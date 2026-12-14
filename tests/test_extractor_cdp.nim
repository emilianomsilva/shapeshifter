## Live headless Chrome/Chromium CDP integration tests for tools/extractor/.
## Extracts ui/main.html -> build/main.ssir.json, validates schema/invariants,
## verifies anchors, pseudo-states (:hover/:active/:focus), --ss-* tokens,
## parentClipId, UTF-8 preservation, and temp profile cleanup.

import std/[json, os, strutils, tables, algorithm]
import contracts/[animation_types, draw_cmd, events, geometry, layout_types, nodes, reactive_types, scene_types]
import core/[anchor_solver, animator, draw_builder, flex_solver, i18n, interaction, ir_loader, overlay, scene3d]
import backends/render_software
import widgets/widgets
import extractor/[extractor_main, ir_validator]
import ./mocks/mock_backends

proc nearEq(a, b: float64; tol = 0.01): bool =
  abs(a - b) <= tol

proc findNode(nodes: JsonNode; id: string): JsonNode =
  for n in nodes:
    if n["id"].getStr() == id:
      return n
  doAssert false, "Missing expected node id: " & id

proc tempProfileNames(): seq[string] =
  ## Sorted temp-profile directory names (set-diff leak check: a leak is a
  ## NEW profile name after the run, not merely a count change).
  for kind, path in walkDir(getTempDir()):
    if kind == pcDir and extractFilename(path).startsWith("shapeshifter_cdp_"):
      result.add(extractFilename(path))
  result.sort()

proc testStarterMainExtraction() =
  let outPath = "build/main.ssir.json"
  runExtract(defaultExtractOptions("ui/main.html", outPath))

  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "build/main.ssir.json validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir["schemaVersion"].getStr() == "2.0.0"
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
  doAssert nearEq(topBar["styleNormal"]["edgeWidths"]["bottom"].getFloat(), 1.0)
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
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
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

proc testRichVisualsV2Fixture() =
  let outPath = "build/rich_visuals_v2.ssir.json"
  runExtract(defaultExtractOptions("tests/fixtures/rich_visuals_v2.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "rich_visuals_v2 IR validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir["schemaVersion"].getStr() == "2.0.0"
  doAssert ir.hasKey("images") and ir["images"].len >= 1

  let hero = findNode(ir["nodes"], "heroCard")
  doAssert hero["styleNormal"].hasKey("shadow")
  doAssert hero["styleNormal"].hasKey("gradient")
  doAssert hero["styleNormal"].hasKey("edgeWidths")
  doAssert hero["styleNormal"].hasKey("radii")
  doAssert nearEq(hero["styleNormal"]["radii"]["topLeft"].getFloat(), 16.0)
  doAssert nearEq(hero["styleNormal"]["radii"]["topRight"].getFloat(), 4.0)
  doAssert nearEq(hero["styleNormal"]["edgeWidths"]["bottom"].getFloat(), 3.0)
  doAssert nearEq(hero["styleNormal"]["edgeWidths"]["left"].getFloat(), 5.0)

  let svgLogo = findNode(ir["nodes"], "svgLogo")
  doAssert svgLogo.hasKey("svgPaths") and svgLogo["svgPaths"].len >= 2

  let styledList = findNode(ir["nodes"], "styledList")
  doAssert styledList["viewport"].hasKey("scrollbarTrackColor")
  doAssert nearEq(styledList["viewport"]["scrollbarWidth"].getFloat(), 10.0)

  var screen = parseScreenIr(readFile(outPath))
  doAssert screen.images.len >= 1
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), makeMockTextMeasurer(), cmds)
  var sawShadow, sawGrad, sawImg, sawPath = false
  for c in cmds:
    case c.kind
    of cmdShadow: sawShadow = true
    of cmdGradient: sawGrad = true
    of cmdImage: sawImg = true
    of cmdPath: sawPath = true
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdLayerPush, cmdLayerPop: discard
  doAssert sawShadow and sawGrad and sawImg and sawPath

