## Pure 3D Vector & Column-Major 4x4 Matrix Math (Zero OS/GPU Dependencies).
## Layer 2 (core): imports contracts/scene_types and std/math ONLY.

import std/math
import contracts/scene_types

func vec3*(x, y, z: float32): Vec3 {.inline.} = Vec3(x: x, y: y, z: z)
func sub3*(a, b: Vec3): Vec3 {.inline.} = Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
func add3*(a, b: Vec3): Vec3 {.inline.} = Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
func scale3*(v: Vec3; s: float32): Vec3 {.inline.} = Vec3(x: v.x * s, y: v.y * s, z: v.z * s)
func dot3*(a, b: Vec3): float32 {.inline.} = a.x * b.x + a.y * b.y + a.z * b.z

func cross3*(a, b: Vec3): Vec3 {.inline.} =
  Vec3(x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x)

func normalize3*(v: Vec3): Vec3 {.inline.} =
  let lenSq = v.x * v.x + v.y * v.y + v.z * v.z
  if lenSq <= 1e-12'f32: return Vec3(x: 0.0'f32, y: 1.0'f32, z: 0.0'f32)
  let inv = 1.0'f32 / sqrt(lenSq)
  Vec3(x: v.x * inv, y: v.y * inv, z: v.z * inv)

func mat4Identity*(): Mat4 {.inline.} =
  result.m = [1.0'f32, 0, 0, 0,  0, 1.0'f32, 0, 0,  0, 0, 1.0'f32, 0,  0, 0, 0, 1.0'f32]

func mat4Mul*(a, b: Mat4): Mat4 =
  for col in 0 .. 3:
    for row in 0 .. 3:
      var sum = 0.0'f32
      for k in 0 .. 3:
        sum += a.m[k * 4 + row] * b.m[col * 4 + k]
      result.m[col * 4 + row] = sum

func mat4Translate*(tx, ty, tz: float32): Mat4 {.inline.} =
  result = mat4Identity()
  result.m[12] = tx; result.m[13] = ty; result.m[14] = tz

