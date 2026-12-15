func hasVisibleRichText(s: string): bool =
  for r in runes(s):
    if not isWhiteSpace(r):
      return true
  result = false

type RichRun = tuple[rect: Rect, color: Color]
var richEmitScratch {.threadvar.}: seq[RichFragment]
var richBgRuns {.threadvar.}: seq[RichRun]
var richUlRuns {.threadvar.}: seq[RichRun]

proc emitRichTextDrawCmds*(node: InteractiveNode; style: VisualStyle; dir: LayoutDirection;
                           effOpacity: float32; measure: TextMeasurer;
                           cmds: var seq[DrawCmd]) =
  ## Emits DrawCmds for rich inline spans (shadows, gradients, code pills, links, bold/italic text).
  const Trans = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)

  if style.gradient.kind != gkNone and style.gradient.stops.len >= 2:
    var scaledStops = newSeqOfCap[GradientStop](style.gradient.stops.len)
    for st in style.gradient.stops:
      scaledStops.add(GradientStop(offset: st.offset, color: scaleAlpha(st.color, effOpacity)))
    var sg = GradientSpec(kind: style.gradient.kind, angleDeg: style.gradient.angleDeg,
                          cx: style.gradient.cx, cy: style.gradient.cy, stops: move(scaledStops))
    cmds.add(DrawCmd(kind: cmdGradient, gradRect: node.rect, gradRadii: effRadii(style),
                     gradient: move(sg), gradEdgeWidths: effEdgeWidths(style),
                     gradEdgeColors: effEdgeColors(style, effOpacity)))
  else:
    emitBoxRect(node.rect, style, effOpacity, cmds)
  layoutRichSpansInto(node.spans, node.rect, style, dir, measure, richEmitScratch)
  let frags = addr richEmitScratch
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  ## AUDIT §5.1: merge contiguous same-color bg pills and underline runs
  ## across word fragments (was a disconnected pill/gap per word).
  richBgRuns.setLen(0)
  richUlRuns.setLen(0)
  for f in frags[]:
    if f.hasBgColor and hasVisibleRichText(f.text):
      let pill = Rect(x: f.rect.x + 1.0'f32, y: f.rect.y + 1.0'f32,
                      w: max(2.0'f32, f.rect.w - 2.0'f32), h: max(2.0'f32, f.rect.h - 2.0'f32))
      if richBgRuns.len > 0 and richBgRuns[^1].color == f.bgColor and
         abs(pill.y - richBgRuns[^1].rect.y) < 0.5'f32 and
         abs(pill.x - (richBgRuns[^1].rect.x + richBgRuns[^1].rect.w)) < 3.0'f32:
        richBgRuns[^1].rect.w = (pill.x + pill.w) - richBgRuns[^1].rect.x
      else:
        richBgRuns.add((pill, f.bgColor))
    if f.underline and hasVisibleRichText(f.text):
      let ulRect = Rect(x: f.rect.x, y: f.rect.y + style.lineHeight - 2.0'f32, w: f.rect.w, h: 1.0'f32)
      if richUlRuns.len > 0 and richUlRuns[^1].color == f.color and
         abs(ulRect.y - richUlRuns[^1].rect.y) < 0.5'f32 and
         abs(ulRect.x - (richUlRuns[^1].rect.x + richUlRuns[^1].rect.w)) < 3.0'f32:
        richUlRuns[^1].rect.w = (ulRect.x + ulRect.w) - richUlRuns[^1].rect.x
      else:
        richUlRuns.add((ulRect, f.color))
  for (r, col) in richBgRuns:
    cmds.add(DrawCmd(kind: cmdRect, rect: r, fillColor: scaleAlpha(col, effOpacity),
                     borderColor: Trans, borderWidth: 0.0'f32, radius: 4.0'f32))
  for f in frags[]:
    let fw = if f.bold: max(700'i32, style.fontWeight) else: style.fontWeight
    let textX = if f.code: f.rect.x + 3.0'f32 else: f.rect.x
    cmds.add(DrawCmd(
      kind: cmdText, x: textX, y: f.rect.y, lineHeight: style.lineHeight,
      text: f.text, fontSize: f.fontSize, fontWeight: fw,
      color: scaleAlpha(f.color, effOpacity), italic: f.italic, monospace: f.code,
      letterSpacing: style.letterSpacing
    ))
  for (r, col) in richUlRuns:
    cmds.add(DrawCmd(
      kind: cmdRect, rect: r,
      fillColor: scaleAlpha(col, effOpacity),
      borderColor: Trans, borderWidth: 0.0'f32, radius: 0.0'f32
    ))
  cmds.add(DrawCmd(kind: cmdClipPop))
