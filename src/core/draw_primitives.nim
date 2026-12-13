## Shared DrawCmd primitives: alpha scaling + box/text emitters.
## Layer 2 (core): imports contracts/* and std/math ONLY.
## Single canonical home for the helpers that were previously copied into
## draw_builder/multiline_text/rich_text/widgets_forms/widgets_table/scene2d
## (post-audit dedupe, Phase 21); breaking the draw_builder<->draw_viewport
## import cycle in the process.

import std/math
import contracts/[draw_cmd, geometry, style]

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
  let activeShadows: seq[BoxShadow] = if style.shadows.len > 0: style.shadows
                                      else: @[style.shadow]
  for sh in activeShadows:
    let sc = scaleAlpha(sh.color, effOpacity)
    if sc.a > 0'u8:
      cmds.add(DrawCmd(kind: cmdShadow, shadowRect: rect, shadowRadii: radii,
        offsetX: sh.offsetX, offsetY: sh.offsetY, blurRadius: sh.blurRadius,
        spreadRadius: sh.spreadRadius, shadowColor: sc, inset: sh.inset))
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
