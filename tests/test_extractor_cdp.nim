## Live headless Chrome/Chromium CDP integration tests for tools/extractor/.
## Extracts ui/main.html -> build/main.ssir.json, validates schema/invariants,
## verifies anchors, pseudo-states (:hover/:active/:focus), --ss-* tokens,
## parentClipId, UTF-8 preservation, and temp profile cleanup.

import std/[json, os, strutils, tables]
import contracts/[draw_cmd, events]
import core/[anchor_solver, draw_builder, i18n, interaction, ir_loader]
import extractor/[extractor_main, ir_validator]
import ./mocks/mock_backends

proc nearEq(a, b: float64; tol = 0.01): bool =
  abs(a - b) <= tol

proc findNode(nodes: JsonNode; id: string): JsonNode =
  for n in nodes:
    if n["id"].getStr() == id:
      return n
  doAssert false, "Missing expected node id: " & id

proc countTempProfiles(): int =
  for kind, path in walkDir(getTempDir()):
    if kind == pcDir and extractFilename(path).startsWith("shapeshifter_cdp_"):
      inc result

proc testStarterMainExtraction() =
  let outPath = "build/main.ssir.json"
  runExtract(defaultExtractOptions("ui/main.html", outPath))

  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "build/main.ssir.json validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir["schemaVersion"].getStr() == "1.0.0"
  doAssert ir["screenId"].getStr() == "main"
  doAssert ir["titleI18nKey"].getStr() == "app.title"
  doAssert ir["direction"].getStr() == "ltr"
  doAssert nearEq(ir["minWindowW"].getFloat(), 720.0)
  doAssert nearEq(ir["minWindowH"].getFloat(), 480.0)

  let nodes = ir["nodes"]
  var gotIds: seq[string] = @[]
  for n in nodes:
    gotIds.add(n["id"].getStr())
  let expectedIds = @[
    "topBar", "brandTitle", "btnLangEn", "btnLangPt", "btnExport",
    "sideBar", "btnTabAll", "btnTabFavorites", "btnTabSettings",
    "mainArea", "searchBox", "btnClearSearch", "itemList",
    "statusBar", "statusLabel"
  ]
  doAssert gotIds == expectedIds, "Node order mismatch: " & $gotIds

  # Container panels must not duplicate child text; leaf panels keep direct text
  for cid in ["topBar", "sideBar", "mainArea", "statusBar"]:
    doAssert findNode(nodes, cid)["text"].getStr() == "", "Container panel leaked text: " & cid
  doAssert findNode(nodes, "brandTitle")["text"].getStr() == "Shapeshifter Studio"
  doAssert findNode(nodes, "statusLabel")["text"].getStr() == "Ready - Zero WebView Runtime"

  # Anchors inferred from 1000x700 -> 1200x800
  let topBar = findNode(nodes, "topBar")
  doAssert nearEq(topBar["anchor"]["aw"].getFloat(), 1.0)
  doAssert nearEq(topBar["anchor"]["ah"].getFloat(), 0.0)

  let btnExport = findNode(nodes, "btnExport")
  doAssert nearEq(btnExport["anchor"]["ax"].getFloat(), 1.0)
  doAssert nearEq(btnExport["anchor"]["aw"].getFloat(), 0.0)

  let sideBar = findNode(nodes, "sideBar")
  doAssert nearEq(sideBar["anchor"]["ax"].getFloat(), 0.0)
  doAssert nearEq(sideBar["anchor"]["aw"].getFloat(), 0.0)
  doAssert nearEq(sideBar["anchor"]["ah"].getFloat(), 1.0)

  let searchBox = findNode(nodes, "searchBox")
  doAssert nearEq(searchBox["anchor"]["aw"].getFloat(), 1.0)
  doAssert nearEq(searchBox["anchor"]["ah"].getFloat(), 0.0)
  doAssert "ação" in searchBox["placeholder"].getStr()

  let itemList = findNode(nodes, "itemList")
  doAssert itemList["kind"].getStr() == "viewport"
  doAssert nearEq(itemList["anchor"]["aw"].getFloat(), 1.0)
  doAssert nearEq(itemList["anchor"]["ah"].getFloat(), 1.0)
  doAssert nearEq(itemList["viewport"]["rowHeight"].getFloat(), 36.0)
  doAssert nearEq(itemList["viewport"]["rowPaddingX"].getFloat(), 14.0)

  let statusBar = findNode(nodes, "statusBar")
  doAssert nearEq(statusBar["anchor"]["ay"].getFloat(), 1.0)
  doAssert nearEq(statusBar["anchor"]["aw"].getFloat(), 1.0)

  # Distinct normal / hover / active / focus pseudo-state colors
  doAssert btnExport["styleNormal"]["bgColor"] != btnExport["styleHover"]["bgColor"]
  doAssert btnExport["styleHover"]["bgColor"] != btnExport["styleActive"]["bgColor"]
  doAssert searchBox["styleNormal"]["borderColor"] != searchBox["styleHover"]["borderColor"]
  doAssert searchBox["styleNormal"]["borderColor"] != searchBox["styleFocus"]["borderColor"]
  doAssert searchBox["styleFocus"]["selectionColor"]["a"].getInt() > 0

  # Cross-phase verification: feed extracted build/main.ssir.json into Phase 2 core
  var screen = parseScreenIr(readFile(outPath))
  resolveAnchors(screen, 1440.0'f32, 900.0'f32)
  var store = initI18nStore()
  registerCatalog(store, parseLocaleCatalog(readFile("locales/en-US.json")))
  registerCatalog(store, parseLocaleCatalog(readFile("locales/pt-BR.json")))
  store.activeLocale = "pt-BR"
  applyLocale(screen, store)
  var listRows = initTable[string, seq[string]]()
  listRows["itemList"] = @["Ação 1", "Coração 2", "Über 3"]
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id == "itemList":
      screen.nodes[i].list.itemCount = 3'i32
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), listRows, makeMockTextMeasurer(), cmds)
  var sawPtExport = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "Exportar":
        sawPtExport = true
    of cmdRect, cmdClipPush, cmdClipPop:
      discard
  doAssert sawPtExport, "Expected localized 'Exportar' DrawCmd from extracted ui/main.html"

