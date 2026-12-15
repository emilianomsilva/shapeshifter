## Headless unit & Phase 5 stress tests for CLI and MVP Demo App.

import std/[json, math, os, strutils, tables]
import contracts/[events, target_types]
import core/[anchor_solver, interaction]
import cli/[cli_platform, shapeshifter_cli]
import extractor/[extract_options, extractor_main]
import app/demo_state
import ./mocks/mock_backends

const
  EmbeddedIr = staticRead("./fixtures/main.ssir.json")
  EmbeddedLocaleEn = staticRead("../locales/en-US.json")
  EmbeddedLocalePt = staticRead("../locales/pt-BR.json")

proc clickNode(app: var DemoApp; id: string; measure = makeMockTextMeasurer();
               clipboard = makeMockClipboard().ops): tuple[localeChanged, needsRedraw: bool] =
  let idx = findNodeIndex(app.screen.nodes, id)
  doAssert idx >= 0, "Missing node id: " & id
  let r = app.screen.nodes[idx].rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  app.input.wheelDeltaY = 0.0'f32
  app.input.mouseJustPressed = true
  app.input.mouseDown = true
  app.input.mouseJustReleased = false
  discard stepAppFrame(app, TextInputEvent(), clipboard, measure, 0.016'f32)
  app.input.mouseJustPressed = false
  app.input.mouseDown = false
  app.input.mouseJustReleased = true
  result = stepAppFrame(app, TextInputEvent(), clipboard, measure, 0.016'f32)
  app.input.mouseJustReleased = false

proc testCliCommands() =
  doAssert runCli(@["--help"]) == 0
  doAssert runCli(@["-h"]) == 0
  doAssert runCli(@["validate", "tests/fixtures/main.ssir.json"]) == 0 # committed fixture: clean-checkout gate (Phase 20 audit C1)
  doAssert runCli(@["validate", "build/nonexistent_screen.ssir.json"]) == 1
  doAssert runCli(@["build", "-rust"]) == 2
  doAssert runCli(@["check", "--target=odin"]) == 2
  doAssert runCli(@["build", "-zig"]) == 2
  doAssert runCli(@["check", "-go"]) == 2
  doAssert runCli(@["build", "-py"]) == 2
  doAssert runCli(@["check", "-c"]) == 2
  doAssert runCli(@["widgets"]) == 0
  doAssert runCli(@["widgets", "--json"]) == 0
  doAssert runCli(@["widgets", "--bogus"]) == 1
  doAssert runCli(@["nonexistentSubcommand"]) == 1

  let (okNim, lNim) = parseTargetLang("-nim")
  doAssert okNim and lNim == tlNim
  let (okRust, lRust) = parseTargetLang("rust")
  doAssert okRust and lRust == tlRust
  let (okBad, _) = parseTargetLang("unknownlang")
  doAssert not okBad

proc testCliConsistency() =
  let nimble = readFile("shapeshifter.nimble")
  var expectedVersion = ""
  for line in nimble.splitLines():
    let stripped = line.strip()
    if stripped.startsWith("version"):
      let parts = stripped.split("=")
      if parts.len >= 2:
        expectedVersion = parts[1].strip().strip(chars = {'"', '\''})
        break
  doAssert expectedVersion.len > 0 and ShapeshifterVersion == expectedVersion
  doAssert resolveRepoHome() == getCurrentDir()
  let cliSource = readFile("src/cli/shapeshifter_cli.nim")
  doAssert "Core quality gate" in cliSource
  doAssert "mirrors nimble gate" notin cliSource

  let parsed = parseExtractArgs(@[
    "in.html", "-o", "out.json", "--theme-out", "theme.json",
    "--browser", "/bin/chrome", "--w1", "1000", "--h1:700",
    "--w2=1200", "--h2=800", "--port=0", "--timeout", "5000"
  ])
  doAssert parsed.ok and not parsed.help
  doAssert parsed.opts.inputHtml == "in.html" and parsed.opts.outputIr == "out.json"
  doAssert parsed.opts.themeOut == "theme.json" and parsed.opts.browserPath == "/bin/chrome"
  doAssert parsed.opts.w1 == 1000 and parsed.opts.h1 == 700
  doAssert parsed.opts.w2 == 1200 and parsed.opts.h2 == 800
  doAssert parsed.opts.port == 0 and parsed.opts.timeoutMs == 5000
  let parsedEq = parseExtractArgs(@[
    "in.html", "--out=out2.json", "--theme-out=theme2.json", "--browser=/bin/chrome2"
  ])
  doAssert parsedEq.ok and parsedEq.opts.themeOut == "theme2.json"
  doAssert parsedEq.opts.browserPath == "/bin/chrome2"
  doAssert parseExtractArgs(@["-h"]).help
  doAssert parseExtractArgs(@["in.html", "-o:out3.json"]).opts.outputIr == "out3.json"

  for bad in [
    @["in.html", "--port=-1"], @["in.html", "--port=65536"],
    @["in.html", "--timeout=0"], @["in.html", "--timeout=-5"],
    @["in.html", "--w1=abc"], @["in.html", "--w1"],
    @["in.html", "--w1=1000", "--w2=1000"],
    @["in.html", "--h1=700", "--h2=700"],
    @["in.html", "--out="], @["in.html", "--theme-out="],
    @["in.html", "--bogus"], @[]
  ]:
    doAssert not parseExtractArgs(bad).ok, "Expected rejection for " & $bad

  doAssert runCli(@["extract"]) == 1
  doAssert runCli(@["extract", "--help"]) == 0
  doAssert runCli(@["extract", "ui/main.html", "--timeout=0"]) == 1
  doAssert runCli(@["extract", "ui/main.html", "--port=-1"]) == 1
  doAssert runCli(@["extract", "ui/main.html", "--w1=bogus"]) == 1
  doAssert runCli(@["extract", "ui/main.html", "--bogus"]) == 1
  doAssert runCli(@["extract", "ui/main.html", "--out="]) == 1

  let themeFile = getTempDir() / ("ss_theme_out_test_" & $getCurrentProcessId() & ".json")
  defer:
    if fileExists(themeFile): removeFile(themeFile)
  doAssert not writeThemeOutput(themeFile, %*{"schemaVersion": "2.0.0"})
  doAssert not fileExists(themeFile)
  doAssert writeThemeOutput(themeFile, %*{
    "themeTokens": {"accent": {"r": 59, "g": 130, "b": 246, "a": 255}}
  })
  doAssert fileExists(themeFile)
  doAssert parseJson(readFile(themeFile))["themeTokens"]["accent"]["r"].getInt() == 59

proc testWidgetsCatalogOutput() =
  let raw = readFile("spec/widgets_catalog.json")
  let doc = parseJson(raw)
  doAssert doc["groups"].len == 5
  for token in ["constrainedBox(", "aspectRatio(", "fittedBox(", "fractionallySized(",
                "overflowBox(", "offstage(", "baselineBox(", "intrinsicWidthBox(",
                "intrinsicHeightBox(", "paddingBox(", "imageBox(", "toolTip(",
                "snapshotHost(id, kind, loading, content, error)",
                "textArea(id, text, placeholder, placeholderI18nKey, showLineNumbers"]:
    doAssert token in raw, "widgets catalog missing " & token
  doAssert runCli(@["widgets", "--json"]) == 0
  doAssert runCli(@["widgets"]) == 0

proc testDemoAppAndStress() =
  let measure = makeMockTextMeasurer()
  let (clipOps, clipState) = makeMockClipboard()
  var app = initDemoApp(EmbeddedIr, EmbeddedLocaleEn, EmbeddedLocalePt)

  # 1. Verify initial 10,000 items & idle sleep redraw discipline
  doAssert app.allItems.len == 10_000
  doAssert app.listRows["itemList"].len == 10_000
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  doAssert vpIdx >= 0 and app.screen.nodes[vpIdx].list.itemCount == 10_000'i32
  let idleStep = stepAppFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32)
  doAssert not idleStep.needsRedraw

  # 2. Rapid resize stress (720x480 -> 2560x1440 -> 1000x700)
  for wh in [(720.0'f32, 480.0'f32), (2560.0'f32, 1440.0'f32), (1000.0'f32, 700.0'f32)]:
    resolveAnchors(app.screen, wh[0], wh[1])
    for n in app.screen.nodes:
      doAssert not isNaN(n.rect.x) and not isNaN(n.rect.w)
      doAssert n.rect.w >= n.anchor.minW and n.rect.h >= n.anchor.minH
  let vpLarge = findNodeIndex(app.screen.nodes, "itemList")
  resolveAnchors(app.screen, 2560.0'f32, 1440.0'f32)
  let largeW = app.screen.nodes[vpLarge].rect.w
  resolveAnchors(app.screen, 1000.0'f32, 700.0'f32)
  doAssert largeW > app.screen.nodes[vpLarge].rect.w

  # 3. Focus searchBox + UTF-8 typing + case-insensitive filtering + clear
  discard clickNode(app, "searchBox", measure, clipOps)
  doAssert app.input.focusedId == "searchBox"
  discard stepAppFrame(app, TextInputEvent(textInput: "CORAÇÃO"), clipOps, measure, 0.016'f32)
  doAssert app.listRows["itemList"].len == 2000

  # 4. UTF-8 Ctrl+A, Ctrl+C, Ctrl+X, and CRLF multi-line Ctrl+V sanitization
  discard stepAppFrame(app, TextInputEvent(keyAction: kaSelectAll, ctrlDown: true), clipOps, measure, 0.016'f32)
  discard stepAppFrame(app, TextInputEvent(keyAction: kaCopy, ctrlDown: true), clipOps, measure, 0.016'f32)
  doAssert clipState.text == "CORAÇÃO"
  discard stepAppFrame(app, TextInputEvent(keyAction: kaCut, ctrlDown: true), clipOps, measure, 0.016'f32)
  let searchIdx = findNodeIndex(app.screen.nodes, "searchBox")
  doAssert app.screen.nodes[searchIdx].text == ""
  clipState.text = "ação\r\ncoração\nüber €100"
  discard stepAppFrame(app, TextInputEvent(keyAction: kaPaste, ctrlDown: true), clipOps, measure, 0.016'f32)
  doAssert app.screen.nodes[searchIdx].text == "ação coração über €100"

  # Clear search button restores 10,000 items
  discard clickNode(app, "btnClearSearch", measure, clipOps)
  doAssert app.screen.nodes[searchIdx].text == ""
  doAssert app.listRows["itemList"].len == 10_000

  # 5. Sidebar tabs (Favorites -> Settings -> All)
  discard clickNode(app, "btnTabFavorites", measure, clipOps)
  doAssert app.listRows["itemList"].len == 2000
  discard clickNode(app, "btnTabSettings", measure, clipOps)
  doAssert app.listRows["itemList"].len > 0 and app.listRows["itemList"].len < 20
  discard clickNode(app, "btnTabAll", measure, clipOps)
  doAssert app.listRows["itemList"].len == 10_000

  # 6. Wheel scroll + row selection updates pluralized statusLabel
  let vpRect = app.screen.nodes[vpIdx].rect
  app.input.mouseX = vpRect.x + 40.0'f32
  app.input.mouseY = vpRect.y + 10.0'f32
  app.input.wheelDeltaY = -10.0'f32
  discard stepAppFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32)
  app.input.wheelDeltaY = 0.0'f32
  doAssert app.screen.nodes[vpIdx].list.scrollY > 0.0'f32
  app.input.mouseJustPressed = true
  app.input.mouseDown = true
  discard stepAppFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32)
  app.input.mouseJustPressed = false
  app.input.mouseDown = false
  app.input.mouseJustReleased = true
  discard stepAppFrame(app, TextInputEvent(), clipOps, measure, 0.016'f32)
  app.input.mouseJustReleased = false
  doAssert app.screen.nodes[vpIdx].list.selectedIndex > 0'i32
  let statusIdx = findNodeIndex(app.screen.nodes, "statusLabel")
  doAssert "1 item selected" in app.screen.nodes[statusIdx].displayText

  # 7. Runtime EN <-> PT-BR locale switch + Export action
  let ptStep = clickNode(app, "btnLangPt", measure, clipOps)
  doAssert ptStep.localeChanged
  doAssert app.currentWindowTitle() == "Shapeshifter Estúdio"
  doAssert "1 item selecionado" in app.screen.nodes[statusIdx].displayText
  discard clickNode(app, "btnExport", measure, clipOps)
  doAssert "Exportado #1" in app.screen.nodes[statusIdx].displayText
  doAssert clipState.text.len > 0
  let enStep = clickNode(app, "btnLangEn", measure, clipOps)
  doAssert enStep.localeChanged
  doAssert app.currentWindowTitle() == "Shapeshifter Studio"

proc testCliBuildProfilesAndGate() =
  doAssert appBinaryRelPath(hostOS) == "build/bin/shapeshifter_app" & ExeExt
  doAssert appBinaryRelPath("windows").endsWith(".exe")
  doAssert not appBinaryRelPath("linux").endsWith(".exe")
  doAssert not appBinaryRelPath("macosx").endsWith(".exe")

  let debugArgs = buildNimArgs(false, false, "linux")
  doAssert debugArgs == @["c", "-o:build/bin/shapeshifter_app", "src/app/main.nim"]
  let releaseArgs = buildNimArgs(true, false, "linux")
  doAssert "-d:release" in releaseArgs and "-d:shapeshifterGui" in releaseArgs
  doAssert "-d:shapeshifterTiny" notin releaseArgs
  doAssert "--passL:-s" notin releaseArgs

  let tinyLinux = buildNimArgs(true, true, "linux")
  doAssert "-d:shapeshifterTiny" in tinyLinux and "--opt:size" in tinyLinux
  doAssert "--passL:-Wl,--gc-sections" in tinyLinux
  doAssert "--passL:-s" in tinyLinux
  doAssert "--passL:-Wl,-dead_strip" notin tinyLinux
  let tinyMac = buildNimArgs(true, true, "macosx")
  doAssert "-o:build/bin/shapeshifter_app" in tinyMac
  doAssert "--passL:-Wl,-dead_strip" in tinyMac and "--passL:-s" in tinyMac
  doAssert "--passL:-Wl,--gc-sections" notin tinyMac
  doAssert "--passC:-ffunction-sections" notin tinyMac
  let tinyWin = buildNimArgs(true, true, "windows")
  doAssert "-o:build/bin/shapeshifter_app.exe" in tinyWin
  doAssert "--passL:-Wl,--gc-sections" in tinyWin

  let buildParsed = parseTargetAndFlags(@["-nim", "--release", "--tiny"], allowRelease = true)
  doAssert buildParsed.ok and buildParsed.target == tlNim and
           buildParsed.releaseMode and buildParsed.tinyMode
  let checkRelease = parseTargetAndFlags(@["--release"], allowRelease = false)
  doAssert not checkRelease.ok and checkRelease.exitCode == 1
  let targetEq = parseTargetAndFlags(@["--target=rust"], allowRelease = true)
  doAssert targetEq.ok and targetEq.target == tlRust
  doAssert not parseTargetAndFlags(@["unexpected"], allowRelease = true).ok

  let gate = gateCommands()
  doAssert gate.len == 17
  doAssert gate[0] == @["nim", "c", "-r", "tools/audit/audit.nim"]
  doAssert gate[^1] == @["nim", "c", "-r", "tests/test_serve.nim"]
  for app in AppNames:
    doAssert @["nim", "check", "src/app/" & app & ".nim"] in gate
  doAssert @["nim", "check", "scripts/showcase.nim"] in gate
  doAssert @["nim", "c", "-r", "tests/test_wasm_api.nim"] in gate
  doAssert @["node", "tools/wasm/host/test_host.js"] in gate

  let nimble = readFile("shapeshifter.nimble")
  let gateIdx = nimble.find("task gate,")
  doAssert gateIdx >= 0
  let tail = nimble[gateIdx .. ^1]
  let nextTask = tail.find("\ntask ", 1)
  let gateBlock = if nextTask > 0: tail[0 ..< nextTask] else: tail
  for expected in ["nimble audit", "nimble test", "nimble conformance",
                   "nim c -r tests/test_wasm_api.nim",
                   "nim check templates/contracts_reference.nim",
                   "nim check templates/cdp_extractor_skeleton.nim",
                   "nim check scripts/showcase.nim",
                   "nimble check_apps_compile", "nimble wasm_host_test",
                   "nimble test_serve"]:
    doAssert expected in gateBlock, "nimble gate drift: " & expected

proc runAppAndCliTests*() =
  testCliCommands()
  testCliConsistency()
  testCliBuildProfilesAndGate()
  testWidgetsCatalogOutput()
  testDemoAppAndStress()
  echo "test_app_and_cli.nim passed (CLI, widgets catalog, 10k rows, UTF-8, CRLF paste, resize, locales)."

when isMainModule:
  runAppAndCliTests()