func mat4Scale*(sx, sy, sz: float32): Mat4 {.inline.} =
  result.m = [sx, 0, 0, 0,  0, sy, 0, 0,  0, 0, sz, 0,  0, 0, 0, 1.0'f32]

func mat4RotateX*(rad: float32): Mat4 =
  let c = cos(rad); let s = sin(rad)
  result.m = [1.0'f32, 0, 0, 0,  0, c, s, 0,  0, -s, c, 0,  0, 0, 0, 1.0'f32]

func mat4RotateY*(rad: float32): Mat4 =
  let c = cos(rad); let s = sin(rad)
  result.m = [c, 0, -s, 0,  0, 1.0'f32, 0, 0,  s, 0, c, 0,  0, 0, 0, 1.0'f32]

func mat4RotateZ*(rad: float32): Mat4 =
  let c = cos(rad); let s = sin(rad)
  result.m = [c, s, 0, 0,  -s, c, 0, 0,  0, 0, 1.0'f32, 0,  0, 0, 0, 1.0'f32]

func mat4Trs*(px, py, pz, rx, ry, rz, sx, sy, sz: float32): Mat4 =
  let rot = mat4Mul(mat4RotateZ(rz), mat4Mul(mat4RotateY(ry), mat4RotateX(rx)))
  mat4Mul(mat4Translate(px, py, pz), mat4Mul(rot, mat4Scale(sx, sy, sz)))

func mat4Perspective*(fovDeg, aspect, nearClip, farClip: float32): Mat4 =
  let f = 1.0'f32 / tan(clamp(fovDeg, 10.0'f32, 160.0'f32) * (PI.float32 / 360.0'f32))
  let nf = -1.0'f32 / max(0.0001'f32, farClip - nearClip)
  result.m = [
    f / max(0.01'f32, aspect), 0, 0, 0,
    0, f, 0, 0,
    0, 0, (farClip + nearClip) * nf, -1.0'f32,
    0, 0, 2.0'f32 * farClip * nearClip * nf, 0
  ]

func mat4Ortho*(left, right, bottom, top, nearClip, farClip: float32): Mat4 =
  let rc = max(0.0001'f32, right - left)
  let tc = max(0.0001'f32, top - bottom)
  let fc = max(0.0001'f32, farClip - nearClip)
  result.m = [
    2.0'f32 / rc, 0, 0, 0,
    0, 2.0'f32 / tc, 0, 0,
    0, 0, -2.0'f32 / fc, 0,
    -(right + left) / rc, -(top + bottom) / tc, -(farClip + nearClip) / fc, 1.0'f32
  ]

func mat4LookAt*(eye, target, up: Vec3): Mat4 =
  let zAxis = normalize3(sub3(eye, target))
  let xAxis = normalize3(cross3(up, zAxis))
  let yAxis = cross3(zAxis, xAxis)
  result.m = [
    xAxis.x, yAxis.x, zAxis.x, 0.0'f32,
    xAxis.y, yAxis.y, zAxis.y, 0.0'f32,
    xAxis.z, yAxis.z, zAxis.z, 0.0'f32,
    -dot3(xAxis, eye), -dot3(yAxis, eye), -dot3(zAxis, eye), 1.0'f32
  ]

func transformVec4*(m: Mat4; v: Vec4): Vec4 {.inline.} =
  Vec4(
    x: m.m[0] * v.x + m.m[4] * v.y + m.m[8] * v.z + m.m[12] * v.w,
    y: m.m[1] * v.x + m.m[5] * v.y + m.m[9] * v.z + m.m[13] * v.w,
    z: m.m[2] * v.x + m.m[6] * v.y + m.m[10] * v.z + m.m[14] * v.w,
    w: m.m[3] * v.x + m.m[7] * v.y + m.m[11] * v.z + m.m[15] * v.w
  )

func transformDir*(m: Mat4; v: Vec3): Vec3 {.inline.} =
  normalize3(Vec3(
    x: m.m[0] * v.x + m.m[4] * v.y + m.m[8] * v.z,
    y: m.m[1] * v.x + m.m[5] * v.y + m.m[9] * v.z,
    z: m.m[2] * v.x + m.m[6] * v.y + m.m[10] * v.z
  ))

func transformNormal*(m: Mat4; v: Vec3): Vec3 {.inline.} =
  ## Applies cofactor inverse-transpose of upper-left 3x3 so non-uniform scaling preserves normals.
  let c00 = m.m[5] * m.m[10] - m.m[9] * m.m[6]
  let c01 = m.m[6] * m.m[8]  - m.m[10] * m.m[4]
  let c02 = m.m[4] * m.m[9]  - m.m[8] * m.m[5]
  let c10 = m.m[9] * m.m[2]  - m.m[1] * m.m[10]
  let c11 = m.m[10] * m.m[0] - m.m[2] * m.m[8]
  let c12 = m.m[8] * m.m[1]  - m.m[0] * m.m[9]
  let c20 = m.m[1] * m.m[6]  - m.m[5] * m.m[2]
  let c21 = m.m[2] * m.m[4]  - m.m[6] * m.m[0]
  let c22 = m.m[0] * m.m[5]  - m.m[4] * m.m[1]
  let det = m.m[0] * c00 + m.m[4] * c01 + m.m[8] * c02
  if abs(det) < 1.0e-8'f32: return transformDir(m, v)
  let s = if det < 0.0'f32: -1.0'f32 else: 1.0'f32
  normalize3(Vec3(
    x: (c00 * v.x + c10 * v.y + c20 * v.z) * s,
    y: (c01 * v.x + c11 * v.y + c21 * v.z) * s,
    z: (c02 * v.x + c12 * v.y + c22 * v.z) * s
  ))
