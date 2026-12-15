## Shared geometry helpers and parity coverage for tests/test_vulkan_smoke.nim.

import std/[math]
import contracts/[geometry, style]
import backends/[font_stb, vulkan_draw2d, vulkan_shapes]

proc near*(a, b: float32; eps = 0.02'f32): bool = abs(a - b) <= eps

proc hasOpaqueColor*(tris: openArray[VkTri]; r, g, b: uint8): bool =
  for t in tris:
    for v in t:
      if v.col[3] > 0.9'f32 and near(v.col[0], float32(r) / 255.0'f32) and
         near(v.col[1], float32(g) / 255.0'f32) and near(v.col[2], float32(b) / 255.0'f32):
        return true

proc insideConvex*(p: VkVertex; poly: openArray[VkPt]): bool =
  var cx = 0.0'f32
  var cy = 0.0'f32
  for q in poly:
    cx += q.x
    cy += q.y
  cx /= float32(poly.len)
  cy /= float32(poly.len)
  for i in 0 ..< poly.len:
    let a = poly[i]
    let b = poly[(i + 1) mod poly.len]
    let ex = b.x - a.x
    let ey = b.y - a.y
    let cc = ex * (cy - a.y) - ey * (cx - a.x)
    let cp = ex * (p.y - a.y) - ey * (p.x - a.x)
    if (cc >= 0.0'f32 and cp < -0.001'f32) or (cc < 0.0'f32 and cp > 0.001'f32):
      return false
  result = true

