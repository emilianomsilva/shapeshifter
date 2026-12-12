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
  cmds.add(DrawCmd(kind: cmdText, x: x, y: y, lineHeight: style.lineHeight,
                   text: text, fontSize: fontSize, fontWeight: style.fontWeight, color: color))

proc emitBoxRect*(rect: Rect; style: VisualStyle; effOpacity: float32; cmds: var seq[DrawCmd]) =
  cmds.add(DrawCmd(
    kind: cmdRect, rect: rect, fillColor: scaleAlpha(style.bgColor, effOpacity),
    borderColor: scaleAlpha(style.borderColor, effOpacity), borderWidth: style.borderWidth,
    radius: style.radius, radii: effRadii(style), hasRadii: style.hasRadii,
    edgeWidths: effEdgeWidths(style), edgeColors: effEdgeColors(style, effOpacity),
    hasEdgeBorders: style.hasEdgeBorders
  ))
