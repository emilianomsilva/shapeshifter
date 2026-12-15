## Dedicated Vulkan Backend Smoke Test (Stages 1..5: Device, SPIR-V, Swapchain, 2D/3D, GL Fallback).
## Exercises Vulkan end-to-end on Wayland/X11/Win32 when available, and verifies OpenGL fallback.
## Includes resource-lifecycle regression coverage: persistent atlas updates, descriptor-set
## reuse, image overwrite cleanup, multi-frame VBO/atlas synchronization, and swapchain recreate.

import std/[math, os, strutils, tables]
import contracts/[draw_cmd, geometry, nodes, scene_types, style]
import core/[art2d, math3d, mesh3d_forms, scene3d]
import backends/[font_stb, platform_native, render_backend, render_vulkan,
                  vulkan_draw2d, vulkan_shapes, vulkan_upload]

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
  EmojiFontPath = "/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf"

proc near(a, b: float32; eps = 0.02'f32): bool = abs(a - b) <= eps

proc hasOpaqueColor(tris: openArray[VkTri]; r, g, b: uint8): bool =
  for t in tris:
    for v in t:
      if v.col[3] > 0.9'f32 and near(v.col[0], float32(r) / 255.0'f32) and
         near(v.col[1], float32(g) / 255.0'f32) and near(v.col[2], float32(b) / 255.0'f32):
        return true

proc insideConvex(p: VkVertex; poly: openArray[VkPt]): bool =
  var cx = 0.0'f32
  var cy = 0.0'f32
  for q in poly:
    cx += q.x
    cy += q.y
  cx /= float32(poly.len)
  cy /= float32(poly.len)
  for i in 0 ..< poly.len:
    let a = poly[i]
    let b = poly[(i + 1) mod poly.len]
    let ex = b.x - a.x
    let ey = b.y - a.y
    let cc = ex * (cy - a.y) - ey * (cx - a.x)
    let cp = ex * (p.y - a.y) - ey * (p.x - a.x)
    if (cc >= 0.0'f32 and cp < -0.001'f32) or (cc < 0.0'f32 and cp > 0.001'f32):
      return false
  result = true