proc testGeometryParity() =
  # Rounded fill with 1px geometric AA feather.
  var fillTris: seq[VkTri] = @[]
  emitRoundedRect(fillTris, Rect(x: 10.0'f32, y: 10.0'f32, w: 100.0'f32, h: 40.0'f32),
                  CornerRadii(topLeft: 8.0'f32, topRight: 8.0'f32, bottomRight: 8.0'f32,
                              bottomLeft: 8.0'f32),
                  EdgeInsets(), EdgeColors(), Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8), false)
  doAssert fillTris.len > 20
  var minX = 1.0e9'f32
  var maxX = -1.0e9'f32
  var minA = 1.0'f32
  var maxA = 0.0'f32
  for t in fillTris:
    for v in t:
      minX = min(minX, v.x)
      maxX = max(maxX, v.x)
      minA = min(minA, v.col[3])
      maxA = max(maxA, v.col[3])
  doAssert minX < 10.0'f32 and maxX > 110.0'f32
  doAssert minA < 0.01'f32 and maxA > 0.99'f32

  # Per-edge borders keep all four edge colors distinct and composite over fill.
  var borderTris: seq[VkTri] = @[]
  emitRoundedRect(borderTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 40.0'f32),
                  CornerRadii(),
                  EdgeInsets(top: 4.0'f32, right: 4.0'f32, bottom: 4.0'f32, left: 4.0'f32),
                  EdgeColors(top: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8),
                             right: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                             bottom: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8),
                             left: Color(r: 255'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
                  Color(r: 40'u8, g: 40'u8, b: 40'u8, a: 255'u8), false)
  doAssert borderTris.len > 10
  doAssert hasOpaqueColor(borderTris, 255, 0, 0)
  doAssert hasOpaqueColor(borderTris, 0, 255, 0)
  doAssert hasOpaqueColor(borderTris, 0, 0, 255)
  doAssert hasOpaqueColor(borderTris, 255, 255, 0)
  doAssert hasOpaqueColor(borderTris, 40, 40, 40)

  # Shadow blur/spread bounds and inset variation.
  var shadowOut: seq[VkTri] = @[]
  emitShadow(shadowOut, Rect(x: 100.0'f32, y: 100.0'f32, w: 60.0'f32, h: 40.0'f32),
             CornerRadii(), 2.0'f32, 3.0'f32, 12.0'f32, 6.0'f32,
             Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), false, false)
  doAssert shadowOut.len > 20
  var sMinX = 1.0e9'f32
  var sMaxX = -1.0e9'f32
  var sMaxA = 0.0'f32
  var sMinA = 1.0'f32
  for t in shadowOut:
    for v in t:
      sMinX = min(sMinX, v.x); sMaxX = max(sMaxX, v.x)
      sMinA = min(sMinA, v.col[3]); sMaxA = max(sMaxA, v.col[3])
  doAssert near(sMinX, 76.0'f32, 0.1'f32) and near(sMaxX, 188.0'f32, 0.1'f32)
  doAssert sMinA < sMaxA * 0.25'f32
  var shadowIn: seq[VkTri] = @[]
  emitShadow(shadowIn, Rect(x: 100.0'f32, y: 100.0'f32, w: 60.0'f32, h: 40.0'f32),
             CornerRadii(), 2.0'f32, 3.0'f32, 12.0'f32, 6.0'f32,
             Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), true, false)
  var outSum = 0.0'f32
  var inSum = 0.0'f32
  for t in shadowOut:
    for v in t: outSum += v.col[3]
  for t in shadowIn:
    for v in t: inSum += v.col[3]
  doAssert abs(outSum - inSum) > 0.5'f32

  # Multi-stop linear gradient (angle 90 => left-to-right) and radial gradient.
  var gradTris: seq[VkTri] = @[]
  let linGrad = GradientSpec(kind: gkLinear, angleDeg: 90.0'f32, stops: @[
    GradientStop(offset: 0.0'f32, color: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 0.5'f32, color: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 1.0'f32, color: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8))])
  emitGradient(gradTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 20.0'f32),
               CornerRadii(), linGrad, EdgeInsets(), EdgeColors(), false)
  doAssert gradTris.len > 50
  var redLeft = false
  var greenMid = false
  var blueRight = false
  for t in gradTris:
    for v in t:
      if v.x < 1.0'f32 and v.col[0] > 0.9'f32 and v.col[2] < 0.1'f32: redLeft = true
      if abs(v.x - 50.0'f32) < 1.0'f32 and v.col[1] > 0.8'f32: greenMid = true
      if v.x > 99.0'f32 and v.col[2] > 0.9'f32 and v.col[0] < 0.1'f32: blueRight = true
  doAssert redLeft and greenMid and blueRight
  var radialTris: seq[VkTri] = @[]
  let radGrad = GradientSpec(kind: gkRadial, cx: 0.5'f32, cy: 0.5'f32, stops: @[
    GradientStop(offset: 0.0'f32, color: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 1.0'f32, color: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8))])
  emitGradient(radialTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 80.0'f32),
               CornerRadii(topLeft: 16.0'f32, topRight: 16.0'f32, bottomRight: 16.0'f32,
                           bottomLeft: 16.0'f32),
               radGrad, EdgeInsets(top: 2.0'f32, right: 2.0'f32, bottom: 2.0'f32, left: 2.0'f32),
               EdgeColors(top: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          right: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          bottom: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          left: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8)), false)
  doAssert radialTris.len > 50 and hasOpaqueColor(radialTris, 0, 255, 0)
  var centerRed = false
  for t in radialTris:
    for v in t:
      if abs(v.x - 40.0'f32) < 2.0'f32 and abs(v.y - 40.0'f32) < 2.0'f32 and
         v.col[0] > 0.8'f32 and v.col[2] < 0.2'f32: centerRed = true
      if v.col[3] > 0.1'f32 and v.x < 0.5'f32 and v.y < 0.5'f32:
        doAssert false, "rounded gradient leaked into clipped corner"
  doAssert centerRed

  # Image srcRect crop + negative mirror + rounded corners.
  var imgTris: seq[VkTri] = @[]
  emitImageGeom(imgTris, Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 50.0'f32),
                CornerRadii(topLeft: 6.0'f32, topRight: 6.0'f32, bottomRight: 6.0'f32,
                            bottomLeft: 6.0'f32),
                Rect(x: 0.25'f32, y: 0.25'f32, w: 0.5'f32, h: 0.5'f32), true,
                Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), false)
  doAssert imgTris.len > 20
  for t in imgTris:
    for v in t:
      doAssert v.u > 0.23'f32 and v.u < 0.77'f32 and v.v > 0.23'f32 and v.v < 0.77'f32
  var mirrorTris: seq[VkTri] = @[]
  emitImageGeom(mirrorTris, Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 50.0'f32),
                CornerRadii(), Rect(x: 1.0'f32, y: 0.0'f32, w: -1.0'f32, h: 1.0'f32), true,
                Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), false)
  var mirroredLeft = false
  for t in mirrorTris:
    for v in t:
      if v.x < 11.0'f32 and v.u > 0.98'f32: mirroredLeft = true
  doAssert mirroredLeft

  # Rounded clip polygon preserves attributes and clips outside geometry.
  let clipPoly = roundedLoop(Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
                             CornerRadii(topLeft: 20.0'f32, topRight: 20.0'f32,
                                         bottomRight: 20.0'f32, bottomLeft: 20.0'f32),
                             0.0'f32, CornerSegs)
  let big: VkTri = [
    VkVertex(x: -10.0'f32, y: -10.0'f32, u: 0.0'f32, v: 0.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]),
    VkVertex(x: 110.0'f32, y: -10.0'f32, u: 1.0'f32, v: 0.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]),
    VkVertex(x: 50.0'f32, y: 110.0'f32, u: 0.5'f32, v: 1.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32])]
  let clipped = clipTriangle(big, clipPoly)
  doAssert clipped.len > 0
  for ct in clipped:
    for v in ct:
      doAssert insideConvex(v, clipPoly)
  doAssert insideConvex(VkVertex(x: 50.0'f32, y: 50.0'f32), clipPoly)
  doAssert not insideConvex(VkVertex(x: 1.0'f32, y: 1.0'f32), clipPoly)

proc runVulkanGeometryParity*() =
  testGeometryParity()
