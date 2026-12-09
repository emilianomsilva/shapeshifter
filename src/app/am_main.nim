## Native App Manager GUI binary (baked SolidJS UI + pure-Nim Linux collectors + SDL2/GL 3.3).
## Layer 4 (app): zero Python, zero WebView, zero stdio JSON subprocess bridge.

import std/[os, strutils]
import contracts/events
import core/[anchor_solver, draw_builder]
import backends/[font_stb, platform_sdl, render_gl]
import ./[am_actions, am_collectors, am_state]

const
  EmbeddedIr = staticRead("../../build/app_manager_solid.ssir.json")
  EmbeddedLocaleEn = staticRead("../../locales/app_manager/en-US.json")
  EmbeddedLocalePt = staticRead("../../locales/app_manager/pt-BR.json")
  EmbeddedInterRegular = staticRead("../../assets/fonts/Inter-Regular.ttf")

proc detectSystemLocale(): string =
  for envKey in ["LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"]:
    let val = getEnv(envKey).toLowerAscii()
    if val.len > 0:
      return if val.startsWith("pt"): "pt-BR" else: "en-US"
  result = "en-US"

proc runAppManager() =
  let font = initFontEngine(EmbeddedInterRegular, "")
  let measure = font.makeTextMeasurer()
  let backend = AppBackendOps(
    listApps: proc (): seq[ManagedApp] {.gcsafe.} = collectApps(),
    openApp: proc (app: ManagedApp) {.gcsafe.} = openManagedApp(app),
    removeApp: proc (app: ManagedApp) {.gcsafe.} = removeManagedApp(app),
    renameApp: proc (app: ManagedApp; newName: string): bool {.gcsafe.} = renameAppImage(app, newName),
    updateApp: proc (app: ManagedApp) {.gcsafe.} = updateAppImage(app)
  )
  let apps = collectApps()
  var st = initAppManagerState(
    EmbeddedIr, EmbeddedLocaleEn, EmbeddedLocalePt,
    apps, backend, detectSystemLocale()
  )

  let plat = initPlatformWindow(
    title = st.currentTitle(),
    width = int32(st.screen.refW1),
    height = int32(st.screen.refH1),
    minW = int32(st.screen.minWindowW),
    minH = int32(st.screen.minWindowH),
    hidden = false
  )
  defer: plat.destroy()

  let renderer = initGlRenderer(sdlGlGetProcAddress, font)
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
      resolveAnchors(st.screen, float32(sizes.logicalW), float32(sizes.logicalH))
      needsRedraw = true

    if needsRedraw:
      buildFrameDrawCmds(st.screen, st.input, st.listRows, measure, st.cmds)
      renderer.renderFrame(
        sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
        st.screen.backgroundColor, st.cmds
      )
      plat.swapBuffers()
      needsRedraw = false

    let timeoutMs = if st.input.focusedId.len > 0: 100'i32 else: 500'i32
    if not plat.pollEvents(timeoutMs, st.input, keyEv, dt, hadInput):
      break

    let step = stepAppManager(st, keyEv, clipboard, measure, dt)
    if step.localeChanged:
      plat.setWindowTitle(st.currentTitle())
    plat.syncCursor(st.input.hoveredId, st.screen.nodes)
    plat.syncIme(st.input.focusedId, st.screen.nodes)
    if hadInput or step.needsRedraw:
      needsRedraw = true

when isMainModule:
  runAppManager()