proc testGeometryParity() =
  # Rounded fill with 1px geometric AA feather.
  var fillTris: seq[VkTri] = @[]
  emitRoundedRect(fillTris, Rect(x: 10.0'f32, y: 10.0'f32, w: 100.0'f32, h: 40.0'f32),
                  CornerRadii(topLeft: 8.0'f32, topRight: 8.0'f32, bottomRight: 8.0'f32,
                              bottomLeft: 8.0'f32),
                  EdgeInsets(), EdgeColors(), Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8), false)
  doAssert fillTris.len > 20
  var minX = 1.0e9'f32
  var maxX = -1.0e9'f32
  var minA = 1.0'f32
  var maxA = 0.0'f32
  for t in fillTris:
    for v in t:
      minX = min(minX, v.x)
      maxX = max(maxX, v.x)
      minA = min(minA, v.col[3])
      maxA = max(maxA, v.col[3])
  doAssert minX < 10.0'f32 and maxX > 110.0'f32
  doAssert minA < 0.01'f32 and maxA > 0.99'f32

  # Per-edge borders keep all four edge colors distinct and composite over fill.
  var borderTris: seq[VkTri] = @[]
  emitRoundedRect(borderTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 40.0'f32),
                  CornerRadii(),
                  EdgeInsets(top: 4.0'f32, right: 4.0'f32, bottom: 4.0'f32, left: 4.0'f32),
                  EdgeColors(top: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8),
                             right: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                             bottom: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8),
                             left: Color(r: 255'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
                  Color(r: 40'u8, g: 40'u8, b: 40'u8, a: 255'u8), false)
  doAssert borderTris.len > 10
  doAssert hasOpaqueColor(borderTris, 255, 0, 0)
  doAssert hasOpaqueColor(borderTris, 0, 255, 0)
  doAssert hasOpaqueColor(borderTris, 0, 0, 255)
  doAssert hasOpaqueColor(borderTris, 255, 255, 0)
  doAssert hasOpaqueColor(borderTris, 40, 40, 40)

  # Shadow blur/spread bounds and inset variation.
  var shadowOut: seq[VkTri] = @[]
  emitShadow(shadowOut, Rect(x: 100.0'f32, y: 100.0'f32, w: 60.0'f32, h: 40.0'f32),
             CornerRadii(), 2.0'f32, 3.0'f32, 12.0'f32, 6.0'f32,
             Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), false, false)
  doAssert shadowOut.len > 20
  var sMinX = 1.0e9'f32
  var sMaxX = -1.0e9'f32
  var sMaxA = 0.0'f32
  var sMinA = 1.0'f32
  for t in shadowOut:
    for v in t:
      sMinX = min(sMinX, v.x); sMaxX = max(sMaxX, v.x)
      sMinA = min(sMinA, v.col[3]); sMaxA = max(sMaxA, v.col[3])
  doAssert near(sMinX, 76.0'f32, 0.1'f32) and near(sMaxX, 188.0'f32, 0.1'f32)
  doAssert sMinA < sMaxA * 0.25'f32
  var shadowIn: seq[VkTri] = @[]
  emitShadow(shadowIn, Rect(x: 100.0'f32, y: 100.0'f32, w: 60.0'f32, h: 40.0'f32),
             CornerRadii(), 2.0'f32, 3.0'f32, 12.0'f32, 6.0'f32,
             Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), true, false)
  var outSum = 0.0'f32
  var inSum = 0.0'f32
  for t in shadowOut:
    for v in t: outSum += v.col[3]
  for t in shadowIn:
    for v in t: inSum += v.col[3]
  doAssert abs(outSum - inSum) > 0.5'f32

  # Multi-stop linear gradient (angle 90 => left-to-right) and radial gradient.
  var gradTris: seq[VkTri] = @[]
  let linGrad = GradientSpec(kind: gkLinear, angleDeg: 90.0'f32, stops: @[
    GradientStop(offset: 0.0'f32, color: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 0.5'f32, color: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 1.0'f32, color: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8))])
  emitGradient(gradTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 20.0'f32),
               CornerRadii(), linGrad, EdgeInsets(), EdgeColors(), false)
  doAssert gradTris.len > 50
  var redLeft = false
  var greenMid = false
  var blueRight = false
  for t in gradTris:
    for v in t:
      if v.x < 1.0'f32 and v.col[0] > 0.9'f32 and v.col[2] < 0.1'f32: redLeft = true
      if abs(v.x - 50.0'f32) < 1.0'f32 and v.col[1] > 0.8'f32: greenMid = true
      if v.x > 99.0'f32 and v.col[2] > 0.9'f32 and v.col[0] < 0.1'f32: blueRight = true
  doAssert redLeft and greenMid and blueRight
  var radialTris: seq[VkTri] = @[]
  let radGrad = GradientSpec(kind: gkRadial, cx: 0.5'f32, cy: 0.5'f32, stops: @[
    GradientStop(offset: 0.0'f32, color: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)),
    GradientStop(offset: 1.0'f32, color: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8))])
  emitGradient(radialTris, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 80.0'f32),
               CornerRadii(topLeft: 16.0'f32, topRight: 16.0'f32, bottomRight: 16.0'f32,
                           bottomLeft: 16.0'f32),
               radGrad, EdgeInsets(top: 2.0'f32, right: 2.0'f32, bottom: 2.0'f32, left: 2.0'f32),
               EdgeColors(top: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          right: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          bottom: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                          left: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8)), false)
  doAssert radialTris.len > 50 and hasOpaqueColor(radialTris, 0, 255, 0)
  var centerRed = false
  for t in radialTris:
    for v in t:
      if abs(v.x - 40.0'f32) < 2.0'f32 and abs(v.y - 40.0'f32) < 2.0'f32 and
         v.col[0] > 0.8'f32 and v.col[2] < 0.2'f32: centerRed = true
      if v.col[3] > 0.1'f32 and v.x < 0.5'f32 and v.y < 0.5'f32:
        doAssert false, "rounded gradient leaked into clipped corner"
  doAssert centerRed

  # Image srcRect crop + negative mirror + rounded corners.
  var imgTris: seq[VkTri] = @[]
  emitImageGeom(imgTris, Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 50.0'f32),
                CornerRadii(topLeft: 6.0'f32, topRight: 6.0'f32, bottomRight: 6.0'f32,
                            bottomLeft: 6.0'f32),
                Rect(x: 0.25'f32, y: 0.25'f32, w: 0.5'f32, h: 0.5'f32), true,
                Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), false)
  doAssert imgTris.len > 20
  for t in imgTris:
    for v in t:
      doAssert v.u > 0.23'f32 and v.u < 0.77'f32 and v.v > 0.23'f32 and v.v < 0.77'f32
  var mirrorTris: seq[VkTri] = @[]
  emitImageGeom(mirrorTris, Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 50.0'f32),
                CornerRadii(), Rect(x: 1.0'f32, y: 0.0'f32, w: -1.0'f32, h: 1.0'f32), true,
                Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), false)
  var mirroredLeft = false
  for t in mirrorTris:
    for v in t:
      if v.x < 11.0'f32 and v.u > 0.98'f32: mirroredLeft = true
  doAssert mirroredLeft

  # Rounded clip polygon preserves attributes and clips outside geometry.
  let clipPoly = roundedLoop(Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
                             CornerRadii(topLeft: 20.0'f32, topRight: 20.0'f32,
                                         bottomRight: 20.0'f32, bottomLeft: 20.0'f32),
                             0.0'f32, CornerSegs)
  let big: VkTri = [
    VkVertex(x: -10.0'f32, y: -10.0'f32, u: 0.0'f32, v: 0.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]),
    VkVertex(x: 110.0'f32, y: -10.0'f32, u: 1.0'f32, v: 0.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32]),
    VkVertex(x: 50.0'f32, y: 110.0'f32, u: 0.5'f32, v: 1.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32])]
  let clipped = clipTriangle(big, clipPoly)
  doAssert clipped.len > 0
  for ct in clipped:
    for v in ct:
      doAssert insideConvex(v, clipPoly)
  doAssert insideConvex(VkVertex(x: 50.0'f32, y: 50.0'f32), clipPoly)
  doAssert not insideConvex(VkVertex(x: 1.0'f32, y: 1.0'f32), clipPoly)

proc testModelSpaceNormalLighting() =
  # Rotated model normal must light in world space (BE-07 model-space bug).
  let rot = mat4RotateY(PI.float32 * 0.5'f32)
  let n = xformNormal(rot, Vec3(x: 1.0'f32, y: 0.0'f32, z: 0.0'f32))
  doAssert abs(n.x) < 0.01'f32 and abs(abs(n.z) - 1.0'f32) < 0.01'f32
  let lightLin = vkColorF4(Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), false)
  let black = vkColorF4(Color(), false)
  let mat = Material3D(baseColor: Color(r: 200'u8, g: 100'u8, b: 50'u8, a: 255'u8),
                       diffuseStrength: 1.0'f32, ambientStrength: 0.0'f32)
  let lDir = Vec3(x: 0.0'f32, y: 0.0'f32, z: -1.0'f32)
  let cam = Vec3(x: 0.0'f32, y: 0.0'f32, z: 5.0'f32)
  let zero = Vec3(x: 0.0'f32, y: 0.0'f32, z: 0.0'f32)
  let litWorld = shade3D(mat, zero, n, lDir, lightLin, black, cam, false, 1.0'f32)
  let litRaw = shade3D(mat, zero, Vec3(x: 1.0'f32, y: 0.0'f32, z: 0.0'f32),
                       lDir, lightLin, black, cam, false, 1.0'f32)
  doAssert litWorld[0] > litRaw[0] + 0.1'f32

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
  testGeometryParity()
  testModelSpaceNormalLighting()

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

    # Feature parity frame: rounded/per-edge borders, shadows, gradients, cropped
    # rounded images, dashed stroked path, rounded clip, layer alpha, 3 blends.
    for textured in [false, true]:
      for blend in 0'i32 .. 2'i32:
        doAssert vkRb.vk.pipes.pipelineFor(textured, blend) != 0'u64
    let featureCmds = @[
      DrawCmd(kind: cmdShadow, shadowRect: Rect(x: 40'f32, y: 40'f32, w: 80'f32, h: 40'f32),
              shadowRadii: CornerRadii(topLeft: 8'f32, topRight: 8'f32, bottomRight: 8'f32,
                                       bottomLeft: 8'f32),
              offsetX: 3'f32, offsetY: 4'f32, blurRadius: 10'f32, spreadRadius: 2'f32,
              shadowColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 160'u8), inset: false),
      DrawCmd(kind: cmdShadow, shadowRect: Rect(x: 40'f32, y: 40'f32, w: 80'f32, h: 40'f32),
              shadowRadii: CornerRadii(), offsetX: 0'f32, offsetY: 0'f32, blurRadius: 8'f32,
              spreadRadius: 0'f32, shadowColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 140'u8),
              inset: true),
      DrawCmd(kind: cmdGradient, gradRect: Rect(x: 20'f32, y: 130'f32, w: 180'f32, h: 40'f32),
              gradRadii: CornerRadii(topLeft: 8'f32, topRight: 8'f32, bottomRight: 8'f32,
                                     bottomLeft: 8'f32),
              gradient: GradientSpec(kind: gkLinear, angleDeg: 45'f32, stops: @[
                GradientStop(offset: 0'f32, color: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)),
                GradientStop(offset: 0.5'f32, color: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
                GradientStop(offset: 1'f32, color: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8))]),
              gradEdgeWidths: EdgeInsets(top: 2'f32, right: 2'f32, bottom: 2'f32, left: 2'f32),
              gradEdgeColors: EdgeColors(top: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                         right: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                         bottom: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                         left: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))),
      DrawCmd(kind: cmdRect, rect: Rect(x: 20'f32, y: 190'f32, w: 90'f32, h: 40'f32),
              fillColor: Color(r: 80'u8, g: 80'u8, b: 200'u8, a: 200'u8),
              borderColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
              borderWidth: 2'f32, radius: 6'f32, blend: 0),
      DrawCmd(kind: cmdRect, rect: Rect(x: 120'f32, y: 190'f32, w: 90'f32, h: 40'f32),
              fillColor: Color(r: 200'u8, g: 80'u8, b: 80'u8, a: 255'u8),
              edgeWidths: EdgeInsets(top: 3'f32, right: 3'f32, bottom: 3'f32, left: 3'f32),
              edgeColors: EdgeColors(top: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8),
                                     right: Color(r: 0'u8, g: 255'u8, b: 0'u8, a: 255'u8),
                                     bottom: Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8),
                                     left: Color(r: 255'u8, g: 255'u8, b: 0'u8, a: 255'u8)),
              hasEdgeBorders: true,
              radii: CornerRadii(topLeft: 10'f32, topRight: 10'f32, bottomRight: 10'f32,
                                 bottomLeft: 10'f32), hasRadii: true, blend: 1),
      DrawCmd(kind: cmdRect, rect: Rect(x: 220'f32, y: 190'f32, w: 50'f32, h: 40'f32),
              fillColor: Color(r: 128'u8, g: 160'u8, b: 90'u8, a: 255'u8), blend: 2),
      DrawCmd(kind: cmdImage, imageRect: Rect(x: 40'f32, y: 250'f32, w: 64'f32, h: 48'f32),
              imageRadii: CornerRadii(topLeft: 10'f32, topRight: 10'f32, bottomRight: 10'f32,
                                      bottomLeft: 10'f32),
              imageId: "sprite", tint: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
              srcRect: Rect(x: 0'f32, y: 0'f32, w: 0.5'f32, h: 0.5'f32), hasSrcRect: true,
              blend: 2),
      DrawCmd(kind: cmdPath, points: @[140'f32, 250'f32, 190'f32, 270'f32, 150'f32, 300'f32],
              closed: true, pathFillColor: Color(r: 50'u8, g: 220'u8, b: 160'u8, a: 200'u8),
              strokeColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
              strokeWidth: 3'f32, strokeCap: scRound, strokeJoin: sjRound,
              dashArray: @[8'f32, 4'f32], fillRule: frNonZero, blend: 1),
      DrawCmd(kind: cmdClipPush, clipRect: Rect(x: 20'f32, y: 20'f32, w: 80'f32, h: 70'f32),
              clipRadii: CornerRadii(topLeft: 12'f32, topRight: 12'f32, bottomRight: 12'f32,
                                     bottomLeft: 12'f32), hasClipRadii: true),
      DrawCmd(kind: cmdRect, rect: Rect(x: 10'f32, y: 10'f32, w: 200'f32, h: 120'f32),
              fillColor: Color(r: 255'u8, g: 200'u8, b: 40'u8, a: 255'u8)),
      DrawCmd(kind: cmdClipPop),
      DrawCmd(kind: cmdLayerPush, layerRect: Rect(x: 0'f32, y: 0'f32, w: 320'f32, h: 240'f32),
              layerOpacity: 0.5'f32),
      DrawCmd(kind: cmdRect, rect: Rect(x: 240'f32, y: 30'f32, w: 40'f32, h: 30'f32),
              fillColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)),
      DrawCmd(kind: cmdLayerPop)
    ]
    doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH,
                                 sz.drawableW, sz.drawableH, clear, featureCmds)
    doAssert vkRb.vk.verts.len > 0
    var sawBlend = [false, false, false]
    var sawClipScissor = false
    for b in vkRb.vk.batches:
      if b.blend >= 0'i32 and b.blend <= 2'i32: sawBlend[int(b.blend)] = true
      if b.scissor.extent.width < uint32(sz.drawableW): sawClipScissor = true
    doAssert sawBlend[0] and sawBlend[1] and sawBlend[2]
    doAssert sawClipScissor, "rounded clip scissor was not applied"

    # BE-14: non-HarfBuzz color-emoji fallback uses colorPixels textures.
    if fileExists(EmojiFontPath):
      discard font.registerNamedFont("noto color emoji", 400'i32, readFile(EmojiFontPath))
      font.hbOn = false
      font.lcdMode = false
      let probe = font.ensureGlyph(0x1F600'i32, 24.0'f32, 400'i32, 1.0'f32, false, false, 0'i32)
      if probe.isColor and probe.colorPixels.len >= int(probe.bmpW * probe.bmpH * 4):
        let emojiCmds = @[
          DrawCmd(kind: cmdText, x: 20'f32, y: 20'f32, lineHeight: 32'f32,
                  text: "\xF0\x9F\x98\x80", fontSize: 24.0'f32, fontWeight: 400'i32,
                  color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
        ]
        doAssert vkRb.vk.renderFrame(vkRb.vkSw, sz.logicalW, sz.logicalH,
                                     sz.drawableW, sz.drawableH, clear, emojiCmds)
        var foundEmojiTex = false
        for key in vkRb.vk.images.keys:
          if key.startsWith("__vk_emoji_cp:128512:"): foundEmojiTex = true
        doAssert foundEmojiTex, "non-HarfBuzz color emoji fallback did not upload a texture"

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
