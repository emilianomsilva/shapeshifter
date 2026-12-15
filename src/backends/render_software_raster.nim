## CPU software rasterization primitives (split from render_software).
## Layer 3 (backends): imports contracts/*, sibling backend modules and std/*.

import std/[math, tables]
import contracts/[geometry, style]
import ./[image_stb, render_software_layer, visual_math]

func pickEdgeColor*(px, py, hw, hh: float32; ew: EdgeInsets; ec: EdgeColors): Color {.inline.} =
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

proc rasterRect*(surf: var SoftwareSurface; clip: SoftClip; rect: Rect; radii: CornerRadii;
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

proc rasterShadow*(surf: var SoftwareSurface; clip: SoftClip; shadowRect: Rect; rad: CornerRadii;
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

proc sampleGradientColor*(g: GradientSpec; t: float32): Color =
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

proc rasterGradient*(surf: var SoftwareSurface; clip: SoftClip; rc: Rect; rad: CornerRadii;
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

proc rasterImage*(surf: var SoftwareSurface; clip: SoftClip; rc: Rect; rad: CornerRadii;
                 imgId: string; tint: Color; imgs: Table[string, ref DecodedImage];
                 blend: int32 = 0'i32; srcRect: Rect = Rect(); hasSrcRect = false) =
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

proc rasterTris*(surf: var SoftwareSurface; clip: SoftClip; tris: openArray[float32]; col: Color; blend: int32 = 0'i32) =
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

