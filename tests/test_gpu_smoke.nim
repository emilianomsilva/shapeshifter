## Live SDL2 + OpenGL 3.3 Core + stb_truetype GPU smoke test.
## Opens a real GL 3.3 window, renders ui/main.html (from tests/fixtures/main.ssir.json)
## with Portuguese UTF-8 labels ("Exportar", "Configurações", "Ação"),
## verifies GL error == 0 and non-background rendered pixels via glReadPixels,
## exercises cursor/IME/clipboard helpers, and cleans up with zero leaks.

import std/[json, os, tables]
import contracts/[draw_cmd, events]
import core/[anchor_solver, animator, draw_builder, flex_solver, i18n, ir_loader, overlay]
import backends/[font_stb, gl_loader, platform_sdl, render_gl, render_software]
import ./mocks/mock_backends
import ./repo_root_helper

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

type
  GlGetErrorProc = proc (): GlEnum {.cdecl.}
  GlReadPixelsProc = proc (x, y: GlInt; w, h: GlSizei; format, kind: GlEnum;
                           data: pointer) {.cdecl.}

proc main() =
  ensureRepoRoot()
  let showWindow = "--show" in commandLineParams()
  var screen = parseScreenIr(readFile("tests/fixtures/main.ssir.json"))
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)

  var store = initI18nStore()
  registerCatalog(store, parseLocaleCatalog(readFile("locales/en-US.json")))
  registerCatalog(store, parseLocaleCatalog(readFile("locales/pt-BR.json")))
  store.activeLocale = "pt-BR"
  applyLocale(screen, store)

  var listRows = initTable[string, seq[string]]()
  listRows["itemList"] = @[
    "001 - Ação Principal (€100)",
    "002 - Coração do Sistema",
    "003 - Über Optimization",
    "004 - Configurações Avançadas"
  ]
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id == "itemList":
      screen.nodes[i].list.itemCount = int32(listRows["itemList"].len)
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
    hoveredId: "btnExport", focusedId: "searchBox", caretVisible: true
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
  # Sample center of top-right btnExport (logical y=26 -> GL bottom-left y = drawableH - 26*dpi)
  let dpi = float32(sizes.drawableW) / float32(sizes.logicalW)
  let sampleX = GlInt(float32(sizes.logicalW - 60) * dpi)
  let sampleY = GlInt(float32(sizes.logicalH - 26) * dpi)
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

  # Verify Phase 7 GPU shaders match CPU software renderer pixels on test_phase7_visuals_v2
  let suite = parseJson(readFile("spec/conformance/test_phase7_visuals_v2.json"))
  var v2Screen = parseScreenIrJson(suite["screen"])
  const TinyPngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR42mP8z8Dwn4EIwDiqBgAACRcD/58wL2wAAAAASUVORK5CYII="
  for i in 0 .. v2Screen.images.high:
    if v2Screen.images[i].id == "badgePng":
      v2Screen.images[i].dataBase64 = TinyPngB64
  resolveAnchors(v2Screen, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.registerImages(v2Screen.images)
  var v2Rows = initTable[string, seq[string]]()
  v2Rows["customList"] = @["Alpha", "Beta", "Gamma", "Delta"]
  for i in 0 .. v2Screen.nodes.high:
    if v2Screen.nodes[i].id == "customList":
      v2Screen.nodes[i].list.itemCount = 4'i32
  var v2Cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(v2Screen, UiInputState(), v2Rows, makeMockTextMeasurer(), v2Cmds)
  renderer.renderFrame(sizes.logicalW, sizes.logicalH,
                       sizes.drawableW, sizes.drawableH,
                       v2Screen.backgroundColor, v2Cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Phase 7 v2 renderFrame"

  let cpuFont = initFontEngine(EmbeddedFont)
  let cpuSurf = renderToRgba(sizes.logicalW, sizes.logicalH, v2Screen.backgroundColor,
                             v2Cmds, cpuFont, v2Screen.images)
  for pt in [(41'i32, 100'i32), (180'i32, 100'i32), (392'i32, 80'i32)]:
    var gpuPx: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
    glReadPixels(GlInt(float32(pt[0]) * dpi), GlInt(float32(sizes.logicalH - pt[1]) * dpi),
                 1, 1, 0x1908'u32, GlUnsignedByte, addr gpuPx[0])
    let off = (int(pt[1]) * int(cpuSurf.width) + int(pt[0])) * 4
    for ch in 0 .. 2:
      doAssert abs(int(gpuPx[ch]) - int(cpuSurf.rgba[off + ch])) <= 12,
        "GPU vs CPU pixel mismatch at (" & $pt[0] & "," & $pt[1] & ")"

  # Verify Phase 8 transitions, keyframes & open modal overlay render cleanly on GPU
  let p8Suite = parseJson(readFile("spec/conformance/test_phase8_animation_and_overlay_v2.json"))
  var p8Screen = parseScreenIrJson(p8Suite["screen"])
  resolveAnchors(p8Screen, float32(sizes.logicalW), float32(sizes.logicalH))
  var p8Ov = initOverlays(p8Screen)
  var p8Anim = initAnimator(p8Screen, p8Ov.openIds)
  var p8Input = UiInputState()
  var p8Evs: seq[UiEvent] = @[]
  openOverlay(p8Ov, p8Screen.nodes, "settingsModal", p8Input, p8Evs)
  stepAnimations(p8Anim, p8Screen, p8Input, p8Ov.openIds, 0.25'f32)
  var p8Cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(p8Screen, p8Input, initTable[string, seq[string]](), p8Anim, p8Ov,
                     makeMockTextMeasurer(), p8Cmds, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       p8Screen.backgroundColor, p8Cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Phase 8 renderFrame"
  var modalPx: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
  glReadPixels(GlInt(450.0'f32 * dpi), GlInt(float32(sizes.logicalH - 280) * dpi),
               1, 1, 0x1908'u32, GlUnsignedByte, addr modalPx[0])
  doAssert modalPx[2] > 30'u8, "Expected rendered Phase 8 modal surface pixel"

  # Verify Phase 9 richText + multi-line textArea + SVG + gradient render on GL 3.3 Core
  let p9Ir = readFile("tests/fixtures/showcase_phase9.ssir.json")
  var p9Screen = parseScreenIr(p9Ir)
  resolveAnchors(p9Screen, float32(sizes.logicalW), float32(sizes.logicalH))
  var p9Ov = initOverlays(p9Screen)
  var p9Anim = initAnimator(p9Screen, p9Ov.openIds)
  var p9Cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(p9Screen, UiInputState(focusedId: "notesEditor", caretVisible: true),
                     initTable[string, seq[string]](), p9Anim, p9Ov,
                     measure, p9Cmds, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       p9Screen.backgroundColor, p9Cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Phase 9 showcase renderFrame"

  # Verify Phase 10 KubePulse Hybrid Flexbox + Grid + @media reflow renders cleanly on GL 3.3 Core
  let p10Ir = readFile("tests/fixtures/cloud_pipeline_p10.ssir.json")
  var p10Screen = parseScreenIr(p10Ir)
  resolveHybridLayout(p10Screen, 1100.0'f32, 720.0'f32)
  var p10Ov = initOverlays(p10Screen)
  var p10Anim = initAnimator(p10Screen, p10Ov.openIds)
  var p10Cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(p10Screen, UiInputState(), initTable[string, seq[string]](), p10Anim, p10Ov,
                     measure, p10Cmds, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       p10Screen.backgroundColor, p10Cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Phase 10 desktop renderFrame"
  resolveHybridLayout(p10Screen, 680.0'f32, 720.0'f32)
  buildFrameDrawCmds(p10Screen, UiInputState(), initTable[string, seq[string]](), p10Anim, p10Ov,
                     measure, p10Cmds, float32(sizes.logicalW), float32(sizes.logicalH))
  renderer.renderFrame(sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                       p10Screen.backgroundColor, p10Cmds)
  doAssert glGetError() == 0'u32, "OpenGL reported error during Phase 10 mobile @media renderFrame"

  echo "test_gpu_smoke.nim passed (GL 3.3 Core v1+v2+p8+p9+p10 shaders, CPU-vs-GPU parity, stb_truetype, SDL2 HiDPI)."

when isMainModule:
  main()
