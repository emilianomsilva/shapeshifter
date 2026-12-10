## Phase 11 Zero-SDL2 Native X11 + OpenGL 3.3 Core + Vulkan GPU Smoke Test.
## Links ZERO SDL2; opens native X11 window via platform_native, renders AetherVault across
## desktop (1140x740) and mobile (720x700), drags scrollbar, checks glGetError == 0 & glReadPixels.

import contracts/events
import core/[draw_builder, flex_solver, interaction]
import backends/[font_stb, gl_loader, platform_native, render_gl, render_vulkan]
import app/[desk_state, vault_state]

const
  VaultIr = staticRead("../build/media_vault_p11.ssir.json")
  DeskIr = staticRead("../build/quant_desk_p12.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  EmbeddedFont = staticRead("../assets/fonts/Inter-Regular.ttf")

type
  GlGetErrorProc = proc (): GlEnum {.cdecl.}
  GlReadPixelsProc = proc (x, y: GlInt; w, h: GlSizei; format, kind: GlEnum; data: pointer) {.cdecl.}

proc main() =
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

  # Phase 12 Quant Desk + Inspector HUD + secondary GLX window smoke check
  var desk = initDeskApp(DeskIr)
  desk.layoutDesk(float32(sizes.logicalW), float32(sizes.logicalH))
  desk.toggleDetachRisk()
  desk.toggleInspector()
  desk.buildDeskDrawCmds(measure)
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       desk.screen.backgroundColor, desk.cmds)
  doAssert glGetError() == 0'u32
  when defined(linux) or defined(bsd):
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

  echo "test_native_gl_smoke.nim passed (Zero-SDL2 X11+GLX 3.3 Core, Vulkan probe, scrollbar drag, mobile reflow, P12 multi-win)."

when isMainModule:
  main()
