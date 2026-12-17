## Vulkan Stage 4: 3D Scene Renderer (world-space CPU shading, PBR/rim/hemisphere,
## wireframe, anisotropic-normal transform, clip scissor, painter depth sort).
## Layer 3 (backends): imports contracts/*, sibling backend modules, std/* ONLY.
## Honest scope vs GL: no depth buffer, no shadow map, no MSAA (painter sort only).

import std/[algorithm, math]
import contracts/[geometry, scene_types]
import ./[vulkan_abi, vulkan_renderer, vulkan_shapes, visual_math]

type
  Tri3D = object
    x0, y0, x1, y1, x2, y2, depth: float32
    depthZ0, depthZ1, depthZ2: float32
    c0, c1, c2: array[4, float32]
    wire: bool

  Vulkan3DRenderer* = ref object
    ready*: bool
    tris: seq[Tri3D]
    wireQuads: seq[float32]

func vSub(a, b: Vec3): Vec3 {.inline.} =
  Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)

func vAdd(a, b: Vec3): Vec3 {.inline.} =
  Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)

func vDot(a, b: Vec3): float32 {.inline.} =
  a.x * b.x + a.y * b.y + a.z * b.z

func vNorm(a: Vec3): Vec3 {.inline.} =
  let lenSq = vDot(a, a)
  if lenSq <= 1.0e-12'f32: return Vec3(x: 0.0'f32, y: 1.0'f32, z: 0.0'f32)
  let inv = 1.0'f32 / sqrt(lenSq)
  Vec3(x: a.x * inv, y: a.y * inv, z: a.z * inv)

func xform4(m: Mat4; x, y, z, w: float32): Vec4 {.inline.} =
  Vec4(
    x: m.m[0] * x + m.m[4] * y + m.m[8] * z + m.m[12] * w,
    y: m.m[1] * x + m.m[5] * y + m.m[9] * z + m.m[13] * w,
    z: m.m[2] * x + m.m[6] * y + m.m[10] * z + m.m[14] * w,
    w: m.m[3] * x + m.m[7] * y + m.m[11] * z + m.m[15] * w)

