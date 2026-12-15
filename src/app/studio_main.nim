## Native Zero-SDL2 Studio App: Formatted Tables, Form Widgets, PixiJS 2D & Three.js 3D.
## Layer 4 (app): runs at up to 120Hz via Wayland/X11/Win32/Cocoa OpenGL 3.3 Core.

import std/times
import contracts/[events, geometry]
import backends/[platform_native, render_gl, render_gl_3d]
import ./[bootstrap, studio_state]

const
  StudioIr = staticRead("../../build/studio_3d_table_p13.ssir.json")

proc runStudioApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let measure = boot.measure
  var app = initStudioApp(StudioIr)
  if boot.appearance.reducedMotion:
    app.autoOrbit = false
  registerAppIcons(app.screen)

  let plat = initNativePlatform(
    title = app.screen.title,
    width = int32(app.screen.refW1), height = int32(app.screen.refH1),
    minW = 780'i32, minH = 520'i32, hidden = false
  )
  defer: plat.destroy()

  let ren2d = initGlRenderer(nativeGlGetProcAddress, font)
  defer: ren2d.destroy()
  ren2d.registerImages(app.screen.images)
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
      app.layoutStudio(float32(sz.logicalW), float32(sz.logicalH))
      needsRedraw = true

    if needsRedraw or app.autoOrbit or app.particles.len > 0:
      let t0 = epochTime()
      app.buildStudioDrawPasses(measure)
      ## Frame contract: 2D main -> 3D scene -> 2D overlay (Pixi stage +
      ## inspector) -> final encode blit (finishFrame). On encodeFinal all
      ## passes render into the same sRGB surface FBO before the single blit.
      ren2d.beginFrame(sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, app.screen.backgroundColor)
      ren2d.submitFrameCmds(app.cmds)
      let vp = app.viewportRect()
      let vpIn = Rect(x: vp.x + 2.0'f32, y: vp.y + 2.0'f32, w: max(1.0'f32, vp.w - 4.0'f32), h: max(1.0'f32, vp.h - 4.0'f32))
      let f3d = app.compileStudio3DFrame()
      ren3d.renderScene3D(f3d, sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH,
                          vpIn, ren2d.renderTargetFbo(), ren2d.linearOn)
      ren2d.renderOverlayPass(sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, app.overlayCmds)
      ren2d.finishFrame()
      plat.swapBuffers()
      let ms = float32((epochTime() - t0) * 1000.0)
      app.inspector.frameTimeMs = ms
      if ms > 0.05'f32: app.inspector.fpsEstimate = min(240'i32, int32(1000.0'f32 / ms))
      needsRedraw = false

    let timeoutMs = if app.autoOrbit or app.particles.len > 0 or app.input.mouseDown: 16'i32 else: 250'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break
    if plat.popF12Pressed():
      when not defined(release) or defined(shapeshifterInspector):
        app.inspector.enabled = not app.inspector.enabled
      needsRedraw = true
    if stepStudioFrame(app, keyEv, dt) or hadInput:
      needsRedraw = true
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)

when isMainModule:
  runStudioApp()
