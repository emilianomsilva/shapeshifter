## Phase 9 Interactive Visual Showcase Native App (-nim).
## Layer 4 (app): wires SDL2 HiDPI window (reference SDL2 path), OpenGL 3.3 Core, fallback Arabic/Mono glyphs, and Phase 9 core.

import std/os
import contracts/events
import core/[animator, draw_builder, flex_solver, overlay]
import backends/[font_stb, platform_sdl, render_gl]
import ./[bootstrap, showcase_state]

const
  ShowcaseIr = staticRead("../../build/showcase_phase9.ssir.json")
  LocaleEn = staticRead("../../locales/en-US.json")
  LocalePt = staticRead("../../locales/pt-BR.json")
  LocaleAr = staticRead("../../locales/ar-SA.json")

proc registerOptionalSystemFallbacks(font: FontEngine) =
  const Paths = [
    "/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
  ]
  for p in Paths:
    if fileExists(p):
      try: font.registerFallbackFontBytes(readFile(p))
      except CatchableError: discard

proc runShowcase() =
  let boot = initAppBootstrap()
  let font = boot.font
  font.registerOptionalSystemFallbacks()
  let measure = boot.measure
  var app = initShowcaseApp(ShowcaseIr, LocaleEn, LocalePt, LocaleAr)
  app.animator.reducedMotion = boot.appearance.reducedMotion
  registerAppIcons(app.screen)

  let plat = initPlatformWindow(
    title = app.currentWindowTitle(),
    width = int32(app.screen.refW1),
    height = int32(app.screen.refH1),
    minW = int32(app.screen.minWindowW),
    minH = int32(app.screen.minWindowH),
    hidden = false
  )
  defer: plat.destroy()

  let renderer = initGlRenderer(sdlGlGetProcAddress, font)
  renderer.registerImages(app.screen.images)
  defer: renderer.destroy()

  let clipboard = makeClipboardOps()
  var keyEv = TextInputEvent()
  var dt = 0.0'f32
  var hadInput = false
  var prevW = 0'i32
  var prevH = 0'i32
  var needsRedraw = true

  while true:
    let sizes = plat.getSizes()
    if sizes.logicalW != prevW or sizes.logicalH != prevH:
      prevW = sizes.logicalW; prevH = sizes.logicalH
      resolveHybridLayout(app.screen, float32(sizes.logicalW), float32(sizes.logicalH))
      needsRedraw = true

    if needsRedraw:
      buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                         measure, app.cmds, float32(sizes.logicalW), float32(sizes.logicalH))
      renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                           app.screen.backgroundColor, app.cmds)
      plat.swapBuffers()
      needsRedraw = false

    let timeoutMs =
      if hasActiveAnimations(app.animator): 16'i32
      elif hasPendingTooltip(app.screen, app.overlays): 50'i32
      elif app.input.focusedId.len > 0: 100'i32
      else: 500'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break

    let step = stepShowcaseFrame(app, keyEv, clipboard, measure, dt, float32(sizes.logicalW))
    if step.localeChanged:
      plat.setWindowTitle(app.currentWindowTitle())
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)
    if hadInput or step.needsRedraw:
      needsRedraw = true

when isMainModule:
  runShowcase()
