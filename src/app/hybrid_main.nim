## Native Zero-SDL2 Hybrid App: Baked HTML Shell + Live Flutter-Style Widget Viewport.
## Layer 4 (app): runs via Wayland/X11/Win32/Cocoa OpenGL 3.3 Core.

import contracts/events
import core/[animator, scene3d]
import backends/[platform_native, render_gl, render_gl_3d]
import ./[bootstrap, hybrid_state]

const
  HybridIr = staticRead("../../build/hybrid_widgets_p14.ssir.json")
  MainCardIr = staticRead("../../build/main.ssir.json")
  EnCat = staticRead("../../locales/en-US.json")
  PtCat = staticRead("../../locales/pt-BR.json")

proc runHybridApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let measure = boot.measure
  var app = initHybridApp(HybridIr, MainCardIr, EnCat, PtCat, measure, boot.metrics)
  app.animator.reducedMotion = boot.appearance.reducedMotion
  registerAppIcons(app.screen)

  let plat = initNativePlatform(
    title = app.screen.title,
    width = int32(app.screen.refW1), height = int32(app.screen.refH1),
    minW = 720'i32, minH = 480'i32, hidden = false
  )
  defer: plat.destroy()
  let clip = plat.makeClipboardOps()
  app.termOps = makeTerminalOps() ## ADR-011 embedded terminal PTY service
  let ren = initGlRenderer(nativeGlGetProcAddress, font)
  defer: ren.destroy()
  ren.registerImages(app.screen.images)
  let ren3d = initGl3DRenderer(nativeGlGetProcAddress)
  defer: ren3d.destroy()

  var keyEv = TextInputEvent()
  var dt = 0.016'f32
  var hadInput = false
  var prevW = 0'i32; var prevH = 0'i32
  var needsRedraw = true

  while true:
    let sz = plat.getSizes()
    if sz.logicalW != prevW or sz.logicalH != prevH:
      prevW = sz.logicalW; prevH = sz.logicalH
      app.applyHybridRebuild(float32(sz.logicalW), float32(sz.logicalH), measure)
      needsRedraw = true

    if needsRedraw:
      app.buildHybridDrawCmds(measure)
      ## Frame contract: 2D main -> 3D scenes -> 2D overlay -> final encode blit
      ## (finishFrame). On encodeFinal all passes land in the same sRGB surface FBO.
      ren.beginFrame(sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, app.activeTheme().bgApp)
      ren.submitFrameCmds(app.cmds)
      let targetFbo = ren.renderTargetFbo()
      for vp in collectScene3DViewports(app.screen.nodes):
        ren3d.renderScene3D(vp.frame, sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH,
                            vp.rect, targetFbo, ren.linearOn)
      if app.overlayCmds.len > 0:
        ren.renderOverlayPass(sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, app.overlayCmds)
      ren.finishFrame()
      plat.swapBuffers()
      needsRedraw = false

    ## AUDIT #15: sleep in the platform poll when idle (no animations, no
    ## caret blink pending) instead of a fixed 16ms busy-spin.
    let timeoutMs = if hasActiveAnimations(app.animator) or
                       (app.input.focusedId.len > 0 and app.input.caretVisible): 16'i32
                    else: 250'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break
    let szNow = plat.getSizes()
    if szNow.logicalW != prevW or szNow.logicalH != prevH:
      prevW = szNow.logicalW; prevH = szNow.logicalH
      app.applyHybridRebuild(float32(szNow.logicalW), float32(szNow.logicalH), measure)
      needsRedraw = true
    if stepHybridFrame(app, float32(szNow.logicalW), float32(szNow.logicalH), keyEv, clip, dt, measure) or hadInput:
      needsRedraw = true
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)

when isMainModule:
  runHybridApp()