proc testParentClipShrinkAndUtf8Fixture() =
  let ir = extractHtmlToIr(defaultExtractOptions("tests/fixtures/clip_shrink_utf8.html", ""))
  doAssert validateIrJson(ir).len == 0
  let parent = findNode(ir["nodes"], "clipParent")
  let child = findNode(ir["nodes"], "btnChild")
  doAssert nearEq(parent["styleNormal"]["borderWidth"].getFloat(), 2.0)
  doAssert child["parentClipId"].getStr() == "clipParent"
  doAssert child["overflowPolicy"].getStr() == "shrinkToFit"
  doAssert nearEq(child["minFontSize"].getFloat(), 11.0)
  doAssert child["cursor"].getStr() == "pointer"
  doAssert child["text"].getStr() == "Ação €100"

proc testAutoCadStudioFixture() =
  let outPath = "build/autocad_studio.ssir.json"
  runExtract(defaultExtractOptions("tests/fixtures/autocad_studio.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "autocad_studio IR validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir["screenId"].getStr() == "autocad_studio"
  doAssert ir["nodes"].len == 48

  let cadCanvas = findNode(ir["nodes"], "cadCanvas")
  doAssert nearEq(cadCanvas["anchor"]["aw"].getFloat(), 1.0)
  doAssert nearEq(cadCanvas["anchor"]["ah"].getFloat(), 1.0)

  let layerFilter = findNode(ir["nodes"], "layerFilter")
  doAssert nearEq(layerFilter["baseRect"]["h"].getFloat(), 26.0)

  var screen = parseScreenIr(readFile(outPath))
  resolveAnchors(screen, 1440.0'f32, 900.0'f32)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), makeMockTextMeasurer(), cmds)
  doAssert cmds.len > 40

proc testSolidJsAppManagerFixture() =
  let outPath = "build/app_manager_solid.ssir.json"
  runExtract(defaultExtractOptions("tests/fixtures/app_manager_solid.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "app_manager_solid IR validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir["screenId"].getStr() == "app_manager"
  doAssert ir["nodes"].len == 28
  let appsListJson = findNode(ir["nodes"], "appsList")
  doAssert nearEq(appsListJson["anchor"]["aw"].getFloat(), 1.0)
  doAssert nearEq(appsListJson["anchor"]["ah"].getFloat(), 1.0)
  let btnRemoveJson = findNode(ir["nodes"], "btnRemove")
  doAssert nearEq(btnRemoveJson["anchor"]["ax"].getFloat(), 1.0)
  doAssert nearEq(btnRemoveJson["anchor"]["ay"].getFloat(), 1.0)

  var screen = parseScreenIr(readFile(outPath))
  resolveAnchors(screen, 1280.0'f32, 800.0'f32)
  var listRows = initTable[string, seq[string]]()
  listRows["appsList"] = @[
    "Firefox  [APT]  133.0.3",
    "Code  [SNAP]  1.96.2",
    "OBS Studio  [FLATPAK]  31.0.0",
    "Kdenlive  [APPIMAGE]  24.12.0"
  ]
  let listIdx = findNodeIndex(screen.nodes, "appsList")
  doAssert listIdx >= 0
  screen.nodes[listIdx].list.itemCount = int32(listRows["appsList"].len)
  screen.nodes[listIdx].list.selectedIndex = 3'i32

  let btnIdx = findNodeIndex(screen.nodes, "btnOpen")
  doAssert btnIdx >= 0
  let hit = hitTest(screen.nodes, screen.nodes[btnIdx].rect.x + 8.0'f32, screen.nodes[btnIdx].rect.y + 8.0'f32)
  doAssert hit == "btnOpen"

  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(hoveredId: "btnOpen"), listRows, makeMockTextMeasurer(), cmds)
  doAssert cmds.len > 25

proc runExtractorCdpTests*() =
  let beforeProfiles = countTempProfiles()
  testStarterMainExtraction()
  testParentClipShrinkAndUtf8Fixture()
  testAutoCadStudioFixture()
  testSolidJsAppManagerFixture()
  doAssert countTempProfiles() <= beforeProfiles, "Temporary Chrome profile directory leaked!"
  echo "test_extractor_cdp.nim passed (live Chrome CDP extraction, fixtures, AutoCAD, SolidJS App Manager)."

when isMainModule:
  runExtractorCdpTests()
