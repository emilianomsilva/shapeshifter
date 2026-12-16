## Shared DrawCmd primitives: alpha scaling + box/text emitters.
## Layer 2 (core): imports contracts/* and std/math ONLY.
## Single canonical home for the helpers that were previously copied into
## draw_builder/multiline_text/rich_text/widgets_forms/widgets_table/scene2d
## (post-audit dedupe, Phase 21); breaking the draw_builder<->draw_viewport
## import cycle in the process.

import std/[base64, math, tables, unicode]
import contracts/[draw_cmd, geometry, layout_ext_types, i18n_types, nodes, style]
import ./[i18n, text_utf8]

const
  TransparentColor* = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)

func scaleAlpha*(c: Color; opacity: float32): Color {.inline.} =
  let clamped = clamp(opacity, 0.0'f32, 1.0'f32)
  result = Color(
    r: c.r, g: c.g, b: c.b,
    a: uint8(clamp(int(round(float32(c.a) * clamped)), 0, 255))
  )

func effRadii*(style: VisualStyle): CornerRadii {.inline.} =
  if style.hasRadii: style.radii
  else: CornerRadii(topLeft: style.radius, topRight: style.radius,
                    bottomRight: style.radius, bottomLeft: style.radius)

func effEdgeWidths*(style: VisualStyle): EdgeInsets {.inline.} =
  if style.hasEdgeBorders: style.edgeWidths
  else: EdgeInsets(top: style.borderWidth, right: style.borderWidth,
                   bottom: style.borderWidth, left: style.borderWidth)

func effEdgeColors*(style: VisualStyle; effOpacity: float32): EdgeColors {.inline.} =
  if style.hasEdgeBorders:
    EdgeColors(
      top: scaleAlpha(style.edgeColors.top, effOpacity),
      right: scaleAlpha(style.edgeColors.right, effOpacity),
      bottom: scaleAlpha(style.edgeColors.bottom, effOpacity),
      left: scaleAlpha(style.edgeColors.left, effOpacity)
    )
  else:
    let bc = scaleAlpha(style.borderColor, effOpacity)
    EdgeColors(top: bc, right: bc, bottom: bc, left: bc)

func hasAnyBorder*(ew: EdgeInsets; ec: EdgeColors): bool {.inline.} =
  (ew.top > 0.0'f32 and ec.top.a > 0'u8) or
    (ew.right > 0.0'f32 and ec.right.a > 0'u8) or
    (ew.bottom > 0.0'f32 and ec.bottom.a > 0'u8) or
    (ew.left > 0.0'f32 and ec.left.a > 0'u8)

