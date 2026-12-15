## Tail helpers for tests/test_widgets.nim (forms retention, event closures, text wrap).

import std/[strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types, widget_types]
import core/[draw_builder, interaction, multiline_text, widgets_forms, widgets_table]
import backends/[font_stb]
import widgets/widgets
import ./mocks/mock_backends

type
  EventSink = ref object
    presses: int
    kinds: seq[UiEventKind]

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

proc runWidgetsTail*() =
  testWidgetFormsCatalogRetention()
  testWidgetEventClosuresAndSpacer()
  testWidgetTextWrap()
