## Vulkan 2D parity geometry: AA rounded rects/fills, per-edge borders,
## blurred/spread/inset shadows, multi-stop gradients, rounded/cropped images.
## Layer 3 (backends): imports contracts/*, sibling visual_math/shapes, std/math.

import std/math
import contracts/[geometry, style]
import ./[visual_math, vulkan_shapes]

const
  ShadowGrid = 12
  GradGrid = 12

func makeVert(x, y, u, v: float32; col: array[4, float32]): VkVertex {.inline.} =
  VkVertex(x: x, y: y, u: u, v: v, col: col)

func alpha0(col: array[4, float32]): array[4, float32] {.inline.} =
  [col[0], col[1], col[2], 0.0'f32]

func withAlpha(col: array[4, float32]; a: float32): array[4, float32] {.inline.} =
  [col[0], col[1], col[2], a]

func mixF4(a, b: array[4, float32]; t: float32): array[4, float32] {.inline.} =
  for i in 0 .. 3:
    result[i] = a[i] + (b[i] - a[i]) * t

proc loopVerts(pts: openArray[VkPt]; col: array[4, float32]): seq[VkVertex] =
  result = newSeqOfCap[VkVertex](pts.len)
  for p in pts:
    result.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, col))

proc emitFeatheredFill(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                       anyRound: bool; col: array[4, float32]) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let segs = if anyRound: CornerSegs else: 0
  let innerOff = min(0.5'f32, min(rc.w, rc.h) * 0.25'f32)
  let outerPts = roundedLoop(rc, rad, 0.5'f32, segs)
  let innerPts = roundedLoop(rc, rad, -innerOff, segs)
  if outerPts.len == 0 or innerPts.len != outerPts.len: return
  let outerV = loopVerts(outerPts, alpha0(col))
  let innerV = loopVerts(innerPts, col)
  emitRing(tris, outerV, innerV)
  let center = makeVert(rc.x + rc.w * 0.5'f32, rc.y + rc.h * 0.5'f32,
                        0.0'f32, 0.0'f32, col)
  emitFan(tris, center, innerV)

proc pickEdgeLin(px, py: float32; rc: Rect; ew: EdgeInsets;
                 cols: array[4, array[4, float32]]): array[4, float32] =
  ## Mirrors GL pickEdgeCol: nearest edge by distance / edge width.
  let cx = rc.x + rc.w * 0.5'f32
  let cy = rc.y + rc.h * 0.5'f32
  let lx = px - cx
  let ly = py - cy
  let hw = rc.w * 0.5'f32
  let hh = rc.h * 0.5'f32
  var bestD = 1.0e30'f32
  var best = cols[0]
  if ew.top > 0.0'f32:
    let d = (ly + hh) / ew.top
    if d < bestD: bestD = d; best = cols[0]
  if ew.right > 0.0'f32:
    let d = (hw - lx) / ew.right
    if d < bestD: bestD = d; best = cols[1]
  if ew.bottom > 0.0'f32:
    let d = (hh - ly) / ew.bottom
    if d < bestD: bestD = d; best = cols[2]
  if ew.left > 0.0'f32:
    let d = (lx + hw) / ew.left
    if d < bestD: bestD = d; best = cols[3]
  result = best

func edgeColorsLin(ec: EdgeColors; srgbOut: bool): array[4, array[4, float32]] =
  [vkColorF4(ec.top, srgbOut), vkColorF4(ec.right, srgbOut),
   vkColorF4(ec.bottom, srgbOut), vkColorF4(ec.left, srgbOut)]

func hasBorderPaint(ew: EdgeInsets; ec: EdgeColors): bool =
  (ew.top > 0.0'f32 and ec.top.a > 0'u8) or
    (ew.right > 0.0'f32 and ec.right.a > 0'u8) or
    (ew.bottom > 0.0'f32 and ec.bottom.a > 0'u8) or
    (ew.left > 0.0'f32 and ec.left.a > 0'u8)

proc borderLoop(rc: Rect; rad: CornerRadii; expand: float32; anyRound: bool): seq[VkPt] =
  if anyRound: return roundedLoop(rc, rad, expand, CornerSegs)
  let x0 = rc.x - expand
  let y0 = rc.y - expand
  let x1 = rc.x + rc.w + expand
  let y1 = rc.y + rc.h + expand
  let mx = (x0 + x1) * 0.5'f32
  let my = (y0 + y1) * 0.5'f32
  @[(x0, y0), (mx, y0), (x1, y0), (x1, my),
    (x1, y1), (mx, y1), (x0, y1), (x0, my)]

proc emitBorderOnly(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                    ew: EdgeInsets; ec: EdgeColors; srgbOut: bool) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32 or not hasBorderPaint(ew, ec): return
  let anyRound = isRounded(rad)
  let cols = edgeColorsLin(ec, srgbOut)
  let outerPts = borderLoop(rc, rad, 0.0'f32, anyRound)
  let featherPts = borderLoop(rc, rad, 0.5'f32, anyRound)
  if outerPts.len == 0 or featherPts.len != outerPts.len: return
  proc colorAt(p: VkPt): array[4, float32] =
    pickEdgeLin(p.x, p.y, rc, ew, cols)
  var featherV = newSeqOfCap[VkVertex](featherPts.len)
  var outerV = newSeqOfCap[VkVertex](outerPts.len)
  for p in featherPts:
    featherV.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, alpha0(colorAt(p))))
  for p in outerPts:
    outerV.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, colorAt(p)))
  emitRing(tris, featherV, outerV)
  let iw = rc.w - ew.left - ew.right
  let ih = rc.h - ew.top - ew.bottom
  if iw > 0.01'f32 and ih > 0.01'f32:
    let innerRc = Rect(x: rc.x + ew.left, y: rc.y + ew.top, w: iw, h: ih)
    let innerRad = CornerRadii(
      topLeft: max(0.0'f32, rad.topLeft - max(ew.top, ew.left)),
      topRight: max(0.0'f32, rad.topRight - max(ew.top, ew.right)),
      bottomRight: max(0.0'f32, rad.bottomRight - max(ew.bottom, ew.right)),
      bottomLeft: max(0.0'f32, rad.bottomLeft - max(ew.bottom, ew.left)))
    let innerPts = borderLoop(innerRc, innerRad, 0.0'f32, anyRound)
    if innerPts.len == outerPts.len:
      var innerV = newSeqOfCap[VkVertex](innerPts.len)
      for p in innerPts:
        innerV.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, colorAt(p)))
      emitRing(tris, outerV, innerV)
      return
  let center = makeVert(rc.x + rc.w * 0.5'f32, rc.y + rc.h * 0.5'f32,
                        0.0'f32, 0.0'f32, colorAt((rc.x + rc.w * 0.5'f32, rc.y + rc.h * 0.5'f32)))
  emitFan(tris, center, outerV)

proc emitRoundedRect*(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                      ew: EdgeInsets; ec: EdgeColors; fill: Color;
                      srgbOut: bool) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let fillLin = vkColorF4(fill, srgbOut)
  let bordered = hasBorderPaint(ew, ec)
  if bordered:
    let iw = rc.w - ew.left - ew.right
    let ih = rc.h - ew.top - ew.bottom
    if fillLin[3] > 0.0'f32 and iw > 0.01'f32 and ih > 0.01'f32:
      let innerRc = Rect(x: rc.x + ew.left, y: rc.y + ew.top, w: iw, h: ih)
      let innerRad = CornerRadii(
        topLeft: max(0.0'f32, rad.topLeft - max(ew.top, ew.left)),
        topRight: max(0.0'f32, rad.topRight - max(ew.top, ew.right)),
        bottomRight: max(0.0'f32, rad.bottomRight - max(ew.bottom, ew.right)),
        bottomLeft: max(0.0'f32, rad.bottomLeft - max(ew.bottom, ew.left)))
      emitFeatheredFill(tris, innerRc, innerRad, isRounded(innerRad), fillLin)
    emitBorderOnly(tris, rc, rad, ew, ec, srgbOut)
  elif fillLin[3] > 0.0'f32:
    emitFeatheredFill(tris, rc, rad, isRounded(rad), fillLin)

proc emitShadow*(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                 offX, offY, blur, spread: float32; col: Color;
                 inset: bool; srgbOut: bool) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let hw = max(1.0'f32, rc.w + spread * 2.0'f32) * 0.5'f32
  let hh = max(1.0'f32, rc.h + spread * 2.0'f32) * 0.5'f32
  let pad = ceil(max(1.5'f32, blur * 1.6'f32))
  let cx = rc.x + rc.w * 0.5'f32 + offX
  let cy = rc.y + rc.h * 0.5'f32 + offY
  let colLin = vkColorF4(col, srgbOut)
  let lx0 = -hw - pad
  let ly0 = -hh - pad
  let lx1 = hw + pad
  let ly1 = hh + pad
  var cov = newSeq[float32]((ShadowGrid + 1) * (ShadowGrid + 1))
  for gy in 0 .. ShadowGrid:
    let ly = ly0 + (ly1 - ly0) * (float32(gy) / float32(ShadowGrid))
    for gx in 0 .. ShadowGrid:
      let lx = lx0 + (lx1 - lx0) * (float32(gx) / float32(ShadowGrid))
      cov[gy * (ShadowGrid + 1) + gx] =
        boxShadowCoverage2(lx, ly, offX, offY, hw, hh, rad, blur, inset)
  proc vertAt(gx, gy: int): VkVertex =
    let lx = lx0 + (lx1 - lx0) * (float32(gx) / float32(ShadowGrid))
    let ly = ly0 + (ly1 - ly0) * (float32(gy) / float32(ShadowGrid))
    let c = cov[gy * (ShadowGrid + 1) + gx]
    makeVert(cx + lx, cy + ly, 0.0'f32, 0.0'f32, withAlpha(colLin, colLin[3] * c))
  for gy in 0 ..< ShadowGrid:
    for gx in 0 ..< ShadowGrid:
      let a = cov[gy * (ShadowGrid + 1) + gx]
      let b = cov[gy * (ShadowGrid + 1) + gx + 1]
      let c = cov[(gy + 1) * (ShadowGrid + 1) + gx + 1]
      let d = cov[(gy + 1) * (ShadowGrid + 1) + gx]
      if max(max(a, b), max(c, d)) <= 0.0005'f32: continue
      let v00 = vertAt(gx, gy)
      let v10 = vertAt(gx + 1, gy)
      let v11 = vertAt(gx + 1, gy + 1)
      let v01 = vertAt(gx, gy + 1)
      tris.add([v00, v10, v11])
      tris.add([v00, v11, v01])

type
  GradData = object
    rc: Rect
    kind: GradientKind
    angleDeg: float32
    cx, cy: float32
    cnt: int
    offs: array[8, float32]
    cols: array[8, array[4, float32]]

func evalGrad(gd: GradData; px, py: float32): array[4, float32] =
  let lx = px - (gd.rc.x + gd.rc.w * 0.5'f32)
  let ly = py - (gd.rc.y + gd.rc.h * 0.5'f32)
  var t = 0.0'f32
  if gd.kind == gkLinear:
    let ang = gd.angleDeg * PI.float32 / 180.0'f32
    let dx = sin(ang)
    let dy = -cos(ang)
    let span = abs(dx) * gd.rc.w + abs(dy) * gd.rc.h
    t = clamp((lx * dx + ly * dy) / max(1.0'f32, span) + 0.5'f32, 0.0'f32, 1.0'f32)
  else:
    let ux = lx / max(gd.rc.w, 1.0'f32) + 0.5'f32
    let uy = ly / max(gd.rc.h, 1.0'f32) + 0.5'f32
    let rx = (ux - gd.cx) * 2.0'f32
    let ry = (uy - gd.cy) * 2.0'f32
    t = clamp(sqrt(rx * rx + ry * ry), 0.0'f32, 1.0'f32)
  result = gd.cols[0]
  for i in 1 ..< gd.cnt:
    if t >= gd.offs[i - 1]:
      let span = max(0.0001'f32, gd.offs[i] - gd.offs[i - 1])
      let frac = clamp((t - gd.offs[i - 1]) / span, 0.0'f32, 1.0'f32)
      result = mixF4(gd.cols[i - 1], gd.cols[i], frac)

proc emitGradient*(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                   g: GradientSpec; ew: EdgeInsets; ec: EdgeColors;
                   srgbOut: bool) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32 or g.stops.len == 0: return
  var gd = GradData(rc: rc, kind: g.kind, angleDeg: g.angleDeg, cx: g.cx, cy: g.cy)
  gd.cnt = min(8, g.stops.len)
  for i in 0 ..< gd.cnt:
    gd.offs[i] = g.stops[i].offset
    gd.cols[i] = vkColorF4(g.stops[i].color, srgbOut)
  let anyRound = isRounded(rad)
  let segs = if anyRound: CornerSegs else: 0
  let maskPts = roundedLoop(rc, rad, 0.0'f32, segs)
  if maskPts.len < 3: return
  var clipPoly = newSeqOfCap[VkPt](maskPts.len)
  for p in maskPts: clipPoly.add(p)
  for gy in 0 ..< GradGrid:
    let ya = rc.y + rc.h * (float32(gy) / float32(GradGrid))
    let yb = rc.y + rc.h * (float32(gy + 1) / float32(GradGrid))
    for gx in 0 ..< GradGrid:
      let xa = rc.x + rc.w * (float32(gx) / float32(GradGrid))
      let xb = rc.x + rc.w * (float32(gx + 1) / float32(GradGrid))
      let va = makeVert(xa, ya, 0.0'f32, 0.0'f32, evalGrad(gd, xa, ya))
      let vb = makeVert(xb, ya, 0.0'f32, 0.0'f32, evalGrad(gd, xb, ya))
      let vc = makeVert(xb, yb, 0.0'f32, 0.0'f32, evalGrad(gd, xb, yb))
      let vd = makeVert(xa, yb, 0.0'f32, 0.0'f32, evalGrad(gd, xa, yb))
      let cell = [[va, vb, vc], [va, vc, vd]]
      if anyRound:
        for t in cell:
          for ct in clipTriangle(t, clipPoly):
            tris.add(ct)
      else:
        tris.add(cell[0])
        tris.add(cell[1])
  let featherPts = roundedLoop(rc, rad, 0.5'f32, segs)
  if featherPts.len == maskPts.len:
    var featherV = newSeqOfCap[VkVertex](featherPts.len)
    var maskV = newSeqOfCap[VkVertex](maskPts.len)
    for p in featherPts:
      featherV.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, alpha0(evalGrad(gd, p.x, p.y))))
    for p in maskPts:
      maskV.add(makeVert(p.x, p.y, 0.0'f32, 0.0'f32, evalGrad(gd, p.x, p.y)))
    emitRing(tris, featherV, maskV)
  emitBorderOnly(tris, rc, rad, ew, ec, srgbOut)

proc emitImageGeom*(tris: var seq[VkTri]; rc: Rect; rad: CornerRadii;
                    srcRect: Rect; hasSrcRect: bool; tint: Color; srgbOut: bool) =
  if rc.w <= 0.0'f32 or rc.h <= 0.0'f32: return
  let anyRound = isRounded(rad)
  let segs = if anyRound: CornerSegs else: 0
  let innerOff = min(0.5'f32, min(rc.w, rc.h) * 0.25'f32)
  let outerPts = roundedLoop(rc, rad, 0.5'f32, segs)
  let innerPts = roundedLoop(rc, rad, -innerOff, segs)
  if outerPts.len == 0 or innerPts.len != outerPts.len: return
  let su0 = if hasSrcRect: srcRect.x else: 0.0'f32
  let sv0 = if hasSrcRect: srcRect.y else: 0.0'f32
  let suW = if hasSrcRect: srcRect.w else: 1.0'f32
  let svH = if hasSrcRect: srcRect.h else: 1.0'f32
  let baseCol = vkColorF4(tint, srgbOut)
  proc uvAt(x, y: float32): tuple[u, v: float32] =
    (su0 + (x - rc.x) / rc.w * suW, sv0 + (y - rc.y) / rc.h * svH)
  proc vertAt(x, y: float32; col: array[4, float32]): VkVertex =
    let uv = uvAt(x, y)
    makeVert(x, y, uv.u, uv.v, col)
  var outerV = newSeqOfCap[VkVertex](outerPts.len)
  var innerV = newSeqOfCap[VkVertex](innerPts.len)
  for p in outerPts: outerV.add(vertAt(p.x, p.y, alpha0(baseCol)))
  for p in innerPts: innerV.add(vertAt(p.x, p.y, baseCol))
  emitRing(tris, outerV, innerV)
  let cx = rc.x + rc.w * 0.5'f32
  let cy = rc.y + rc.h * 0.5'f32
  let center = vertAt(cx, cy, baseCol)
  emitFan(tris, center, innerV)
