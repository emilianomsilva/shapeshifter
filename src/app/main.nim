## Flagship Shapeshifter Studio Native Desktop App (-nim MVP).
## Layer 4 (app): wires contracts, core, backends (SDL2 reference path), and embedded assets.

import std/[os, times]
import contracts/events
import core/[animator, draw_builder, flex_solver, overlay]
import backends/[platform_sdl, render_gl]
import ./[bootstrap, demo_state]

const
  EmbeddedIr = staticRead("../../build/main.ssir.json")
  EmbeddedLocaleEn = staticRead("../../locales/en-US.json")
  EmbeddedLocalePt = staticRead("../../locales/pt-BR.json")
  IrPath = "build/main.ssir.json"

proc currentIr(): string =
  ## Prefer the on-disk IR so `nimble extract` output can be hot-reloaded;
  ## the compiled-in copy is the fallback for installed binaries.
  if fileExists(IrPath): readFile(IrPath) else: EmbeddedIr

proc irMtime(): Time =
  if fileExists(IrPath): getLastModificationTime(IrPath) else: Time()

proc runApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let measure = boot.measure
  var app = initDemoApp(currentIr(), EmbeddedLocaleEn, EmbeddedLocalePt)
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
  var lastIrMtime = irMtime()

  while true:
    ## Hot reload: re-extract (nimble extract) rewrites build/main.ssir.json;
    ## pick it up without restarting the app (hot-restart semantics).
    let mt = irMtime()
    if mt != lastIrMtime:
      lastIrMtime = mt
      try:
        app = initDemoApp(readFile(IrPath), EmbeddedLocaleEn, EmbeddedLocalePt)
        if prevW > 0'i32 and prevH > 0'i32:
          resolveHybridLayout(app.screen, float32(prevW), float32(prevH))
        renderer.registerImages(app.screen.images)
        plat.setWindowTitle(app.currentWindowTitle())
        needsRedraw = true
        echo "[hot] reloaded ", IrPath
      except CatchableError as e:
        echo "[hot] reload failed: ", e.msg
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
