## Headless CPU RGBA8 framebuffer renderer for Phase 7 deterministic golden-pixel CI.
## Layer 3 (backends): shares math with render_gl via visual_math; zero GPU/GL required.

import std/[math, tables, unicode]
import contracts/[draw_cmd, geometry, nodes, style]
import ./[font_stb, image_stb, render_software_layer, visual_math]
export render_software_layer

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

proc rasterRect(surf: var SoftwareSurface; clip: SoftClip; rect: Rect; radii: CornerRadii;
                edges: EdgeInsets; fill: Color; ec: EdgeColors; blend: int32 = 0'i32) =
  let hw = rect.w * 0.5'f32; let hh = rect.h * 0.5'f32
  if hw <= 0.0'f32 or hh <= 0.0'f32: return
  let hasBorder = edges.top > 0.0'f32 or edges.right > 0.0'f32 or edges.bottom > 0.0'f32 or edges.left > 0.0'f32
  let innerHalfW = max(0.0'f32, hw - (edges.left + edges.right) * 0.5'f32)
  let innerHalfH = max(0.0'f32, hh - (edges.top + edges.bottom) * 0.5'f32)
  let shiftX = (edges.left - edges.right) * 0.5'f32; let shiftY = (edges.top - edges.bottom) * 0.5'f32
  ## AUDIT §2.2: per-corner inner radius from the corner's two adjacent edges.
  let inRad = CornerRadii(
    topLeft: max(0.0'f32, radii.topLeft - max(edges.top, edges.left)),
    topRight: max(0.0'f32, radii.topRight - max(edges.top, edges.right)),
    bottomRight: max(0.0'f32, radii.bottomRight - max(edges.bottom, edges.right)),
    bottomLeft: max(0.0'f32, radii.bottomLeft - max(edges.bottom, edges.left))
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
      var outerA = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, d)
      outerA *= clipMaskAt(clip, float32(x) + 0.5'f32, float32(y) + 0.5'f32)
      if outerA <= 0.001'f32: continue
      var colR = float32(fill.r); var colG = float32(fill.g); var colB = float32(fill.b)
      var colA = float32(fill.a) / 255.0'f32
      if hasBorder:
        let dIn = sdBox4(px - shiftX, py - shiftY, innerHalfW, innerHalfH, inRad)
        let inMask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, dIn)
        let bc = pickEdgeColor(px, py, hw, hh, edges, ec)
        ## AUDIT §2.2: premultiplied border-over-fill composite.
        let bMask = 1.0'f32 - inMask
        let bA01 = float32(bc.a) / 255.0'f32
        let outA = bA01 * bMask + colA * inMask
        if outA > 0.0001'f32:
          colR = (float32(bc.r) * bA01 * bMask + colR * colA * inMask) / outA
          colG = (float32(bc.g) * bA01 * bMask + colG * colA * inMask) / outA
          colB = (float32(bc.b) * bA01 * bMask + colB * colA * inMask) / outA
        colA = outA
      surf.rgba.blendPxMode(surf.width, x, y, colR, colG, colB, colA * outerA, blend)

proc rasterShadow(surf: var SoftwareSurface; clip: SoftClip; shadowRect: Rect; rad: CornerRadii;
                  offX, offY, blurRadius, spreadRadius: float32; col: Color; inset = false) =
  if shadowRect.w <= 0.0'f32 or shadowRect.h <= 0.0'f32: return
  let bw = max(1.0'f32, shadowRect.w + spreadRadius * 2.0'f32)
  let bh = max(1.0'f32, shadowRect.h + spreadRadius * 2.0'f32)
  let hw = bw * 0.5'f32; let hh = bh * 0.5'f32
  let growRad = CornerRadii(
    topLeft: max(0.0'f32, rad.topLeft + spreadRadius), topRight: max(0.0'f32, rad.topRight + spreadRadius),
    bottomRight: max(0.0'f32, rad.bottomRight + spreadRadius), bottomLeft: max(0.0'f32, rad.bottomLeft + spreadRadius))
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
      var cov = boxShadowCoverage2(lx, ly, offX, offY, hw, hh, growRad, blurRadius, inset)
      cov *= clipMaskAt(clip, float32(x) + 0.5'f32, float32(y) + 0.5'f32)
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

proc rasterGradient(surf: var SoftwareSurface; clip: SoftClip; rc: Rect; rad: CornerRadii;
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
      var mask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, d)
      mask *= clipMaskAt(clip, float32(x) + 0.5'f32, float32(y) + 0.5'f32)
      if mask <= 0.001'f32: continue
      let t =
        if grad.kind == gkLinear: clamp((px * dirX + py * dirY) / span + 0.5'f32, 0.0'f32, 1.0'f32)
        else:
          let u = px / rc.w + 0.5'f32; let v = py / rc.h + 0.5'f32
          clamp(sqrt((u - grad.cx) * (u - grad.cx) + (v - grad.cy) * (v - grad.cy)) * 2.0'f32, 0.0'f32, 1.0'f32)
      var col = sampleGradientColor(grad, t)
      ## AUDIT §2.5 / IMP-22: fast integer dither hash (zero per-pixel sin).
      let hv = (uint32(x) * 73856093'u32) xor (uint32(y) * 19349663'u32)
      let dith = float32((hv xor (hv shr 13)) and 255'u32) / 255.0'f32 - 0.5'f32
      col.r = uint8(clamp(int(col.r) + int(round(dith)), 0, 255))
      col.g = uint8(clamp(int(col.g) + int(round(dith)), 0, 255))
      col.b = uint8(clamp(int(col.b) + int(round(dith)), 0, 255))
      surf.rgba.blendPx(surf.width, x, y, float32(col.r), float32(col.g), float32(col.b),
                        (float32(col.a) / 255.0'f32) * mask)
  if ew.top > 0.0'f32 or ew.right > 0.0'f32 or ew.bottom > 0.0'f32 or ew.left > 0.0'f32:
    surf.rasterRect(clip, rc, rad, ew, Color(), ec)

proc rasterImage(surf: var SoftwareSurface; clip: SoftClip; rc: Rect; rad: CornerRadii;
                 imgId: string; tint: Color; imgs: Table[string, DecodedImage]; blend: int32 = 0'i32;
                 srcRect: Rect = Rect(); hasSrcRect = false) =
  if imgId notin imgs or rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let img = imgs[imgId]; let hw = rc.w * 0.5'f32; let hh = rc.h * 0.5'f32
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(rc.x))); let x1 = min(cb.x1, int32(ceil(rc.x + rc.w)))
  let y0 = max(cb.y0, int32(floor(rc.y))); let y1 = min(cb.y1, int32(ceil(rc.y + rc.h)))
  let cx = rc.x + hw; let cy = rc.y + hh; let tintA = float32(tint.a) / 255.0'f32
  let su0 = if hasSrcRect: srcRect.x else: 0.0'f32
  let sv0 = if hasSrcRect: srcRect.y else: 0.0'f32
  let suW = if hasSrcRect: srcRect.w else: 1.0'f32
  let svH = if hasSrcRect: srcRect.h else: 1.0'f32
  let iw = max(1, int(img.width)); let ih = max(1, int(img.height))
  proc sampleBilinear(uu, vv: float32): tuple[r, g, b, a: float32] =
    ## AUDIT §3.2: bilinear sampling (was nearest-only) in UV space.
    ## Standard texel-center mapping: texel i center sits at (i+0.5)/size.
    let fx = clamp(clamp(uu, 0.0'f32, 1.0'f32) * float32(iw) - 0.5'f32,
                   0.0'f32, float32(max(0, iw - 1)))
    let fy = clamp(clamp(vv, 0.0'f32, 1.0'f32) * float32(ih) - 0.5'f32,
                   0.0'f32, float32(max(0, ih - 1)))
    let xA = int(floor(fx)); let yA = int(floor(fy))
    let xB = min(iw - 1, xA + 1); let yB = min(ih - 1, yA + 1)
    let tx = fx - float32(xA); let ty = fy - float32(yA)
    var acc: array[4, float32]
    for (xx, yy, ww) in [(xA, yA, (1.0'f32 - tx) * (1.0'f32 - ty)), (xB, yA, tx * (1.0'f32 - ty)),
                         (xA, yB, (1.0'f32 - tx) * ty), (xB, yB, tx * ty)]:
      let off = (yy * iw + xx) * 4
      for ch in 0 .. 3:
        acc[ch] += float32(img.rgba[off + ch]) * ww
    result = (acc[0], acc[1], acc[2], acc[3])
  for y in y0 ..< y1:
    let v = ((float32(y) + 0.5'f32) - rc.y) / rc.h
    let vv = sv0 + v * svH
    let py = (float32(y) + 0.5'f32) - cy
    for x in x0 ..< x1:
      let px = (float32(x) + 0.5'f32) - cx
      var mask = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, sdBox4(px, py, hw, hh, rad))
      mask *= clipMaskAt(clip, float32(x) + 0.5'f32, float32(y) + 0.5'f32)
      if mask <= 0.001'f32: continue
      let u = ((float32(x) + 0.5'f32) - rc.x) / rc.w
      let uu = su0 + u * suW
      let smp = sampleBilinear(uu, vv)
      surf.rgba.blendPxMode(surf.width, x, y,
        smp.r * (float32(tint.r) / 255.0'f32),
        smp.g * (float32(tint.g) / 255.0'f32),
        smp.b * (float32(tint.b) / 255.0'f32),
        (smp.a / 255.0'f32) * tintA * mask, blend)

proc rasterTris(surf: var SoftwareSurface; clip: SoftClip; tris: openArray[float32]; col: Color; blend: int32 = 0'i32) =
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
    ## Analytic edge AA: coverage from signed distance to the nearest edge
    ## (AUDIT SVG perfection pass; GL relies on MSAA for the same effect).
    let area2 = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
    let edgeSign = if area2 >= 0.0'f32: 1.0'f32 else: -1.0'f32
    let len0 = max(0.0001'f32, sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay)))
    let len1 = max(0.0001'f32, sqrt((cx - bx) * (cx - bx) + (cy - by) * (cy - by)))
    let len2 = max(0.0001'f32, sqrt((ax - cx) * (ax - cx) + (ay - cy) * (ay - cy)))
    for y in minY ..< maxY:
      let py = float32(y) + 0.5'f32
      for x in minX ..< maxX:
        let px = float32(x) + 0.5'f32
        let d0 = edgeSign * ((bx - ax) * (py - ay) - (by - ay) * (px - ax)) / len0
        let d1 = edgeSign * ((cx - bx) * (py - by) - (cy - by) * (px - bx)) / len1
        let d2 = edgeSign * ((ax - cx) * (py - cy) - (ay - cy) * (px - cx)) / len2
        let minD = min(d0, min(d1, d2))
        if minD > -0.5'f32:
          let cov = clamp(minD + 0.5'f32, 0.0'f32, 1.0'f32)
          if cov > 0.001'f32:
            let cm = clipMaskAt(clip, px, py) * cov
            if cm > 0.001'f32:
              surf.rgba.blendPxMode(surf.width, x, y, float32(col.r), float32(col.g), float32(col.b), fa * cm, blend)
    i += 6

proc rasterText(surf: var SoftwareSurface; clip: SoftClip; font: FontEngine;
                tx, ty, lineHeight: float32; text: string; fontSize: float32; fontWeight: int32;
                color: Color; italic = false; monospace = false; letterSpacing = 0.0'f32) =
  if text.len == 0 or font == nil: return
  let (asc, desc) = font.getVerticalMetrics(fontSize, fontWeight, monospace)
  let baselineY = round(ty + (lineHeight - (asc - desc)) * 0.5'f32 + asc)
  let cb = clipBounds(clip, surf.width, surf.height)
  let fa = float32(color.a) / 255.0'f32
  let lum = (0.2126'f32 * float32(color.r) + 0.7152'f32 * float32(color.g) +
             0.0722'f32 * float32(color.b)) / 255.0'f32
  ## Phase 4: fontconfig/env display gamma scales the coverage exponent.
  let expo = (0.82'f32 + (1.08'f32 - 0.82'f32) * clamp(lum, 0.0'f32, 1.0'f32)) *
             clamp(font.textGamma, 0.1'f32, 10.0'f32)
  let atlasBpp = if font.lcdMode: 4 else: 1
  let shaped = font.shapeRun(text, fontSize, fontWeight, monospace, italic)
  let useShaped = shaped.len > 0
  let stepCount = if useShaped: shaped.len else: text.runeLen
  var penX = tx; var prevCp = 0'i32; var hasPrev = false
  var runeSeq: seq[Rune] = @[]
  if not useShaped:
    for r in runes(text): runeSeq.add(r)
  for ri in 0 ..< stepCount:
    var glyphPenX = penX
    var g: GlyphEntry
    var adv = 0.0'f32
    var yOff = 0.0'f32
    if useShaped:
      let sg = shaped[ri]
      glyphPenX = penX + sg.xOffset
      yOff = sg.yOffset
      let fractPart = glyphPenX - floor(glyphPenX)
      let phase = clamp(int32(floor(fractPart * 4.0'f32)), 0'i32, 3'i32)
      g = font.ensureShapedGlyph(sg.glyphId, fontSize, fontWeight, 1.0'f32, italic, monospace, phase, int32(sg.faceIdx))
      adv = sg.xAdvance
    else:
      let cp = int32(runeSeq[ri])
      if hasPrev:
        penX += font.getKernLogical(prevCp, cp, fontSize, fontWeight, monospace)
      glyphPenX = penX
      let fractPart = glyphPenX - floor(glyphPenX)
      let phase = clamp(int32(floor(fractPart * 4.0'f32)), 0'i32, 3'i32)
      g = font.ensureGlyph(cp, fontSize, fontWeight, 1.0'f32, italic, monospace, phase)
      adv = g.advanceLogical
      prevCp = cp; hasPrev = true
    if g.bmpW > 0'i32 and g.bmpH > 0'i32:
      let ax0 = int(round(g.u0 * float32(AtlasSize)))
      let ay0 = int(round(g.v0 * float32(AtlasSize)))
      let gx = int32(floor(glyphPenX)) + g.offX
      let gy = int32(round(baselineY - yOff)) + g.offY
      for row in 0'i32 ..< g.bmpH:
        let py = gy + row
        if py < cb.y0 or py >= cb.y1: continue
        for colIdx in 0'i32 ..< g.bmpW:
          let px = gx + colIdx
          if px < cb.x0 or px >= cb.x1: continue
          let cmBase = clipMaskAt(clip, float32(px) + 0.5'f32, float32(py) + 0.5'f32)
          if g.isColor and g.colorPixels.len >= int(g.bmpW * g.bmpH * 4):
            let cBase = (int(row) * int(g.bmpW) + int(colIdx)) * 4
            let ca = (float32(g.colorPixels[cBase + 3]) / 255.0'f32) * fa * cmBase
            if ca > 0.002'f32:
              surf.rgba.blendPx(surf.width, px, py,
                                float32(g.colorPixels[cBase + 0]),
                                float32(g.colorPixels[cBase + 1]),
                                float32(g.colorPixels[cBase + 2]), ca)
          elif atlasBpp == 4:
            ## LCD subpixel blend: independent coverage per channel.
            let aBase = ((ay0 + int(row)) * int(AtlasSize) + (ax0 + int(colIdx))) * 4
            let covR = float32(font.swAtlas[aBase + 0]) / 255.0'f32
            let covG = float32(font.swAtlas[aBase + 1]) / 255.0'f32
            let covB = float32(font.swAtlas[aBase + 2]) / 255.0'f32
            if max(covR, max(covG, covB)) > 0.002'f32:
              let dOff = (int(py) * int(surf.width) + int(px)) * 4
              let fgC = [float32(color.r), float32(color.g), float32(color.b)]
              for ch in 0 .. 2:
                let cov = pow([covR, covG, covB][ch], expo) * fa * cmBase
                if cov > 0.001'f32:
                  ## Phase 3: per-channel LCD blend in linear light.
                  let dOffC = dOff + ch
                  let outLin = srgbToLinear01(fgC[ch]) * cov +
                    srgbToLinear01(float32(surf.rgba[dOffC])) * (1.0'f32 - cov)
                  surf.rgba[dOffC] = uint8(clamp(int(round(linearToSrgb255(outLin))), 0, 255))
          else:
            let rawCov = float32(font.swAtlas[(ay0 + int(row)) * int(AtlasSize) + (ax0 + int(colIdx))]) / 255.0'f32
            if rawCov > 0.002'f32:
              ## AUDIT §1.3: luminance-aware gamma (mirrors TextFragGraySrc).
              let cov = pow(rawCov, expo) * cmBase
              surf.rgba.blendPx(surf.width, px, py, float32(color.r),
                                float32(color.g), float32(color.b), fa * cov)
    penX += adv + letterSpacing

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

  var savedAtlas: SwAtlasSnapshot
  if font != nil:
    savedAtlas = font.beginSwAtlas()
  defer:
    if font != nil:
      font.endSwAtlas(savedAtlas)

  let fullClip = SoftClip(rect: Rect(x: 0.0'f32, y: 0.0'f32, w: float32(logicalW), h: float32(logicalH)),
                          radii: CornerRadii(), hasRadii: false)
  var clipStack: seq[SoftClip] = @[]
  var layerStack: seq[SoftLayer] = @[]

  for cmd in cmds:
    let curClip = if clipStack.len == 0: fullClip else: clipStack[^1]
    case cmd.kind
    of cmdRect:
      let rad = if cmd.hasRadii: cmd.radii else: CornerRadii(topLeft: cmd.radius, topRight: cmd.radius, bottomRight: cmd.radius, bottomLeft: cmd.radius)
      let ew = if cmd.hasEdgeBorders: cmd.edgeWidths else: EdgeInsets(top: cmd.borderWidth, right: cmd.borderWidth, bottom: cmd.borderWidth, left: cmd.borderWidth)
      let ec = if cmd.hasEdgeBorders: cmd.edgeColors else: EdgeColors(top: cmd.borderColor, right: cmd.borderColor, bottom: cmd.borderColor, left: cmd.borderColor)
      surf.rasterRect(curClip, cmd.rect, rad, ew, cmd.fillColor, ec, cmd.blend)
    of cmdShadow: surf.rasterShadow(curClip, cmd.shadowRect, cmd.shadowRadii, cmd.offsetX, cmd.offsetY, cmd.blurRadius, cmd.spreadRadius, cmd.shadowColor, cmd.inset)
    of cmdGradient: surf.rasterGradient(curClip, cmd.gradRect, cmd.gradRadii, cmd.gradient, cmd.gradEdgeWidths, cmd.gradEdgeColors)
    of cmdImage: surf.rasterImage(curClip, cmd.imageRect, cmd.imageRadii, cmd.imageId, cmd.tint, images, cmd.blend, cmd.srcRect, cmd.hasSrcRect)
    of cmdPath:
      if cmd.closed and cmd.pathFillColor.a > 0'u8:
        if cmd.fillRule == frEvenOdd:
          surf.rasterPathEvenOdd(curClip, cmd.points, cmd.pathFillColor, cmd.blend)
        else:
          surf.rasterTris(curClip, triangulatePolygon(cmd.points), cmd.pathFillColor, cmd.blend)
      if cmd.strokeWidth > 0.0'f32 and cmd.strokeColor.a > 0'u8:
        surf.rasterTris(curClip, buildStrokeQuads(cmd.points, cmd.closed, cmd.strokeWidth,
                                                  int32(cmd.strokeCap), int32(cmd.strokeJoin),
                                                  cmd.dashArray), cmd.strokeColor, cmd.blend)
    of cmdText: surf.rasterText(curClip, font, cmd.x, cmd.y, cmd.lineHeight, cmd.text, cmd.fontSize, cmd.fontWeight, cmd.color, cmd.italic, cmd.monospace, cmd.letterSpacing)
    of cmdClipPush:
      let base = if clipStack.len == 0: fullClip else: clipStack[^1]
      let ix0 = max(base.rect.x, cmd.clipRect.x); let iy0 = max(base.rect.y, cmd.clipRect.y)
      let ix1 = min(base.rect.x + base.rect.w, cmd.clipRect.x + cmd.clipRect.w)
      let iy1 = min(base.rect.y + base.rect.h, cmd.clipRect.y + cmd.clipRect.h)
      var rnd = base.rounded
      if cmd.hasClipRadii:
        rnd.add((cmd.clipRect, cmd.clipRadii))
      clipStack.add(SoftClip(rect: Rect(x: ix0, y: iy0, w: max(0.0'f32, ix1 - ix0), h: max(0.0'f32, iy1 - iy0)),
                             radii: (if cmd.hasClipRadii: cmd.clipRadii else: CornerRadii()),
                             hasRadii: rnd.len > 0, rounded: rnd))
    of cmdClipPop:
      if clipStack.len > 0: discard clipStack.pop()
    of cmdLayerPush:
      layerStack.add(SoftLayer(savedRgba: surf.rgba, rect: cmd.layerRect, radii: cmd.layerRadii,
                               hasRadii: cmd.hasLayerRadii, opacity: cmd.layerOpacity,
                               blurRadius: cmd.backdropBlurRadius))
      let base = if clipStack.len == 0: fullClip else: clipStack[^1]
      let lr = if cmd.layerRect.w > 0.0'f32 and cmd.layerRect.h > 0.0'f32: cmd.layerRect else: base.rect
      let ix0 = max(base.rect.x, lr.x); let iy0 = max(base.rect.y, lr.y)
      let ix1 = min(base.rect.x + base.rect.w, lr.x + lr.w)
      let iy1 = min(base.rect.y + base.rect.h, lr.y + lr.h)
      var rnd = base.rounded
      if cmd.hasLayerRadii:
        rnd.add((lr, cmd.layerRadii))
      clipStack.add(SoftClip(rect: Rect(x: ix0, y: iy0, w: max(0.0'f32, ix1 - ix0), h: max(0.0'f32, iy1 - iy0)),
                             radii: (if cmd.hasLayerRadii: cmd.layerRadii else: CornerRadii()),
                             hasRadii: rnd.len > 0, rounded: rnd))
    of cmdLayerPop:
      popOneSoftwareLayer(surf, layerStack, clipStack, logicalW, logicalH)
  while layerStack.len > 0:
    popOneSoftwareLayer(surf, layerStack, clipStack, logicalW, logicalH)
  result = surf
