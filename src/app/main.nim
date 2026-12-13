## Flagship Shapeshifter Studio Native Desktop App (-nim MVP).
## Layer 4 (app): wires contracts, core, backends, and embedded assets.

import contracts/events
import core/[animator, draw_builder, flex_solver, overlay]
import backends/[font_stb, font_system, icon_system, platform_sdl, render_gl]
import ./demo_state

const
  EmbeddedIr = staticRead("../../build/main.ssir.json")
  EmbeddedLocaleEn = staticRead("../../locales/en-US.json")
  EmbeddedLocalePt = staticRead("../../locales/pt-BR.json")
  EmbeddedInterRegular = staticRead("../vendor/fonts/Inter-Regular.ttf")
  InterBold = staticRead("../vendor/fonts/Inter-Bold.otf")

proc runApp() =
  let font = initFontEngine(EmbeddedInterRegular, InterBold)
  # Embedded weights first (no primary), then system fonts may become primary; icon font fallback.
  discard registerEmbeddedInterWeights(font)
  discard registerSystemFonts(font, preferredUiFamilies())
  discard registerSystemIconFont(font)
  let measure = font.makeTextMeasurer()
  var app = initDemoApp(EmbeddedIr, EmbeddedLocaleEn, EmbeddedLocalePt)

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
      prevW = sizes.logicalW
      prevH = sizes.logicalH
      resolveHybridLayout(app.screen, float32(sizes.logicalW), float32(sizes.logicalH))
      needsRedraw = true

    if needsRedraw:
      buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                         measure, app.cmds, float32(sizes.logicalW), float32(sizes.logicalH))
      renderer.renderFrame(
        sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
        app.screen.backgroundColor, app.cmds
      )
      plat.swapBuffers()
      needsRedraw = false

    let timeoutMs =
      if hasActiveAnimations(app.animator): 16'i32
      elif hasPendingTooltip(app.screen, app.overlays): 50'i32
      elif app.input.focusedId.len > 0: 100'i32
      else: 500'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break

    let step = stepAppFrame(app, keyEv, clipboard, measure, dt)
    if step.localeChanged:
      plat.setWindowTitle(app.currentWindowTitle())
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)
    if hadInput or step.needsRedraw:
      needsRedraw = true

when isMainModule:
  runApp()
