## Vulkan Stage 4: 3D Scene Renderer (MeshDrawCmd3D projection, directional lighting & depth sort).
## Layer 3 (backends): imports contracts/[geometry, scene_types], ./vulkan_renderer, std/algorithm, std/math ONLY.

import std/[algorithm, math]
import contracts/[geometry, scene_types]
import ./[vulkan_renderer, vulkan_swapchain]

type
  Vulkan3DRenderer* = ref object
    ready*: bool

  Tri3D = object
    x0, y0, x1, y1, x2, y2, depth: float32
    col: array[4, float32]

proc initVulkan3DRenderer*(): Vulkan3DRenderer =
  Vulkan3DRenderer(ready: true)

proc renderScene3D*(vr3: Vulkan3DRenderer; vr: VulkanRenderer; frame: Scene3DFrame;
                    clipRect: Rect) =
  ## Projects and lights Scene3DFrame draws into VulkanRenderer's active batch stream.
  if vr3 == nil or not vr3.ready or vr == nil or clipRect.w <= 1.0'f32 or clipRect.h <= 1.0'f32:
    return
  let l = frame.light
  let ll = max(0.0001'f32, sqrt(l.dx*l.dx + l.dy*l.dy + l.dz*l.dz))
  let ld = [-l.dx / ll, -l.dy / ll, -l.dz / ll]
  var tris: seq[Tri3D] = @[]
  for d in frame.draws:
    if d.indices.len < 3 or d.verts.len == 0: continue
    let mvp = d.mvp.m
    let baseCol = colorToLinearF4(d.material.baseColor, vr.srgbOut)
    var i = 0
    while i + 2 < d.indices.len:
      let v0 = d.verts[int(d.indices[i])]
      let v1 = d.verts[int(d.indices[i + 1])]
      let v2 = d.verts[int(d.indices[i + 2])]
      template xform(v: Vertex3D; sx, sy, sz, sw: var float32) =
        let cx = mvp[0]*v.px + mvp[4]*v.py + mvp[8]*v.pz + mvp[12]
        let cy = mvp[1]*v.px + mvp[5]*v.py + mvp[9]*v.pz + mvp[13]
        let cz = mvp[2]*v.px + mvp[6]*v.py + mvp[10]*v.pz + mvp[14]
        let cw = mvp[3]*v.px + mvp[7]*v.py + mvp[11]*v.pz + mvp[15]
        sw = cw
        if cw > 0.001'f32:
          sx = clipRect.x + (cx / cw * 0.5'f32 + 0.5'f32) * clipRect.w
          sy = clipRect.y + (1.0'f32 - (cy / cw * 0.5'f32 + 0.5'f32)) * clipRect.h
          sz = cz / cw
      var x0, y0, z0, w0, x1, y1, z1, w1, x2, y2, z2, w2: float32
      xform(v0, x0, y0, z0, w0); xform(v1, x1, y1, z1, w1); xform(v2, x2, y2, z2, w2)
      if w0 > 0.001'f32 and w1 > 0.001'f32 and w2 > 0.001'f32:
        let nx = (v0.nx + v1.nx + v2.nx) / 3.0'f32
        let ny = (v0.ny + v1.ny + v2.ny) / 3.0'f32
        let nz = (v0.nz + v1.nz + v2.nz) / 3.0'f32
        let nl = clamp(0.28'f32 + max(0.0'f32, nx*ld[0] + ny*ld[1] + nz*ld[2]) * 0.72'f32, 0.18'f32, 1.0'f32)
        tris.add(Tri3D(x0: x0, y0: y0, x1: x1, y1: y1, x2: x2, y2: y2,
          depth: (z0 + z1 + z2) / 3.0'f32,
          col: [baseCol[0]*nl, baseCol[1]*nl, baseCol[2]*nl, baseCol[3]]))
      i += 3
  tris.sort(proc (a, b: Tri3D): int = cmp(b.depth, a.depth))
  for t in tris:
    vr.addTri(t.x0, t.y0, 0'f32, 0'f32, t.x1, t.y1, 0'f32, 0'f32, t.x2, t.y2, 0'f32, 0'f32, t.col, false, 0'u64)
