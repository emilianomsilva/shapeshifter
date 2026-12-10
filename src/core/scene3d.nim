## Pure Three.js-Style 3D Procedural Meshes, Orbit Camera, Lighting & Depth Software Rasterizer.
## Layer 2 (core): imports contracts/*, math3d, and std/math ONLY; zero OS/GPU imports.

import std/math
import contracts/[geometry, nodes, scene_types]
import ./[math3d, mesh3d_forms]

export mesh3d_forms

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

proc shadeVertexColor(mat: Material3D; worldPos, worldNorm: Vec3; light: Light3D;
                      ambientColor: Color; camPos: Vec3): Color =
  let lDir = normalize3(vec3(-light.dx, -light.dy, -light.dz))
  let nrm = normalize3(worldNorm)
  let diff = max(0.0'f32, dot3(nrm, lDir)) * mat.diffuseStrength * light.intensity
  let vDir = normalize3(sub3(camPos, worldPos))
  let halfV = normalize3(add3(lDir, vDir))
  let spec = pow(max(0.0'f32, dot3(nrm, halfV)), max(1.0'f32, mat.shininess)) * mat.specularStrength
  let amb = mat.ambientStrength
  let lr = float32(light.color.r) / 255.0'f32; let lg = float32(light.color.g) / 255.0'f32; let lb = float32(light.color.b) / 255.0'f32
  let ar = 0.65'f32 + 0.35'f32 * (float32(ambientColor.r) / 255.0'f32)
  let ag = 0.65'f32 + 0.35'f32 * (float32(ambientColor.g) / 255.0'f32)
  let ab = 0.65'f32 + 0.35'f32 * (float32(ambientColor.b) / 255.0'f32)
  let rr = clamp(float32(mat.baseColor.r) * (amb * ar + diff * lr) + float32(mat.specularColor.r) * spec * lr, 0.0'f32, 255.0'f32)
  let gg = clamp(float32(mat.baseColor.g) * (amb * ag + diff * lg) + float32(mat.specularColor.g) * spec * lg, 0.0'f32, 255.0'f32)
  let bb = clamp(float32(mat.baseColor.b) * (amb * ab + diff * lb) + float32(mat.specularColor.b) * spec * lb, 0.0'f32, 255.0'f32)
  Color(r: uint8(rr), g: uint8(gg), b: uint8(bb), a: mat.baseColor.a)

proc drawLineSoft3D(x0, y0, z0, x1, y1, z1: float32; col: Color;
                    rgba: var seq[uint8]; zBuf: var seq[float32]; fbW, fbH: int32; rect: Rect) =
  let rx0 = max(0'i32, int32(floor(rect.x))); let rx1 = min(fbW - 1'i32, int32(ceil(rect.x + rect.w)) - 1'i32)
  let ry0 = max(0'i32, int32(floor(rect.y))); let ry1 = min(fbH - 1'i32, int32(ceil(rect.y + rect.h)) - 1'i32)
  let steps = max(1, int(ceil(max(abs(x1 - x0), abs(y1 - y0)))))
  for s in 0 .. steps:
    let t = float32(s) / float32(steps)
    let px = int32(round(x0 + (x1 - x0) * t)); let py = int32(round(y0 + (y1 - y0) * t))
    if px < rx0 or px > rx1 or py < ry0 or py > ry1: continue
    let z = z0 + (z1 - z0) * t - 0.002'f32
    let pIdx = int(py * fbW + px)
    if z >= -1.0'f32 and z <= 1.0'f32 and z < zBuf[pIdx]:
      zBuf[pIdx] = z
      let off = pIdx * 4
      rgba[off + 0] = col.r; rgba[off + 1] = col.g; rgba[off + 2] = col.b; rgba[off + 3] = col.a

proc rasterMeshSoft(mesh: Mesh3DNode; parentMat: Mat4; vp: Mat4; light: Light3D; ambientColor: Color; camPos: Vec3;
                    rgba: var seq[uint8]; zBuf: var seq[float32]; fbW, fbH: int32; rect: Rect) =
  if not mesh.visible: return
  let model = meshModelMatrix(mesh, parentMat)
  let mvp = mat4Mul(vp, model)
  let data = resolveGeometryData(mesh)
  let vLen = data.verts.len
  var i = 0
  while i + 2 < data.indices.len:
    let ia = int(data.indices[i]); let ib = int(data.indices[i + 1]); let ic = int(data.indices[i + 2])
    if ia < 0 or ia >= vLen or ib < 0 or ib >= vLen or ic < 0 or ic >= vLen:
      i += 3; continue
    let va = data.verts[ia]; let vb = data.verts[ib]; let vc = data.verts[ic]
    let ca = transformVec4(mvp, Vec4(x: va.px, y: va.py, z: va.pz, w: 1.0'f32))
    let cb = transformVec4(mvp, Vec4(x: vb.px, y: vb.py, z: vb.pz, w: 1.0'f32))
    let cc = transformVec4(mvp, Vec4(x: vc.px, y: vc.py, z: vc.pz, w: 1.0'f32))
    if ca.w > 0.05'f32 and cb.w > 0.05'f32 and cc.w > 0.05'f32:
      let ax = rect.x + (ca.x / ca.w * 0.5'f32 + 0.5'f32) * rect.w; let ay = rect.y + (0.5'f32 - ca.y / ca.w * 0.5'f32) * rect.h; let az = ca.z / ca.w
      let bx = rect.x + (cb.x / cb.w * 0.5'f32 + 0.5'f32) * rect.w; let by = rect.y + (0.5'f32 - cb.y / cb.w * 0.5'f32) * rect.h; let bz = cb.z / cb.w
      let cx = rect.x + (cc.x / cc.w * 0.5'f32 + 0.5'f32) * rect.w; let cy = rect.y + (0.5'f32 - cc.y / cc.w * 0.5'f32) * rect.h; let cz = cc.z / cc.w
      let wPosA = transformVec4(model, Vec4(x: va.px, y: va.py, z: va.pz, w: 1.0'f32))
      if mesh.material.wireframe:
        let col = shadeVertexColor(mesh.material, vec3(wPosA.x, wPosA.y, wPosA.z),
                                   transformNormal(model, vec3(va.nx, va.ny, va.nz)), light, ambientColor, camPos)
        drawLineSoft3D(ax, ay, az, bx, by, bz, col, rgba, zBuf, fbW, fbH, rect)
        drawLineSoft3D(bx, by, bz, cx, cy, cz, col, rgba, zBuf, fbW, fbH, rect)
        drawLineSoft3D(cx, cy, cz, ax, ay, az, col, rgba, zBuf, fbW, fbH, rect)
      else:
        let area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if area < -0.5'f32: # CCW screen (Y-down -> negative area = front facing)
          let wNorm = transformNormal(model, vec3(va.nx + vb.nx + vc.nx, va.ny + vb.ny + vc.ny, va.nz + vb.nz + vc.nz))
          let col = shadeVertexColor(mesh.material, vec3(wPosA.x, wPosA.y, wPosA.z), wNorm, light, ambientColor, camPos)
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
    rasterMeshSoft(ch, model, vp, light, ambientColor, camPos, rgba, zBuf, fbW, fbH, rect)

proc collectDraws3D(mesh: Mesh3DNode; parentMat, vp: Mat4; outDraws: var seq[MeshDrawCmd3D]) =
  if not mesh.visible: return
  let model = meshModelMatrix(mesh, parentMat)
  let data = resolveGeometryData(mesh)
  if data.verts.len > 0 and data.indices.len > 0:
    var safeIndices = newSeqOfCap[uint32](data.indices.len)
    let vMax = uint32(data.verts.len)
    var i = 0
    while i + 2 < data.indices.len:
      if data.indices[i] < vMax and data.indices[i + 1] < vMax and data.indices[i + 2] < vMax:
        safeIndices.add([data.indices[i], data.indices[i + 1], data.indices[i + 2]])
      i += 3
    if safeIndices.len > 0:
      outDraws.add(MeshDrawCmd3D(model: model, mvp: mat4Mul(vp, model),
                                 verts: data.verts, indices: safeIndices, material: mesh.material))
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
    rasterMeshSoft(m, idMat, vp, scene.dirLight, scene.ambientColor, camPos, rgba, zBuf, fbW, fbH, viewport)

proc findNodeById3D(nodes: openArray[InteractiveNode]; id: string): int =
  for i in 0 .. nodes.high:
    if nodes[i].id == id: return i
  -1

proc clipViewport3D(nodes: openArray[InteractiveNode]; idx: int; vpOut: var Rect): bool =
  var pid = nodes[idx].parentId
  var hops = 0
  while pid.len > 0 and hops <= nodes.len:
    let pIdx = findNodeById3D(nodes, pid)
    if pIdx < 0 or not nodes[pIdx].visible: return false
    pid = nodes[pIdx].parentId
    inc hops
  var r = Rect(x: nodes[idx].rect.x + 1.0'f32, y: nodes[idx].rect.y + 1.0'f32,
               w: max(0.0'f32, nodes[idx].rect.w - 2.0'f32), h: max(0.0'f32, nodes[idx].rect.h - 2.0'f32))
  var cid = nodes[idx].parentClipId
  hops = 0
  while cid.len > 0 and hops <= nodes.len:
    let cIdx = findNodeById3D(nodes, cid)
    if cIdx < 0 or not nodes[cIdx].visible: return false
    let cr = nodes[cIdx].rect
    let x0 = max(r.x, cr.x); let y0 = max(r.y, cr.y)
    let x1 = min(r.x + r.w, cr.x + cr.w); let y1 = min(r.y + r.h, cr.y + cr.h)
    r = Rect(x: x0, y: y0, w: max(0.0'f32, x1 - x0), h: max(0.0'f32, y1 - y0))
    cid = nodes[cIdx].parentClipId
    inc hops
  vpOut = r
  r.w > 2.0'f32 and r.h > 2.0'f32

proc collectScene3DViewports*(nodes: openArray[InteractiveNode]): seq[tuple[id: string; rect: Rect; frame: Scene3DFrame]] =
  ## Collects compiled Scene3D frames for visible & unclipped nodes declaring scene3d.
  for i in 0 .. nodes.high:
    if nodes[i].visible and nodes[i].hasScene3d:
      var vpIn: Rect
      if clipViewport3D(nodes, i, vpIn):
        result.add((nodes[i].id, vpIn, compileScene3DFrame(nodes[i].scene3d, max(0.1'f32, vpIn.w / vpIn.h))))

proc renderScene3DViewportsSoft*(nodes: openArray[InteractiveNode]; rgba: var seq[uint8]; fbW, fbH: int32) =
  for i in 0 .. nodes.high:
    if nodes[i].visible and nodes[i].hasScene3d:
      var vpIn: Rect
      if clipViewport3D(nodes, i, vpIn):
        renderScene3DSoftware(nodes[i].scene3d, rgba, fbW, fbH, vpIn)
