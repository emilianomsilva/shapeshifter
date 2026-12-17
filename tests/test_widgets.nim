## Headless unit & CPU framebuffer verification for Flutter-Style Widget Layer (docs/13).

import std/[json, tables]
import contracts/[draw_cmd, events, geometry, nodes, os_types, style, typography_types]
import core/[draw_builder, i18n, interaction, ir_loader, scene3d, text_input,
             virtual_list, widgets_forms]
import backends/[font_stb, render_software]
import widgets/widgets
import app/hybrid_state
import ./mocks/mock_backends
import ./widgets_helpers

const
  HybridScreenJson = staticRead("./fixtures/hybrid_widgets_p14.ssir.json")
  MainScreenJson = staticRead("./fixtures/main.ssir.json")
  EnCatalogJson = staticRead("../locales/en-US.json")
  PtCatalogJson = staticRead("../locales/pt-BR.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testConstraintsAndFlexLayout() =
  let c = loose(300.0'f32, 200.0'f32)
  let s = constrain(tight(100.0'f32, 50.0'f32), Size(w: 220.0'f32, h: 10.0'f32))
  doAssert s.w == 100.0'f32 and s.h == 50.0'f32
  let dc = deflate(c, padXY(10.0'f32, 5.0'f32))
  doAssert dc.maxW == 280.0'f32 and dc.maxH == 190.0'f32

  let meas = makeMockTextMeasurer()
  var rects = initTable[string, Rect]()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]

  let root = row(id = "r1", gap = 10.0'f32, padding = padAll(10.0'f32), crossAlign = caaStretch, children = @[
    sizedBox(id = "fixedBox", w = 80.0'f32, h = 40.0'f32),
    expanded(flex = 1'i32, child = button(id = "btn1", text = "Ação")),
    expanded(flex = 2'i32, child = button(id = "btn2", text = "日本語"))
  ])
  # 600 wide -> minus 20 padding - 20 gaps = 560 -> fixed 80 leaves 480 split 1:2 => 160 and 320
  reconcileAndLayout(root, 600.0'f32, 100.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["fixedBox"].w - 80.0'f32) < 0.01'f32
  doAssert abs(rects["btn1"].w - 160.0'f32) < 0.01'f32
  doAssert abs(rects["btn2"].w - 320.0'f32) < 0.01'f32
  doAssert abs(rects["btn2"].h - 80.0'f32) < 0.01'f32 # caaStretch inside 100 - 20 = 80
  doAssert abs(rects["btn1"].x - 100.0'f32) < 0.01'f32
  doAssert abs(rects["btn2"].x - 270.0'f32) < 0.01'f32

proc testReconcilerStatePreservationAndBlurSweep() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState(focusedId: "inSearch")
  var evs: seq[UiEvent] = @[]

  proc buildTree(showInput: bool; count: int32): Widget =
    var ch: seq[Widget] = @[]
    if showInput:
      ch.add(textInput(id = "inSearch", text = "coração", placeholder = "Type..."))
    ch.add(expanded(child = virtualList(id = "vlist", itemCount = count, rowHeight = 28.0'f32)))
    column(id = "rootCol", gap = 8.0'f32, padding = padAll(12.0'f32), children = ch)

  reconcileAndLayout(buildTree(true, 100'i32), 500.0'f32, 400.0'f32, retained, nodes, input, evs, meas)
  let inIdx = findNodeIndex(nodes, "inSearch")
  let vlIdx = findNodeIndex(nodes, "vlist")
  doAssert inIdx >= 0 and vlIdx >= 0
  nodes[inIdx].caretRuneIdx = 3'i32
  nodes[inIdx].selectionAnchor = 3'i32
  processTextInput(nodes, input, TextInputEvent(textInput: "é"), makeMockClipboard().ops, 0.016'f32, evs)
  updateVirtualList(nodes[vlIdx], UiInputState(hoveredId: "vlist",
                                             mouseX: nodes[vlIdx].rect.x + 20.0'f32,
                                             mouseY: nodes[vlIdx].rect.y + 40.0'f32,
                                             wheelDeltaY: -5.0'f32), evs)
  nodes[vlIdx].list.selectedIndex = 12'i32
  let savedScroll = nodes[vlIdx].list.scrollY
  let savedCaret = nodes[inIdx].caretRuneIdx
  doAssert savedScroll > 100.0'f32 and savedCaret == 4'i32
  syncRetainedState(nodes, retained)

  # Dirty rebuild preserves UTF-8 caret, selection, and VirtualList scroll
  reconcileAndLayout(buildTree(true, 120'i32), 620.0'f32, 480.0'f32, retained, nodes, input, evs, meas)
  let inIdx2 = findNodeIndex(nodes, "inSearch")
  let vlIdx2 = findNodeIndex(nodes, "vlist")
  doAssert nodes[inIdx2].caretRuneIdx == savedCaret and nodes[inIdx2].selectionAnchor == savedCaret
  doAssert abs(nodes[vlIdx2].list.scrollY - savedScroll) < 0.01'f32
  doAssert nodes[vlIdx2].list.selectedIndex == 12'i32

  # Removing focused input sweeps its retained state and emits evBlur
  evs.setLen(0)
  reconcileAndLayout(buildTree(false, 120'i32), 620.0'f32, 480.0'f32, retained, nodes, input, evs, meas)
  doAssert input.focusedId == ""
  doAssert "inSearch" notin retained
  var sawBlur = false
  for e in evs:
    if e.kind == evBlur and e.targetId == "inSearch": sawBlur = true
  doAssert sawBlur

proc testI18nThemeTokensAndDualHybridBridges() =
  let meas = makeMockTextMeasurer()
  var i18nStore = initI18nStore("en-US", "pt-BR")
  i18nStore.registerCatalog(parseLocaleCatalog(EnCatalogJson))
  i18nStore.registerCatalog(parseLocaleCatalog(PtCatalogJson))

  let tokJson = """{
    "themeTokens": {
      "bgApp": {"r": 12, "g": 18, "b": 30, "a": 255},
      "accent": {"r": 245, "g": 158, "b": 11, "a": 255},
      "fontSizeBase": 14,
      "radiusMd": 8
    }
  }"""
  let th = parseThemeFromJson(tokJson)
  doAssert th.accent.r == 245'u8 and th.fontSizeBase == 14.0'f32 and th.radiusMd == 8.0'f32

  # Bridge 1: Baked HTML embedded inside Flutter Scaffold via BakedView
  var bakedMap = initTable[string, ScreenIR]()
  bakedMap["mainCard"] = parseScreenIr(MainScreenJson)
  let tree = scaffold(
    theme = th,
    topBar = row(id = "topBar", gap = 8, padding = padXY(12, 8), children = @[
      text(id = "hdrTxt", i18nKey = "app.title", text = "Default", theme = th),
      expanded(child = sizedBox()),
      button(id = "btnAct", text = "€100 • über", variant = bvPrimary, theme = th)
    ]),
    sidebar = column(id = "sideBar", fixedW = 180, padding = padAll(10), gap = 6, children = @[
      checkbox(id = "chkOpt", checked = true, label = "Ação Locale", theme = th)
    ]),
    body = bakedView(id = "bakedCard", bakedScreenId = "mainCard"),
    statusBar = padding(padXY(12, 6), child = text(id = "stTxt", text = "Ready", overflow = opEllipsis, theme = th))
  )
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 1100.0'f32, 740.0'f32, retained, nodes, input, evs, meas, i18nStore, th, bakedMap)
  let hdrIdx = findNodeIndex(nodes, "hdrTxt")
  doAssert hdrIdx >= 0 and nodes[hdrIdx].displayText.len > 0 and nodes[hdrIdx].displayText != "app.title"
  let bakedHost = findNodeIndex(nodes, "bakedCard")
  let bakedInner = findNodeIndex(nodes, "bakedCard__btnExport")
  doAssert bakedHost >= 0 and bakedInner >= 0
  doAssert nodes[bakedInner].rect.x >= nodes[bakedHost].rect.x and
           nodes[bakedInner].rect.x + nodes[bakedInner].rect.w <= nodes[bakedHost].rect.x + nodes[bakedHost].rect.w + 0.5'f32

  # Dual BakedView isolation: identical bakedScreenId produces distinct scoped IDs & rects
  var rDup = initRetainedStore()
  var nDup: seq[InteractiveNode] = @[]
  var iDup = UiInputState(); var eDup: seq[UiEvent] = @[]
  let dualTree = row(id = "dupRow", gap = 10, children = @[
    expanded(child = bakedView(id = "cardA", bakedScreenId = "mainCard")),
    expanded(child = bakedView(id = "cardB", bakedScreenId = "mainCard"))
  ])
  reconcileAndLayout(dualTree, 900.0'f32, 400.0'f32, rDup, nDup, iDup, eDup, meas, i18nStore, th, bakedMap)
  let aBtn = findNodeIndex(nDup, "cardA__btnExport")
  let bBtn = findNodeIndex(nDup, "cardB__btnExport")
  doAssert aBtn >= 0 and bBtn >= 0 and nDup[bBtn].rect.x > nDup[aBtn].rect.x + 100.0'f32

  # Dual mountWidgetsInViewport isolation: distinct ownerScopes and no duplicate nodes on rebuild
  var dualScr = parseScreenIr(MainScreenJson)
  let mountA = column(children = @[textInput(id = "inA", text = "ação"), button(id = "btnA", text = "A")])
  let mountB = column(children = @[textInput(id = "inB", text = "über"), button(id = "btnB", text = "B")])
  mountWidgetsInViewport(dualScr, "sideBar", mountA, rDup, iDup, eDup, meas, i18nStore, th)
  mountWidgetsInViewport(dualScr, "itemList", mountB, rDup, iDup, eDup, meas, i18nStore, th)
  let beforeCount = dualScr.nodes.len
  doAssert "inA" in rDup and "inB" in rDup
  mountWidgetsInViewport(dualScr, "itemList", mountB, rDup, iDup, eDup, meas, i18nStore, th)
  doAssert dualScr.nodes.len == beforeCount and "inA" in rDup and "inB" in rDup

  # Bridge 2: Flutter-style widgets mounted inside baked HTML data-viewport box
  var screen = parseScreenIr(MainScreenJson)
  screen.nodes[findNodeIndex(screen.nodes, "itemList")].rect = Rect(x: 40.0'f32, y: 120.0'f32, w: 400.0'f32, h: 300.0'f32)
  let widgetPanel = column(id = "mntCol", gap = 8.0'f32, padding = padAll(8.0'f32), children = @[
    text(id = "mntTitle", text = "Mounted Flutter Panel", theme = th),
    button(id = "mntBtn", text = "Click Me", variant = bvPrimary, theme = th)
  ])
  mountWidgetsInViewport(screen, "itemList", widgetPanel, retained, input, evs, meas, i18nStore, th)
  let mb = findNodeIndex(screen.nodes, "mntBtn")
  doAssert mb >= 0 and screen.nodes[mb].rect.x >= 40.0'f32 and screen.nodes[mb].rect.y >= 120.0'f32
  doAssert screen.nodes[mb].parentClipId == "itemList"

  # CPU Pixel verification of Scaffold + Widgets
  let font = initFontEngine(EmbeddedFont)
  let realMeas = font.makeTextMeasurer()
  var cmds: seq[DrawCmd] = @[]
  var scr = ScreenIR(refW1: 1100.0'f32, refH1: 740.0'f32, backgroundColor: th.bgApp, nodes: nodes)
  buildFrameDrawCmds(scr, input, initTable[string, seq[string]](), realMeas, cmds)
  let surf = renderToRgba(1100'i32, 740'i32, th.bgApp, cmds, font)
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 32):
    if surf.rgba[i] != th.bgApp.r or surf.rgba[i + 1] != th.bgApp.g: inc nonBg
  doAssert nonBg > 1000

proc testHybridAppEndToEnd() =
  let meas = makeMockTextMeasurer()
  let clip = makeMockClipboard().ops
  var app = initHybridApp(HybridScreenJson, MainScreenJson, EnCatalogJson, PtCatalogJson, meas)
  let initItems = app.filteredIndices.len
  doAssert initItems == 6
  let embIdx = findNodeIndex(app.screen.nodes, "embeddedMainCard")
  let embBtn = findNodeIndex(app.screen.nodes, "embeddedMainCard__btnExport")
  doAssert embIdx >= 0 and embBtn >= 0
  let embRect = app.screen.nodes[embIdx].rect
  let btnRect = app.screen.nodes[embBtn].rect
  doAssert btnRect.x >= embRect.x and (btnRect.x + btnRect.w) <= (embRect.x + embRect.w + 0.5'f32)

  ## Theme reskin is memoized: same-theme rebuild leaves baked styles untouched.
  let sentinel = Color(r: 7'u8, g: 8'u8, b: 9'u8, a: 255'u8)
  let hdr0 = findNodeIndex(app.screen.nodes, "hybridHeader")
  let oldHdrBg = app.screen.nodes[hdr0].styleNormal.bgColor
  app.screen.nodes[hdr0].styleNormal.bgColor = sentinel
  app.applyHybridRebuild(1100.0'f32, 720.0'f32, meas)
  let hdr1 = findNodeIndex(app.screen.nodes, "hybridHeader")
  doAssert app.screen.nodes[hdr1].styleNormal.bgColor == sentinel,
    "same-theme rebuild must not re-run applyThemeToScreen"
  app.screen.nodes[hdr1].styleNormal.bgColor = oldHdrBg

  # Tab navigation cycles across focusable controls even from empty focus
  doAssert stepFocusNavigation(app.screen.nodes, app.input, TextInputEvent(keyAction: kaTab), app.events)
  doAssert app.input.focusedId.len > 0

  # Focus filter input and type UTF-8 "ação"
  let fIdx = findNodeIndex(app.screen.nodes, "wFilterInput")
  doAssert fIdx >= 0
  let fr = app.screen.nodes[fIdx].rect
  app.input.mouseX = fr.x + 12.0'f32; app.input.mouseY = fr.y + fr.h * 0.5'f32
  app.input.mouseDown = true; app.input.mouseJustPressed = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip, 0.016'f32, meas)
  app.input.mouseDown = false; app.input.mouseJustPressed = false; app.input.mouseJustReleased = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip, 0.016'f32, meas)
  app.input.mouseJustReleased = false
  doAssert app.input.focusedId == "wFilterInput"
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(textInput: "ação"), clip, 0.016'f32, meas)
  doAssert app.filterQuery == "ação" and app.filteredIndices.len == 1
  doAssert app.input.focusedId == "wFilterInput" # preserved across dirty rebuild!

  # Toggle light theme & PT-BR locale cleanly
  let darkBg = app.screen.backgroundColor
  let tIdx = findNodeIndex(app.screen.nodes, "btnThemeToggle")
  let tr = app.screen.nodes[tIdx].rect
  app.input.mouseX = tr.x + 10.0'f32; app.input.mouseY = tr.y + 10.0'f32
  app.input.mouseDown = true; app.input.mouseJustPressed = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip, 0.016'f32, meas)
  app.input.mouseDown = false; app.input.mouseJustPressed = false; app.input.mouseJustReleased = true
  discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip, 0.016'f32, meas)
  app.input.mouseJustReleased = false
  doAssert app.useLight
  doAssert darkBg.r < 30'u8 and app.screen.backgroundColor.r > 235'u8

  # Verify light theme consistency on outer HTML shell ("hybridHeader", "lblHybridStatus") & embedded BakedView + 2D & 3D sub-widgets
  let hdrIdx = findNodeIndex(app.screen.nodes, "hybridHeader")
  let lblIdx = findNodeIndex(app.screen.nodes, "lblHybridStatus")
  let sideEmbIdx = findNodeIndex(app.screen.nodes, "embeddedMainCard__sideBar")
  doAssert hdrIdx >= 0 and lblIdx >= 0 and sideEmbIdx >= 0
  doAssert app.screen.nodes[hdrIdx].styleNormal.bgColor.r > 235'u8
  doAssert app.screen.nodes[lblIdx].styleNormal.textColor.r < 90'u8
  doAssert app.screen.nodes[sideEmbIdx].styleNormal.bgColor.r > 225'u8
  doAssert app.screen.nodes[sideEmbIdx].styleNormal.textColor.r < 40'u8
  doAssert findNodeIndex(app.screen.nodes, "hybrid2dArt") >= 0
  doAssert findNodeIndex(app.screen.nodes, "hybrid3dShowcase") >= 0

  ## AUDIT #15: the hybrid app now runs a real AnimatorState, so the theme
  ## switch transitions over ~160ms instead of snapping; settle frames first.
  for _ in 0 ..< 30:
    discard stepHybridFrame(app, 1100.0'f32, 720.0'f32, TextInputEvent(), clip, 0.016'f32, meas)
  app.buildHybridDrawCmds(meas)
  doAssert app.cmds.len > 25
  let font = initFontEngine(EmbeddedFont)
  var surf = renderToRgba(1100'i32, 720'i32, app.activeTheme().bgApp, app.cmds, font, app.screen.images)
  renderScene3DViewportsSoft(app.screen.nodes, surf.rgba, 1100'i32, 720'i32)
  # Embedded BakedView region should be bright in Light mode, and 3D widget viewport should contain distinct pixels
  let er = app.screen.nodes[embIdx].rect
  let eOff = (clamp(int(er.y + 18.0'f32), 0, 719) * 1100 + clamp(int(er.x + er.w * 0.5'f32), 0, 1099)) * 4
  doAssert surf.rgba[eOff] > 215'u8 and surf.rgba[eOff + 1] > 215'u8, "BakedView stayed dark in Light mode!"
  let vp3 = app.screen.nodes[findNodeIndex(app.screen.nodes, "hybrid3dShowcase")].rect
  let bg3 = app.screen.nodes[findNodeIndex(app.screen.nodes, "hybrid3dShowcase")].scene3d.clearColor
  var diff3d = 0
  for y in countup(int(vp3.y + 8.0'f32), int(vp3.y + vp3.h - 8.0'f32), 6):
    for x in countup(int(vp3.x + 8.0'f32), int(vp3.x + vp3.w - 8.0'f32), 6):
      let o = (y * 1100 + x) * 4
      if abs(int(surf.rgba[o]) - int(bg3.r)) + abs(int(surf.rgba[o + 1]) - int(bg3.g)) +
         abs(int(surf.rgba[o + 2]) - int(bg3.b)) > 20: inc diff3d
  doAssert diff3d > 80, "Expected hybrid3dShowcase 3D widget pixels, got " & $diff3d

## Phase 16: widget table/forms catalog layout + retained state across rebuilds.

proc testWidgetI18nArgsAndRichScratch() =
  let meas = makeMockTextMeasurer()
  var store = initI18nStore("en-US", "en-US")
  store.registerCatalog(parseLocaleCatalog(
    """{"schemaVersion":"1.0.0","locale":"en-US","displayName":"English","direction":"ltr","messages":{"greet":"Hello {name}"}}"""))
  var argsA = initTable[string, string]()
  argsA["name"] = "Ação"
  var argsB = initTable[string, string]()
  argsB["name"] = "日本語"
  let tree = column(id = "i18nArgsRoot", crossAlign = caaStart, children = @[
    text(id = "tA", i18nKey = "greet", i18nArgs = argsA, text = "fallbackA"),
    text(id = "tB", i18nKey = "greet", i18nArgs = argsB, text = "fallbackB")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas, store)
  let aIdx = findNodeIndex(nodes, "tA")
  let bIdx = findNodeIndex(nodes, "tB")
  doAssert aIdx >= 0 and bIdx >= 0
  doAssert nodes[aIdx].displayText == "Hello Ação"
  doAssert nodes[bIdx].displayText == "Hello 日本語"
  var rects = initTable[string, Rect]()
  let richTree = column(id = "richScratchRoot", crossAlign = caaStart, children = @[
    sizedBox(id = "rb1", w = 80.0'f32, h = -1.0'f32, child =
      richText(id = "r1", spans = @[RichSpan(text: "Ação coração "), RichSpan(text: "über €100")])),
    sizedBox(id = "rb2", w = 200.0'f32, h = -1.0'f32, child =
      richText(id = "r2", spans = @[RichSpan(text: "日本語")]))])
  reconcileAndLayout(richTree, 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas,
                     layoutRects = addr rects)
  doAssert rects["r1"].h > rects["r2"].h,
    "rich text scratch must not leak wrapped content between widgets"

proc testWidgetInspector() =
  ## Inspector JSON snapshots stay deterministic and structural.
  let t = column(id = "root", children = @[
    button(id = "ok", text = "OK", variant = bvPrimary),
    text(id = "lbl", text = "hi")])
  let j = widgetToJson(t)
  doAssert j["id"].getStr() == "root" and j["kind"].getStr() == "wkColumn"
  doAssert j["children"].len == 2
  doAssert j["children"][0]["id"].getStr() == "ok"
  doAssert j["children"][0]["kind"].getStr() == "wkButton"
  doAssert j["children"][1]["text"].getStr() == "hi"
  doAssert widgetToJson(t, maxDepth = 0)["truncated"].getInt() == 2
  var retained = initRetainedStore()
  var outNodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(column(id = "inspRoot", children = @[button(id = "ok", text = "OK")]),
                     200.0'f32, 100.0'f32, retained, outNodes, inp, evs, makeMockTextMeasurer())
  let nj = nodesToJson(outNodes)
  var found = false
  for o in nj:
    if o["id"].getStr() == "ok":
      found = true
      doAssert o["rect"]["w"].getFloat() > 0.0
      if o.hasKey("parent"): doAssert o["parent"].getStr() == "inspRoot"
  doAssert found, "emitted button node missing from inspector output"
  let at = A11yTree(rootTitle: "Root", focusedId: "ok", nodes: @[
    A11yNode(id: "ok", role: arButton, name: "OK", focusable: true, focused: true)])
  let aj = a11yToJson(at)
  doAssert aj["rootTitle"].getStr() == "Root" and aj["focusedId"].getStr() == "ok"
  doAssert aj["nodes"][0]["role"].getStr() == "arButton"
  doAssert aj["nodes"][0]["focused"].getBool()

proc runWidgetsTests*() =
  testConstraintsAndFlexLayout()
  testReconcilerStatePreservationAndBlurSweep()
  testI18nThemeTokensAndDualHybridBridges()
  testWidgetI18nArgsAndRichScratch()
  testWidgetInspector()
  testHybridAppEndToEnd()
  runWidgetsTail()
  echo "test_widgets.nim passed (constraints, 3-pass flex, keyed reconciler, i18n, theme tokens, BakedView + ViewportMount, HybridApp, CPU render, Phase 16 widget forms retention, Phase 17 events/spacer)."

when isMainModule:
  runWidgetsTests()
