## Rich inline typography engine (<b>, <i>, <code>, <a> links) with word wrapping & BiDi.
## Specification: docs/09_WEBVIEW_PARITY_VISION.md Phase 9 & spec/ir_schema_v2.json.

import std/[hashes, math, tables, unicode]
import contracts/[draw_cmd, geometry, i18n_types, nodes, style, typography_types]
import ./[bidi, draw_primitives, text_utf8]

type
  RichFragment* = object
    rect*: Rect
    spanIdx*: int32
    text*: string
    bold*: bool
    italic*: bool
    code*: bool
    underline*: bool
    href*: string
    color*: Color
    bgColor*: Color
    hasBgColor*: bool
    fontSize*: float32

func hasRichLinks*(node: InteractiveNode): bool {.inline.} =
  for sp in node.spans:
    if sp.href.len > 0: return true
  result = false

type
  Token = object
    text: string
    spanIdx: int32
    isNewline: bool
    isSpace: bool
    span: RichSpan

proc tokenizeSpans(spans: openArray[RichSpan]): seq[Token] =
  result = @[]
  for idx, sp in spans:
    var i = 0
    let s = sp.text
    while i < s.len:
      if s[i] == '\n':
        result.add(Token(spanIdx: int32(idx), isNewline: true, span: sp))
        inc i
      elif s[i] == ' ':
        var j = i
        while j < s.len and s[j] == ' ': inc j
        result.add(Token(text: s[i ..< j], spanIdx: int32(idx), isSpace: true, span: sp))
        i = j
      else:
        var j = i
        while j < s.len and s[j] != ' ' and s[j] != '\n': inc j
        result.add(Token(text: s[i ..< j], spanIdx: int32(idx), span: sp))
        i = j

proc pushRichChunk(tk: Token; chunk: string; chunkW, maxW: float32;
                   style: VisualStyle; dir: LayoutDirection;
                   col, defCodeBg: Color;
                   lines: var seq[seq[RichFragment]];
                   lineWidths: var seq[float32]) =
  if lines[^1].len > 0 and not tk.isSpace and lineWidths[^1] + chunkW > maxW:
    lines.add(@[])
    lineWidths.add(0.0'f32)
  let visText =
    if dir == ldRtl or detectParaDirection(chunk, dir) == ldRtl:
      reorderBidiLine(chunk, dir).visualText
    else: chunk
  lines[^1].add(RichFragment(
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: chunkW, h: style.lineHeight),
    spanIdx: tk.spanIdx, text: visText, bold: tk.span.bold, italic: tk.span.italic,
    code: tk.span.code, underline: tk.span.underline or tk.span.href.len > 0,
    href: tk.span.href, color: col,
    bgColor: if tk.span.hasBgColor: tk.span.bgColor else: defCodeBg,
    hasBgColor: tk.span.hasBgColor or tk.span.code,
    fontSize: style.fontSize
  ))
  lineWidths[^1] += chunkW

proc appendTokenOrSplit(tk: Token; maxW: float32; style: VisualStyle;
                              dir: LayoutDirection; measure: TextMeasurer;
                              lines: var seq[seq[RichFragment]];
                              lineWidths: var seq[float32]) =
  let fw = if tk.span.bold: max(700'i32, style.fontWeight) else: style.fontWeight
  let padCode = if tk.span.code: 6.0'f32 else: 0.0'f32
  let col = if tk.span.hasColor: tk.span.color else: style.textColor
  let txtLum = int(style.textColor.r) * 299 + int(style.textColor.g) * 587 + int(style.textColor.b) * 114
  let defCodeBg =
    if txtLum < 128000: Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)
    else: Color(r: 36'u8, g: 46'u8, b: 64'u8, a: 255'u8)

  let w = measure(tk.text, style.fontSize, fw, tk.span.code) + padCode
  if tk.isSpace or w <= maxW:
    pushRichChunk(tk, tk.text, w, maxW, style, dir, col, defCodeBg, lines, lineWidths)
    return
  # Grapheme-break oversized non-space token so long URLs/words wrap cleanly.
  let totalRunes = int32(tk.text.runeLen)
  var cur = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
  var chunkStart = 0
  while cur.byteIdx < tk.text.len:
    let nextStep = advanceGraphemeCursor(tk.text, cur, totalRunes)
    let candidate = tk.text[chunkStart ..< nextStep.cursor.byteIdx]
    let cw = measure(candidate, style.fontSize, fw, tk.span.code) + padCode
    if cw > maxW and cur.byteIdx > chunkStart:
      let piece = tk.text[chunkStart ..< cur.byteIdx]
      pushRichChunk(tk, piece, measure(piece, style.fontSize, fw, tk.span.code) + padCode,
                    maxW, style, dir, col, defCodeBg, lines, lineWidths)
      chunkStart = cur.byteIdx
    else:
      cur = nextStep.cursor
  if chunkStart < tk.text.len:
    let piece = tk.text[chunkStart .. ^1]
    pushRichChunk(tk, piece, measure(piece, style.fontSize, fw, tk.span.code) + padCode,
                  maxW, style, dir, col, defCodeBg, lines, lineWidths)

