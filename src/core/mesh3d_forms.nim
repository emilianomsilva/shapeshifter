## Pure Complex Procedural 3D Forms (Cylinder, Cone, Torus, Icosphere, Helix, Heightfield Terrain).
## Layer 2 (core): imports contracts/*, math3d, and std/math ONLY; zero OS/GPU/FFI imports.

import std/math
import contracts/scene_types
import ./math3d

type
  BuiltMeshData* = object
    verts*: seq[Vertex3D]
    indices*: seq[uint32]

proc buildCylinderMesh*(segments = 24'i32; radius = 0.45'f32; height = 1.0'f32): BuiltMeshData =
  ## Builds a capped vertical cylinder centered at origin with crisp rim caps.
  let seg = max(6'i32, segments)
  let hy = height * 0.5'f32
  for pair in [(-hy, 0.0'f32), (hy, 1.0'f32)]:
    let (ringY, ringV) = pair
    for s in 0 .. seg:
      let u = float32(s) / float32(seg)
      let a = u * 2.0'f32 * PI.float32
      let ca = cos(a); let sa = sin(a)
      result.verts.add(Vertex3D(px: ca * radius, py: ringY, pz: sa * radius,
                                nx: ca, ny: 0.0'f32, nz: sa, u: u, v: ringV))
  let stride = uint32(seg + 1'i32)
  for s in 0 ..< seg:
    let b0 = uint32(s); let t0 = b0 + stride
    result.indices.add([b0, t0, b0 + 1'u32, b0 + 1'u32, t0, t0 + 1'u32])

  for isTop in [false, true]:
    let y = if isTop: hy else: -hy
    let ny = if isTop: 1.0'f32 else: -1.0'f32
    let cIdx = uint32(result.verts.len)
    result.verts.add(Vertex3D(px: 0.0'f32, py: y, pz: 0.0'f32, nx: 0.0'f32, ny: ny, nz: 0.0'f32, u: 0.5'f32, v: 0.5'f32))
    let rBase = uint32(result.verts.len)
    for s in 0 .. seg:
      let a = (float32(s) / float32(seg)) * 2.0'f32 * PI.float32
      let ca = cos(a); let sa = sin(a)
      result.verts.add(Vertex3D(px: ca * radius, py: y, pz: sa * radius, nx: 0.0'f32, ny: ny, nz: 0.0'f32,
                                u: 0.5'f32 + ca * 0.5'f32, v: 0.5'f32 + sa * 0.5'f32))
    for s in 0 ..< seg:
      if isTop: result.indices.add([cIdx, rBase + uint32(s + 1), rBase + uint32(s)])
      else: result.indices.add([cIdx, rBase + uint32(s), rBase + uint32(s + 1)])

proc buildConeMesh*(segments = 24'i32; radius = 0.5'f32; height = 1.0'f32): BuiltMeshData =
  ## Builds a smooth cone pointing +Y with base cap.
  let seg = max(4'i32, segments)
  let hy = height * 0.5'f32
  let slope = radius / max(0.01'f32, height)
  let baseIdx = uint32(result.verts.len)
  for s in 0 .. seg:
    let a = (float32(s) / float32(seg)) * 2.0'f32 * PI.float32
    let ca = cos(a); let sa = sin(a)
    let n = normalize3(vec3(ca, slope, sa))
    result.verts.add(Vertex3D(px: 0.0'f32, py: hy, pz: 0.0'f32, nx: n.x, ny: n.y, nz: n.z, u: 0.5'f32, v: 0.0'f32))
    result.verts.add(Vertex3D(px: ca * radius, py: -hy, pz: sa * radius, nx: n.x, ny: n.y, nz: n.z, u: float32(s) / float32(seg), v: 1.0'f32))
  for s in 0 ..< seg:
    let i0 = baseIdx + uint32(s * 2)
    result.indices.add([i0, i0 + 3'u32, i0 + 1'u32])

  let cIdx = uint32(result.verts.len)
  result.verts.add(Vertex3D(px: 0.0'f32, py: -hy, pz: 0.0'f32, nx: 0.0'f32, ny: -1.0'f32, nz: 0.0'f32, u: 0.5'f32, v: 0.5'f32))
  let rBase = uint32(result.verts.len)
  for s in 0 .. seg:
    let a = (float32(s) / float32(seg)) * 2.0'f32 * PI.float32
    result.verts.add(Vertex3D(px: cos(a) * radius, py: -hy, pz: sin(a) * radius, nx: 0.0'f32, ny: -1.0'f32, nz: 0.0'f32, u: 0.5'f32, v: 0.5'f32))
  for s in 0 ..< seg:
    result.indices.add([cIdx, rBase + uint32(s), rBase + uint32(s + 1)])

proc buildTorusMesh*(majorR = 0.38'f32; minorR = 0.14'f32; majorSeg = 28'i32; minorSeg = 16'i32): BuiltMeshData =
  ## Builds a parametric smooth torus in the XZ plane with analytical ring normals.
  let mj = max(8'i32, majorSeg); let mn = max(6'i32, minorSeg)
  for j in 0 .. mj:
    let v = float32(j) / float32(mj)
    let phi = v * 2.0'f32 * PI.float32
    let cp = cos(phi); let sp = sin(phi)
    for i in 0 .. mn:
      let u = float32(i) / float32(mn)
      let theta = u * 2.0'f32 * PI.float32
      let ct = cos(theta); let st = sin(theta)
      let ringR = majorR + minorR * ct
      let px = ringR * cp; let py = minorR * st; let pz = ringR * sp
      let nx = cp * ct; let ny = st; let nz = sp * ct
      result.verts.add(Vertex3D(px: px, py: py, pz: pz, nx: nx, ny: ny, nz: nz, u: u, v: v))
  let stride = uint32(mn + 1'i32)
  for j in 0 ..< mj:
    for i in 0 ..< mn:
      let a = uint32(j) * stride + uint32(i); let b = a + stride
      result.indices.add([a, a + 1'u32, b, a + 1'u32, b + 1'u32, b])

proc buildIcosphereMesh*(subdivisions = 1'i32; radius = 0.5'f32): BuiltMeshData =
  ## Builds a geodesic subdivided icosphere (CCW outward winding, smooth spherical normals).
  let t = (1.0'f32 + sqrt(5.0'f32)) * 0.5'f32
  let basePts = [
    normalize3(vec3(-1.0'f32, t, 0.0'f32)), normalize3(vec3(1.0'f32, t, 0.0'f32)),
    normalize3(vec3(-1.0'f32, -t, 0.0'f32)), normalize3(vec3(1.0'f32, -t, 0.0'f32)),
    normalize3(vec3(0.0'f32, -1.0'f32, t)), normalize3(vec3(0.0'f32, 1.0'f32, t)),
    normalize3(vec3(0.0'f32, -1.0'f32, -t)), normalize3(vec3(0.0'f32, 1.0'f32, -t)),
    normalize3(vec3(t, 0.0'f32, -1.0'f32)), normalize3(vec3(t, 0.0'f32, 1.0'f32)),
    normalize3(vec3(-t, 0.0'f32, -1.0'f32)), normalize3(vec3(-t, 0.0'f32, 1.0'f32))
  ]
  var tris = @[
    (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
    (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
    (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
    (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)
  ]
  var pts: seq[Vec3] = @[]
  for p in basePts: pts.add(p)
  let steps = clamp(subdivisions, 0'i32, 2'i32)
  for _ in 0 ..< steps:
    var nextTris: seq[(int, int, int)] = @[]
    for tr in tris:
      let pA = pts[tr[0]]; let pB = pts[tr[1]]; let pC = pts[tr[2]]
      let mAB = normalize3(scale3(add3(pA, pB), 0.5'f32)); let iAB = pts.len; pts.add(mAB)
      let mBC = normalize3(scale3(add3(pB, pC), 0.5'f32)); let iBC = pts.len; pts.add(mBC)
      let mCA = normalize3(scale3(add3(pC, pA), 0.5'f32)); let iCA = pts.len; pts.add(mCA)
      nextTris.add([(tr[0], iAB, iCA), (tr[1], iBC, iAB), (tr[2], iCA, iBC), (iAB, iBC, iCA)])
    tris = nextTris
  for tr in tris:
    let base = uint32(result.verts.len)
    for vi in [tr[0], tr[1], tr[2]]:
      let n = pts[vi]
      result.verts.add(Vertex3D(px: n.x * radius, py: n.y * radius, pz: n.z * radius,
                                nx: n.x, ny: n.y, nz: n.z, u: 0.5'f32 + n.x * 0.5'f32, v: 0.5'f32 + n.y * 0.5'f32))
    result.indices.add([base, base + 1'u32, base + 2'u32])

proc buildHelixMesh*(turns = 2.5'f32; coilR = 0.34'f32; tubeR = 0.08'f32; height = 1.0'f32;
                     steps = 44'i32; tubeSeg = 10'i32): BuiltMeshData =
  ## Builds a 3D corkscrew helix tube centered at origin using analytical Frenet ring frames.
  let st = max(12'i32, steps); let ts = max(6'i32, tubeSeg)
  let pitchRate = height / max(0.2'f32, turns * 2.0'f32 * PI.float32)
  for s in 0 .. st:
    let v = float32(s) / float32(st)
    let ang = v * turns * 2.0'f32 * PI.float32
    let ca = cos(ang); let sa = sin(ang)
    let center = vec3(ca * coilR, (v - 0.5'f32) * height, sa * coilR)
    let tang = normalize3(vec3(-sa * coilR, pitchRate, ca * coilR))
    let rad = vec3(ca, 0.0'f32, sa)
    let bino = normalize3(cross3(tang, rad))
    for k in 0 .. ts:
      let u = float32(k) / float32(ts)
      let ta = u * 2.0'f32 * PI.float32
      let nrm = normalize3(add3(scale3(rad, cos(ta)), scale3(bino, sin(ta))))
      let pos = add3(center, scale3(nrm, tubeR))
      result.verts.add(Vertex3D(px: pos.x, py: pos.y, pz: pos.z, nx: nrm.x, ny: nrm.y, nz: nrm.z, u: u, v: v))
  let stride = uint32(ts + 1'i32)
  for s in 0 ..< st:
    for k in 0 ..< ts:
      let a = uint32(s) * stride + uint32(k); let b = a + stride
      result.indices.add([a, a + 1'u32, b, a + 1'u32, b + 1'u32, b])

proc buildWaveTerrainMesh*(grid = 14'i32; amp = 0.22'f32): BuiltMeshData =
  ## Builds a sinusoidal wave heightfield g3CustomMesh with central-difference normals.
  let n = max(4'i32, grid)
  for gz in 0 .. n:
    let fz = float32(gz) / float32(n)
    let z = fz - 0.5'f32
    for gx in 0 .. n:
      let fx = float32(gx) / float32(n)
      let x = fx - 0.5'f32
      let y = sin(x * 7.5'f32) * cos(z * 7.5'f32) * amp
      let dx = cos(x * 7.5'f32) * cos(z * 7.5'f32) * amp * 7.5'f32
      let dz = -sin(x * 7.5'f32) * sin(z * 7.5'f32) * amp * 7.5'f32
      let nrm = normalize3(vec3(-dx, 1.0'f32, -dz))
      result.verts.add(Vertex3D(px: x, py: y, pz: z, nx: nrm.x, ny: nrm.y, nz: nrm.z, u: fx, v: fz))
  let stride = uint32(n + 1'i32)
  for gz in 0 ..< n:
    for gx in 0 ..< n:
      let a = uint32(gz) * stride + uint32(gx); let b = a + stride
      result.indices.add([a, b, a + 1'u32, a + 1'u32, b, b + 1'u32])