proc emitFlatRect*(rect: Rect; fill: Color; radius = 0.0'f32; cmds: var seq[DrawCmd]) {.inline.} =
  cmds.add(DrawCmd(kind: cmdRect, rect: rect, fillColor: fill,
                   borderColor: TransparentColor, borderWidth: 0.0'f32, radius: radius))

proc emitTextLine*(x, y: float32; style: VisualStyle; text: string; fontSize: float32;
                  color: Color; cmds: var seq[DrawCmd]) {.inline.} =
  ## AUDIT §1.5: letterSpacing is forwarded (was dropped on every core path).
  cmds.add(DrawCmd(kind: cmdText, x: x, y: y, lineHeight: style.lineHeight,
                   text: text, fontSize: fontSize, fontWeight: style.fontWeight, color: color,
                   monospace: style.monospace, letterSpacing: style.letterSpacing))

func strokeCapOf*(i: int32): StrokeCapKind {.inline.} =
  case i
  of 1'i32: scRound
  of 2'i32: scSquare
  else: scButt

func strokeJoinOf*(i: int32): StrokeJoinKind {.inline.} =
  case i
  of 1'i32: sjRound
  of 2'i32: sjBevel
  else: sjMiter

proc flattenVectorOp*(opKind: int32; points: openArray[float32]; closed: bool): seq[float32] =
  ## ADR-015: flatten voQuad(1)/voCubic(2)/voArc(3) ops to polylines in the same
  ## coordinate space; voPolyline(0) passes through. Arc encodes
  ## [cx, cy, rx, ry, startDeg, endDeg] (degrees, y-down clockwise).
  result = newSeqOfCap[float32](points.len * 2)
  case opKind
  of 1'i32: ## quadratic: start, control, end
    if points.len < 6: return @[]
    let steps = 16
    for i in 0 .. steps:
      let t = float32(i) / float32(steps)
      let u = 1.0'f32 - t
      result.add(u * u * points[0] + 2.0'f32 * u * t * points[2] + t * t * points[4])
      result.add(u * u * points[1] + 2.0'f32 * u * t * points[3] + t * t * points[5])
  of 2'i32: ## cubic: start, c1, c2, end
    if points.len < 8: return @[]
    let steps = 24
    for i in 0 .. steps:
      let t = float32(i) / float32(steps)
      let u = 1.0'f32 - t
      result.add(u * u * u * points[0] + 3.0'f32 * u * u * t * points[2] +
                 3.0'f32 * u * t * t * points[4] + t * t * t * points[6])
      result.add(u * u * u * points[1] + 3.0'f32 * u * u * t * points[3] +
                 3.0'f32 * u * t * t * points[5] + t * t * t * points[7])
  of 3'i32: ## arc
    if points.len < 6: return @[]
    let steps = 32
    for i in 0 .. steps:
      let deg = points[4] + (points[5] - points[4]) * float32(i) / float32(steps)
      let rad = deg * (PI / 180.0'f32)
      result.add(points[0] + points[2] * cos(rad))
      result.add(points[1] + points[3] * sin(rad))
  else:
    if closed and points.len >= 4:
      result = @points[0 ..< points.len]
    else:
      result = @points[0 ..< points.len]

proc emitStyleShadowAndOutline*(rect: Rect; style: VisualStyle; effOpacity: float32;
                                cmds: var seq[DrawCmd]) =
  ## ADR-015: emit legacy single shadow plus the multi-shadow list, then the
  ## exterior outline (focus ring) inflated by offset+width so it never
  ## shifts layout. Callers emit this before the fill so the fill cannot be
  ## punched by a translucent outline/hairline (AUDIT §2.2 premultiplied fix
  ## lives in the backends' border compositing).
  let radii = effRadii(style)
  template emitOneShadow(sh: BoxShadow) =
    let sc = scaleAlpha(sh.color, effOpacity)
    if sc.a > 0'u8:
      cmds.add(DrawCmd(kind: cmdShadow, shadowRect: rect, shadowRadii: radii,
        offsetX: sh.offsetX, offsetY: sh.offsetY, blurRadius: sh.blurRadius,
        spreadRadius: sh.spreadRadius, shadowColor: sc, inset: sh.inset))
  if style.shadows.len > 0:
    for sh in style.shadows:
      emitOneShadow(sh)
  else:
    emitOneShadow(style.shadow)
  if style.outlineWidth > 0.0'f32 and style.outlineColor.a > 0'u8:
    let grow = style.outlineOffset + style.outlineWidth
    let oc = scaleAlpha(style.outlineColor, effOpacity)
    if oc.a > 0'u8:
      cmds.add(DrawCmd(kind: cmdRect,
        rect: Rect(x: rect.x - grow, y: rect.y - grow,
                   w: rect.w + grow * 2.0'f32, h: rect.h + grow * 2.0'f32),
        fillColor: TransparentColor, borderColor: oc,
        borderWidth: style.outlineWidth, radius: style.radius + grow,
        radii: CornerRadii(topLeft: radii.topLeft + grow, topRight: radii.topRight + grow,
                           bottomRight: radii.bottomRight + grow, bottomLeft: radii.bottomLeft + grow),
        hasRadii: true,
        edgeWidths: EdgeInsets(top: style.outlineWidth, right: style.outlineWidth,
                               bottom: style.outlineWidth, left: style.outlineWidth),
        edgeColors: EdgeColors(top: oc, right: oc, bottom: oc, left: oc),
        hasEdgeBorders: true))

proc emitBoxRect*(rect: Rect; style: VisualStyle; effOpacity: float32; cmds: var seq[DrawCmd]) =
  cmds.add(DrawCmd(
    kind: cmdRect, rect: rect, fillColor: scaleAlpha(style.bgColor, effOpacity),
    borderColor: scaleAlpha(style.borderColor, effOpacity), borderWidth: style.borderWidth,
    radius: style.radius, radii: effRadii(style), hasRadii: style.hasRadii,
    edgeWidths: effEdgeWidths(style), edgeColors: effEdgeColors(style, effOpacity),
    hasEdgeBorders: style.hasEdgeBorders
  ))

proc copyRuneRange*(dst: var string; off: int; s: string;
                    startRune, endRune: int32): int =
  ## runeSlice into a caller-owned scratch buffer (same byte-range semantics).
  if endRune <= startRune or s.len == 0: return 0
  let sByte = runeByteOffset(s, startRune)
  let eByte = runeByteOffset(s, endRune)
  if sByte >= eByte: return 0
  result = eByte - sByte
  dst.setLen(off + result)
  copyMem(dst[off].addr, s[sByte].addr, result)

proc setRuneRange*(dst: var string; s: string; startRune, endRune: int32) =
  dst.setLen(0)
  discard copyRuneRange(dst, 0, s, startRune, endRune)

func hasVisibleTextAscii*(s: string): bool {.inline.} =
  ## Non-allocating equivalent of `s.strip().len > 0` for strutils Whitespace.
  for ch in s:
    if ch notin {' ', '\t', '\v', '\r', '\l', '\f'}:
      return true
  result = false

type
  FitCacheKey = object
    text: string
    maxWidth, fontSize, minFontSize, letterSpacing: float32
    fontWeight: int32
    policy: OverflowPolicy
    mono: bool
    procPtr, envPtr: uint
  FitCacheEntry = object
    fittedText: string
    fittedFontSize: float32
    needsClip: bool
    fittedWidth: float32

const FitCacheCap = 1024
var fitCache {.threadvar.}: Table[FitCacheKey, FitCacheEntry]
var fitCacheOrder {.threadvar.}: seq[FitCacheKey]
var fitCacheHead {.threadvar.}: int
var fitCacheInit {.threadvar.}: bool

proc fitTextToWidthCached*(text: string; maxWidth, fontSize: float32; fontWeight: int32;
                           policy: OverflowPolicy; minFontSize: float32;
                           measure: TextMeasurer; letterSpacing = 0.0'f32;
                           mono = false):
    tuple[fittedText: string, fittedFontSize: float32, needsClip: bool, fittedWidth: float32] =
  ## Bounded FIFO cache around fitTextToWidth for per-frame table/viewport/form
  ## cells; the cache key covers every fit input (content, geometry, policy and
  ## measurer identity), so invalidated rows/fonts simply miss.
  if not fitCacheInit:
    fitCache = initTable[FitCacheKey, FitCacheEntry]()
    fitCacheOrder = @[]
    fitCacheHead = 0
    fitCacheInit = true
  let key = FitCacheKey(text: text, maxWidth: maxWidth, fontSize: fontSize,
    minFontSize: minFontSize, letterSpacing: letterSpacing, fontWeight: fontWeight,
    policy: policy, mono: mono, procPtr: cast[uint](rawProc(measure)),
    envPtr: cast[uint](rawEnv(measure)))
  fitCache.withValue(key, entry):
    return (entry.fittedText, entry.fittedFontSize, entry.needsClip, entry.fittedWidth)
  let fit = fitTextToWidth(text, maxWidth, fontSize, fontWeight, policy, minFontSize,
                           measure, letterSpacing, mono)
  var fittedW = measure(fit.fittedText, fit.fittedFontSize, fontWeight, mono)
  if letterSpacing != 0.0'f32 and fit.fittedText.len > 0:
    fittedW += float32(max(0, fit.fittedText.runeLen - 1)) * letterSpacing
  var entry = FitCacheEntry(fittedText: fit.fittedText, fittedFontSize: fit.fittedFontSize,
                            needsClip: fit.needsClip, fittedWidth: fittedW)
  if fitCacheOrder.len < FitCacheCap:
    fitCacheOrder.add(key)
  else:
    let oldKey = fitCacheOrder[fitCacheHead]
    fitCache.del(oldKey)
    fitCacheOrder[fitCacheHead] = key
    fitCacheHead = (fitCacheHead + 1) mod FitCacheCap
  fitCache[key] = entry
  result = (fit.fittedText, fit.fittedFontSize, fit.needsClip, entry.fittedWidth)
# ---- Image metadata + BoxFit draw-rect / UV-srcRect math (WF-01) ----

func readBe32(raw: string; off: int): int32 {.inline.} =
  let v = (int64(ord(raw[off])) shl 24) or (int64(ord(raw[off + 1])) shl 16) or
          (int64(ord(raw[off + 2])) shl 8) or int64(ord(raw[off + 3]))
  int32(min(v, int64(high(int32))))

proc sniffImageSize*(dataBase64: string): tuple[w, h: int32] =
  ## Pure header sniff for PNG/GIF/JPEG baked assets (no stb_image dependency).
  result = (0'i32, 0'i32)
  if dataBase64.len == 0:
    return
  var raw = ""
  try:
    raw = decode(dataBase64)
  except CatchableError:
    return
  if raw.len >= 24 and raw[0 .. 7] == "\x89PNG\r\n\x1a\n" and raw[12 .. 15] == "IHDR":
    result = (readBe32(raw, 16), readBe32(raw, 20))
    return
  if raw.len >= 10 and (raw[0 .. 5] == "GIF87a" or raw[0 .. 5] == "GIF89a"):
    result = (int32(ord(raw[6])) or (int32(ord(raw[7])) shl 8),
              int32(ord(raw[8])) or (int32(ord(raw[9])) shl 8))
    return
  if raw.len >= 4 and ord(raw[0]) == 0xFF and ord(raw[1]) == 0xD8:
    var i = 2
    while i + 3 < raw.len:
      if ord(raw[i]) != 0xFF:
        inc i
        continue
      while i < raw.len and ord(raw[i]) == 0xFF: inc i
      if i >= raw.len: break
      let marker = ord(raw[i]); inc i
      if marker == 0xD8 or marker == 0xD9 or marker == 0x01 or
         (marker >= 0xD0 and marker <= 0xD7):
        continue
      if i + 1 >= raw.len: break
      let segLen = int(ord(raw[i])) shl 8 or int(ord(raw[i + 1]))
      if segLen < 2: break
      if marker in [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
                    0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]:
        if i + 6 < raw.len:
          result = (int32((ord(raw[i + 5]) shl 8) or ord(raw[i + 6])),
                    int32((ord(raw[i + 3]) shl 8) or ord(raw[i + 4])))
        break
      i += segLen

proc imageAssetDims*(a: ImageAsset): tuple[w, h: int32] =
  if a.width > 0'i32 and a.height > 0'i32: (a.width, a.height)
  else: sniffImageSize(a.dataBase64)

proc imageDimsById*(images: openArray[ImageAsset]; id: string): tuple[w, h: int32] =
  for a in images:
    if a.id == id:
      return imageAssetDims(a)
  result = (0'i32, 0'i32)

proc fitImageRect*(dst: Rect; srcW, srcH: int32; fit: BoxFit):
    tuple[rect: Rect, srcRect: Rect, hasSrcRect: bool] =
  ## Computes the draw rect and UV-normalized source crop for all 7 BoxFit modes.
  ## Missing dimensions fall back to legacy full-rect stretch.
  result = (rect: dst, srcRect: Rect(x: 0.0'f32, y: 0.0'f32, w: 1.0'f32, h: 1.0'f32),
            hasSrcRect: false)
  if dst.w <= 0.0'f32 or dst.h <= 0.0'f32 or srcW <= 0'i32 or srcH <= 0'i32:
    return
  let sw = float32(srcW)
  let sh = float32(srcH)
  let srcAspect = sw / sh
  let dstAspect = dst.w / dst.h
  case fit
  of bfFill:
    discard
  of bfContain:
    var dw = dst.w
    var dh = dst.w / srcAspect
    if dh > dst.h:
      dh = dst.h
      dw = dh * srcAspect
    result.rect = Rect(x: dst.x + (dst.w - dw) * 0.5'f32,
                       y: dst.y + (dst.h - dh) * 0.5'f32, w: dw, h: dh)
  of bfCover:
    if dstAspect > srcAspect:
      let cropH = srcAspect / dstAspect
      result.srcRect = Rect(x: 0.0'f32, y: (1.0'f32 - cropH) * 0.5'f32,
                            w: 1.0'f32, h: cropH)
    else:
      let cropW = dstAspect / srcAspect
      result.srcRect = Rect(x: (1.0'f32 - cropW) * 0.5'f32, y: 0.0'f32,
                            w: cropW, h: 1.0'f32)
    result.hasSrcRect = true
  of bfFitWidth:
    let dh = dst.w / srcAspect
    result.rect = Rect(x: dst.x, y: dst.y + (dst.h - dh) * 0.5'f32,
                       w: dst.w, h: dh)
  of bfFitHeight:
    let dw = dst.h * srcAspect
    result.rect = Rect(x: dst.x + (dst.w - dw) * 0.5'f32, y: dst.y,
                       w: dw, h: dst.h)
  of bfNoneFit:
    let nx = dst.x + (dst.w - sw) * 0.5'f32
    let ny = dst.y + (dst.h - sh) * 0.5'f32
    let vx0 = max(dst.x, nx)
    let vy0 = max(dst.y, ny)
    let vx1 = min(dst.x + dst.w, nx + sw)
    let vy1 = min(dst.y + dst.h, ny + sh)
    if vx1 > vx0 and vy1 > vy0:
      result.rect = Rect(x: vx0, y: vy0, w: vx1 - vx0, h: vy1 - vy0)
      if (vx1 - vx0) < sw - 0.001'f32 or (vy1 - vy0) < sh - 0.001'f32:
        result.srcRect = Rect(x: (vx0 - nx) / sw, y: (vy0 - ny) / sh,
                              w: (vx1 - vx0) / sw, h: (vy1 - vy0) / sh)
        result.hasSrcRect = true
  of bfScaleDown:
    let scale = min(1.0'f32, min(dst.w / sw, dst.h / sh))
    let dw = sw * scale
    let dh = sh * scale
    result.rect = Rect(x: dst.x + (dst.w - dw) * 0.5'f32,
                       y: dst.y + (dst.h - dh) * 0.5'f32, w: dw, h: dh)
