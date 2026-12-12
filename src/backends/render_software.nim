## Headless CPU RGBA8 framebuffer renderer for Phase 7 deterministic golden-pixel CI.
## Layer 3 (backends): shares math with render_gl via visual_math; zero GPU/GL required.

import std/[math, tables, unicode]
import contracts/[draw_cmd, geometry, nodes, style]
import ./[font_stb, image_stb, visual_math]

type
  SoftwareSurface* = object
    width*: int32
    height*: int32
    rgba*: seq[uint8]

func blendPxMode(dst: var seq[uint8]; w, x, y: int32; r, g, b, alpha: float32; mode: int32) {.inline.} =
  ## mode mirrors DrawCmd.blend / GL blendFunc triples (Phase 18.1):
  ## 0 normal SRC_ALPHA/ONE_MINUS_SRC_ALPHA, 1 additive SRC_ALPHA/ONE,
  ## 2 multiply DST_COLOR/ZERO alpha-composited over the destination.
  if alpha <= 0.001'f32: return
  let a = clamp(alpha, 0.0'f32, 1.0'f32)
  let off = (int(y) * int(w) + int(x)) * 4
  let inv = 1.0'f32 - a
  let d0 = float32(dst[off + 0]); let d1 = float32(dst[off + 1]); let d2 = float32(dst[off + 2])
  var o0 = r * a + d0 * inv
  var o1 = g * a + d1 * inv
  var o2 = b * a + d2 * inv
  var outA = 255.0'f32 * (a * a + (float32(dst[off + 3]) / 255.0'f32) * inv)
  if mode == 1'i32:
    o0 = r * a + d0; o1 = g * a + d1; o2 = b * a + d2
    outA = 255.0'f32 * a * a + float32(dst[off + 3])
  elif mode == 2'i32:
    # GL DST_COLOR/ZERO: rgb = src*dst (src alpha ignored), a = srcA*dstA.
    o0 = d0 * r / 255.0'f32
    o1 = d1 * g / 255.0'f32
    o2 = d2 * b / 255.0'f32
    outA = a * float32(dst[off + 3])
  dst[off + 0] = uint8(clamp(int(round(o0)), 0, 255))
  dst[off + 1] = uint8(clamp(int(round(o1)), 0, 255))
  dst[off + 2] = uint8(clamp(int(round(o2)), 0, 255))
  dst[off + 3] = uint8(clamp(int(round(outA)), 0, 255))

