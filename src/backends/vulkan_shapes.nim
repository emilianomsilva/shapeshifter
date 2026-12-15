## Pure geometry & color helpers for Vulkan 2D parity: rounded loops, fan/ring
## tessellation, convex polygon clipping. Layer 3 (backends): contracts + std/math only.

import std/math
import contracts/geometry

const
  CornerSegs* = 6

type
  VkVertex* = object
    x*, y*, u*, v*: float32
    col*: array[4, float32]

  VkTri* = array[3, VkVertex]
  VkPt* = tuple[x, y: float32]

func srgbByteToLinear*(b: uint8): float32 {.inline.} =
  let s = float32(b) / 255.0'f32
  if s <= 0.04045'f32: s / 12.92'f32
  else: pow((s + 0.055'f32) / 1.055'f32, 2.4'f32)

func vkColorF4*(c: Color; srgbOut: bool): array[4, float32] {.inline.} =
  if srgbOut:
    [srgbByteToLinear(c.r), srgbByteToLinear(c.g), srgbByteToLinear(c.b),
     float32(c.a) / 255.0'f32]
  else:
    [float32(c.r) / 255.0'f32, float32(c.g) / 255.0'f32,
     float32(c.b) / 255.0'f32, float32(c.a) / 255.0'f32]

func clampRadii*(rc: Rect; radius: float32; radii: CornerRadii;
                 hasRadii: bool): CornerRadii =
  let mr = min(rc.w, rc.h) * 0.5'f32
  if hasRadii:
    result = CornerRadii(
      topLeft: clamp(radii.topLeft, 0.0'f32, mr),
      topRight: clamp(radii.topRight, 0.0'f32, mr),
      bottomRight: clamp(radii.bottomRight, 0.0'f32, mr),
      bottomLeft: clamp(radii.bottomLeft, 0.0'f32, mr))
  else:
    let cr = clamp(radius, 0.0'f32, mr)
    result = CornerRadii(topLeft: cr, topRight: cr, bottomRight: cr, bottomLeft: cr)

func isRounded*(r: CornerRadii): bool {.inline.} =
  r.topLeft > 0.001'f32 or r.topRight > 0.001'f32 or
    r.bottomRight > 0.001'f32 or r.bottomLeft > 0.001'f32

proc addArc(res: var seq[VkPt]; cx, cy, r, a0, a1: float32; segs: int) =
  for s in 0 .. segs:
    let a = a0 + (a1 - a0) * (float32(s) / float32(segs))
    res.add((cx + cos(a) * r, cy + sin(a) * r))

proc roundedLoop*(rc: Rect; rad: CornerRadii; expand = 0.0'f32;
                  segs = CornerSegs): seq[VkPt] =
  ## Boundary points (clockwise on screen) of a rounded rect expanded outward
  ## by `expand` (negative insets). segs=0 returns 4 sharp corners.
  let x0 = rc.x - expand
  let y0 = rc.y - expand
  let x1 = rc.x + rc.w + expand
  let y1 = rc.y + rc.h + expand
  if x1 <= x0 + 0.001'f32 or y1 <= y0 + 0.001'f32: return @[]
  if segs <= 0:
    return @[(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
  let mr = max(0.0'f32, min(x1 - x0, y1 - y0) * 0.5'f32)
  let tl = clamp(max(0.0'f32, rad.topLeft + expand), 0.0'f32, mr)
  let tr = clamp(max(0.0'f32, rad.topRight + expand), 0.0'f32, mr)
  let br = clamp(max(0.0'f32, rad.bottomRight + expand), 0.0'f32, mr)
  let bl = clamp(max(0.0'f32, rad.bottomLeft + expand), 0.0'f32, mr)
  result = newSeqOfCap[VkPt](4 * (segs + 1))
  addArc(result, x0 + tl, y0 + tl, tl, PI.float32, PI.float32 * 1.5'f32, segs)
  addArc(result, x1 - tr, y0 + tr, tr, PI.float32 * 1.5'f32, PI.float32 * 2.0'f32, segs)
  addArc(result, x1 - br, y1 - br, br, 0.0'f32, PI.float32 * 0.5'f32, segs)
  addArc(result, x0 + bl, y1 - bl, bl, PI.float32 * 0.5'f32, PI.float32, segs)

proc emitFan*(tris: var seq[VkTri]; center: VkVertex;
              loopPts: openArray[VkVertex]) =
  let n = loopPts.len
  if n < 3: return
  if n == 4:
    tris.add([loopPts[0], loopPts[1], loopPts[2]])
    tris.add([loopPts[0], loopPts[2], loopPts[3]])
    return
  for i in 0 ..< n:
    let j = (i + 1) mod n
    tris.add([center, loopPts[i], loopPts[j]])

proc emitRing*(tris: var seq[VkTri]; outer, inner: openArray[VkVertex]) =
  if outer.len != inner.len or outer.len < 2: return
  for i in 0 ..< outer.len:
    let j = (i + 1) mod outer.len
    tris.add([outer[i], outer[j], inner[j]])
    tris.add([outer[i], inner[j], inner[i]])

func cross2(ax, ay, bx, by: float32): float32 {.inline.} =
  ax * by - ay * bx

func lerpV(a, b: VkVertex; t: float32): VkVertex =
  result.x = a.x + (b.x - a.x) * t
  result.y = a.y + (b.y - a.y) * t
  result.u = a.u + (b.u - a.u) * t
  result.v = a.v + (b.v - a.v) * t
  for ch in 0 .. 3:
    result.col[ch] = a.col[ch] + (b.col[ch] - a.col[ch]) * t

func sideOf(ex, ey, ax, ay, sgn: float32; p: VkVertex): float32 {.inline.} =
  cross2(ex, ey, p.x - ax, p.y - ay) * sgn

proc clipTriangle*(tri: VkTri; poly: openArray[VkPt]): seq[VkTri] =
  ## Sutherland-Hodgman clip of one triangle against a convex polygon,
  ## interpolating UV/color attributes; output is fan-triangulated.
  if poly.len < 3: return @[tri]
  var cx = 0.0'f32
  var cy = 0.0'f32
  for p in poly:
    cx += p.x
    cy += p.y
  cx /= float32(poly.len)
  cy /= float32(poly.len)
  var src: seq[VkVertex] = @[tri[0], tri[1], tri[2]]
  var dst: seq[VkVertex] = @[]
  for i in 0 ..< poly.len:
    let a = poly[i]
    let b = poly[(i + 1) mod poly.len]
    let ex = b.x - a.x
    let ey = b.y - a.y
    if ex * ex + ey * ey < 1.0e-12'f32: continue
    let sgn = if cross2(ex, ey, cx - a.x, cy - a.y) >= 0.0'f32: 1.0'f32 else: -1.0'f32
    dst.setLen(0)
    if src.len > 0:
      var prev = src[^1]
      var prevD = sideOf(ex, ey, a.x, a.y, sgn, prev)
      for cur in src:
        let curD = sideOf(ex, ey, a.x, a.y, sgn, cur)
        let prevIn = prevD >= -0.0001'f32
        let curIn = curD >= -0.0001'f32
        if curIn:
          if not prevIn:
            let denom = prevD - curD
            let t = if abs(denom) > 1.0e-12'f32: clamp(prevD / denom, 0.0'f32, 1.0'f32) else: 0.0'f32
            dst.add(lerpV(prev, cur, t))
          dst.add(cur)
        elif prevIn:
          let denom = prevD - curD
          let t = if abs(denom) > 1.0e-12'f32: clamp(prevD / denom, 0.0'f32, 1.0'f32) else: 0.0'f32
          dst.add(lerpV(prev, cur, t))
        prev = cur
        prevD = curD
    swap(src, dst)
    if src.len < 3: return @[]
  result = newSeqOfCap[VkTri](src.len - 2)
  for i in 1 ..< src.len - 1:
    result.add([src[0], src[i], src[i + 1]])
