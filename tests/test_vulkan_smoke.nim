## Dedicated Vulkan Backend Smoke Test (Stages 1..5: Device, SPIR-V, Swapchain, 2D/3D, GL Fallback).
## Exercises Vulkan end-to-end on Wayland/X11/Win32 when available, and verifies OpenGL fallback.
## Includes resource-lifecycle regression coverage: persistent atlas updates, descriptor-set
## reuse, image overwrite cleanup, multi-frame VBO/atlas synchronization, and swapchain recreate.

import std/tables
import contracts/[draw_cmd, geometry, nodes, scene_types]
import core/[art2d, mesh3d_forms, scene3d]
import backends/[font_stb, platform_native, render_backend, render_vulkan, vulkan_upload]

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testAtlasDirtyRectMerge() =
  var up = VulkanTextureUpload()
  up.addDirtyRect(10'i32, 20'i32, 30'i32, 40'i32, 2048'i32, 2048'i32)
  doAssert up.dirtyRects.len == 1
  up.addDirtyRect(20'i32, 30'i32, 30'i32, 40'i32, 2048'i32, 2048'i32)
  doAssert up.dirtyRects.len == 1
  doAssert up.dirtyRects[0].offset.x == 10'i32 and up.dirtyRects[0].offset.y == 20'i32
  doAssert up.dirtyRects[0].extent.width == 40'u32 and up.dirtyRects[0].extent.height == 50'u32
  up.addDirtyRect(100'i32, 100'i32, 10'i32, 10'i32, 2048'i32, 2048'i32)
  doAssert up.dirtyRects.len == 2
  up.addDirtyRect(-50'i32, -50'i32, 60'i32, 60'i32, 2048'i32, 2048'i32)
  doAssert up.dirtyRects.len == 3
  doAssert up.dirtyRects[2].offset.x == 0'i32 and up.dirtyRects[2].offset.y == 0'i32
  up.addDirtyRect(5000'i32, 5000'i32, 5'i32, 5'i32, 2048'i32, 2048'i32)
  doAssert up.dirtyRects.len == 3
  up.clearDirty()
  doAssert up.dirtyRects.len == 0

proc main() =
  doAssert parseGpuBackend("vulkan") == gbVulkan
  doAssert parseGpuBackend("VK") == gbVulkan
  doAssert parseGpuBackend("gl") == gbOpenGl
  doAssert parseGpuBackend("auto") == gbAuto
  doAssert parseGpuBackend("") == gbAuto
  testAtlasDirtyRectMerge()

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
    let clear = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
    let redPx = [255'u8, 0'u8, 0'u8, 255'u8]
    let greenPx = [0'u8, 255'u8, 0'u8, 255'u8]
    let redPng = encodeRgbaToPngBase64(redPx, 1'i32, 1'i32)
    let greenPng = encodeRgbaToPngBase64(greenPx, 1'i32, 1'i32)

    # Image overwrite must destroy old textures and free their descriptor sets.
    vkRb.registerImages(@[ImageAsset(id: "sprite", mimeType: "image/png", dataBase64: redPng)])
    doAssert "sprite" in vkRb.vk.images
    for i in 0 ..< 132:
      let png = if (i and 1) == 0: greenPng else: redPng
      vkRb.registerImages(@[ImageAsset(id: "sprite", mimeType: "image/png", dataBase64: png)])
    doAssert "sprite" in vkRb.vk.images and vkRb.vk.images["sprite"].descSet != 0'u64
    vkRb.registerImages(@[ImageAsset(id: "fresh", mimeType: "image/png", dataBase64: redPng)])
    doAssert "fresh" in vkRb.vk.images, "descriptor pool exhausted after image overwrites"

    let mesh = buildWaveTerrainMesh(8'i32, 0.3'f32)
    let scene = Scene3D(
      camera: Camera3D(px: 0'f32, py: 2'f32, pz: 4'f32, upY: 1'f32, fovDeg: 45'f32, nearClip: 0.1'f32, farClip: 30'f32),
      dirLight: Light3D(dx: -0.4'f32, dy: -0.8'f32, dz: -0.4'f32),
      meshes: @[Mesh3DNode(visible: true, geometry: g3CustomMesh, customVerts: mesh.verts,
                           customIndices: mesh.indices, sx: 1'f32, sy: 1'f32, sz: 1'f32,
                           material: Material3D(baseColor: Color(r: 100'u8, g: 200'u8, b: 255'u8, a: 255'u8)))]
    )
    let sc = compileScene3DFrame(scene, 300.0'f32 / 200.0'f32)

    # Many frames with fresh glyphs exercise persistent atlas partial uploads,
    # double-buffered VBOs, descriptor-set reuse, and 3D + 2D batching.
    for i in 0 ..< 132:
      let fsz = 16.0'f32 + float32(i) * 0.25'f32
      let cmds = @[
        DrawCmd(kind: cmdRect, rect: Rect(x: 20'f32, y: 20'f32, w: 200'f32, h: 60'f32),
                fillColor: Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)),
        DrawCmd(kind: cmdText, x: 32'f32, y: 36'f32, lineHeight: 24'f32,
                text: "Vulkan 1.x UI ação €100", fontSize: fsz, fontWeight: 400'i32,
                color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)),
        DrawCmd(kind: cmdImage, imageRect: Rect(x: 240'f32, y: 20'f32, w: 32'f32, h: 32'f32),
                imageId: "sprite", tint: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
      ]
      if i == 0:
        doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH,
                                     sz.drawableW, sz.drawableH, clear, cmds,
          proc (vr: VulkanRenderer) {.closure.} =
            vkRb.vk3d.renderScene3D(vr, sc, Rect(x: 20'f32, y: 100'f32, w: 300'f32, h: 200'f32)))
      else:
        doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH,
                                     sz.drawableW, sz.drawableH, clear, cmds)
      doAssert vkRb.vk.atlasTex != nil and vkRb.vk.atlasTex.descSet != 0'u64
    doAssert vkRb.vk.atlasUpload.dirtyRects.len == 0
    vkRb.registerImages(@[ImageAsset(id: "fresh2", mimeType: "image/png", dataBase64: greenPng)])
    doAssert "fresh2" in vkRb.vk.images, "descriptor pool exhausted after font frames"

    # Swapchain recreation + render pass compatibility after resize.
    doAssert vkRb.vkSw.recreate(sz.drawableW, sz.drawableH)
    let lastCmds = @[
      DrawCmd(kind: cmdText, x: 32'f32, y: 36'f32, lineHeight: 24'f32,
              text: "Vulkan recreate", fontSize: 16'f32, fontWeight: 400'i32,
              color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
    ]
    doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH,
                                 sz.drawableW, sz.drawableH, clear, lastCmds)
    echo "Vulkan live 2D + 3D + Swapchain + lifecycle smoke passed! GPU=", vkRb.vkCtx.gpuName
  vkRb.destroy()
  echo "test_vulkan_smoke.nim passed."

when isMainModule:
  main()
