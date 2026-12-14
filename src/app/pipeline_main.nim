## Phase 10 Interactive Hybrid Dynamic Layout Native App (-nim).
## Layer 4 (app): wires SDL2 HiDPI window (reference SDL2 path), OpenGL 3.3 Core, and KubePulse Flexbox/Grid/@media Inspector.

import contracts/events
import core/[animator, draw_builder, overlay]
import backends/[platform_sdl, render_gl]
import ./[bootstrap, pipeline_state]

const
  PipelineIr = staticRead("../../build/cloud_pipeline_p10.ssir.json")
  LocaleEn = staticRead("../../locales/en-US.json")

proc runPipelineApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let measure = boot.measure
  var app = initPipelineApp(PipelineIr, LocaleEn)
  app.animator.reducedMotion = boot.appearance.reducedMotion
  registerAppIcons(app.screen)

  let plat = initPlatformWindow(
    title = app.screen.title,
    width = int32(app.screen.refW1),
    height = int32(app.screen.refH1),
    minW = 480'i32,
    minH = 520'i32,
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
      app.applyStateAndReflow(float32(sizes.logicalW), float32(sizes.logicalH))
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

    let postSizes = plat.getSizes()
    if postSizes.logicalW != prevW or postSizes.logicalH != prevH:
      prevW = postSizes.logicalW; prevH = postSizes.logicalH
      app.applyStateAndReflow(float32(postSizes.logicalW), float32(postSizes.logicalH))
      needsRedraw = true
    let stepped = stepPipelineFrame(app, keyEv, clipboard, measure, dt,
                                    float32(postSizes.logicalW), float32(postSizes.logicalH))
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)
    if hadInput or stepped:
      needsRedraw = true

when isMainModule:
  runPipelineApp()
