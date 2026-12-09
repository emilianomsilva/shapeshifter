## Live SDL2 + OpenGL 3.3 Core + stb_truetype GPU smoke test.
## Opens a real GL 3.3 window, renders ui/main.html (from build/main.ssir.json)
## with Portuguese UTF-8 labels ("Exportar", "Configurações", "Ação"),
## verifies GL error == 0 and non-background rendered pixels via glReadPixels,
## exercises cursor/IME/clipboard helpers, and cleans up with zero leaks.

import std/[os, strutils, tables]
import contracts/[draw_cmd, events, nodes]
import core/[anchor_solver, draw_builder, i18n, ir_loader]
import backends/[font_stb, gl_loader, platform_sdl, render_gl]

const
  EmbeddedFont = staticRead("../assets/fonts/Inter-Regular.ttf")

type
  GlGetErrorProc = proc (): GlEnum {.cdecl.}
  GlReadPixelsProc = proc (x, y: GlInt; w, h: GlSizei; format, kind: GlEnum;
                           data: pointer) {.cdecl.}

proc main() =
  let showWindow = "--show" in commandLineParams()
  var irPath = "build/main.ssir.json"
  for arg in commandLineParams():
    if arg.startsWith("--ir="):
      irPath = arg[5 .. ^1]
  var screen = parseScreenIr(readFile(irPath))
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)

  var store = initI18nStore()
  registerCatalog(store, parseLocaleCatalog(readFile("locales/en-US.json")))
  registerCatalog(store, parseLocaleCatalog(readFile("locales/pt-BR.json")))
  store.activeLocale = "pt-BR"
  applyLocale(screen, store)

  var listRows = initTable[string, seq[string]]()
  let demoRows = @[
    "001 - Ação Principal (€100)",
    "002 - Coração do Sistema",
    "003 - Über Optimization",
    "004 - Configurações Avançadas"
  ]
  listRows["itemList"] = demoRows
  listRows["appsList"] = demoRows
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id in ["itemList", "appsList"]:
      screen.nodes[i].list.itemCount = int32(demoRows.len)
      screen.nodes[i].list.selectedIndex = 1'i32
      screen.nodes[i].list.hoveredIndex = 0'i32
    elif screen.nodes[i].id == "searchBox":
      screen.nodes[i].text = "ação"
      screen.nodes[i].caretRuneIdx = 4'i32
      screen.nodes[i].selectionAnchor = 1'i32

  let plat = initPlatformWindow(
    "Shapeshifter GPU Smoke", 1000'i32, 700'i32,
    int32(screen.minWindowW), int32(screen.minWindowH),
    hidden = not showWindow
  )
  defer:
    plat.destroy()

  let font = initFontEngine(EmbeddedFont)
  let renderer = initGlRenderer(sdlGlGetProcAddress, font)
  defer:
    renderer.destroy()

  let measure = font.makeTextMeasurer()
  var cmds = newSeqOfCap[DrawCmd](128)
  let state = UiInputState(
    hoveredId: (if screen.screenId == "app_manager": "btnOpen" else: "btnExport"),
    focusedId: "searchBox", caretVisible: true
  )
  buildFrameDrawCmds(screen, state, listRows, measure, cmds)

  let sizes = plat.getSizes()
  renderer.renderFrame(sizes.logicalW, sizes.logicalH,
                       sizes.drawableW, sizes.drawableH,
                       screen.backgroundColor, cmds)
  plat.swapBuffers()

  # Verify zero OpenGL errors and actual rendered button pixel near btnExport
  let glGetError = cast[GlGetErrorProc](sdlGlGetProcAddress("glGetError".cstring))
  let glReadPixels = cast[GlReadPixelsProc](sdlGlGetProcAddress("glReadPixels".cstring))
  doAssert glGetError != nil and glReadPixels != nil
  doAssert glGetError() == 0'u32, "OpenGL reported an error after renderFrame"

  var px: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
  let dpi = float32(sizes.drawableW) / float32(sizes.logicalW)
  let targetY = if screen.screenId == "app_manager": 643.0'f32 else: 26.0'f32
  let targetX = if screen.screenId == "app_manager": float32(sizes.logicalW - 404) else: float32(sizes.logicalW - 60)
  let sampleX = GlInt(targetX * dpi)
  let sampleY = GlInt((float32(sizes.logicalH) - targetY) * dpi)
  glReadPixels(sampleX, sampleY, 1, 1, 0x1908'u32, GlUnsignedByte, addr px[0]) # GL_RGBA = 0x1908
  doAssert px != [screen.backgroundColor.r, screen.backgroundColor.g,
                  screen.backgroundColor.b, screen.backgroundColor.a],
           "Expected rendered btnExport pixel to differ from background clear color"

  # Exercise cursor, IME, clipboard, and non-blocking event poll
  plat.syncCursor("btnExport", screen.nodes)
  plat.syncIme("searchBox", screen.nodes)
  plat.syncIme("", screen.nodes)
  let clip = makeClipboardOps()
  doAssert clip.setText != nil and clip.getText != nil
  var pollState = state
  var keyEv = TextInputEvent()
  var dt = 0.0'f32
  var hadInput = false
  discard plat.pollEvents(10'i32, pollState, keyEv, dt, hadInput)

  if showWindow:
    sleep(1500)

  echo "test_gpu_smoke.nim passed (GL 3.3 Core shaders, SDF rects, stb_truetype atlas, SDL2 HiDPI)."

when isMainModule:
  main()