func blendPx(dst: var seq[uint8]; w, x, y: int32; r, g, b, alpha: float32) {.inline.} =
  blendPxMode(dst, w, x, y, r, g, b, alpha, 0'i32)

func smoothstep01(e0, e1, x: float32): float32 {.inline.} =
  let t = clamp((x - e0) / max(0.0001'f32, e1 - e0), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func clipBounds(clipRect: Rect; surfW, surfH: int32): tuple[x0, y0, x1, y1: int32] =
  (max(0'i32, int32(floor(clipRect.x))), max(0'i32, int32(floor(clipRect.y))),
   min(surfW, int32(ceil(clipRect.x + clipRect.w))), min(surfH, int32(ceil(clipRect.y + clipRect.h))))

func pickEdgeColor(px, py, hw, hh: float32; ew: EdgeInsets; ec: EdgeColors): Color {.inline.} =
  var bestD = 1e9'f32
  result = ec.top
  if ew.top > 0.0'f32:
    let d = (py + hh) / ew.top
    if d < bestD: bestD = d; result = ec.top
  if ew.right > 0.0'f32:
    let d = (hw - px) / ew.right
    if d < bestD: bestD = d; result = ec.right
  if ew.bottom > 0.0'f32:
    let d = (hh - py) / ew.bottom
    if d < bestD: bestD = d; result = ec.bottom
  if ew.left > 0.0'f32:
    let d = (px + hw) / ew.left
    if d < bestD: result = ec.left

proc rasterRect(surf: var SoftwareSurface; clip: Rect; rect: Rect; radii: CornerRadii;
                edges: EdgeInsets; fill: Color; ec: EdgeColors; blend: int32 = 0'i32) =
  let hw = rect.w * 0.5'f32; let hh = rect.h * 0.5'f32
  if hw <= 0.0'f32 or hh <= 0.0'f32: return
  let hasBorder = edges.top > 0.0'f32 or edges.right > 0.0'f32 or edges.bottom > 0.0'f32 or edges.left > 0.0'f32
  let maxB = max(max(edges.top, edges.right), max(edges.bottom, edges.left))
  let innerHalfW = max(0.0'f32, hw - (edges.left + edges.right) * 0.5'f32)
  let innerHalfH = max(0.0'f32, hh - (edges.top + edges.bottom) * 0.5'f32)
  let shiftX = (edges.left - edges.right) * 0.5'f32; let shiftY = (edges.top - edges.bottom) * 0.5'f32
  let inRad = CornerRadii(
    topLeft: max(0.0'f32, radii.topLeft - maxB), topRight: max(0.0'f32, radii.topRight - maxB),
    bottomRight: max(0.0'f32, radii.bottomRight - maxB), bottomLeft: max(0.0'f32, radii.bottomLeft - maxB)
  )
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(rect.x - 1.0'f32))); let x1 = min(cb.x1, int32(ceil(rect.x + rect.w + 1.0'f32)))
  let y0 = max(cb.y0, int32(floor(rect.y - 1.0'f32))); let y1 = min(cb.y1, int32(ceil(rect.y + rect.h + 1.0'f32)))
  let cx = rect.x + hw; let cy = rect.y + hh
  for y in y0 ..< y1:
    let py = (float32(y) + 0.5'f32) - cy
    for x in x0 ..< x1:
      let px = (float32(x) + 0.5'f32) - cx
      let d = sdBox4(px, py, hw, hh, radii)
      let outerA = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, d)
      if outerA <= 0.001'f32: continue
      var colR = float32(fill.r); var colG = float32(fill.g); var colB = float32(fill.b)
      var colA = float32(fill.a) / 255.0'f32
      if hasBorder:
        let dIn = sdBox4(px - shiftX, py - shiftY, innerHalfW, innerHalfH, inRad)
        let inMask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, dIn)
        let bc = pickEdgeColor(px, py, hw, hh, edges, ec)
        colR = float32(bc.r) * (1.0'f32 - inMask) + colR * inMask
        colG = float32(bc.g) * (1.0'f32 - inMask) + colG * inMask
        colB = float32(bc.b) * (1.0'f32 - inMask) + colB * inMask
        colA = (float32(bc.a) / 255.0'f32) * (1.0'f32 - inMask) + colA * inMask
      surf.rgba.blendPxMode(surf.width, x, y, colR, colG, colB, colA * outerA, blend)

proc rasterShadow(surf: var SoftwareSurface; clip: Rect; shadowRect: Rect; rad: CornerRadii;
                  offX, offY, blurRadius, spreadRadius: float32; col: Color) =
  if shadowRect.w <= 0.0'f32 or shadowRect.h <= 0.0'f32: return
  let bw = max(1.0'f32, shadowRect.w + spreadRadius * 2.0'f32)
  let bh = max(1.0'f32, shadowRect.h + spreadRadius * 2.0'f32)
  let hw = bw * 0.5'f32; let hh = bh * 0.5'f32
  let pad = ceil(max(1.5'f32, blurRadius * 1.6'f32))
  let cx = shadowRect.x + shadowRect.w * 0.5'f32 + offX
  let cy = shadowRect.y + shadowRect.h * 0.5'f32 + offY
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(cx - hw - pad))); let x1 = min(cb.x1, int32(ceil(cx + hw + pad)))
  let y0 = max(cb.y0, int32(floor(cy - hh - pad))); let y1 = min(cb.y1, int32(ceil(cy + hh + pad)))
  let sa = float32(col.a) / 255.0'f32
  for y in y0 ..< y1:
    let ly = (float32(y) + 0.5'f32) - cy
    for x in x0 ..< x1:
      let lx = (float32(x) + 0.5'f32) - cx
      let cov = boxShadowCoverage(lx, ly, hw, hh, rad.topLeft, blurRadius)
      if cov > 0.002'f32:
        surf.rgba.blendPx(surf.width, x, y, float32(col.r), float32(col.g), float32(col.b), sa * cov)

proc sampleGradientColor(g: GradientSpec; t: float32): Color =
  if g.stops.len == 0: return Color()
  if g.stops.len == 1 or t <= g.stops[0].offset: return g.stops[0].color
  for i in 1 ..< g.stops.len:
    if t <= g.stops[i].offset:
      let span = max(0.0001'f32, g.stops[i].offset - g.stops[i - 1].offset)
      let f = clamp((t - g.stops[i - 1].offset) / span, 0.0'f32, 1.0'f32)
      let a = g.stops[i - 1].color; let b = g.stops[i].color
      return Color(
        r: uint8(clamp(int(round(float32(a.r) * (1.0'f32 - f) + float32(b.r) * f)), 0, 255)),
        g: uint8(clamp(int(round(float32(a.g) * (1.0'f32 - f) + float32(b.g) * f)), 0, 255)),
        b: uint8(clamp(int(round(float32(a.b) * (1.0'f32 - f) + float32(b.b) * f)), 0, 255)),
        a: uint8(clamp(int(round(float32(a.a) * (1.0'f32 - f) + float32(b.a) * f)), 0, 255))
      )
  result = g.stops[^1].color

proc rasterGradient(surf: var SoftwareSurface; clip, rc: Rect; rad: CornerRadii;
                    grad: GradientSpec; ew: EdgeInsets; ec: EdgeColors) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let hw = rc.w * 0.5'f32; let hh = rc.h * 0.5'f32
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(rc.x))); let x1 = min(cb.x1, int32(ceil(rc.x + rc.w)))
  let y0 = max(cb.y0, int32(floor(rc.y))); let y1 = min(cb.y1, int32(ceil(rc.y + rc.h)))
  let cx = rc.x + hw; let cy = rc.y + hh
  let angRad = grad.angleDeg * PI / 180.0'f32
  let dirX = sin(angRad); let dirY = -cos(angRad)
  let span = max(1.0'f32, abs(dirX) * rc.w + abs(dirY) * rc.h)
  for y in y0 ..< y1:
    let py = (float32(y) + 0.5'f32) - cy
    for x in x0 ..< x1:
      let px = (float32(x) + 0.5'f32) - cx
      let d = sdBox4(px, py, hw, hh, rad)
      let mask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, d)
      if mask <= 0.001'f32: continue
      let t =
        if grad.kind == gkLinear: clamp((px * dirX + py * dirY) / span + 0.5'f32, 0.0'f32, 1.0'f32)
        else:
          let u = px / rc.w + 0.5'f32; let v = py / rc.h + 0.5'f32
          clamp(sqrt((u - grad.cx) * (u - grad.cx) + (v - grad.cy) * (v - grad.cy)) * 2.0'f32, 0.0'f32, 1.0'f32)
      let col = sampleGradientColor(grad, t)
      surf.rgba.blendPx(surf.width, x, y, float32(col.r), float32(col.g), float32(col.b),
                        (float32(col.a) / 255.0'f32) * mask)
  if ew.top > 0.0'f32 or ew.right > 0.0'f32 or ew.bottom > 0.0'f32 or ew.left > 0.0'f32:
    surf.rasterRect(clip, rc, rad, ew, Color(), ec)

proc rasterImage(surf: var SoftwareSurface; clip, rc: Rect; rad: CornerRadii;
                 imgId: string; tint: Color; imgs: Table[string, DecodedImage]; blend: int32 = 0'i32) =
  if imgId notin imgs or rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let img = imgs[imgId]; let hw = rc.w * 0.5'f32; let hh = rc.h * 0.5'f32
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(rc.x))); let x1 = min(cb.x1, int32(ceil(rc.x + rc.w)))
  let y0 = max(cb.y0, int32(floor(rc.y))); let y1 = min(cb.y1, int32(ceil(rc.y + rc.h)))
  let cx = rc.x + hw; let cy = rc.y + hh; let tintA = float32(tint.a) / 255.0'f32
  for y in y0 ..< y1:
    let v = ((float32(y) + 0.5'f32) - rc.y) / rc.h
    let sy = clamp(int(floor(v * float32(img.height))), 0, int(img.height) - 1)
    let py = (float32(y) + 0.5'f32) - cy
    for x in x0 ..< x1:
      let px = (float32(x) + 0.5'f32) - cx
      let mask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, sdBox4(px, py, hw, hh, rad))
      if mask <= 0.001'f32: continue
      let u = ((float32(x) + 0.5'f32) - rc.x) / rc.w
      let sx = clamp(int(floor(u * float32(img.width))), 0, int(img.width) - 1)
      let pOff = (sy * int(img.width) + sx) * 4
      surf.rgba.blendPxMode(surf.width, x, y,
        float32(img.rgba[pOff + 0]) * (float32(tint.r) / 255.0'f32),
        float32(img.rgba[pOff + 1]) * (float32(tint.g) / 255.0'f32),
        float32(img.rgba[pOff + 2]) * (float32(tint.b) / 255.0'f32),
        (float32(img.rgba[pOff + 3]) / 255.0'f32) * tintA * mask, blend)

proc rasterTris(surf: var SoftwareSurface; clip: Rect; tris: openArray[float32]; col: Color; blend: int32 = 0'i32) =
  if col.a == 0'u8 or tris.len < 6: return
  let cb = clipBounds(clip, surf.width, surf.height)
  let fa = float32(col.a) / 255.0'f32
  var i = 0
  while i + 5 < tris.len:
    let ax = tris[i]; let ay = tris[i + 1]; let bx = tris[i + 2]; let by = tris[i + 3]
    let cx = tris[i + 4]; let cy = tris[i + 5]
    let minX = max(cb.x0, int32(floor(min(ax, min(bx, cx)))))
    let maxX = min(cb.x1, int32(ceil(max(ax, max(bx, cx)))))
    let minY = max(cb.y0, int32(floor(min(ay, min(by, cy)))))
    let maxY = min(cb.y1, int32(ceil(max(ay, max(by, cy)))))
    for y in minY ..< maxY:
      let py = float32(y) + 0.5'f32
      for x in minX ..< maxX:
        let px = float32(x) + 0.5'f32
        let w0 = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
        let w1 = (cx - bx) * (py - by) - (cy - by) * (px - bx)
        let w2 = (ax - cx) * (py - cy) - (ay - cy) * (px - cx)
        if (w0 >= 0.0'f32 and w1 >= 0.0'f32 and w2 >= 0.0'f32) or
           (w0 <= 0.0'f32 and w1 <= 0.0'f32 and w2 <= 0.0'f32):
          surf.rgba.blendPxMode(surf.width, x, y, float32(col.r), float32(col.g), float32(col.b), fa, blend)
    i += 6

proc rasterText(surf: var SoftwareSurface; clip: Rect; atlas: seq[uint8]; font: FontEngine;
                tx, ty, lineHeight: float32; text: string; fontSize: float32; fontWeight: int32;
                color: Color; italic = false; monospace = false) =
  if text.len == 0 or font == nil: return
  let (asc, desc) = font.getVerticalMetrics(fontSize, fontWeight, monospace)
  let baselineY = round(ty + (lineHeight - (asc - desc)) * 0.5'f32 + asc)
  let cb = clipBounds(clip, surf.width, surf.height)
  let fa = float32(color.a) / 255.0'f32
  var penX = tx; var prevCp = 0'i32; var hasPrev = false
  for rune in runes(text):
    let cp = int32(rune)
    if hasPrev: penX += font.getKernLogical(prevCp, cp, fontSize, fontWeight, monospace)
    let g = font.ensureGlyph(cp, fontSize, fontWeight, 1.0'f32, italic, monospace)
    if g.bmpW > 0'i32 and g.bmpH > 0'i32:
      let ax0 = int(round(g.u0 * float32(AtlasSize)))
      let ay0 = int(round(g.v0 * float32(AtlasSize)))
      let gx = int32(round(penX)) + g.offX
      let gy = int32(baselineY) + g.offY
      for row in 0'i32 ..< g.bmpH:
        let py = gy + row
        if py < cb.y0 or py >= cb.y1: continue
        for colIdx in 0'i32 ..< g.bmpW:
          let px = gx + colIdx
          if px < cb.x0 or px >= cb.x1: continue
          let rawCov = float32(atlas[(ay0 + int(row)) * int(AtlasSize) + (ax0 + int(colIdx))]) / 255.0'f32
          if rawCov > 0.002'f32:
            let cov = pow(rawCov, 0.96'f32)
            surf.rgba.blendPx(surf.width, px, py, float32(color.r),
                              float32(color.g), float32(color.b), fa * cov)
    penX += g.advanceLogical; prevCp = cp; hasPrev = true

proc renderToRgba*(logicalW, logicalH: int32; clearColor: Color; cmds: openArray[DrawCmd];
                   font: FontEngine = nil;
                   assets: openArray[ImageAsset] = []): SoftwareSurface =
  ## Renders a complete DrawCmd stream headlessly on CPU into an RGBA8 buffer.
  var surf = SoftwareSurface(width: logicalW, height: logicalH, rgba: newSeq[uint8](int(logicalW * logicalH) * 4))
  var p = 0
  while p < surf.rgba.len:
    surf.rgba[p] = clearColor.r; surf.rgba[p + 1] = clearColor.g
    surf.rgba[p + 2] = clearColor.b; surf.rgba[p + 3] = clearColor.a
    p += 4

  var images = initTable[string, DecodedImage]()
  for a in assets:
    if a.dataBase64.len > 0:
      images[a.id] = decodeBase64Image(a.dataBase64)

  var atlas = newSeq[uint8](int(AtlasSize * AtlasSize))
  var savedUpload: GlyphUploadProc = nil
  var savedClear: AtlasClearProc = nil
  if font != nil:
    savedUpload = font.onUpload
    savedClear = font.onClear
    font.setAtlasCallbacks(
      proc (x, y, w, h: int32; pixels: openArray[uint8]) {.gcsafe, raises: [].} =
        for row in 0 ..< int(h):
          for colIdx in 0 ..< int(w):
            atlas[(int(y) + row) * int(AtlasSize) + (int(x) + colIdx)] = pixels[row * int(w) + colIdx],
      proc () {.gcsafe, raises: [].} =
        for i in 0 ..< atlas.len: atlas[i] = 0'u8
    )
  defer:
    if font != nil:
      font.setAtlasCallbacks(savedUpload, savedClear)

  let fullClip = Rect(x: 0.0'f32, y: 0.0'f32, w: float32(logicalW), h: float32(logicalH))
  var clipStack: seq[Rect] = @[]
  for cmd in cmds:
    let curClip = if clipStack.len == 0: fullClip else: clipStack[^1]
    case cmd.kind
    of cmdRect:
      let rad = if cmd.hasRadii: cmd.radii else: CornerRadii(topLeft: cmd.radius, topRight: cmd.radius, bottomRight: cmd.radius, bottomLeft: cmd.radius)
      let ew = if cmd.hasEdgeBorders: cmd.edgeWidths else: EdgeInsets(top: cmd.borderWidth, right: cmd.borderWidth, bottom: cmd.borderWidth, left: cmd.borderWidth)
      let ec = if cmd.hasEdgeBorders: cmd.edgeColors else: EdgeColors(top: cmd.borderColor, right: cmd.borderColor, bottom: cmd.borderColor, left: cmd.borderColor)
      surf.rasterRect(curClip, cmd.rect, rad, ew, cmd.fillColor, ec, cmd.blend)
    of cmdShadow: surf.rasterShadow(curClip, cmd.shadowRect, cmd.shadowRadii, cmd.offsetX, cmd.offsetY, cmd.blurRadius, cmd.spreadRadius, cmd.shadowColor)
    of cmdGradient: surf.rasterGradient(curClip, cmd.gradRect, cmd.gradRadii, cmd.gradient, cmd.gradEdgeWidths, cmd.gradEdgeColors)
    of cmdImage: surf.rasterImage(curClip, cmd.imageRect, cmd.imageRadii, cmd.imageId, cmd.tint, images, cmd.blend)
    of cmdPath:
      if cmd.closed and cmd.pathFillColor.a > 0'u8:
        surf.rasterTris(curClip, triangulatePolygon(cmd.points), cmd.pathFillColor, cmd.blend)
      if cmd.strokeWidth > 0.0'f32 and cmd.strokeColor.a > 0'u8:
        surf.rasterTris(curClip, buildStrokeQuads(cmd.points, cmd.closed, cmd.strokeWidth), cmd.strokeColor, cmd.blend)
    of cmdText: surf.rasterText(curClip, atlas, font, cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight, cmd.color, cmd.italic, cmd.monospace)
    of cmdClipPush:
      let base = if clipStack.len == 0: fullClip else: clipStack[^1]
      let ix0 = max(base.x, cmd.clipRect.x); let iy0 = max(base.y, cmd.clipRect.y)
      let ix1 = min(base.x + base.w, cmd.clipRect.x + cmd.clipRect.w)
      let iy1 = min(base.y + base.h, cmd.clipRect.y + cmd.clipRect.h)
      clipStack.add(Rect(x: ix0, y: iy0, w: max(0.0'f32, ix1 - ix0), h: max(0.0'f32, iy1 - iy0)))
    of cmdClipPop:
      if clipStack.len > 0: discard clipStack.pop()
  result = surf
