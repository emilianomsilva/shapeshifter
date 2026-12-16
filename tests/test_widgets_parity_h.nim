## Wave H wiring tests: hybrid demo icon buttons (iconButton/wkButton via
## fallbackIconButton) end-to-end clicks, plus system/embedded font wiring
## smoke (initFontEngine with a real bold face, embedded Inter weights, and
## preferred system families). Hybrid setup mirrors test_widgets.nim.

import contracts/[events, i18n_types, nodes]
import core/interaction
import backends/[font_stb, font_system, icon_system]
import app/hybrid_state
import ./mocks/mock_backends

const
  HybridScreenJson = staticRead("./fixtures/hybrid_widgets_p14.ssir.json")
  MainScreenJson = staticRead("./fixtures/main.ssir.json")
  EnCatalogJson = staticRead("../locales/en-US.json")
  PtCatalogJson = staticRead("../locales/pt-BR.json")
  InterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
  InterBoldOTF = staticRead("../src/vendor/fonts/Inter-Bold.otf")

proc clickHybridNode(app: var HybridApp; meas: TextMeasurer; clip: ClipboardOps;
                     id: string) =
  ## Press+release at the node rect center, mirroring the test_widgets
  ## hybrid click pattern (stepHybridFrame runs updateInteraction inside).
  let idx = findNodeIndex(app.screen.nodes, id)
  doAssert idx >= 0, "clickHybridNode: node not found: " & id
  let r = app.screen.nodes[idx].rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  app.input.mouseDown = true
  app.input.mouseJustPressed = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip,
                          0.016'f32, meas)
  app.input.mouseDown = false
  app.input.mouseJustPressed = false
  app.input.mouseJustReleased = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip,
                          0.016'f32, meas)
  app.input.mouseJustReleased = false

proc testHybridIconButtons() =
  let meas = makeMockTextMeasurer()
  let clip = makeMockClipboard().ops
  var app = initHybridApp(HybridScreenJson, MainScreenJson, EnCatalogJson,
                          PtCatalogJson, meas)
  app.applyHybridRebuild(1100.0'f32, 720.0'f32, meas)

  let searchIdx = findNodeIndex(app.screen.nodes, "wIconSearch")
  doAssert searchIdx >= 0, "wIconSearch node missing"
  doAssert app.screen.nodes[searchIdx].kind == nkButton,
    "wIconSearch kind=" & $app.screen.nodes[searchIdx].kind
  doAssert app.screen.nodes[searchIdx].svgPaths.len > 0,
    "wIconSearch svgPaths=" & $app.screen.nodes[searchIdx].svgPaths.len
  doAssert app.screen.nodes[searchIdx].a11yLabel == "Search",
    "wIconSearch a11yLabel=" & app.screen.nodes[searchIdx].a11yLabel

  let settingsIdx = findNodeIndex(app.screen.nodes, "wIconSettings")
  doAssert settingsIdx >= 0, "wIconSettings node missing"
  doAssert app.screen.nodes[settingsIdx].kind == nkButton,
    "wIconSettings kind=" & $app.screen.nodes[settingsIdx].kind
  doAssert app.screen.nodes[settingsIdx].svgPaths.len > 0,
    "wIconSettings svgPaths=" & $app.screen.nodes[settingsIdx].svgPaths.len
  doAssert app.screen.nodes[settingsIdx].a11yLabel == "Settings",
    "wIconSettings a11yLabel=" & app.screen.nodes[settingsIdx].a11yLabel

  doAssert not app.useLight, "hybrid app starts in dark theme"
  clickHybridNode(app, meas, clip, "wIconSearch")
  doAssert app.statusText == "Search: type in the filter box",
    "search statusText=" & app.statusText

  clickHybridNode(app, meas, clip, "wIconSettings")
  doAssert app.useLight, "wIconSettings must toggle theme like btnThemeToggle"
  doAssert app.statusText == "Settings: theme light",
    "settings statusText=" & app.statusText

proc testFontWiringSmoke() =
  let eng = initFontEngine(InterRegular, InterBoldOTF)
  discard registerEmbeddedInterWeights(eng)
  discard registerSystemFonts(eng, preferredUiFamilies())
  discard registerSystemIconFont(eng)
  let measure = eng.makeTextMeasurer()
  let hello400 = measure("Hello", 16.0'f32, 400'i32)
  let hello700 = measure("Hello", 16.0'f32, 700'i32)
  let acao400 = measure("ação", 16.0'f32, 400'i32)
  let acao700 = measure("ação", 16.0'f32, 700'i32)
  doAssert hello400 > 0.0'f32,
    "Hello400=" & $hello400 & " Hello700=" & $hello700
  doAssert hello700 > 0.0'f32,
    "Hello400=" & $hello400 & " Hello700=" & $hello700
  doAssert acao400 > 0.0'f32,
    "acao400=" & $acao400 & " acao700=" & $acao700
  doAssert acao700 > 0.0'f32,
    "acao400=" & $acao400 & " acao700=" & $acao700
  echo "  parity_h font measures: Hello400=", hello400, " Hello700=", hello700,
       " acao400=", acao400, " acao700=", acao700

proc runWidgetsParityHTests*() =
  testHybridIconButtons()
  testFontWiringSmoke()
  echo "test_widgets_parity_h.nim passed (hybrid icon buttons nkButton/svgPaths/a11y + search/settings clicks, font wiring smoke Hello/acão at 400/700)."

when isMainModule:
  runWidgetsParityHTests()