type
  RichCacheKey = object
    spansFp: uint64
    spanCount: int32
    w: float32
    padLeft, padRight, padTop: float32
    fontSize: float32
    fontWeight: int32
    lineHeight: float32
    textAlign: TextAlign
    textColor: Color
    dir: LayoutDirection
    procPtr: uint
    envPtr: uint
  RichCacheEntry = object
    frags: seq[RichFragment]

func mixRich(h: var uint64; v: uint64) {.inline.} =
  h = (h xor v) * 0x100000001b3'u64

func colorBits(c: Color): uint64 {.inline.} =
  uint64(c.r) or (uint64(c.g) shl 8) or (uint64(c.b) shl 16) or (uint64(c.a) shl 24)

func richSpansFingerprint(spans: openArray[RichSpan]): uint64 =
  var h = 0xcbf29ce484222325'u64
  mixRich(h, uint64(spans.len))
  for sp in spans:
    mixRich(h, uint64(hash(sp.text)))
    mixRich(h, uint64(hash(sp.i18nKey)))
    mixRich(h, uint64(hash(sp.href)))
    var flags = 0'u64
    if sp.bold: flags = flags or 1'u64
    if sp.italic: flags = flags or 2'u64
    if sp.code: flags = flags or 4'u64
    if sp.underline: flags = flags or 8'u64
    if sp.hasColor: flags = flags or 16'u64
    if sp.hasBgColor: flags = flags or 32'u64
    mixRich(h, flags)
    mixRich(h, colorBits(sp.color))
    mixRich(h, colorBits(sp.bgColor))
  result = h

func richKey(spans: openArray[RichSpan]; w: float32; style: VisualStyle;
             dir: LayoutDirection; measure: TextMeasurer): RichCacheKey =
  RichCacheKey(spansFp: richSpansFingerprint(spans), spanCount: int32(spans.len),
    w: w, padLeft: style.padding.left, padRight: style.padding.right, padTop: style.padding.top,
    fontSize: style.fontSize, fontWeight: style.fontWeight, lineHeight: style.lineHeight,
    textAlign: style.textAlign, textColor: style.textColor, dir: dir,
    procPtr: cast[uint](rawProc(measure)), envPtr: cast[uint](rawEnv(measure)))

const RichCacheCap = 512
var richLayoutCache {.threadvar.}: Table[RichCacheKey, RichCacheEntry]
var richCacheOrder {.threadvar.}: seq[RichCacheKey]
var richCacheHead {.threadvar.}: int
var richCacheInit {.threadvar.}: bool

proc initRichCache() {.inline.} =
  if not richCacheInit:
    richLayoutCache = initTable[RichCacheKey, RichCacheEntry]()
    richCacheOrder = @[]
    richCacheHead = 0
    richCacheInit = true

proc storeRichCache(key: RichCacheKey; frags: var seq[RichFragment]) =
  if richCacheOrder.len < RichCacheCap:
    richCacheOrder.add(key)
  else:
    richLayoutCache.del(richCacheOrder[richCacheHead])
    richCacheOrder[richCacheHead] = key
    richCacheHead = (richCacheHead + 1) mod RichCacheCap
  richLayoutCache[key] = RichCacheEntry(frags: move(frags))

