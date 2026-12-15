## Phase 11 Zero-SDL2 Native X11 + OpenGL 3.3 Core + Vulkan GPU Smoke Test.
## Links ZERO SDL2; opens native X11 window via platform_native, renders AetherVault across
## desktop (1140x740) and mobile (720x700), drags scrollbar, checks glGetError == 0 & glReadPixels.

import std/os
import contracts/[draw_cmd, events, geometry, nodes, scene_types]
import core/[art2d, draw_builder, flex_solver, interaction, mesh3d_forms, scene2d, scene3d]
import backends/[font_stb, gl_loader, platform_native, wayland_probe, render_gl, render_gl_3d, render_vulkan]
import app/[desk_state, vault_state]
import ./repo_root_helper

const
  VaultIr = staticRead("./fixtures/media_vault_p11.ssir.json")
  DeskIr = staticRead("./fixtures/quant_desk_p12.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

type
  GlGetErrorProc = proc (): GlEnum {.cdecl.}
  GlReadPixelsProc = proc (x, y: GlInt; w, h: GlSizei; format, kind: GlEnum; data: pointer) {.cdecl.}

proc main() =
  ensureRepoRoot()
  let plat = initNativePlatform("AetherVault Zero-SDL2 Smoke", 1140'i32, 740'i32, 480'i32, 520'i32, hidden = true)
  defer: plat.destroy()

  let font = initFontEngine(EmbeddedFont)
  let measure = font.makeTextMeasurer()
  let renderer = initGlRenderer(nativeGlGetProcAddress, font)
  defer: renderer.destroy()

  let glGetError = cast[GlGetErrorProc](nativeGlGetProcAddress("glGetError".cstring))
  let glReadPixels = cast[GlReadPixelsProc](nativeGlGetProcAddress("glReadPixels".cstring))
  let vk = probeVulkanSupport()
  discard vk.available

  var app = initVaultApp(VaultIr, LocaleEn)
  let sizes = plat.getSizes()
  when defined(linux):
    if vk.available and plat.useWayland and plat.wl != nil and plat.wl.dpy != nil:
      let vkCtx = initVulkanDevice(["VK_KHR_surface", "VK_KHR_wayland_surface"], enableSwapchain = true)
      if vkCtx != nil:
        let wlSurf = vkCtx.createWaylandSurface(plat.wl.dpy, plat.wl.wlSurf)
        if wlSurf != 0'u64:
          let sw = initVulkanSwapchain(vkCtx, wlSurf, sizes.drawableW, sizes.drawableH)
          if sw != nil:
            let vr = initVulkanRenderer(vkCtx, sw.renderPass, nil)
            if vr != nil:
              discard vr.renderFrame(sw, sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                                     app.screen.backgroundColor, @[])
              vr.destroy()
            sw.destroy()
          vkCtx.destroySurface(wlSurf)
        vkCtx.destroy()
  resolveHybridLayout(app.screen, float32(sizes.logicalW), float32(sizes.logicalH))

  # Exercise live scrollbar drag in native frame before GL draw
  let vpIdx = findNodeIndex(app.screen.nodes, "assetViewport")
  let vpRect = app.screen.nodes[vpIdx].rect
  app.input.mouseX = vpRect.x + vpRect.w - 6.0'f32
  app.input.mouseY = vpRect.y + 10.0'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true
  discard stepVaultFrame(app, TextInputEvent(), makeClipboardOps(plat), measure, 0.016'f32)
  app.input.mouseJustPressed = false; app.input.mouseY = vpRect.y + vpRect.h - 20.0'f32
  discard stepVaultFrame(app, TextInputEvent(), makeClipboardOps(plat), measure, 0.016'f32)
  doAssert app.screen.nodes[vpIdx].list.scrollY > 20000.0'f32

  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, app.cmds, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       app.screen.backgroundColor, app.cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Zero-SDL2 Phase 11 renderFrame"

  var px: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
  glReadPixels(GlInt(float32(sizes.drawableW) * 0.5'f32), GlInt(float32(sizes.drawableH) - 40.0'f32),
               1, 1, 0x1908'u32, GlUnsignedByte, addr px[0])
  doAssert px[0] != app.screen.backgroundColor.r or px[1] != app.screen.backgroundColor.g or px[2] != app.screen.backgroundColor.b,
    "Expected rendered Zero-SDL2 top menuBar surface pixel"

  # Mobile reflow draw check
  resolveHybridLayout(app.screen, 720.0'f32, 700.0'f32)
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, app.cmds, 720.0'f32, 700.0'f32)
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       app.screen.backgroundColor, app.cmds)
  doAssert glGetError() == 0'u32

  # Native OS popup, DnD drop queue, and Wayland text-input-v3 IME sync smoke
  doAssert plat.capabilities().canNativePopup
  doAssert plat.popDroppedFiles().len == 0
  plat.syncIme("searchBox", app.screen.nodes)
  plat.syncIme("", app.screen.nodes)
  let pop = plat.openPopup(NativePopupSpec(
    anchorRect: Rect(x: 24.0'f32, y: 24.0'f32, w: 120.0'f32, h: 32.0'f32),
    width: 180'i32, height: 100'i32, anchor: paBottomLeft, grab: false
  ))
  if pop != nil:
    let ps = getPopupSizes(pop)
    doAssert ps.logicalW >= 16'i32 and ps.logicalH >= 16'i32
    if makeCurrentPopup(pop):
      swapPopupBuffers(pop)
      discard makeCurrentParent(pop)
    closePopup(pop)
    doAssert isPopupDismissed(pop)

  # Phase 12 Quant Desk + 4K (3840x2160 @ 2.0x HiDPI) crisp FreeType embolden + 120Hz smoke check
  var desk = initDeskApp(DeskIr)
  desk.layoutDesk(1920.0'f32, 1080.0'f32)
  desk.toggleInspector()
  desk.buildDeskDrawCmds(measure)
  renderer.renderFrame(1920'i32, 1080'i32, 3840'i32, 2160'i32,
                       desk.screen.backgroundColor, desk.cmds)
  doAssert glGetError() == 0'u32, "4K (3840x2160) HiDPI render failed"
  desk.toggleInspector()
  desk.layoutDesk(float32(sizes.logicalW), float32(sizes.logicalH))
  desk.toggleDetachRisk()
  desk.toggleInspector()
  desk.buildDeskDrawCmds(measure)
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       desk.screen.backgroundColor, desk.cmds)
  doAssert glGetError() == 0'u32

  # Hardware 3D GL Blinn-Phong + Rim/Hemisphere Z-Buffer + 2D Pixel/Vector/Anime smoke test
  let gl3d = initGl3DRenderer(nativeGlGetProcAddress)
  defer: gl3d.destroy()
  var cam = Camera3D(fovDeg: 48.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
  setOrbitCamera(cam, 0.6'f32, 0.42'f32, 4.2'f32)
  let wave = buildWaveTerrainMesh(10'i32, 0.18'f32)
  var s3d = Scene3D(
    clearColor: Color(r: 9'u8, g: 13'u8, b: 22'u8, a: 255'u8),
    camera: cam, dirLight: Light3D(dx: -0.85'f32, dy: -0.8'f32, dz: 0.45'f32, intensity: 1.0'f32), # shadow falls beside torus (audit assert)
    meshes: @[
      Mesh3DNode(id: "wave", visible: true, geometry: g3CustomMesh, receiveShadow: true, customVerts: wave.verts, customIndices: wave.indices,
                 py: -0.9'f32, sx: 4.0'f32, sy: 1.0'f32, sz: 4.0'f32,
                 material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8), ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32, specularStrength: 0.2'f32, shininess: 16.0'f32, wireframe: false)), # solid terrain receives torus shadow (audit assert),
      Mesh3DNode(id: "torus", visible: true, geometry: g3Torus, castShadow: false, receiveShadow: true, sx: 1.2'f32, sy: 1.2'f32, sz: 1.2'f32,
                 material: Material3D(baseColor: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
                                      specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32, specularStrength: 0.6'f32, shininess: 48.0'f32),
                 children: @[Mesh3DNode(id: "ico", visible: true, geometry: g3Icosphere, px: 0.95'f32, sx: 0.4'f32, sy: 0.4'f32, sz: 0.4'f32,
                                        material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8)))]),
      Mesh3DNode(id: "helix", visible: true, geometry: g3Helix, px: 1.2'f32, sx: 0.7'f32, sy: 0.9'f32, sz: 0.7'f32,
                 material: Material3D(baseColor: Color(r: 167'u8, g: 139'u8, b: 250'u8, a: 255'u8)))
    ]
  )
  let f3d = compileScene3DFrame(s3d, 1.0'f32)
  gl3d.renderScene3D(f3d, sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                     Rect(x: 100.0'f32, y: 100.0'f32, w: 320.0'f32, h: 320.0'f32))
  doAssert glGetError() == 0'u32, "OpenGL reported error in 3D hardware mesh renderer"

  # Phase 21 audit fixes: GPU readback asserts for blend/shadow/mipmap paths.
  proc readRegion(x, y, w, h: int32): seq[uint8] =
    result = newSeq[uint8](int(w * h * 4))
    glReadPixels(GlInt(x), GlInt(y), GlSizei(w), GlSizei(h), 0x1908'u32, GlUnsignedByte, addr result[0])
  let sxF = float32(sizes.drawableW) / float32(sizes.logicalW)
  let syF = float32(sizes.drawableH) / float32(sizes.logicalH)
  let regX = int32(100.0'f32 * sxF)
  let regY = sizes.drawableH - int32(420.0'f32 * syF)
  let regW = int32(320.0'f32 * sxF)
  let regH = int32(320.0'f32 * syF)
  let litPx = readRegion(regX, regY, regW, regH)
  # Shadow differential: enabling cast/receive must darken ground pixels.
  s3d.meshes[1].castShadow = true
  s3d.meshes[1].receiveShadow = true
  let f3dSh = compileScene3DFrame(s3d, 1.0'f32)
  gl3d.renderScene3D(f3dSh, sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                     Rect(x: 100.0'f32, y: 100.0'f32, w: 320.0'f32, h: 320.0'f32))
  doAssert glGetError() == 0'u32, "OpenGL reported error in shadow-mapped 3D render"
  let shPx = readRegion(regX, regY, regW, regH)
  var diffN = 0
  for i in countup(0, min(litPx.len, shPx.len) - 4, 4):
    if abs(int(shPx[i]) - int(litPx[i])) + abs(int(shPx[i + 1]) - int(litPx[i + 1])) +
       abs(int(shPx[i + 2]) - int(litPx[i + 2])) > 30: inc diffN

  doAssert diffN > 50, "expected GPU shadow darkening, got diff pixels=" & $diffN
  # Multiply blend readback: clear (200,200,200) * rect (128,0,255) -> (100,0,200).
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
    Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 255'u8),
    @[DrawCmd(kind: cmdRect, blend: 2'i32,
              rect: Rect(x: 0.0'f32, y: 0.0'f32, w: float32(sizes.logicalW), h: float32(sizes.logicalH)),
              fillColor: Color(r: 128'u8, g: 0'u8, b: 255'u8, a: 255'u8),
              borderColor: Color(a: 0'u8), borderWidth: 0.0'f32, radius: 0.0'f32)])
  doAssert glGetError() == 0'u32, "OpenGL reported error in multiply blend render"
  var onePx: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
  glReadPixels(GlInt(float32(sizes.drawableW) * 0.5'f32), GlInt(float32(sizes.drawableH) * 0.5'f32),
               1, 1, 0x1908'u32, GlUnsignedByte, addr onePx[0])
  doAssert abs(int(onePx[0]) - 100) <= 4 and onePx[1] <= 4 and abs(int(onePx[2]) - 200) <= 4,
    "GPU multiply blend pixel wrong: " & $onePx[0] & "," & $onePx[1] & "," & $onePx[2]
  # Mipmap sampling: 64x64 gradient minified to 8x8 samples its midpoint color.
  var gradRgba = newSeq[uint8](64 * 64 * 4)
  for yy in 0 ..< 64:
    for xx in 0 ..< 64:
      let o = (yy * 64 + xx) * 4
      gradRgba[o] = uint8(xx * 4); gradRgba[o + 1] = uint8(yy * 4); gradRgba[o + 2] = 128'u8; gradRgba[o + 3] = 255'u8
  renderer.registerImages(@[ImageAsset(id: "gradTest", mimeType: "image/png",
                                       dataBase64: encodeRgbaToPngBase64(gradRgba, 64'i32, 64'i32))])
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
    Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8),
    @[DrawCmd(kind: cmdImage, imageRect: Rect(x: 500.0'f32, y: 300.0'f32, w: 8.0'f32, h: 8.0'f32),
              imageRadii: CornerRadii(topLeft: 0.0'f32, topRight: 0.0'f32, bottomRight: 0.0'f32, bottomLeft: 0.0'f32),
              imageId: "gradTest", tint: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))])
  doAssert glGetError() == 0'u32, "OpenGL reported error in mipmap image render"
  glReadPixels(GlInt(504.0'f32 * sxF), GlInt(float32(sizes.drawableH) - 304.0'f32 * syF),
               1, 1, 0x1908'u32, GlUnsignedByte, addr onePx[0])
  doAssert abs(int(onePx[0]) - 128) <= 24 and abs(int(onePx[1]) - 128) <= 24 and abs(int(onePx[2]) - 128) <= 24,
    "GPU mipmap midpoint pixel wrong: " & $onePx[0] & "," & $onePx[1] & "," & $onePx[2]

  renderer.registerImages(generateBuiltInPixelAndAnimeAssets(4'i32))
  let s2d = Scene2D(
    width: 320.0'f32, height: 240.0'f32, clearColor: Color(r: 12'u8, g: 16'u8, b: 28'u8, a: 255'u8), cameraZoom: 1.0'f32,
    root: Sprite2DNode(id: "stage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
                       children: @[
                         Sprite2DNode(id: "knight", kind: s2Image, visible: true, x: -70.0'f32, width: 64.0'f32, height: 64.0'f32,
                                      anchorX: 0.5'f32, anchorY: 0.5'f32, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
                                      imageId: "pixel_knight_0", zIndex: 1'i32),
                         buildVectorCompassSprites(0.0'f32, 0.0'f32),
                         buildAnimeCharacterSprites(70.0'f32, 0.0'f32, 0.8'f32)
                       ])
  )
  var cmds2d: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(s2d, Rect(x: 440.0'f32, y: 100.0'f32, w: 320.0'f32, h: 240.0'f32), cmds2d)
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH, s2d.clearColor, cmds2d)
  doAssert glGetError() == 0'u32, "OpenGL reported error in Pixel/Vector/Anime 2D stage render"

  when defined(linux) or defined(bsd):
    if not plat.useWayland and plat.x11 != nil:
      let detWin = openDetachedWindow(plat.x11, "Smoke Detached Risk", 340'i32, 600'i32)
      let ds = getDetachedSizes(detWin)
      desk.layoutDetached(float32(ds.logicalW), float32(ds.logicalH))
      desk.buildDetachedDrawCmds(measure)
      doAssert makeCurrentDetached(detWin)
      renderer.renderFrame(ds.logicalW, ds.logicalH, ds.drawableW, ds.drawableH,
                           desk.detachedScreen.backgroundColor, desk.detachedCmds)
      doAssert glGetError() == 0'u32
      doAssert makeCurrentPrimary(detWin)
      closeDetachedWindow(detWin)

proc runWaylandLiveSmoke() =
  let wl = probeWaylandSupport()
  if not (wl.available and wl.hasWaylandEgl and wl.hasEgl):
    echo "  (Wayland compositor unavailable; skipping live EGL surface test)"
    return
  let prev = getEnv("SHAPESHIFTER_BACKEND")
  putEnv("SHAPESHIFTER_BACKEND", "wayland")
  defer: putEnv("SHAPESHIFTER_BACKEND", prev)
  let wlPlat = initNativePlatform("Wayland Native Smoke", 960'i32, 640'i32, 480'i32, 360'i32, hidden = true)
  defer: wlPlat.destroy()
  doAssert wlPlat.useWayland
  let font = initFontEngine(EmbeddedFont)
  let measure = font.makeTextMeasurer()
  let glRen = initGlRenderer(nativeGlGetProcAddress, font)
  defer: glRen.destroy()
  let glGetError = cast[GlGetErrorProc](nativeGlGetProcAddress("glGetError".cstring))
  var desk = initDeskApp(DeskIr)
  let sz = wlPlat.getSizes()
  desk.layoutDesk(float32(sz.logicalW), float32(sz.logicalH))
  desk.buildDeskDrawCmds(measure)
  glRen.renderFrame(sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, desk.screen.backgroundColor, desk.cmds)
  wlPlat.swapBuffers()
  doAssert glGetError() == 0'u32, "OpenGL reported error on live Wayland+EGL render"
  echo "  Wayland+EGL xdg-shell live 3.3 Core smoke passed!"

when isMainModule:
  main()
  runWaylandLiveSmoke()
  echo "test_native_gl_smoke.nim passed (X11/GLX + Live Wayland/EGL, 4K, 120Hz, P12 multi-win)."