proc testPhase8MotionAndOverlaysFixture() =
  let outPath = "build/phase8_motion_overlays.ssir.json"
  runExtract(defaultExtractOptions("tests/fixtures/phase8_motion_overlays.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "phase8_motion_overlays IR validation failed:\n" & errs.join("\n")

  var screen = parseScreenIr(readFile(outPath))
  doAssert screen.animations.len >= 1
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)

  let btnIdx = findNodeIndex(screen.nodes, "btnModal")
  doAssert btnIdx >= 0 and screen.nodes[btnIdx].transitions.len >= 1
  let drawerIdx = findNodeIndex(screen.nodes, "sideDrawer")
  doAssert drawerIdx >= 0 and screen.nodes[drawerIdx].overlay.kind == okDrawer
  doAssert not screen.nodes[drawerIdx].overlayInitialOpen
  doAssert screen.nodes[drawerIdx].overlay.closedTransform.translateX < -100.0'f32
  let modalIdx = findNodeIndex(screen.nodes, "confirmModal")
  doAssert modalIdx >= 0 and screen.nodes[modalIdx].overlay.kind == okModal
  doAssert screen.nodes[modalIdx].overlay.trapFocus
  let modalOkIdx = findNodeIndex(screen.nodes, "btnModalOk")
  doAssert modalOkIdx >= 0 and screen.nodes[modalOkIdx].parentId == "confirmModal"
  let tipIdx = findNodeIndex(screen.nodes, "helpTip")
  doAssert tipIdx >= 0 and screen.nodes[tipIdx].overlay.kind == okTooltip
  let badgeIdx = findNodeIndex(screen.nodes, "pulseBadge")
  doAssert badgeIdx >= 0 and screen.nodes[badgeIdx].animation.name == "pulseDot"

  # Exercise extracted IR live with animator + overlay focus trap + draw_builder
  var ov = initOverlays(screen)
  doAssert not ov.isOverlayOpen("confirmModal")
  var anim = initAnimator(screen, ov.openIds)
  var evs: seq[UiEvent] = @[]
  var input = UiInputState()
  openOverlay(ov, screen.nodes, "confirmModal", input, evs)
  doAssert input.focusedId == "modalInput"
  stepAnimations(anim, screen, input, ov.openIds, 0.25'f32)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), anim, ov,
                     makeMockTextMeasurer(), cmds, 1000.0'f32, 700.0'f32)
  doAssert cmds.len > 4

proc testPhase9ShowcaseFixture() =
  let outPath = "build/showcase_phase9.ssir.json"
  runExtract(defaultExtractOptions("ui/showcase_phase9.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "showcase_phase9 IR validation failed:\n" & errs.join("\n")

  let screen = parseScreenIr(readFile(outPath))
  let richIdx = findNodeIndex(screen.nodes, "richDocs")
  doAssert richIdx >= 0 and screen.nodes[richIdx].kind == nkRichText
  doAssert screen.nodes[richIdx].spans.len >= 4
  let taIdx = findNodeIndex(screen.nodes, "notesEditor")
  doAssert taIdx >= 0 and screen.nodes[taIdx].kind == nkTextArea
  doAssert screen.nodes[taIdx].textArea.showLineNumbers
  doAssert "مرحبا" in screen.nodes[taIdx].text
  doAssert findNodeIndex(screen.nodes, "aboutModal") >= 0

proc testCloudPipelineP10Fixture() =
  let outPath = "build/cloud_pipeline_p10.ssir.json"
  var opts = defaultExtractOptions("ui/cloud_pipeline_p10.html", outPath)
  opts.w1 = 1120'i32; opts.h1 = 740'i32
  opts.w2 = 1280'i32; opts.h2 = 840'i32
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "cloud_pipeline_p10 IR validation failed:\n" & errs.join("\n")

  var screen = parseScreenIr(readFile(outPath))
  let gIdx = findNodeIndex(screen.nodes, "clusterGrid")
  doAssert gIdx >= 0 and screen.nodes[gIdx].layout.mode == lmGrid
  doAssert screen.nodes[gIdx].layout.gridCols.len == 3
  doAssert screen.nodes[gIdx].breakpoints.len >= 1
  let asideIdx = findNodeIndex(screen.nodes, "telemetryAside")
  doAssert asideIdx >= 0 and screen.nodes[asideIdx].breakpoints.len >= 1

  resolveHybridLayout(screen, 1120.0'f32, 740.0'f32)
  doAssert screen.nodes[asideIdx].visible
  resolveHybridLayout(screen, 700.0'f32, 740.0'f32)
  doAssert not screen.nodes[asideIdx].visible

proc testMediaVaultP11Fixture() =
  let outPath = "build/media_vault_p11.ssir.json"
  var opts = defaultExtractOptions("ui/media_vault_p11.html", outPath)
  opts.w1 = 1140'i32; opts.h1 = 740'i32
  opts.w2 = 1280'i32; opts.h2 = 840'i32
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "media_vault_p11 IR validation failed:\n" & errs.join("\n")

  let screen = parseScreenIr(readFile(outPath))
  doAssert screen.schemaVersion == "2.0.0"
  let openIdx = findNodeIndex(screen.nodes, "btnMenuOpenFiles")
  doAssert openIdx >= 0 and screen.nodes[openIdx].a11yLabel == "Open Media Files"
  let hdrIdx = findNodeIndex(screen.nodes, "a11yHeading")
  doAssert hdrIdx >= 0 and screen.nodes[hdrIdx].a11yRole == "heading"
  let svgIdx = findNodeIndex(screen.nodes, "dropSvgIcon")
  doAssert svgIdx >= 0 and screen.nodes[svgIdx].svgPaths.len >= 2

proc testQuantDeskP12Fixture() =
  let outPath = "build/quant_desk_p12.ssir.json"
  var opts = defaultExtractOptions("ui/quant_desk_p12.html", outPath)
  opts.w1 = 1140'i32; opts.h1 = 700'i32
  opts.w2 = 1280'i32; opts.h2 = 840'i32
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "quant_desk_p12 IR validation failed:\n" & errs.join("\n")

  let screen = parseScreenIr(readFile(outPath))
  doAssert screen.schemaVersion == "2.0.0"
  let priceIdx = findNodeIndex(screen.nodes, "livePricePill")
  doAssert priceIdx >= 0 and screen.nodes[priceIdx].bindKey == "ticker.price"
  doAssert screen.nodes[priceIdx].classDeltas.len >= 2
  let rightIdx = findNodeIndex(screen.nodes, "rightPane")
  doAssert rightIdx >= 0 and screen.nodes[rightIdx].dockZone == dzRight
  let sparkIdx = findNodeIndex(screen.nodes, "sparkCard")
  doAssert sparkIdx >= 0 and screen.nodes[sparkIdx].svgPaths.len >= 4

proc testTableAndFormsFixture() =
  let outPath = "build/table_and_forms.ssir.json"
  var opts = defaultExtractOptions("tests/fixtures/table_and_forms.html", outPath)
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "table_and_forms IR validation failed:\n" & errs.join("\n")

  let screen = parseScreenIr(readFile(outPath))
  let tIdx = findNodeIndex(screen.nodes, "ledgerTable")
  doAssert tIdx >= 0 and screen.nodes[tIdx].kind == nkTable
  doAssert screen.nodes[tIdx].table.columns.len == 3
  doAssert screen.nodes[tIdx].tableState.rows.len == 2
  let cIdx = findNodeIndex(screen.nodes, "chkAuto")
  doAssert cIdx >= 0 and screen.nodes[cIdx].kind == nkCheckbox and screen.nodes[cIdx].form.checked
  let sIdx = findNodeIndex(screen.nodes, "selVenue")
  doAssert sIdx >= 0 and screen.nodes[sIdx].kind == nkSelect and screen.nodes[sIdx].form.selectedIndex == 1'i32
  let rIdx = findNodeIndex(screen.nodes, "sldLev")
  doAssert rIdx >= 0 and screen.nodes[rIdx].kind == nkSlider and abs(screen.nodes[rIdx].form.sliderValue - 15.0'f32) < 0.01'f32

proc testHybridWidgetRootThemeTokens() =
  let outPath = "build/hybrid_widgets_p14.ssir.json"
  let themeOut = "build/hybrid_theme_test.sstheme.json"
  var opts = defaultExtractOptions("ui/hybrid_widgets_p14.html", outPath)
  opts.w1 = 1100; opts.h1 = 720; opts.w2 = 1280; opts.h2 = 840
  opts.themeOut = themeOut
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "hybrid_widgets_p14 validation failed:\n" & errs.join("\n")
  let ir = parseJson(readFile(outPath))
  doAssert ir.hasKey("themeTokens")
  doAssert fileExists(themeOut)
  let th = parseThemeFromJson(readFile(themeOut))
  removeFile(themeOut)
  doAssert th.accent.r == 59'u8 and th.accent.g == 130'u8 and th.accent.b == 246'u8
  doAssert abs(th.fontSizeBase - 14.0'f32) < 0.01'f32 and abs(th.radiusMd - 12.0'f32) < 0.01'f32

proc testScenes2D3DAndLightThemeParity() =
  let outPath = "build/scenes_2d_3d.ssir.json"
  var opts = defaultExtractOptions("tests/fixtures/scenes_2d_3d.html", outPath)
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "scenes_2d_3d IR validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir.hasKey("themeTokens") and ir.hasKey("lightThemeTokens")
  doAssert not ir["lightThemeTokens"].hasKey("accentActive"), "Omitted CSS var leaked into lightThemeTokens!"
  let darkTh = parseThemeFromJson(readFile(outPath), useLightKey = false)
  let lightTh = parseThemeFromJson(readFile(outPath), useLightKey = true)
  doAssert darkTh.bgApp.r < 30'u8 and lightTh.bgApp.r > 235'u8
  doAssert lightTh.accentActive.g > lightTh.accentActive.r # DefaultLightTheme preserved instead of dark fallback!

  var screen = parseScreenIr(readFile(outPath))
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)
  let s2Idx = findNodeIndex(screen.nodes, "stage2d")
  let s3Idx = findNodeIndex(screen.nodes, "stage3d")
  doAssert s2Idx >= 0 and screen.nodes[s2Idx].hasScene2d
  doAssert s3Idx >= 0 and screen.nodes[s3Idx].hasScene3d
  doAssert screen.nodes[s2Idx].scene2d.root.children.len == 4
  doAssert screen.nodes[s3Idx].scene3d.meshes.len == 5
  doAssert screen.nodes[s3Idx].scene3d.meshes[1].geometry == g3Torus
  doAssert screen.nodes[s3Idx].scene3d.meshes[1].children[0].geometry == g3Icosphere

  # Switch to extracted Light theme + open <select> popup -> verify light popup surface & crisp 2D+3D pixels
  applyThemeToScreen(screen, lightTh)
  let selIdx = findNodeIndex(screen.nodes, "selSceneMode")
  doAssert selIdx >= 0
  screen.nodes[selIdx].form.open = true

  let meas = makeMockTextMeasurer()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), meas, cmds, 1000.0'f32, 700.0'f32)
  var surf = renderToRgba(1000'i32, 700'i32, screen.backgroundColor, cmds)
  renderScene3DViewportsSoft(screen.nodes, surf.rgba, 1000'i32, 700'i32)

  # Sample open <select> dropdown popup below selSceneMode -> light bg (> 220), NOT dark (#0f172a)
  let sr = screen.nodes[selIdx].rect
  let py = clamp(int(sr.y + sr.h + 12.0'f32), 0, 699)
  let px = clamp(int(sr.x + sr.w * 0.8'f32), 0, 999)
  let off = (py * 1000 + px) * 4
  doAssert surf.rgba[off] > 180'u8 and surf.rgba[off + 1] > 180'u8, "Light <select> popup remained dark!"

  # Sample stage3d viewport center -> should contain rendered 3D geometry pixels distinct from stage3d clearColor
  let vp3 = screen.nodes[s3Idx].rect
  let c3 = screen.nodes[s3Idx].scene3d.clearColor
  var diff3d = 0
  for y in countup(int(vp3.y + 20.0'f32), int(vp3.y + vp3.h - 20.0'f32), 6):
    for x in countup(int(vp3.x + 20.0'f32), int(vp3.x + vp3.w - 20.0'f32), 6):
      let o = (y * 1000 + x) * 4
      if abs(int(surf.rgba[o]) - int(c3.r)) + abs(int(surf.rgba[o + 1]) - int(c3.g)) +
         abs(int(surf.rgba[o + 2]) - int(c3.b)) > 20:
        inc diff3d
  doAssert diff3d > 200, "Expected Chrome CLI stage3d meshes in CPU framebuffer, got " & $diff3d

## Phase 18.4: ss-sprite src inlining (local file baked; remote URL dropped).
proc testSpriteImageInlining() =
  let outPath = "build/sprite_inlining.ssir.json"
  runExtract(defaultExtractOptions("tests/fixtures/sprite_image_inlining.html", outPath))
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "sprite_inlining IR validation failed:\n" & errs.join("\n")
  var screen = parseScreenIr(readFile(outPath))
  let sIdx = findNodeIndex(screen.nodes, "stage")
  doAssert sIdx >= 0 and screen.nodes[sIdx].hasScene2d
  let kids = screen.nodes[sIdx].scene2d.root.children
  doAssert kids.len == 2
  doAssert kids[0].id == "localImg" and kids[0].imageId.startsWith("img_sprite_"), kids[0].imageId
  doAssert kids[1].id == "remoteImg" and kids[1].imageId.len == 0
  var foundAsset = false
  for img in screen.images:
    if img.id == kids[0].imageId and img.dataBase64.len > 0 and img.mimeType == "image/png":
      foundAsset = true
  doAssert foundAsset

proc testLiveWidgetHintHydration() =
  let p10 = parseScreenIr(readFile("build/cloud_pipeline_p10.ssir.json"))
  var hasFlexHint = false
  for n in p10.nodes:
    if n.widgetHint.hasHint and n.widgetHint.widgetKind in ["row", "column", "wrap"]:
      hasFlexHint = true
  doAssert hasFlexHint, "Expected live Chrome CDP extraction to emit flex widgetHint"
  var actions = initTable[string, proc () {.closure.}]()
  let tree = hydrateWidgetTree(p10, actions, defaultDarkTheme())
  var ret = initRetainedStore(); var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState(); var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 1120.0'f32, 740.0'f32, ret, nodes, inp, evs, makeMockTextMeasurer())
  doAssert nodes.len >= p10.nodes.len

proc runExtractorCdpTests*() =
  let beforeProfiles = tempProfileNames()
  testStarterMainExtraction()
  testParentClipShrinkAndUtf8Fixture()
  testRichVisualsV2Fixture()
  testPhase8MotionAndOverlaysFixture()
  testPhase9ShowcaseFixture()
  testCloudPipelineP10Fixture()
  testMediaVaultP11Fixture()
  testQuantDeskP12Fixture()
  testTableAndFormsFixture()
  testHybridWidgetRootThemeTokens()
  testScenes2D3DAndLightThemeParity()
  testSpriteImageInlining()
  testLiveWidgetHintHydration()
  doAssert tempProfileNames() == beforeProfiles, "Temporary Chrome profile directory leaked: " & $tempProfileNames()
  echo "test_extractor_cdp.nim passed (live Chrome CDP extraction v1+v2+p10+p11+p12+tables_forms+widgets+scenes2d3d)."

when isMainModule:
  runExtractorCdpTests()
