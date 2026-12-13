## Headless unit & CPU framebuffer verification for Flutter-Style Widget Layer (docs/13).

import std/[strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types, widget_types]
import core/[draw_builder, i18n, interaction, ir_loader, multiline_text, scene3d, text_input,
             virtual_list, widgets_forms, widgets_table]
import backends/[font_stb, render_software]
import widgets/widgets
import app/hybrid_state
import ./mocks/mock_backends

type
  EventSink* = ref object
    presses: int
    kinds: seq[UiEventKind]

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
proc testWidgetFormsCatalogRetention() =
  let meas = makeMockTextMeasurer()
  let clip = makeMockClipboard()
  proc tblRows(): seq[seq[string]] =
    @[@["Ação", "30"], @["über", "10"], @["日本語", "20"], @["Mesh-9", "40"],
      @["Beta", "50"], @["Gamma", "60"], @["Delta", "70"], @["Epsilon", "80"],
      @["Zeta", "90"], @["Eta", "100"]]
  proc buildTree(rows: seq[seq[string]]): Widget =
    column(id = "formsCol", gap = 8.0'f32, padding = padAll(10.0'f32), crossAlign = caaStart, children = @[
      table(id = "wTbl", columns = @[
        TableColSpec(title: "Name", width: 80.0'f32, align: taLeft, sortable: true),
        TableColSpec(title: "Score", width: 120.0'f32, align: taRight, sortable: true)], rows = rows),
      row(id = "radioRow", gap = 12.0'f32, children = @[
        radio(id = "radA", checked = true, label = "Ação", group = "grp16"),
        radio(id = "radB", checked = false, label = "über", group = "grp16")]),
      select(id = "wSel", options = @["Beta", "Ação", "€100"], selectedIndex = 0'i32),
      slider(id = "wSld", minValue = 0.0'f32, maxValue = 100.0'f32, step = 25.0'f32, value = 130.0'f32),
      textArea(id = "wTa", text = "ação", placeholder = "Notes"),
      richText(id = "wRich", spans = @[RichSpan(text: "Ação", bold: true), RichSpan(text: " €100", code: true)])
    ])

  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(buildTree(tblRows()), 800.0'f32, 900.0'f32, retained, nodes, input, evs, meas)
  let tIdx = findNodeIndex(nodes, "wTbl")
  doAssert tIdx >= 0 and nodes[tIdx].kind == nkTable
  doAssert nodes[tIdx].tableState.rows.len == 10 and nodes[tIdx].tableState.sortCol == -1'i32
  doAssert abs(nodes[tIdx].rect.h - (30.0'f32 + 10.0'f32 * 24.0'f32)) < 0.01'f32
  let sIdx = findNodeIndex(nodes, "wSld")
  doAssert nodes[sIdx].kind == nkSlider and abs(nodes[sIdx].form.sliderValue - 100.0'f32) < 0.01'f32 # clamped from 130
  let selIdx = findNodeIndex(nodes, "wSel")
  doAssert nodes[selIdx].kind == nkSelect and nodes[selIdx].text == "Beta"
  let richIdx = findNodeIndex(nodes, "wRich")
  doAssert nodes[richIdx].kind == nkRichText and nodes[richIdx].spans.len == 2
  doAssert nodes[richIdx].text.contains("€100")

  # Mutate runtime state: sort table (selection tracks the row), scroll, slider, select, radio, textarea edit.
  nodes[tIdx].tableState.selectedRow = 1'i32 # "über"
  sortTableByColumn(nodes[tIdx], 1'i32)
  doAssert nodes[tIdx].tableState.rows[0][0] == "über"
  doAssert nodes[tIdx].tableState.selectedRow == 0'i32
  nodes[tIdx].tableState.scrollY = 50.0'f32
  doAssert quantizeSliderValue(nodes[sIdx], 0.5'f32) # -> 50 with step 25
  nodes[selIdx].form.selectedIndex = 2'i32
  nodes[selIdx].text = "€100"; nodes[selIdx].displayText = "€100"
  let raIdx = findNodeIndex(nodes, "radA"); let rbIdx = findNodeIndex(nodes, "radB")
  nodes[raIdx].form.checked = false; nodes[rbIdx].form.checked = true
  let taIdx = findNodeIndex(nodes, "wTa")
  doAssert nodes[taIdx].kind == nkTextArea and nodes[taIdx].caretRuneIdx == 4'i32
  processTextAreaInput(nodes[taIdx], input, TextInputEvent(textInput: "é"), clip.ops, meas, evs)
  doAssert nodes[taIdx].text == "açãoé" and nodes[taIdx].taState.undoStack.len == 1
  syncRetainedState(nodes, retained)

  # Dirty rebuild with identical props preserves forms state.
  reconcileAndLayout(buildTree(tblRows()), 900.0'f32, 900.0'f32, retained, nodes, input, evs, meas)
  let t2 = findNodeIndex(nodes, "wTbl")
  doAssert nodes[t2].tableState.rows[0][0] == "über" and nodes[t2].tableState.sortCol == 1'i32
  doAssert not nodes[t2].tableState.sortDescending
  doAssert abs(nodes[t2].tableState.scrollY - 50.0'f32) < 0.01'f32
  doAssert nodes[t2].tableState.selectedRow == 0'i32
  let s2 = findNodeIndex(nodes, "wSld")
  doAssert abs(nodes[s2].form.sliderValue - 50.0'f32) < 0.01'f32
  let sel2 = findNodeIndex(nodes, "wSel")
  doAssert nodes[sel2].form.selectedIndex == 2'i32 and nodes[sel2].text == "€100"
  doAssert not nodes[findNodeIndex(nodes, "radA")].form.checked
  doAssert nodes[findNodeIndex(nodes, "radB")].form.checked
  let ta2 = findNodeIndex(nodes, "wTa")
  doAssert nodes[ta2].text == "açãoé" and nodes[ta2].taState.undoStack.len == 1
  doAssert nodes[ta2].caretRuneIdx == 5'i32

  # Changed rows prop replaces retained rows and resets sort.
  reconcileAndLayout(buildTree(@[@["Only", "1"]]), 900.0'f32, 900.0'f32, retained, nodes, input, evs, meas)
  let t3 = findNodeIndex(nodes, "wTbl")
  doAssert nodes[t3].tableState.rows == @[@["Only", "1"]]
  doAssert nodes[t3].tableState.sortCol == -1'i32

## Phase 17 (ADR-008): closure sugar + router priority + spacer layout.
proc testWidgetEventClosuresAndSpacer() =
  let sink = EventSink(presses: 0, kinds: @[])
  let tree = row(id = "evRow", children = @[
    button(id = "bPing", text = "Ping", onPress = proc () {.closure.} =
      inc sink.presses),
    spacer(id = "sp1"),
    textInput(id = "tiEv", text = "", onEvent = proc (ev: UiEvent) {.closure.} =
      sink.kinds.add(ev.kind))
  ])
  var router = initWidgetEventRouter()
  rebuildWidgetClosures(tree, router)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "bPing", rowIndex: NoRow))
  doAssert sink.presses == 1
  doAssert router.dispatchEvent(UiEvent(kind: evChange, targetId: "tiEv", rowIndex: NoRow))
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "tiEv", rowIndex: NoRow))
  doAssert sink.kinds == @[evChange, evClick]
  doAssert not router.dispatchEvent(UiEvent(kind: evClick, targetId: "nope", rowIndex: NoRow))
  # Generic per-id registration (registerWidgetEvent) + bulk dispatchEvents.
  var router2 = initWidgetEventRouter()
  router2.registerWidgetEvent("bPing", proc (ev: UiEvent) {.closure.} =
    sink.kinds.add(ev.kind))
  doAssert router2.dispatchEvents(@[UiEvent(kind: evMouseEnter, targetId: "bPing", rowIndex: NoRow),
                                    UiEvent(kind: evClick, targetId: "unknown", rowIndex: NoRow)]) == 1
  # Exact (id, kind) registration beats the collected onPress closure.
  router.registerEvent("bPing", evClick, proc (ev: UiEvent) {.closure.} =
    sink.presses += 100)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "bPing", rowIndex: NoRow))
  doAssert sink.presses == 101
  # spacer() absorbs leftover main-axis space between siblings.
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var ns: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  let spTree = row(id = "spRow", children = @[
    text(id = "tA", text = "A"), spacer(id = "spFill"), text(id = "tB", text = "B")])
  reconcileAndLayout(spTree, 300.0'f32, 40.0'f32, retained, ns, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["tA"].w - 7.0'f32) < 0.01'f32
  doAssert abs(rects["spFill"].w - 286.0'f32) < 0.01'f32
  doAssert abs(rects["tB"].x - 293.0'f32) < 0.01'f32

## Phase 17: wkText word-wrap height + per-line draw commands.
proc testWidgetTextWrap() =
  let meas = makeMockTextMeasurer()
  proc buildTree(wrap: bool): Widget =
    column(id = "wrapCol", crossAlign = caaStart, children = @[
      sizedBox(w = 100.0'f32, h = -1.0'f32, id = "wrapBox", child =
        text(id = "wWrapTxt", text = "Ação coração über €100", wrapText = wrap))])
  var retained = initRetainedStore()
  var ns: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(buildTree(false), 400.0'f32, 300.0'f32, retained, ns, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["wWrapTxt"].h - 17.5'f32) < 0.01'f32 # unwrapped single line
  reconcileAndLayout(buildTree(true), 400.0'f32, 300.0'f32, retained, ns, input, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["wWrapTxt"].w - 100.0'f32) < 0.01'f32
  doAssert abs(rects["wWrapTxt"].h - 35.0'f32) < 0.01'f32 # two wrapped lines
  let txtIdx = findNodeIndex(ns, "wWrapTxt")
  doAssert txtIdx >= 0 and ns[txtIdx].wrappedText
  var scr = ScreenIR(refW1: 400.0'f32, refH1: 300.0'f32, nodes: ns)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, input, initTable[string, seq[string]](), meas, cmds)
  var sawCora, sawEuro = false
  var ys: seq[float32] = @[]
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text.contains("coração"): sawCora = true
      if c.text.contains("€100"): sawEuro = true
      if c.text.len > 0: ys.add(c.y)
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawCora and sawEuro
  doAssert ys.len >= 2 and abs(ys[0] - ys[1]) > 1.0'f32

proc runWidgetsTests*() =
  testConstraintsAndFlexLayout()
  testReconcilerStatePreservationAndBlurSweep()
  testI18nThemeTokensAndDualHybridBridges()
  testHybridAppEndToEnd()
  testWidgetFormsCatalogRetention()
  testWidgetEventClosuresAndSpacer()
  testWidgetTextWrap()
  echo "test_widgets.nim passed (constraints, 3-pass flex, keyed reconciler, i18n, theme tokens, BakedView + ViewportMount, HybridApp, CPU render, Phase 16 widget forms retention, Phase 17 events/spacer)."

when isMainModule:
  runWidgetsTests()
