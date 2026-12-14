## Dedicated Vulkan Backend Smoke Test (Stages 1..5: Device, SPIR-V, Swapchain, 2D/3D, GL Fallback).
## Exercises Vulkan end-to-end on Wayland/X11/Win32 when available, and verifies OpenGL fallback.

import contracts/[draw_cmd, geometry, scene_types]
import core/[mesh3d_forms, scene3d]
import backends/[font_stb, platform_native, render_backend, render_vulkan]

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc main() =
  doAssert parseGpuBackend("vulkan") == gbVulkan
  doAssert parseGpuBackend("VK") == gbVulkan
  doAssert parseGpuBackend("gl") == gbOpenGl
  doAssert parseGpuBackend("auto") == gbAuto
  doAssert parseGpuBackend("") == gbAuto

  let vertSpv = build2DVertSpirv()
  let solidSpv = buildSolidFragSpirv()
  let texSpv = buildTexturedFragSpirv()
  doAssert vertSpv.len > 10 and vertSpv[0] == SpirvMagic
  doAssert solidSpv.len > 10 and solidSpv[0] == SpirvMagic
  doAssert texSpv.len > 10 and texSpv[0] == SpirvMagic

  let plat = initNativePlatform("Vulkan Smoke", 640'i32, 480'i32, 320'i32, 240'i32, hidden = true)
  defer: plat.destroy()
  let font = initFontEngine(EmbeddedFont)
  let sz = plat.getSizes()

  # 1. Verify transparent OpenGL fallback path
  let glRb = initRenderBackend(plat, font, want = gbOpenGl)
  doAssert glRb != nil and glRb.activeKind == gbOpenGl
  glRb.destroy()

  # 2. Verify live Vulkan backend (or graceful GL fallback if no WSI surface)
  let vkRb = initRenderBackend(plat, font, want = gbVulkan)
  doAssert vkRb != nil
  if vkRb.activeKind == gbVulkan:
    let cmds = @[
      DrawCmd(kind: cmdRect, rect: Rect(x: 20'f32, y: 20'f32, w: 200'f32, h: 60'f32),
              fillColor: Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)),
      DrawCmd(kind: cmdText, x: 32'f32, y: 36'f32, lineHeight: 24'f32,
              text: "Vulkan 1.x UI", fontSize: 16'f32, fontWeight: 400'i32,
              color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
    ]
    let mesh = buildWaveTerrainMesh(8'i32, 0.3'f32)
    let scene = Scene3D(
      camera: Camera3D(px: 0'f32, py: 2'f32, pz: 4'f32, upY: 1'f32, fovDeg: 45'f32, nearClip: 0.1'f32, farClip: 30'f32),
      dirLight: Light3D(dx: -0.4'f32, dy: -0.8'f32, dz: -0.4'f32),
      meshes: @[Mesh3DNode(visible: true, geometry: g3CustomMesh, customVerts: mesh.verts,
                           customIndices: mesh.indices, sx: 1'f32, sy: 1'f32, sz: 1'f32,
                           material: Material3D(baseColor: Color(r: 100'u8, g: 200'u8, b: 255'u8, a: 255'u8)))]
    )
    let sc = compileScene3DFrame(scene, 300.0'f32 / 200.0'f32)
    doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH,
                                 Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8), cmds)
    vkRb.vk3d.renderScene3D(vkRb.vk, sc, Rect(x: 20'f32, y: 100'f32, w: 300'f32, h: 200'f32))
    echo "Vulkan live 2D + 3D + Swapchain smoke passed! GPU=", vkRb.vkCtx.gpuName
  vkRb.destroy()
  echo "test_vulkan_smoke.nim passed."

when isMainModule:
  main()
