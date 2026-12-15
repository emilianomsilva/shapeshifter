## Shared pure visual SDF, shadow blur, and vector geometry math for GPU & CPU renderers.
## Layer 3 (backends): imports contracts/geometry and std/math ONLY.

import std/[math, tables]
import contracts/geometry

const
  SrgbToLinLut: array[256, float32] = block:
    var t: array[256, float32]
    for i in 0 .. 255:
      let c = float32(i) / 255.0'f32
      t[i] = if c <= 0.04045'f32: c / 12.92'f32 else: pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)
    t

  LinToSrgbLut: array[4096, float32] = block:
    var t: array[4096, float32]
    for i in 0 .. 4095:
      let c = float32(i) / 4095.0'f32
      let s = if c <= 0.0031308'f32: c * 12.92'f32
              else: pow(c, 1.0'f32 / 2.4'f32) * 1.055'f32 - 0.055'f32
      t[i] = s * 255.0'f32
    t

func srgbToLinear*(c: float32): float32 {.inline.} =
  ## sRGB-encoded 0..1 channel -> linear-light 0..1 (IEC 61966-2-1 curve).
  if c <= 0.04045'f32: c / 12.92'f32
  else: pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)

func srgbByteToLinear*(u: uint8): float32 {.inline.} =
  ## sRGB-encoded byte -> linear-light 0..1.
  srgbToLinear(float32(u) / 255.0'f32)

func colorToLinearF4*(c: Color; srgb = true): array[4, float32] {.inline.} =
  ## Contract color -> linear-light RGBA (linear or already-encoded bytes).
  if srgb:
    [srgbByteToLinear(c.r), srgbByteToLinear(c.g), srgbByteToLinear(c.b),
     float32(c.a) / 255.0'f32]
  else:
    [float32(c.r) / 255.0'f32, float32(c.g) / 255.0'f32,
     float32(c.b) / 255.0'f32, float32(c.a) / 255.0'f32]

func linearColorF4*(c: Color): array[4, float32] {.inline.} =
  ## sRGB contract color -> linear-light RGBA for sRGB targets (2D + 3D).
  colorToLinearF4(c, true)

func srgbToLinear01*(v: float32): float32 {.inline.} =
  ## Phase 3 / IMP-22: exact O(1) LUT for integer byte inputs; fallback for fractional.
  let iv = int(v)
  if float32(iv) == v and iv >= 0 and iv <= 255:
    return SrgbToLinLut[iv]
  let c = clamp(v / 255.0'f32, 0.0'f32, 1.0'f32)
  if c <= 0.04045'f32: c / 12.92'f32
  else: pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)

func linearToSrgb255*(v: float32): float32 {.inline.} =
  ## Phase 3 / IMP-22: 4096-entry LUT inverse EOTF (zero per-pixel pow).
  let idx = clamp(int(v * 4095.0'f32 + 0.5'f32), 0, 4095)
  result = LinToSrgbLut[idx]

const VisualGeomCacheMax = 128
type
  TriCacheEntry = object
    pts: seq[float32]
    tris: seq[float32]
  StrokeCacheEntry = object
    pts: seq[float32]
    dash: seq[float32]
    closed: bool
    strokeW: float32
    capKind, joinKind: int32
    quads: seq[float32]

var gTriCache {.threadvar.}: Table[uint64, seq[TriCacheEntry]]
var gStrokeCache {.threadvar.}: Table[uint64, seq[StrokeCacheEntry]]
var gTriCacheSize {.threadvar.}: int
var gStrokeCacheSize {.threadvar.}: int

func mix64(h: uint64; v: uint64): uint64 {.inline.} =
  ((h xor v) * 0x100000001B3'u64) xor ((h xor v) shr 29)

func hashFloats(pts: openArray[float32]; seed: uint64): uint64 =
  result = seed xor (uint64(pts.len) * 0x9E3779B97F4A7C15'u64)
  for v in pts:
    result = mix64(result, uint64(cast[uint32](v)))

func sameFloats(a: seq[float32]; b: openArray[float32]): bool {.inline.} =
  a.len == b.len and (a.len == 0 or
    equalMem(unsafeAddr a[0], unsafeAddr b[0], a.len * sizeof(float32)))

func colorF4*(c: Color): array[4, float32] {.inline.} =
  [float32(c.r) / 255.0'f32, float32(c.g) / 255.0'f32,
   float32(c.b) / 255.0'f32, float32(c.a) / 255.0'f32]

func sdBox4*(px, py, hw, hh: float32; radii: CornerRadii): float32 {.inline.} =
  ## Signed distance to rounded box centered at origin (+y downward).
  let rTop = if px > 0.0'f32: radii.topRight else: radii.topLeft
  let rBot = if px > 0.0'f32: radii.bottomRight else: radii.bottomLeft
  let rRaw = if py > 0.0'f32: rBot else: rTop
  let r = min(rRaw, min(hw, hh))
  let qx = abs(px) - hw + r
  let qy = abs(py) - hh + r
  result = min(max(qx, qy), 0.0'f32) + sqrt(max(0.0'f32, qx) * max(0.0'f32, qx) +
             max(0.0'f32, qy) * max(0.0'f32, qy)) - r

func erfApproxF32(x: float32): float32 {.inline.} =
  let s = if x >= 0.0'f32: 1.0'f32 else: -1.0'f32
  let a = abs(x)
  let t = 1.0'f32 + (0.278393'f32 + (0.230389'f32 + 0.078108'f32 * a * a) * a) * a
  let t4 = t * t * t * t
  result = s - s / t4

func pickCornerR(px, py: float32; radii: CornerRadii): float32 {.inline.} =
  if py > 0.0'f32:
    if px > 0.0'f32: radii.bottomRight else: radii.bottomLeft
  elif px > 0.0'f32: radii.topRight
  else: radii.topLeft

func boxShadowCoverage2*(lx, ly, offX, offY, hw, hh: float32; radii: CornerRadii;
                         blurRadius: float32; inset: bool): float32 =
  ## Analytical Gaussian integral matching ShadowFragSrc (AUDIT bug #3/#8):
  ## local 6-sigma window clamped to the box, per-corner radii, outset
  ## interior cutout, and true inset (inside * (1 - outset)).
  let sigma = max(0.5'f32, blurRadius * 0.5'f32)
  let bx = lx + offX; let by = ly + offY
  let low = max(-hh - offY, ly - 3.0'f32 * sigma)
  let high = min(hh - offY, ly + 3.0'f32 * sigma)
  var acc = 0.0'f32
  if high > low:
    let stepY = (high - low) / 8.0'f32
    let invRoot2Sig = 0.70710678'f32 / sigma
    let invTwoSig2 = -0.5'f32 / (sigma * sigma)
    let normFactor = stepY / (2.506628'f32 * sigma)
    let minHwHh = min(hw, hh)
    for i in 0 ..< 8:
      let sampleY = low + (float32(i) + 0.5'f32) * stepY
      let syRel = sampleY + offY
      let r = min(pickCornerR(bx, syRel, radii), minHwHh)
      let delta = min(hh - r - abs(syRel), 0.0'f32)
      let curved = hw - r + sqrt(max(0.0'f32, r * r - delta * delta))
      let bx0 = 0.5'f32 + 0.5'f32 * erfApproxF32((bx - curved) * invRoot2Sig)
      let bx1 = 0.5'f32 + 0.5'f32 * erfApproxF32((bx + curved) * invRoot2Sig)
      let dy = ly - sampleY
      let weight = exp(dy * dy * invTwoSig2) * normFactor
      acc += (bx1 - bx0) * weight
  acc = clamp(acc, 0.0'f32, 1.0'f32)
  let dBox = sdBox4(bx, by, hw, hh, radii)
  let inside = 1.0'f32 - clamp((dBox + 0.5'f32) / 1.0'f32, 0.0'f32, 1.0'f32)
  result = if inset: inside * (1.0'f32 - acc) else: acc * (1.0'f32 - inside)
  result = clamp(result, 0.0'f32, 1.0'f32)

func cross2d(ax, ay, bx, by, cx, cy: float32): float32 {.inline.} =
  (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)

func ptInTri(px, py, ax, ay, bx, by, cx, cy: float32): bool {.inline.} =
  let c1 = cross2d(ax, ay, bx, by, px, py)
  let c2 = cross2d(bx, by, cx, cy, px, py)
  let c3 = cross2d(cx, cy, ax, ay, px, py)
  (c1 >= 0.0'f32 and c2 >= 0.0'f32 and c3 >= 0.0'f32) or
    (c1 <= 0.0'f32 and c2 <= 0.0'f32 and c3 <= 0.0'f32)

proc triangulatePolygonUncached(pts: openArray[float32]): seq[float32] =
  ## Ear-clipping triangulation returning flat triangle vertices (x0,y0,x1,y1,x2,y2,...).
  ## Uses an intrusion-free doubly linked ring so ear removal stays O(1).
  let nVerts = pts.len div 2
  if nVerts < 3:
    return @[]
  var area = 0.0'f32
  for i in 0 ..< nVerts:
    let j = (i + 1) mod nVerts
    area += pts[i * 2] * pts[j * 2 + 1] - pts[j * 2] * pts[i * 2 + 1]
  var active = nVerts
  # Remove closing duplicate vertex if last == first
  if active > 3 and abs(pts[0] - pts[(active - 1) * 2]) < 0.01'f32 and
     abs(pts[1] - pts[(active - 1) * 2 + 1]) < 0.01'f32:
    dec active
  if active < 3:
    return @[]

  var nextIdx = newSeq[int32](active)
  var prevIdx = newSeq[int32](active)
  for i in 0 ..< active:
    nextIdx[i] = int32((i + 1) mod active)
    prevIdx[i] = int32((i + active - 1) mod active)
  let windingSign = if area >= 0.0'f32: 1.0'f32 else: -1.0'f32
  result = newSeqOfCap[float32]((active - 2) * 6)
  var guard = 0
  var start = 0
  while active > 3 and guard < active * active:
    inc guard
    var clipped = false
    var curr = start
    for _ in 0 ..< active:
      let iPrev = int(prevIdx[curr])
      let iCurr = curr
      let iNext = int(nextIdx[curr])
      let ax = pts[iPrev * 2]; let ay = pts[iPrev * 2 + 1]
      let bx = pts[iCurr * 2]; let by = pts[iCurr * 2 + 1]
      let cx = pts[iNext * 2]; let cy = pts[iNext * 2 + 1]
      if cross2d(ax, ay, bx, by, cx, cy) * windingSign > 0.0'f32:
        var hasInside = false
        var k = start
        for _ in 0 ..< active:
          if k != iPrev and k != iCurr and k != iNext and
             ptInTri(pts[k * 2], pts[k * 2 + 1], ax, ay, bx, by, cx, cy):
            hasInside = true
            break
          k = int(nextIdx[k])
        if not hasInside:
          result.add([ax, ay, bx, by, cx, cy])
          nextIdx[iPrev] = int32(iNext)
          prevIdx[iNext] = int32(iPrev)
          if iCurr == start: start = iNext
          dec active
          clipped = true
          break
      curr = iNext
    if not clipped:
      break
  if active == 3:
    let a = start; let b = int(nextIdx[a]); let c = int(nextIdx[b])
    result.add([pts[a * 2], pts[a * 2 + 1], pts[b * 2], pts[b * 2 + 1], pts[c * 2], pts[c * 2 + 1]])

proc triangulatePolygon*(pts: openArray[float32]): seq[float32] =
  ## Cached wrapper: exact same triangle output, bounded per-thread LRU-less cache.
  if pts.len < 6 or pts.len > 4096:
    return triangulatePolygonUncached(pts)
  let h = hashFloats(pts, 0xA5A5F00D'u64)
  let b0 = addr gTriCache.mgetOrPut(h, @[])
  for e in b0[]:
    if sameFloats(e.pts, pts): return e.tris
  result = triangulatePolygonUncached(pts)
  if gTriCacheSize >= VisualGeomCacheMax:
    gTriCache.clear(); gTriCacheSize = 0
  let bucket = addr gTriCache.mgetOrPut(h, @[])
  bucket[].add(TriCacheEntry(pts: @pts, tris: result))
  inc gTriCacheSize

proc addDiscTris(result: var seq[float32]; cx, cy, r: float32; steps = 16) =
  for i in 0 ..< steps:
    let a0 = 6.283185307179586'f32 * float32(i) / float32(steps)
    let a1 = 6.283185307179586'f32 * float32(i + 1) / float32(steps)
    result.add([cx, cy, cx + r * cos(a0), cy + r * sin(a0),
                cx + r * cos(a1), cy + r * sin(a1)])

proc addSegQuad(outp: var seq[float32]; x0, y0, x1, y1, halfW: float32): bool =
  let dx = x1 - x0; let dy = y1 - y0
  let len = sqrt(dx * dx + dy * dy)
  if len <= 0.0001'f32:
    return false
  let nx = (-dy / len) * halfW
  let ny = (dx / len) * halfW
  outp.add([
    x0 + nx, y0 + ny, x1 + nx, y1 + ny, x1 - nx, y1 - ny,
    x0 + nx, y0 + ny, x1 - nx, y1 - ny, x0 - nx, y0 - ny
  ])
  result = true

proc buildStrokeQuadsInto*(outp: var seq[float32]; pts: openArray[float32];
                           closed: bool; strokeW: float32; capKind: int32 = 0'i32;
                           joinKind: int32 = 0'i32; dashArray: openArray[float32] = []) =
  ## Thick polyline triangles (AUDIT §2.4): capKind 0 butt / 1 round / 2 square,
  ## joinKind 0 miter / 1 round / 2 bevel (round stamps seal joins; bevel and
  ## miter keep legacy quads), dashArray clips the polyline into dash segments.
  ## Writes into `outp` (cleared, capacity retained) to avoid per-frame allocs.
  outp.setLen(0)
  let nVerts = pts.len div 2
  if nVerts < 2 or strokeW <= 0.0'f32:
    return
  let halfW = strokeW * 0.5'f32
  let segCount = if closed: nVerts else: nVerts - 1
  if dashArray.len >= 2:
    var remain = dashArray[0]
    var dashOn = true
    var dashIdx = 0
    for i in 0 ..< segCount:
      let j = (i + 1) mod nVerts
      var x0 = pts[i * 2]; var y0 = pts[i * 2 + 1]
      let x1 = pts[j * 2]; let y1 = pts[j * 2 + 1]
      let segLen = sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0))
      if segLen <= 0.0001'f32:
        continue
      let ux = (x1 - x0) / segLen; let uy = (y1 - y0) / segLen
      var consumed = 0.0'f32
      while consumed < segLen:
        let take = min(remain, segLen - consumed)
        let nx0 = x0 + ux * take; let ny0 = y0 + uy * take
        if dashOn:
          discard addSegQuad(outp, x0, y0, nx0, ny0, halfW)
        x0 = nx0; y0 = ny0
        consumed += take; remain -= take
        if remain <= 0.0001'f32:
          dashIdx = (dashIdx + 1) mod dashArray.len
          remain = dashArray[dashIdx]
          dashOn = not dashOn
    return
  for i in 0 ..< segCount:
    let j = (i + 1) mod nVerts
    var x0 = pts[i * 2]; var y0 = pts[i * 2 + 1]
    var x1 = pts[j * 2]; var y1 = pts[j * 2 + 1]
    if capKind == 2'i32 and not closed:
      let dx = x1 - x0; let dy = y1 - y0
      let len = sqrt(dx * dx + dy * dy)
      if len > 0.0001'f32:
        let ux = dx / len * halfW; let uy = dy / len * halfW
        if i == 0:
          x0 -= ux; y0 -= uy
        if i == segCount - 1:
          x1 += ux; y1 += uy
    discard addSegQuad(outp, x0, y0, x1, y1, halfW)
  if joinKind == 1'i32:
    for i in 0 ..< nVerts:
      if not closed and (i == 0 or i == nVerts - 1):
        continue
      addDiscTris(outp, pts[i * 2], pts[i * 2 + 1], halfW)
  if capKind == 1'i32 and not closed:
    addDiscTris(outp, pts[0], pts[1], halfW)
    addDiscTris(outp, pts[(nVerts - 1) * 2], pts[(nVerts - 1) * 2 + 1], halfW)

proc buildStrokeQuadsUncached(pts: openArray[float32]; closed: bool; strokeW: float32;
                              capKind, joinKind: int32;
                              dashArray: openArray[float32]): seq[float32] =
  result = newSeqOfCap[float32]((pts.len div 2) * 12 + 256)
  buildStrokeQuadsInto(result, pts, closed, strokeW, capKind, joinKind, dashArray)

proc buildStrokeQuads*(pts: openArray[float32]; closed: bool; strokeW: float32;
                       capKind: int32 = 0'i32; joinKind: int32 = 0'i32;
                       dashArray: openArray[float32] = []): seq[float32] =
  if pts.len < 4 or strokeW <= 0.0'f32: return @[]
  let h = mix64(mix64(mix64(mix64(mix64(hashFloats(pts, 0x51ED7A11'u64),
    uint64(cast[uint32](strokeW))), uint64(if closed: 1 else: 0)),
    uint64(cast[uint32](capKind))), uint64(cast[uint32](joinKind))),
    hashFloats(dashArray, 0x0D45A4D0'u64))
  let b0 = addr gStrokeCache.mgetOrPut(h, @[])
  for e in b0[]:
    if e.closed == closed and e.capKind == capKind and e.joinKind == joinKind and
       cast[uint32](e.strokeW) == cast[uint32](strokeW) and
       sameFloats(e.pts, pts) and sameFloats(e.dash, dashArray):
      return e.quads
  result = buildStrokeQuadsUncached(pts, closed, strokeW, capKind, joinKind, dashArray)
  if gStrokeCacheSize >= VisualGeomCacheMax:
    gStrokeCache.clear(); gStrokeCacheSize = 0
  let bucket = addr gStrokeCache.mgetOrPut(h, @[])
  bucket[].add(StrokeCacheEntry(pts: @pts, dash: @dashArray, closed: closed,
    strokeW: strokeW, capKind: capKind, joinKind: joinKind, quads: result))
  inc gStrokeCacheSize
