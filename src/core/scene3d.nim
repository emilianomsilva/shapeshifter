## Pure Three.js-Style 3D Procedural Meshes, Orbit Camera, Lighting & Depth Software Rasterizer.
## Layer 2 (core): imports contracts/*, math3d, and std/math ONLY; zero OS/GPU imports.

import std/math
import contracts/[geometry, nodes, scene_types]
import ./[math3d, mesh3d_forms, mesh_builders]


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

proc lightViewProjMatrix*(scene: Scene3D): Mat4 =
  ## Phase 20.3 directional shadow camera: ortho looking along the light dir.
  let toLight = normalize3(vec3(-scene.dirLight.dx, -scene.dirLight.dy, -scene.dirLight.dz))
  let lightPos = scale3(toLight, 12.0'f32)
  let upRef = if abs(toLight.y) > 0.99'f32: vec3(1.0'f32, 0.0'f32, 0.0'f32) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let lightView = mat4LookAt(lightPos, vec3(0.0'f32, 0.0'f32, 0.0'f32), upRef)
  let lightProj = mat4Ortho(-6.0'f32, 6.0'f32, -6.0'f32, 6.0'f32, 1.0'f32, 30.0'f32)
  result = mat4Mul(lightProj, lightView)

proc anyShadowMesh(ms: openArray[Mesh3DNode]): bool =
  for m in ms:
    if m.castShadow or m.receiveShadow or anyShadowMesh(m.children): return true
  result = false

const ShadowMapSizeSoft = 128

proc buildShadowDepthMap(scene: Scene3D): seq[float32] =
  ## Rasterizes castShadow meshes (solid only) into a light-space depth map.
  type DepthRef = ref object
    map: seq[float32]
  let depthHolder = DepthRef(map: newSeq[float32](ShadowMapSizeSoft * ShadowMapSizeSoft))
  for i in 0 ..< depthHolder.map.len: depthHolder.map[i] = 1.0'f32
  let lvp = lightViewProjMatrix(scene)
  proc castMesh(mesh: Mesh3DNode; parentMat: Mat4) =
    if not mesh.visible: return
    let model = meshModelMatrix(mesh, parentMat)
    if mesh.castShadow and not mesh.material.wireframe:
      let mvp = mat4Mul(lvp, model)
      let data = resolveGeometryData(mesh)
      var i = 0
      while i + 2 < data.indices.len:
        let ia = int(data.indices[i]); let ib = int(data.indices[i + 1]); let ic = int(data.indices[i + 2])
        if ia >= 0 and ia < data.verts.len and ib >= 0 and ib < data.verts.len and ic >= 0 and ic < data.verts.len:
          let cs = [transformVec4(mvp, Vec4(x: data.verts[ia].px, y: data.verts[ia].py, z: data.verts[ia].pz, w: 1.0'f32)),
                    transformVec4(mvp, Vec4(x: data.verts[ib].px, y: data.verts[ib].py, z: data.verts[ib].pz, w: 1.0'f32)),
                    transformVec4(mvp, Vec4(x: data.verts[ic].px, y: data.verts[ic].py, z: data.verts[ic].pz, w: 1.0'f32))]
          var xs: array[3, float32]; var ys: array[3, float32]; var zs: array[3, float32]
          for k in 0 .. 2:
            xs[k] = (cs[k].x * 0.5'f32 + 0.5'f32) * float32(ShadowMapSizeSoft - 1)
            ys[k] = (0.5'f32 - cs[k].y * 0.5'f32) * float32(ShadowMapSizeSoft - 1)
            zs[k] = cs[k].z * 0.5'f32 + 0.5'f32
          let area = (xs[1] - xs[0]) * (ys[2] - ys[0]) - (xs[2] - xs[0]) * (ys[1] - ys[0])
          if abs(area) > 0.001'f32:
            let x0 = max(0, int(floor(min(xs[0], min(xs[1], xs[2])))))
            let x1 = min(ShadowMapSizeSoft - 1, int(ceil(max(xs[0], max(xs[1], xs[2])))))
            let y0 = max(0, int(floor(min(ys[0], min(ys[1], ys[2])))))
            let y1 = min(ShadowMapSizeSoft - 1, int(ceil(max(ys[0], max(ys[1], ys[2])))))
            for py in y0 .. y1:
              for px in x0 .. x1:
                let fx = float32(px) + 0.5'f32; let fy = float32(py) + 0.5'f32
                let w0 = ((ys[1] - ys[2]) * (fx - xs[2]) + (xs[2] - xs[1]) * (fy - ys[2])) / area
                let w1 = ((ys[2] - ys[0]) * (fx - xs[2]) + (xs[0] - xs[2]) * (fy - ys[2])) / area
                let w2 = 1.0'f32 - w0 - w1
                if w0 >= 0.0'f32 and w1 >= 0.0'f32 and w2 >= 0.0'f32:
                  let d = w0 * zs[0] + w1 * zs[1] + w2 * zs[2]
                  let di = py * ShadowMapSizeSoft + px
                  if d < depthHolder.map[di]: depthHolder.map[di] = d
        i += 3
    for ch in mesh.children:
      castMesh(ch, model)
  let idMat = mat4Identity()
  for m in scene.meshes:
    castMesh(m, idMat)
  result = depthHolder.map

proc shadowFactorAt(depthMap: seq[float32]; lvp: Mat4; w0, w1, w2: float32;
                    la, lb, lc: Vec4): float32 =
  ## PCF 3x3 over the shadow depth map; weights match rasterMeshSoft barycentrics.
  if depthMap.len == 0: return 1.0'f32
  let lx = (w0 * lc.x + w1 * la.x + w2 * lb.x)
  let ly = (w0 * lc.y + w1 * la.y + w2 * lb.y)
  let lz = (w0 * lc.z + w1 * la.z + w2 * lb.z)
  let u = lx * 0.5'f32 + 0.5'f32
  let v = 0.5'f32 - ly * 0.5'f32
  let depth = lz * 0.5'f32 + 0.5'f32
  if u < 0.0'f32 or u > 1.0'f32 or v < 0.0'f32 or v > 1.0'f32 or depth < 0.0'f32 or depth > 1.0'f32:
    return 1.0'f32
  let cx = clamp(int(u * float32(ShadowMapSizeSoft - 1)), 0, ShadowMapSizeSoft - 1)
  let cy = clamp(int(v * float32(ShadowMapSizeSoft - 1)), 0, ShadowMapSizeSoft - 1)
  var sum = 0.0'f32
  for dy in -1 .. 1:
    for dx in -1 .. 1:
      let sx = clamp(cx + dx, 0, ShadowMapSizeSoft - 1)
      let sy = clamp(cy + dy, 0, ShadowMapSizeSoft - 1)
      if depth - 0.003'f32 <= depthMap[sy * ShadowMapSizeSoft + sx]: sum += 1.0'f32
  result = sum / 9.0'f32

proc shadeVertexColor(mat: Material3D; worldPos, worldNorm: Vec3; light: Light3D;
                      ambientColor: Color; camPos: Vec3; shadowFactor = 1.0'f32): Color =
  let lDir = normalize3(vec3(-light.dx, -light.dy, -light.dz))
  let nrm = normalize3(worldNorm)
  # Phase 20.4 PBR terms: metallic suppresses diffuse and tints specular by the
  # base color; roughness widens/weakens the Blinn lobe. metallic=roughness=0
  # reproduces the legacy Blinn-Phong look exactly.
  let metal = clamp(mat.metallic, 0.0'f32, 1.0'f32)
  let rough = clamp(mat.roughness, 0.0'f32, 1.0'f32)
  let diff = max(0.0'f32, dot3(nrm, lDir)) * mat.diffuseStrength * light.intensity *
             (1.0'f32 - metal * 0.75'f32) * shadowFactor
  let vDir = normalize3(sub3(camPos, worldPos))
  let halfV = normalize3(add3(lDir, vDir))
  let specExp = max(1.0'f32, mat.shininess * (1.0'f32 - rough * 0.85'f32) + rough * 2.0'f32)
  let spec = pow(max(0.0'f32, dot3(nrm, halfV)), specExp) * mat.specularStrength *
             (1.0'f32 - rough * 0.6'f32) * shadowFactor
  let amb = mat.ambientStrength
  let lr = float32(light.color.r) / 255.0'f32; let lg = float32(light.color.g) / 255.0'f32; let lb = float32(light.color.b) / 255.0'f32
  let ar = 0.65'f32 + 0.35'f32 * (float32(ambientColor.r) / 255.0'f32)
  let ag = 0.65'f32 + 0.35'f32 * (float32(ambientColor.g) / 255.0'f32)
  let ab = 0.65'f32 + 0.35'f32 * (float32(ambientColor.b) / 255.0'f32)
  let sr = float32(mat.specularColor.r) * (1.0'f32 - metal) + float32(mat.baseColor.r) * metal
  let sg = float32(mat.specularColor.g) * (1.0'f32 - metal) + float32(mat.baseColor.g) * metal
  let sb = float32(mat.specularColor.b) * (1.0'f32 - metal) + float32(mat.baseColor.b) * metal
  let rr = clamp(float32(mat.baseColor.r) * (amb * ar + diff * lr) + sr * spec * lr, 0.0'f32, 255.0'f32)
  let gg = clamp(float32(mat.baseColor.g) * (amb * ag + diff * lg) + sg * spec * lg, 0.0'f32, 255.0'f32)
  let bb = clamp(float32(mat.baseColor.b) * (amb * ab + diff * lb) + sb * spec * lb, 0.0'f32, 255.0'f32)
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
                    rgba: var seq[uint8]; zBuf: var seq[float32]; fbW, fbH: int32; rect: Rect;
                    shadowMap: seq[float32] = @[]; lvp: Mat4 = Mat4()) =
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
          var triShadow = 1.0'f32
          var laH, lbH, lcH: Vec4
          if mesh.receiveShadow and shadowMap.len > 0:
            laH = transformVec4(lvp, wPosA)
            lbH = transformVec4(lvp, transformVec4(model, Vec4(x: vb.px, y: vb.py, z: vb.pz, w: 1.0'f32)))
            lcH = transformVec4(lvp, transformVec4(model, Vec4(x: vc.px, y: vc.py, z: vc.pz, w: 1.0'f32)))
            triShadow = shadowFactorAt(shadowMap, lvp, 1.0'f32 / 3.0'f32, 1.0'f32 / 3.0'f32, 1.0'f32 / 3.0'f32,
                                       laH, lbH, lcH)
          let col = shadeVertexColor(mesh.material, vec3(wPosA.x, wPosA.y, wPosA.z), wNorm, light, ambientColor, camPos, triShadow)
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
                  var pcol = col
                  if mesh.receiveShadow and shadowMap.len > 0:
                    let ps = shadowFactorAt(shadowMap, lvp, w0, w1, w2, laH, lbH, lcH)
                    if abs(ps - triShadow) > 0.01'f32:
                      pcol = shadeVertexColor(mesh.material, vec3(wPosA.x, wPosA.y, wPosA.z), wNorm, light, ambientColor, camPos, ps)
                  let off = pIdx * 4
                  rgba[off + 0] = pcol.r; rgba[off + 1] = pcol.g; rgba[off + 2] = pcol.b; rgba[off + 3] = pcol.a
    i += 3
  for ch in mesh.children:
    rasterMeshSoft(ch, model, vp, light, ambientColor, camPos, rgba, zBuf, fbW, fbH, rect, shadowMap, lvp)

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
                                 verts: data.verts, indices: safeIndices, material: mesh.material,
                                 castShadow: mesh.castShadow, receiveShadow: mesh.receiveShadow))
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
  result.lightVP = lightViewProjMatrix(scene)
  proc anyShadow(ms: seq[Mesh3DNode]): bool =
    for m in ms:
      if m.castShadow or m.receiveShadow or anyShadow(m.children): return true
    result = false
  result.hasShadow = anyShadow(scene.meshes)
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
  let sMap = if anyShadowMesh(scene.meshes): buildShadowDepthMap(scene) else: @[]
  let lvp = if sMap.len > 0: lightViewProjMatrix(scene) else: Mat4()
  for m in scene.meshes:
    rasterMeshSoft(m, idMat, vp, scene.dirLight, scene.ambientColor, camPos, rgba, zBuf, fbW, fbH, viewport, sMap, lvp)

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
