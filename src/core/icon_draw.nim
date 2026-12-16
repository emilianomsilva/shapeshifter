## nkIcon draw emission (ADR-013): vector paths / glyph text / image.
## Layer 2 (core): imports contracts/*, std/[math, unicode], ./draw_primitives.

import std/[math, unicode]
import contracts/[draw_cmd, geometry, nodes, style]
import ./draw_primitives

proc iconColor(specColor: Color; style: VisualStyle; effOpacity: float32;
               useCurrent: bool): Color =
  var base = specColor
  if useCurrent and base.a > 0'u8:
    base = style.textColor
  scaleAlpha(base, effOpacity)

proc emitIconDrawCmds*(node: InteractiveNode; style: VisualStyle;
                       effOpacity: float32; rtl: bool;
                       cmds: var seq[DrawCmd]) =
  ## Emits the node.icon payload. Vector paths scale into the centered
  ## square inscribed in node.rect (uniform scale, never stretched);
  ## directional specs (mirrorRtl) flip horizontally in RTL.
  let spec = node.icon
  if spec.kind == ikNone and spec.paths.len == 0 and
     spec.codepoint == 0'i32 and spec.imageId.len == 0:
    return ## empty spec; named vector specs (kind=ikNone with paths) still draw
  case spec.source
  of iksVector:
    let s = min(node.rect.w, node.rect.h)
    if s <= 0.0'f32:
      return
    let ox = node.rect.x + (node.rect.w - s) * 0.5'f32
    let oy = node.rect.y + (node.rect.h - s) * 0.5'f32
    for op in spec.paths:
      let flatPts = flattenVectorOp(int32(op.opKind), op.points, op.closed)
      if flatPts.len < 4:
        continue
      var worldPts = newSeqOfCap[float32](flatPts.len)
      var pi = 0
      while pi + 1 < flatPts.len:
        var wx = ox + flatPts[pi] * s
        let wy = oy + flatPts[pi + 1] * s
        if spec.mirrorRtl and rtl:
          wx = node.rect.x + node.rect.w - (wx - node.rect.x)
        worldPts.add(wx)
        worldPts.add(wy)
        pi += 2
      cmds.add(DrawCmd(kind: cmdPath, points: worldPts, closed: op.closed,
        pathFillColor: iconColor(op.fillColor, style, effOpacity, spec.useCurrentColor),
        strokeColor: iconColor(op.strokeColor, style, effOpacity, spec.useCurrentColor),
        strokeWidth: op.strokeWidth * s,
        strokeCap: strokeCapOf(op.strokeCap),
        strokeJoin: strokeJoinOf(op.strokeJoin)))
  of iksGlyph:
    if spec.codepoint <= 0'i32:
      return
    let ch = toUTF8(Rune(spec.codepoint))
    if ch.len == 0:
      return
    ## AUDIT §3.1: horizontally centered in the rect and the icon-font role
    ## is forwarded (ADR-015 fontRole) so Fluent/MDL2 faces can be selected.
    let glyphSize = node.rect.h * 0.85'f32
    let glyphW = max(1.0'f32, glyphSize * 0.6'f32)
    cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + max(0.0'f32, (node.rect.w - glyphW) * 0.5'f32),
      y: node.rect.y, lineHeight: node.rect.h, text: ch,
      fontSize: glyphSize, fontWeight: 400'i32, color: scaleAlpha(style.textColor, effOpacity),
      italic: false, monospace: false, letterSpacing: 0.0'f32, fontRole: spec.fontRole))
  of iksImage:
    if spec.imageId.len == 0:
      return
    ## AUDIT §3.1: full-color images are NOT tinted unless useCurrentColor;
    ## the rect is the centered square (no non-square stretch) and RTL
    ## mirroring is applied via a flipped srcRect (UV mirror).
    let s = min(node.rect.w, node.rect.h)
    if s <= 0.0'f32:
      return
    let imgRect = Rect(x: node.rect.x + (node.rect.w - s) * 0.5'f32,
                       y: node.rect.y + (node.rect.h - s) * 0.5'f32, w: s, h: s)
    let tint = if spec.useCurrentColor: scaleAlpha(style.textColor, effOpacity)
               else: Color(r: 255'u8, g: 255'u8, b: 255'u8,
                           a: uint8(clamp(int(round(255.0'f32 * clamp(effOpacity, 0.0'f32, 1.0'f32))), 0, 255)))
    var src = Rect(x: 0.0'f32, y: 0.0'f32, w: 1.0'f32, h: 1.0'f32)
    if spec.mirrorRtl and rtl:
      src.x = 1.0'f32; src.w = -1.0'f32 ## negative UV extent mirrors in backends
    cmds.add(DrawCmd(kind: cmdImage, imageRect: imgRect, imageId: spec.imageId,
      tint: tint, srcRect: src, hasSrcRect: true))
