## Pure Three.js-Style 3D Procedural Meshes, Orbit Camera, Lighting & Depth Software Rasterizer.
## Layer 2 (core): imports contracts/*, math3d, and std/math ONLY; zero OS/GPU imports.

import std/math
import contracts/[geometry, scene_types]
import ./math3d

type
  BuiltMeshData* = object
    verts*: seq[Vertex3D]
    indices*: seq[uint32]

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
  of g3CustomMesh: BuiltMeshData(verts: mesh.customVerts, indices: mesh.customIndices)

proc setOrbitCamera*(cam: var Camera3D; yawRad, pitchRad, distance: float32;
                     cx = 0.0'f32; cy = 0.0'f32; cz = 0.0'f32) =
  let clPitch = clamp(pitchRad, -1.45'f32, 1.45'f32)
  let d = max(0.5'f32, distance)
  cam.targetX = cx; cam.targetY = cy; cam.targetZ = cz
  cam.px = cx + d * cos(clPitch) * sin(yawRad)
  cam.py = cy + d * sin(clPitch)
  cam.pz = cz + d * cos(clPitch) * cos(yawRad)
  cam.upX = 0.0'f32; cam.upY = 1.0'f32; cam.upZ = 0.0'f32

proc meshModelMatrix*(m: Mesh3DNode; parentMat: Mat4): Mat4 =
  let sx = if abs(m.sx) > 1e-4'f32: m.sx else: 1.0'f32
  let sy = if abs(m.sy) > 1e-4'f32: m.sy else: 1.0'f32
  let sz = if abs(m.sz) > 1e-4'f32: m.sz else: 1.0'f32
  mat4Mul(parentMat, mat4Trs(m.px, m.py, m.pz, m.rx, m.ry, m.rz, sx, sy, sz))

proc viewProjMatrix*(scene: Scene3D; aspect: float32): Mat4 =
  let c = scene.camera
  let proj = mat4Perspective(c.fovDeg, aspect, max(0.05'f32, c.nearClip), max(10.0'f32, c.farClip))
  let view = mat4LookAt(vec3(c.px, c.py, c.pz), vec3(c.targetX, c.targetY, c.targetZ), vec3(c.upX, c.upY, c.upZ))
  mat4Mul(proj, view)

proc shadeVertexColor(mat: Material3D; worldPos, worldNorm: Vec3; light: Light3D; camPos: Vec3): Color =
  let lDir = normalize3(vec3(-light.dx, -light.dy, -light.dz))
  let nrm = normalize3(worldNorm)
  let diff = max(0.0'f32, dot3(nrm, lDir)) * mat.diffuseStrength * light.intensity
  let vDir = normalize3(sub3(camPos, worldPos))
  let halfV = normalize3(add3(lDir, vDir))
  let spec = pow(max(0.0'f32, dot3(nrm, halfV)), max(1.0'f32, mat.shininess)) * mat.specularStrength
  let amb = mat.ambientStrength
  let rr = clamp(float32(mat.baseColor.r) * (amb + diff) + float32(mat.specularColor.r) * spec, 0.0'f32, 255.0'f32)
  let gg = clamp(float32(mat.baseColor.g) * (amb + diff) + float32(mat.specularColor.g) * spec, 0.0'f32, 255.0'f32)
  let bb = clamp(float32(mat.baseColor.b) * (amb + diff) + float32(mat.specularColor.b) * spec, 0.0'f32, 255.0'f32)
  Color(r: uint8(rr), g: uint8(gg), b: uint8(bb), a: mat.baseColor.a)

proc rasterMeshSoft(mesh: Mesh3DNode; parentMat: Mat4; vp: Mat4; light: Light3D; camPos: Vec3;
                    rgba: var seq[uint8]; zBuf: var seq[float32]; fbW, fbH: int32; rect: Rect) =
  if not mesh.visible: return
  let model = meshModelMatrix(mesh, parentMat)
  let mvp = mat4Mul(vp, model)
  let data = resolveGeometryData(mesh)
  var i = 0
  while i + 2 < data.indices.len:
    let va = data.verts[int(data.indices[i])]; let vb = data.verts[int(data.indices[i + 1])]; let vc = data.verts[int(data.indices[i + 2])]
    let ca = transformVec4(mvp, Vec4(x: va.px, y: va.py, z: va.pz, w: 1.0'f32))
    let cb = transformVec4(mvp, Vec4(x: vb.px, y: vb.py, z: vb.pz, w: 1.0'f32))
    let cc = transformVec4(mvp, Vec4(x: vc.px, y: vc.py, z: vc.pz, w: 1.0'f32))
    if ca.w > 0.05'f32 and cb.w > 0.05'f32 and cc.w > 0.05'f32:
      let ax = rect.x + (ca.x / ca.w * 0.5'f32 + 0.5'f32) * rect.w; let ay = rect.y + (0.5'f32 - ca.y / ca.w * 0.5'f32) * rect.h; let az = ca.z / ca.w
      let bx = rect.x + (cb.x / cb.w * 0.5'f32 + 0.5'f32) * rect.w; let by = rect.y + (0.5'f32 - cb.y / cb.w * 0.5'f32) * rect.h; let bz = cb.z / cb.w
      let cx = rect.x + (cc.x / cc.w * 0.5'f32 + 0.5'f32) * rect.w; let cy = rect.y + (0.5'f32 - cc.y / cc.w * 0.5'f32) * rect.h; let cz = cc.z / cc.w
      let area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
      if area < -0.5'f32: # CCW screen (Y-down -> negative area = front facing)
        let wPosA = transformVec4(model, Vec4(x: va.px, y: va.py, z: va.pz, w: 1.0'f32))
        let wNorm = transformNormal(model, vec3(va.nx + vb.nx + vc.nx, va.ny + vb.ny + vc.ny, va.nz + vb.nz + vc.nz))
        let col = shadeVertexColor(mesh.material, vec3(wPosA.x, wPosA.y, wPosA.z), wNorm, light, camPos)
        let x0 = max(max(0'i32, int32(floor(rect.x))), int32(floor(min(ax, min(bx, cx)))))
        let x1 = min(min(fbW - 1'i32, int32(ceil(rect.x + rect.w)) - 1'i32), int32(ceil(max(ax, max(bx, cx)))))
        let y0 = max(max(0'i32, int32(floor(rect.y))), int32(floor(min(ay, min(by, cy)))))
        let y1 = min(min(fbH - 1'i32, int32(ceil(rect.y + rect.h)) - 1'i32), int32(ceil(max(ay, max(by, cy)))))
        for py in y0 .. y1:
          let fy = float32(py) + 0.5'f32
          for px in x0 .. x1:
            let fx = float32(px) + 0.5'f32
            let w0 = ((bx - ax) * (fy - ay) - (by - ay) * (fx - ax)) / area
            let w1 = ((cx - bx) * (fy - by) - (cy - by) * (fx - bx)) / area
            let w2 = ((ax - cx) * (fy - cy) - (ay - cy) * (fx - cx)) / area
            if w0 >= 0.0'f32 and w1 >= 0.0'f32 and w2 >= 0.0'f32:
              let z = az * w1 + bz * w2 + cz * w0
              let pIdx = int(py * fbW + px)
              if z >= -1.0'f32 and z <= 1.0'f32 and z < zBuf[pIdx]:
                zBuf[pIdx] = z
                let off = pIdx * 4
                rgba[off + 0] = col.r; rgba[off + 1] = col.g; rgba[off + 2] = col.b; rgba[off + 3] = col.a
    i += 3
  for ch in mesh.children:
    rasterMeshSoft(ch, model, vp, light, camPos, rgba, zBuf, fbW, fbH, rect)

proc collectDraws3D(mesh: Mesh3DNode; parentMat, vp: Mat4; outDraws: var seq[MeshDrawCmd3D]) =
  if not mesh.visible: return
  let model = meshModelMatrix(mesh, parentMat)
  let data = resolveGeometryData(mesh)
  if data.verts.len > 0 and data.indices.len > 0:
    outDraws.add(MeshDrawCmd3D(model: model, mvp: mat4Mul(vp, model),
                               verts: data.verts, indices: data.indices, material: mesh.material))
  for ch in mesh.children:
    collectDraws3D(ch, model, vp, outDraws)

proc compileScene3DFrame*(scene: Scene3D; aspect: float32): Scene3DFrame =
  ## Compiles Three.js-style 3D scene hierarchy into GPU-ready MeshDrawCmd3D draws cleanly.
  result = Scene3DFrame(
    clearColor: scene.clearColor,
    camPos: vec3(scene.camera.px, scene.camera.py, scene.camera.pz),
    light: scene.dirLight,
    ambientColor: scene.ambientColor,
    draws: @[]
  )
  let vp = viewProjMatrix(scene, max(0.05'f32, aspect))
  let idMat = mat4Identity()
  for m in scene.meshes:
    collectDraws3D(m, idMat, vp, result.draws)

proc renderScene3DSoftware*(scene: Scene3D; rgba: var seq[uint8]; fbW, fbH: int32; viewport: Rect) =
  ## Pure deterministic CPU depth-buffered Three.js-style 3D rasterizer cleanly runnable headlessly.
  if fbW <= 0'i32 or fbH <= 0'i32 or viewport.w <= 1.0'f32 or viewport.h <= 1.0'f32: return
  var zBuf = newSeq[float32](int(fbW * fbH))
  for idx in 0 ..< zBuf.len: zBuf[idx] = 1.0'f32
  let vx0 = max(0'i32, int32(floor(viewport.x))); let vx1 = min(fbW - 1'i32, int32(ceil(viewport.x + viewport.w)) - 1'i32)
  let vy0 = max(0'i32, int32(floor(viewport.y))); let vy1 = min(fbH - 1'i32, int32(ceil(viewport.y + viewport.h)) - 1'i32)
  for y in vy0 .. vy1:
    for x in vx0 .. vx1:
      let off = (int(y) * int(fbW) + int(x)) * 4
      rgba[off + 0] = scene.clearColor.r; rgba[off + 1] = scene.clearColor.g
      rgba[off + 2] = scene.clearColor.b; rgba[off + 3] = scene.clearColor.a
  let vp = viewProjMatrix(scene, viewport.w / viewport.h)
  let camPos = vec3(scene.camera.px, scene.camera.py, scene.camera.pz)
  let idMat = mat4Identity()
  for m in scene.meshes:
    rasterMeshSoft(m, idMat, vp, scene.dirLight, camPos, rgba, zBuf, fbW, fbH, viewport)
