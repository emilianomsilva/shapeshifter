func resolvedUnderlineColor(seg: DecorationSegment; effOpacity: float32;
                            effText: Color): Color {.inline.} =
  ## Winning underline color, else the segment fg, else the line text color.
  ## effText is already alpha-scaled by the caller; never scale it again.
  if seg.hasUnderlineColor:
    result = scaleAlpha(seg.underlineColor, effOpacity)
  elif seg.hasFgColor:
    result = scaleAlpha(seg.fgColor, effOpacity)
  else:
    result = effText

proc squigglyPoints(x0, x1, baseY: float32): seq[float32] =
  ## Zigzag polyline points (alternating x, y) for one ukSquiggly segment:
  ## nominal 4px tooth (at least 2 steps so narrow segments still zig) and
  ## 1.5px amplitude around baseY. Emitted as a cmdPath stroke (both the GL
  ## and software renderers stroke open cmdPath polylines), not rects.
  if x1 <= x0:
    return @[]
  let width = x1 - x0
  var steps = int(width / 4.0'f32)
  if steps < 2:
    steps = 2
  let amp = 1.5'f32
  result = newSeqOfCap[float32]((steps + 1) * 2)
  for k in 0 .. steps:
    let px = x0 + width * float32(k) / float32(steps)
    let py = if (k mod 2) == 0: baseY - amp else: baseY + amp
    result.add(px)
    result.add(py)

var decStartsScratch {.threadvar.}: seq[float32]
var decEndsScratch {.threadvar.}: seq[float32]

proc emitDecoratedTextLine(node: InteractiveNode; vl: VisualLine; ly: float32;
                           contentX: float32; style: VisualStyle; effOpacity: float32;
                           effText: Color; measure: TextMeasurer;
                           cmds: var seq[DrawCmd]) =
  ## Segmented emission for one decorated line (ADR-011 follow-up):
  ## decorations are caller-owned; core never rewrites stored runs on edit or
  ## undo (callers shift/clamp/clear them), it only clips/snaps copies here.
  ## Per line, z-order is: node background, selection (emitted by the caller
  ## before this proc), segment backgrounds, segment text, underlines, then
  ## the caret (emitted by the caller after). Segment x offsets reuse the
  ## line-local linePrefixWidth so wrapped lines measure from their own start.
  let segs = decorationSegmentsForVisualLine(vl, node.taState.decorations)
  var starts = addr decStartsScratch
  var ends = addr decEndsScratch
  starts[].setLen(0); ends[].setLen(0)
  for seg in segs:
    starts[].add(linePrefixWidth(vl, seg.startRune, style.fontSize, style.fontWeight, measure, style.monospace))
    ends[].add(linePrefixWidth(vl, seg.endRune, style.fontSize, style.fontWeight, measure, style.monospace))
  for i in 0 ..< segs.len:
    if segs[i].hasBgColor:
      emitFlatRect(Rect(x: contentX + starts[][i] - node.taState.scrollX, y: ly + 2.0'f32,
                      w: max(1.0'f32, ends[][i] - starts[][i]),
                      h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(segs[i].bgColor, effOpacity), 0.0'f32, cmds)
  for i in 0 ..< segs.len:
    let segText = runeSlice(vl.text, segs[i].startRune - vl.startRune,
                            segs[i].endRune - vl.startRune)
    if segText.len == 0:
      continue
    let segColor = if segs[i].hasFgColor: scaleAlpha(segs[i].fgColor, effOpacity)
                   else: effText
    cmds.add(DrawCmd(kind: cmdText, x: contentX + starts[][i] - node.taState.scrollX, y: ly,
                     lineHeight: style.lineHeight, text: segText, fontSize: style.fontSize,
                     fontWeight: style.fontWeight, color: segColor, monospace: style.monospace, letterSpacing: style.letterSpacing))
  for i in 0 ..< segs.len:
    case segs[i].underlineKind
    of ukNone:
      discard
    of ukSolid:
      emitFlatRect(Rect(x: contentX + starts[][i] - node.taState.scrollX,
                      y: ly + style.lineHeight - 2.0'f32,
                      w: max(1.0'f32, ends[][i] - starts[][i]), h: 1.0'f32),
                 resolvedUnderlineColor(segs[i], effOpacity, effText), 0.0'f32, cmds)
    of ukSquiggly:
      let segX0 = contentX + starts[][i] - node.taState.scrollX
      let segX1 = contentX + ends[][i] - node.taState.scrollX
      var sqPts = squigglyPoints(segX0, segX1, ly + style.lineHeight - 2.0'f32)
      cmds.add(DrawCmd(kind: cmdPath, points: move(sqPts), closed: false,
                       pathFillColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                       strokeColor: resolvedUnderlineColor(segs[i], effOpacity, effText),
                       strokeWidth: 1.0'f32))

include ./text_area_scrollbars_inc

proc emitTextAreaDrawCmds*(node: var InteractiveNode; state: UiInputState;
                           style: VisualStyle; effOpacity: float32;
                           measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  ## node is `var` solely so the wrap cache in taState can be populated and
  ## reused across frames (ADR-011); no other node field is mutated and the
  ## emitted DrawCmds are identical to the uncached computation.
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)
  emitBoxRect(node.rect, style, effOpacity, cmds)
  let gw = gutterWidthFor(node)
  let contentX = node.rect.x + gw + style.padding.left
  let contentW = max(8.0'f32, node.rect.w - gw - style.padding.left - style.padding.right)
  ensureTextAreaWrap(node, contentW, style.fontSize, style.fontWeight, measure, style.monospace)
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  if gw > 0.0'f32:
    emitFlatRect(Rect(x: node.rect.x, y: node.rect.y, w: gw, h: node.rect.h),
               scaleAlpha(node.textArea.lineNumberBgColor, effOpacity), 0.0'f32, cmds)
    ## AUDIT §5.1: 1px divider hairline between gutter and text.
    emitFlatRect(Rect(x: node.rect.x + gw - 1.0'f32, y: node.rect.y, w: 1.0'f32, h: node.rect.h),
               scaleAlpha(style.borderColor, effOpacity), 0.0'f32, cmds)
  ## AUDIT #11: when horizontally scrolled, clip text to the content region
  ## (starting after the gutter) so it can never paint over the line numbers.
  let textClipPushed = node.taState.scrollX > 0.0'f32
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
      x: node.rect.x + gw, y: node.rect.y,
      w: max(0.0'f32, node.rect.w - gw), h: node.rect.h)))
  let isFoc = (state.focusedId == node.id) and not node.disabled
  let (selS, selE) = node.selectionRange()
  let cVLine = visualLineForCaret(node.taState.wrapCacheLines, node.caretRuneIdx)
  let effText = scaleAlpha(style.textColor, effOpacity)

  for idx in 0 ..< node.taState.wrapCacheLines.len:
    let ly = node.rect.y + style.padding.top + float32(idx) * style.lineHeight - node.taState.scrollY
    if ly + style.lineHeight < node.rect.y or ly > node.rect.y + node.rect.h: continue
    let vl = node.taState.wrapCacheLines[idx]
    if gw > 0.0'f32 and vl.isFirstInLogical:
      let numStr = $(vl.logicalIdx + 1'i32)
      ## Gutter digits follow the textarea flag: mono digits keep a stable
      ## right-aligned column when the editor face is monospace.
      let nw = measure(numStr, style.fontSize * 0.85'f32, 400'i32, style.monospace)
      cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + max(2.0'f32, gw - nw - 6.0'f32), y: ly,
                       lineHeight: style.lineHeight, text: numStr, fontSize: style.fontSize * 0.85'f32,
                       fontWeight: 400'i32, color: scaleAlpha(node.textArea.lineNumberColor, effOpacity),
                       monospace: style.monospace, letterSpacing: style.letterSpacing))
    if node.textArea.currentLineHighlight and isFoc and idx == cVLine:
      ## Steady caret-line band (drawn regardless of the caret blink phase):
      ## behind selection/text, above the node bg, spanning the visible
      ## content width. Fill is the selection color at 35% alpha (x
      ## effOpacity), so the band stays subordinate to a real selection.
      ## Horizontal scroll does not shift it (it covers the viewport width);
      ## vertical placement follows the loop's ly (scrollY) math.
      emitFlatRect(Rect(x: contentX, y: ly + 2.0'f32, w: contentW,
                      h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(style.selectionColor, effOpacity * 0.35'f32), 0.0'f32, cmds)
    if isFoc and node.hasSelection() and selE > vl.startRune and selS < vl.endRune:
      let s0 = max(selS, vl.startRune); let e0 = min(selE, vl.endRune)
      let sx = linePrefixWidth(vl, s0, style.fontSize, style.fontWeight, measure, style.monospace)
      let ex = linePrefixWidth(vl, e0, style.fontSize, style.fontWeight, measure, style.monospace)
      emitFlatRect(Rect(x: contentX + sx - node.taState.scrollX, y: ly + 2.0'f32,
                      w: max(3.0'f32, ex - sx), h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(style.selectionColor, effOpacity), 2.0'f32, cmds)
    if vl.text.len > 0 and node.taState.decorations.len == 0:
      ## Golden path: with no decorations the emitted sequence is identical
      ## to the pre-decoration single-color emission, field for field.
      cmds.add(DrawCmd(kind: cmdText, x: contentX - node.taState.scrollX, y: ly,
                       lineHeight: style.lineHeight, text: vl.text, fontSize: style.fontSize,
                       fontWeight: style.fontWeight, color: effText, monospace: style.monospace, letterSpacing: style.letterSpacing))
    elif vl.text.len > 0:
      emitDecoratedTextLine(node, vl, ly, contentX, style, effOpacity, effText, measure, cmds)
    elif idx == 0 and node.text.len == 0 and node.placeholder.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: contentX, y: ly, lineHeight: style.lineHeight,
                       text: node.placeholder, fontSize: style.fontSize,
                       fontWeight: style.fontWeight, color: scaleAlpha(node.placeholderColor, effOpacity),
                       monospace: style.monospace, letterSpacing: style.letterSpacing))
    if isFoc and state.caretVisible and idx == cVLine:
      let cx = linePrefixWidth(vl, node.caretRuneIdx, style.fontSize, style.fontWeight, measure, style.monospace)
      emitFlatRect(Rect(x: contentX + cx - node.taState.scrollX, y: ly + 2.0'f32,
                      w: 1.5'f32, h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 effText, 0.0'f32, cmds)
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPop))
  emitTextAreaScrollbars(node, style, effOpacity, effText, contentX, contentW, measure, cmds)
  cmds.add(DrawCmd(kind: cmdClipPop))