func xformNormal*(m: Mat4; v: Vec3): Vec3 =
  ## Cofactor inverse-transpose of the upper-left 3x3 (world-space normals).
  let a00 = m.m[0]; let a01 = m.m[4]; let a02 = m.m[8]
  let a10 = m.m[1]; let a11 = m.m[5]; let a12 = m.m[9]
  let a20 = m.m[2]; let a21 = m.m[6]; let a22 = m.m[10]
  let c00 = a11 * a22 - a12 * a21
  let c01 = a12 * a20 - a10 * a22
  let c02 = a10 * a21 - a11 * a20
  let c10 = a02 * a21 - a01 * a22
  let c11 = a00 * a22 - a02 * a20
  let c12 = a01 * a20 - a00 * a21
  let c20 = a01 * a12 - a02 * a11
  let c21 = a02 * a10 - a00 * a12
  let c22 = a00 * a11 - a01 * a10
  let det = a00 * c00 + a01 * c01 + a02 * c02
  if abs(det) < 1.0e-8'f32:
    let t = xform4(m, v.x, v.y, v.z, 0.0'f32)
    return vNorm(Vec3(x: t.x, y: t.y, z: t.z))
  let s = if det < 0.0'f32: -1.0'f32 else: 1.0'f32
  vNorm(Vec3(
    x: (c00 * v.x + c01 * v.y + c02 * v.z) * s,
    y: (c10 * v.x + c11 * v.y + c12 * v.z) * s,
    z: (c20 * v.x + c21 * v.y + c22 * v.z) * s))

func shade3D*(mat: Material3D; worldPos, worldNorm: Vec3; lDir: Vec3;
              lightLin, ambLin: array[4, float32]; camPos: Vec3;
              srgbOut: bool; lightIntensity: float32): array[4, float32] =
  let n = vNorm(worldNorm)
  let v = vNorm(vSub(camPos, worldPos))
  let h = vNorm(vAdd(lDir, v))
  let baseCol = vkColorF4(mat.baseColor, srgbOut)
  let specCol = vkColorF4(mat.specularColor, srgbOut)
  let metal = clamp(mat.metallic, 0.0'f32, 1.0'f32)
  let rough = clamp(mat.roughness, 0.0'f32, 1.0'f32)
  let diff = max(0.0'f32, vDot(n, lDir)) * mat.diffuseStrength * lightIntensity *
             (1.0'f32 - metal * 0.75'f32)
  let hemi = max(0.0'f32, n.y * 0.5'f32 + 0.5'f32) * 0.14'f32
  let rim = pow(1.0'f32 - max(0.0'f32, vDot(n, v)), 3.0'f32) * 0.22'f32 *
            clamp(1.0'f32 - max(ambLin[0], 0.25'f32), 0.15'f32, 1.0'f32)
  let shine = max(mat.shininess * (1.0'f32 - rough * 0.85'f32) + rough * 2.0'f32, 1.0'f32)
  let spec = pow(max(0.0'f32, vDot(n, h)), shine) * mat.specularStrength *
             (1.0'f32 - rough * 0.6'f32)
  let ambTint = [
    1.0'f32 + (ambLin[0] - 1.0'f32) * 0.35'f32,
    1.0'f32 + (ambLin[1] - 1.0'f32) * 0.35'f32,
    1.0'f32 + (ambLin[2] - 1.0'f32) * 0.35'f32]
  let specRgb = [
    specCol[0] * (1.0'f32 - metal) + baseCol[0] * metal,
    specCol[1] * (1.0'f32 - metal) + baseCol[1] * metal,
    specCol[2] * (1.0'f32 - metal) + baseCol[2] * metal]
  for ch in 0 .. 2:
    let lit = baseCol[ch] * (mat.ambientStrength * ambTint[ch] + diff * lightLin[ch] + hemi) +
              specRgb[ch] * lightLin[ch] * (spec + rim * 0.35'f32)
    result[ch] = clamp(lit, 0.0'f32, 1.0'f32)
  result[3] = baseCol[3]

proc initVulkan3DRenderer*(): Vulkan3DRenderer =
  Vulkan3DRenderer(ready: true)

proc renderScene3D*(vr3: Vulkan3DRenderer; vr: VulkanRenderer; frame: Scene3DFrame;
                    clipRect: Rect) =
  ## Projects and shades Scene3DFrame draws into VulkanRenderer's batch stream.
  if vr3 == nil or not vr3.ready or vr == nil or clipRect.w <= 1.0'f32 or clipRect.h <= 1.0'f32:
    return
  let light = frame.light
  let lDir = vNorm(Vec3(x: -light.dx, y: -light.dy, z: -light.dz))
  let lightCol = if light.color.a > 0'u8: light.color
                 else: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  let ambCol = if frame.ambientColor.a > 0'u8: frame.ambientColor else: frame.clearColor
  let lightLin = vkColorF4(lightCol, vr.srgbOut)
  let ambLin = vkColorF4(ambCol, vr.srgbOut)
  let lightIntensity = max(0.0'f32, light.intensity)
  vr3.tris.setLen(0)
  for d in frame.draws:
    if d.indices.len < 3 or d.verts.len == 0: continue
    let vCount = uint32(d.verts.len)
    let model = d.model
    let mvp = d.mvp
    var i = 0
    while i + 2 < d.indices.len:
      let ia = d.indices[i]; let ib = d.indices[i + 1]; let ic = d.indices[i + 2]
      i += 3
      if ia >= vCount or ib >= vCount or ic >= vCount: continue
      let va = d.verts[int(ia)]; let vb = d.verts[int(ib)]; let vc = d.verts[int(ic)]
      let ca = xform4(mvp, va.px, va.py, va.pz, 1.0'f32)
      let cb = xform4(mvp, vb.px, vb.py, vb.pz, 1.0'f32)
      let cc = xform4(mvp, vc.px, vc.py, vc.pz, 1.0'f32)
      if ca.w <= 0.001'f32 or cb.w <= 0.001'f32 or cc.w <= 0.001'f32: continue
      let x0 = clipRect.x + (ca.x / ca.w * 0.5'f32 + 0.5'f32) * clipRect.w
      let y0 = clipRect.y + (1.0'f32 - (ca.y / ca.w * 0.5'f32 + 0.5'f32)) * clipRect.h
      let x1 = clipRect.x + (cb.x / cb.w * 0.5'f32 + 0.5'f32) * clipRect.w
      let y1 = clipRect.y + (1.0'f32 - (cb.y / cb.w * 0.5'f32 + 0.5'f32)) * clipRect.h
      let x2 = clipRect.x + (cc.x / cc.w * 0.5'f32 + 0.5'f32) * clipRect.w
      let y2 = clipRect.y + (1.0'f32 - (cc.y / cc.w * 0.5'f32 + 0.5'f32)) * clipRect.h
      let z0 = ca.z / ca.w; let z1 = cb.z / cb.w; let z2 = cc.z / cc.w
      let depth = (z0 + z1 + z2) / 3.0'f32
      if d.material.wireframe:
        let wa = xform4(model, va.px, va.py, va.pz, 1.0'f32)
        let wb = xform4(model, vb.px, vb.py, vb.pz, 1.0'f32)
        let wc = xform4(model, vc.px, vc.py, vc.pz, 1.0'f32)
        let center = Vec3(x: (wa.x + wb.x + wc.x) / 3.0'f32,
                          y: (wa.y + wb.y + wc.y) / 3.0'f32,
                          z: (wa.z + wb.z + wc.z) / 3.0'f32)
        let avgNorm = xformNormal(model,
          Vec3(x: va.nx + vb.nx + vc.nx, y: va.ny + vb.ny + vc.ny, z: va.nz + vb.nz + vc.nz))
        let col = shade3D(d.material, center, avgNorm, lDir, lightLin, ambLin,
                          frame.camPos, vr.srgbOut, lightIntensity)
        vr3.tris.add(Tri3D(x0: x0, y0: y0, x1: x1, y1: y1, x2: x2, y2: y2, depth: depth,
                           depthZ0: z0, depthZ1: z1, depthZ2: z2,
                           c0: col, c1: col, c2: col, wire: true))
      else:
        let wa = xform4(model, va.px, va.py, va.pz, 1.0'f32)
        let wb = xform4(model, vb.px, vb.py, vb.pz, 1.0'f32)
        let wc = xform4(model, vc.px, vc.py, vc.pz, 1.0'f32)
        let wpa = Vec3(x: wa.x, y: wa.y, z: wa.z)
        let wpb = Vec3(x: wb.x, y: wb.y, z: wb.z)
        let wpc = Vec3(x: wc.x, y: wc.y, z: wc.z)
        let wnA = xformNormal(model, Vec3(x: va.nx, y: va.ny, z: va.nz))
        let wnB = xformNormal(model, Vec3(x: vb.nx, y: vb.ny, z: vb.nz))
        let wnC = xformNormal(model, Vec3(x: vc.nx, y: vc.ny, z: vc.nz))
        let c0 = shade3D(d.material, wpa, wnA, lDir, lightLin, ambLin, frame.camPos, vr.srgbOut, lightIntensity)
        let c1 = shade3D(d.material, wpb, wnB, lDir, lightLin, ambLin, frame.camPos, vr.srgbOut, lightIntensity)
        let c2 = shade3D(d.material, wpc, wnC, lDir, lightLin, ambLin, frame.camPos, vr.srgbOut, lightIntensity)
        vr3.tris.add(Tri3D(x0: x0, y0: y0, x1: x1, y1: y1, x2: x2, y2: y2, depth: depth,
                           depthZ0: z0, depthZ1: z1, depthZ2: z2,
                           c0: c0, c1: c1, c2: c2, wire: false))
  vr3.tris.sort(proc (a, b: Tri3D): int = cmp(b.depth, a.depth))
  let savedScissor = vr.curScissor
  let savedBlend = vr.curBlend
  let sx0 = max(savedScissor.offset.x, int32(floor(clipRect.x * vr.dpiX)))
  let sy0 = max(savedScissor.offset.y, int32(floor(clipRect.y * vr.dpiY)))
  let sx1 = min(savedScissor.offset.x + int32(savedScissor.extent.width),
                int32(ceil((clipRect.x + clipRect.w) * vr.dpiX)))
  let sy1 = min(savedScissor.offset.y + int32(savedScissor.extent.height),
                int32(ceil((clipRect.y + clipRect.h) * vr.dpiY)))
  vr.curScissor = VkRect2D(offset: VkOffset2D(x: sx0, y: sy0),
    extent: VkExtent2D(width: uint32(max(0'i32, sx1 - sx0)), height: uint32(max(0'i32, sy1 - sy0))))
  vr.curBlend = 0
  for t in vr3.tris:
    if t.wire:
      let pts = [t.x0, t.y0, t.x1, t.y1, t.x2, t.y2, t.x0, t.y0]
      buildStrokeQuadsInto(vr3.wireQuads, pts, true, 1.2'f32)
      let col = t.c0
      var i = 0
      while i + 5 < vr3.wireQuads.len:
        vr.addTri(vr3.wireQuads[i], vr3.wireQuads[i + 1], 0.0'f32, 0.0'f32,
                  vr3.wireQuads[i + 2], vr3.wireQuads[i + 3], 0.0'f32, 0.0'f32,
                  vr3.wireQuads[i + 4], vr3.wireQuads[i + 5], 0.0'f32, 0.0'f32, col, false, 0'u64,
                  z = t.depth)
        i += 6
    else:
      let tri: VkTri = [
        VkVertex(x: t.x0, y: t.y0, col: t.c0, z: t.depthZ0),
        VkVertex(x: t.x1, y: t.y1, col: t.c1, z: t.depthZ1),
        VkVertex(x: t.x2, y: t.y2, col: t.c2, z: t.depthZ2)]
      vr.addVkTri(tri, false, 0'u64)
  vr.curScissor = savedScissor
  vr.curBlend = savedBlend