proc ensureRichFrags(spans: openArray[RichSpan]; box: Rect; style: VisualStyle;
                     dir: LayoutDirection; measure: TextMeasurer): RichCacheKey =
  initRichCache()
  let key = richKey(spans, box.w, style, dir, measure)
  if key in richLayoutCache:
    return key
  var baseFrags: seq[RichFragment] = @[]
  let contentX = style.padding.left
  let maxW = max(16.0'f32, box.w - style.padding.left - style.padding.right)
  let lh = style.lineHeight
  let tokens = tokenizeSpans(spans)

  var lines: seq[seq[RichFragment]] = @[@[]]
  var lineWidths: seq[float32] = @[0.0'f32]

  for tk in tokens:
    if tk.isNewline:
      lines.add(@[])
      lineWidths.add(0.0'f32)
      continue
    if tk.isSpace and lines[^1].len == 0:
      continue
    let fw = if tk.span.bold: max(700'i32, style.fontWeight) else: style.fontWeight
    let padCode = if tk.span.code: 6.0'f32 else: 0.0'f32
    let w = measure(tk.text, style.fontSize, fw, tk.span.code) + padCode
    if not tk.isSpace and w > maxW:
      appendTokenOrSplit(tk, maxW, style, dir, measure, lines, lineWidths)
      continue
    if lines[^1].len > 0 and not tk.isSpace and lineWidths[^1] + w > maxW:
      lines.add(@[])
      lineWidths.add(0.0'f32)
    let col = if tk.span.hasColor: tk.span.color else: style.textColor
    let txtLum = int(style.textColor.r) * 299 + int(style.textColor.g) * 587 + int(style.textColor.b) * 114
    let defCodeBg =
      if txtLum < 128000: Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)
      else: Color(r: 36'u8, g: 46'u8, b: 64'u8, a: 255'u8)
    let visText =
      if dir == ldRtl or detectParaDirection(tk.text, dir) == ldRtl:
        reorderBidiLine(tk.text, dir).visualText
      else: tk.text
    lines[^1].add(RichFragment(
      rect: Rect(x: 0.0'f32, y: 0.0'f32, w: w, h: lh),
      spanIdx: tk.spanIdx, text: visText, bold: tk.span.bold, italic: tk.span.italic,
      code: tk.span.code, underline: tk.span.underline or tk.span.href.len > 0,
      href: tk.span.href, color: col,
      bgColor: if tk.span.hasBgColor: tk.span.bgColor else: defCodeBg,
      hasBgColor: tk.span.hasBgColor or tk.span.code,
      fontSize: style.fontSize
    ))
    lineWidths[^1] += w

  var yCursor = style.padding.top
  for lIdx in 0 ..< lines.len:
    let lw = lineWidths[lIdx]
    let effAlign =
      if dir == ldRtl and style.textAlign == taLeft: taRight
      else: style.textAlign
    var xCursor =
      case effAlign
      of taLeft: contentX
      of taCenter: contentX + max(0.0'f32, (maxW - lw) * 0.5'f32)
      of taRight: contentX + max(0.0'f32, maxW - lw)
    if dir == ldRtl:
      # Reverse outer span order for RTL, while preserving contiguous Latin/LTR run order
      var ordered: seq[RichFragment] = @[]
      var idx = lines[lIdx].high
      while idx >= 0:
        if detectParaDirection(lines[lIdx][idx].text, ldRtl) == ldLtr:
          var startLtr = idx
          while startLtr > 0 and detectParaDirection(lines[lIdx][startLtr - 1].text, ldRtl) == ldLtr:
            dec startLtr
          for k in startLtr .. idx: ordered.add(lines[lIdx][k])
          idx = startLtr - 1
        else:
          ordered.add(lines[lIdx][idx])
          dec idx
      for f in ordered:
        var nf = f
        nf.rect.x = xCursor; nf.rect.y = yCursor
        xCursor += nf.rect.w
        baseFrags.add(nf)
    else:
      for i in 0 .. lines[lIdx].high:
        var f = lines[lIdx][i]
        f.rect.x = xCursor
        f.rect.y = yCursor
        xCursor += f.rect.w
        baseFrags.add(f)
    yCursor += lh

  storeRichCache(key, baseFrags)
  result = key

proc layoutRichSpansInto*(spans: openArray[RichSpan]; box: Rect; style: VisualStyle;
                          dir: LayoutDirection; measure: TextMeasurer;
                          dst: var seq[RichFragment]) =
  ## Like layoutRichSpans but fills a reusable destination seq.
  let key = ensureRichFrags(spans, box, style, dir, measure)
  dst.setLen(0)
  for f in richLayoutCache[key].frags:
    var nf = f
    nf.rect.x += box.x
    nf.rect.y += box.y
    dst.add(nf)

proc layoutRichSpans*(spans: openArray[RichSpan]; box: Rect; style: VisualStyle;
                      dir: LayoutDirection; measure: TextMeasurer): seq[RichFragment] =
  ## Wraps and lays out styled inline spans into positioned fragments inside box.
  layoutRichSpansInto(spans, box, style, dir, measure, result)

proc hitTestRichLink*(node: InteractiveNode; style: VisualStyle; dir: LayoutDirection;
                      measure: TextMeasurer; px, py: float32): string =
  ## Returns href string under (px, py) or "" if pointer is not over a link fragment.
  if not hasRichLinks(node):
    return ""
  let key = ensureRichFrags(node.spans, node.rect, style, dir, measure)
  let bx = node.rect.x
  let by = node.rect.y
  for f in richLayoutCache[key].frags:
    if f.href.len > 0 and px >= f.rect.x + bx and px <= f.rect.x + bx + f.rect.w and
       py >= f.rect.y + by and py <= f.rect.y + by + f.rect.h:
      return f.href
  result = ""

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
