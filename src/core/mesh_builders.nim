## Procedural primitive meshes (box/sphere/plane) + geometry resolution.
## Layer 2 (core): imports contracts/*, mesh3d_forms, std/math ONLY.
## Extracted from scene3d.nim (Phase 20.3) to stay under the 350-line cap.

import std/math
import contracts/scene_types
import ./mesh3d_forms

proc buildBoxMesh*(): BuiltMeshData =
  ## Builds a unit cube [-0.5 .. +0.5] with crisp face normals (24 verts, 36 indices).
  const Faces = [
    (nx: 0.0'f32, ny: 0.0'f32, nz: 1.0'f32, p: [(-0.5'f32,-0.5'f32,0.5'f32),(0.5'f32,-0.5'f32,0.5'f32),(0.5'f32,0.5'f32,0.5'f32),(-0.5'f32,0.5'f32,0.5'f32)]),
    (nx: 0.0'f32, ny: 0.0'f32, nz: -1.0'f32, p: [(0.5'f32,-0.5'f32,-0.5'f32),(-0.5'f32,-0.5'f32,-0.5'f32),(-0.5'f32,0.5'f32,-0.5'f32),(0.5'f32,0.5'f32,-0.5'f32)]),
    (nx: 0.0'f32, ny: 1.0'f32, nz: 0.0'f32, p: [(-0.5'f32,0.5'f32,0.5'f32),(0.5'f32,0.5'f32,0.5'f32),(0.5'f32,0.5'f32,-0.5'f32),(-0.5'f32,0.5'f32,-0.5'f32)]),
    (nx: 0.0'f32, ny: -1.0'f32, nz: 0.0'f32, p: [(-0.5'f32,-0.5'f32,-0.5'f32),(0.5'f32,-0.5'f32,-0.5'f32),(0.5'f32,-0.5'f32,0.5'f32),(-0.5'f32,-0.5'f32,0.5'f32)]),
    (nx: 1.0'f32, ny: 0.0'f32, nz: 0.0'f32, p: [(0.5'f32,-0.5'f32,0.5'f32),(0.5'f32,-0.5'f32,-0.5'f32),(0.5'f32,0.5'f32,-0.5'f32),(0.5'f32,0.5'f32,0.5'f32)]),
    (nx: -1.0'f32, ny: 0.0'f32, nz: 0.0'f32, p: [(-0.5'f32,-0.5'f32,-0.5'f32),(-0.5'f32,-0.5'f32,0.5'f32),(-0.5'f32,0.5'f32,0.5'f32),(-0.5'f32,0.5'f32,-0.5'f32)])
  ]
  for f in Faces:
    let base = uint32(result.verts.len)
    const Uvs = [(0.0'f32,0.0'f32),(1.0'f32,0.0'f32),(1.0'f32,1.0'f32),(0.0'f32,1.0'f32)]
    for k in 0 .. 3:
      result.verts.add(Vertex3D(px: f.p[k][0], py: f.p[k][1], pz: f.p[k][2],
                                nx: f.nx, ny: f.ny, nz: f.nz, u: Uvs[k][0], v: Uvs[k][1]))
    result.indices.add([base, base + 1'u32, base + 2'u32, base, base + 2'u32, base + 3'u32])

proc buildSphereMesh*(segments = 20'i32; rings = 14'i32): BuiltMeshData =
  ## Builds a unit UV sphere (radius 0.5) with smooth outward normals.
  let seg = max(6'i32, segments); let rng = max(4'i32, rings)
  for y in 0 .. rng:
    let v = float32(y) / float32(rng)
    let phi = v * PI.float32
    for x in 0 .. seg:
      let u = float32(x) / float32(seg)
      let theta = u * 2.0'f32 * PI.float32
      let nx = -cos(theta) * sin(phi); let ny = cos(phi); let nz = sin(theta) * sin(phi)
      result.verts.add(Vertex3D(px: nx * 0.5'f32, py: ny * 0.5'f32, pz: nz * 0.5'f32,
                                nx: nx, ny: ny, nz: nz, u: u, v: v))
  let stride = uint32(seg + 1'i32)
  for y in 0 ..< rng:
    for x in 0 ..< seg:
      let a = uint32(y) * stride + uint32(x); let b = a + stride
      result.indices.add([a, b, a + 1'u32, a + 1'u32, b, b + 1'u32])

proc buildPlaneMesh*(subdiv = 4'i32): BuiltMeshData =
  let n = max(1'i32, subdiv)
  for z in 0 .. n:
    let fz = float32(z) / float32(n)
    for x in 0 .. n:
      let fx = float32(x) / float32(n)
      result.verts.add(Vertex3D(px: fx - 0.5'f32, py: 0.0'f32, pz: fz - 0.5'f32,
                                nx: 0.0'f32, ny: 1.0'f32, nz: 0.0'f32, u: fx, v: fz))
  let stride = uint32(n + 1'i32)
  for z in 0 ..< n:
    for x in 0 ..< n:
      let a = uint32(z) * stride + uint32(x); let b = a + stride
      result.indices.add([a, b, a + 1'u32, a + 1'u32, b, b + 1'u32])

proc resolveGeometryData*(mesh: Mesh3DNode): BuiltMeshData =
  case mesh.geometry
  of g3Box: buildBoxMesh()
  of g3Sphere: buildSphereMesh()
  of g3Plane: buildPlaneMesh()
  of g3Cylinder: buildCylinderMesh()
  of g3Cone: buildConeMesh()
  of g3Torus: buildTorusMesh()
  of g3Icosphere: buildIcosphereMesh()
  of g3Helix: buildHelixMesh()
  of g3CustomMesh: BuiltMeshData(verts: mesh.customVerts, indices: mesh.customIndices)

