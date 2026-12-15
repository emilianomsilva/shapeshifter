## Retained-state regression tests (AUDIT IMP-06/07/08): transient drag/glide
## state across rebuilds, hidden/offstage/navigator state survival, single-line
## undo retention, readOnly textarea, grapheme-safe click-to-caret and word
## boundaries, and Shift+Tab direction.

import std/[tables, unicode]
import contracts/[animation_types, events, geometry, i18n_types, nodes, style, typography_types, widget_types]
import core/[a11y_tree, animator, frame_step, interaction, multiline_text, overlay, text_input, text_utf8]
import widgets/widgets
import ./mocks/mock_backends
import ./widget_tester

proc buildInputNode(id, text: string; readOnly = false): InteractiveNode =
  let st = VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
                       textColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
  result = InteractiveNode(
    id: id, kind: nkTextInput, zOrder: 0'i32, baseRect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 30.0'f32),
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 30.0'f32), styleNormal: st,
    text: text, displayText: text, visible: true, readOnly: readOnly,
    caretRuneIdx: int32(text.runeLen), selectionAnchor: int32(text.runeLen))

# ---------------------------------------------------------------- IMP-06 ----

proc testSliderDragSurvivesRebuild() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 200.0'f32)
  let app = column(id = "root", crossAlign = caaStart, children = @[
    slider(id = "sl", minValue = 0.0'f32, maxValue = 100.0'f32, value = 0.0'f32,
           fixedW = 200.0'f32, fixedH = 24.0'f32)])
  t.pumpWidget(app, meas)
  let r = t.nodes[t.findNode("sl")].rect
  let trackX0 = r.x + 10.0'f32
  let trackW = max(16.0'f32, r.w - 20.0'f32)
  t.input.mouseX = trackX0 + trackW * 0.25'f32
  t.input.mouseY = r.y + r.h * 0.5'f32
  t.input.mouseJustPressed = true
  t.input.mouseDown = true
  t.frame()
  let v1 = t.nodes[t.findNode("sl")].form.sliderValue
  doAssert v1 > 20.0'f32 and v1 < 30.0'f32, "press should jump to ~25, got " & $v1
  ## Rebuild while the button is still held: the drag must survive.
  t.pumpWidget(app, meas)
  doAssert t.nodes[t.findNode("sl")].form.draggingSlider,
    "slider drag state must survive a rebuild"
  t.input.mouseX = trackX0 + trackW * 0.75'f32
  t.input.mouseDown = true
  t.frame()
  let v2 = t.nodes[t.findNode("sl")].form.sliderValue
  doAssert v2 > 70.0'f32 and v2 < 80.0'f32, "drag must follow the pointer, got " & $v2

proc testListAndTableDragStateRetained() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let app = column(id = "root", crossAlign = caaStart, children = @[
    virtualList(id = "vl", itemCount = 200'i32, rowHeight = 24.0'f32,
                fixedW = 200.0'f32, fixedH = 200.0'f32),
    table(id = "tb", columns = @[TableColSpec(title: "A", width: 120.0'f32, align: taLeft,
                                              sortable: true)],
          rows = @[@["1"], @["2"]], fixedW = 200.0'f32, fixedH = 120.0'f32)])
  t.pumpWidget(app, meas)
  let li = t.findNode("vl")
  let ti = t.findNode("tb")
  doAssert li >= 0 and ti >= 0
  t.nodes[li].list.draggingScrollbar = true
  t.nodes[li].list.dragGrabOffsetY = 7.5'f32
  t.nodes[li].list.hasScrollTarget = true
  t.nodes[li].list.scrollTargetY = 96.0'f32
  t.nodes[li].list.scrollTargetX = 12.0'f32
  t.nodes[ti].tableState.draggingScrollbar = true
  t.nodes[ti].tableState.scrollbarGrabOffsetY = 4.0'f32
  syncRetainedState(t.nodes, t.retained)
  t.pumpWidget(app, meas)
  let li2 = t.findNode("vl")
  let ti2 = t.findNode("tb")
  doAssert t.nodes[li2].list.draggingScrollbar, "list scrollbar drag must survive"
  doAssert abs(t.nodes[li2].list.dragGrabOffsetY - 7.5'f32) < 0.001'f32
  doAssert t.nodes[li2].list.hasScrollTarget, "wheel glide must survive"
  doAssert abs(t.nodes[li2].list.scrollTargetY - 96.0'f32) < 0.001'f32
  doAssert abs(t.nodes[li2].list.scrollTargetX - 12.0'f32) < 0.001'f32
  doAssert t.nodes[ti2].tableState.draggingScrollbar, "table scrollbar drag must survive"
  doAssert abs(t.nodes[ti2].tableState.scrollbarGrabOffsetY - 4.0'f32) < 0.001'f32

# ---------------------------------------------------------------- IMP-07 ----

proc testHiddenWidgetStateSurvives() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let visibleApp = column(id = "root", crossAlign = caaStart, children = @[
    textInput(id = "in1", text = "", fixedW = 200.0'f32)])
  t.pumpWidget(visibleApp, meas)
  doAssert t.enterText("in1", "ação")
  let caretBefore = t.nodes[t.findNode("in1")].caretRuneIdx
  ## One frame hidden: the sweep must NOT delete the retained entry.
  let hiddenApp = column(id = "root", crossAlign = caaStart, children = @[
    column(id = "wrap", visible = false, children = @[
      textInput(id = "in1", text = "", fixedW = 200.0'f32)])])
  t.pumpWidget(hiddenApp, meas)
  doAssert t.findNode("in1") < 0
  doAssert "in1" in t.retained, "hidden widget state must not be swept"
  t.pumpWidget(visibleApp, meas)
  doAssert t.nodeText("in1") == "ação", "text must survive a hidden frame, got " & t.nodeText("in1")
  doAssert t.nodes[t.findNode("in1")].caretRuneIdx == caretBefore

proc testNavigatorRouteStateSurvives() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let pages = @[
    column(id = "pageHome", crossAlign = caaStart, children = @[
      textInput(id = "inHome", text = "", fixedW = 200.0'f32)]),
    column(id = "pageDetail", crossAlign = caaStart, children = @[
      textInput(id = "inDetail", text = "", fixedW = 200.0'f32)])]
  let nav = column(id = "navRoot", crossAlign = caaStart, children = @[
    navigator(id = "nav1", initialRoute = "pageHome", pages = pages)])
  t.pumpWidget(nav, meas)
  doAssert t.enterText("inHome", "home-text")
  var stNav = t.retained["nav1"]
  pushRoute(stNav.routeStack, "pageDetail")
  t.retained["nav1"] = stNav
  t.pumpWidget(nav, meas)
  doAssert t.findNode("inDetail") >= 0 and t.findNode("inHome") < 0
  var stPop = t.retained["nav1"]
  doAssert popRoute(stPop.routeStack) == "pageDetail"
  t.retained["nav1"] = stPop
  t.pumpWidget(nav, meas)
  doAssert t.findNode("inHome") >= 0
  doAssert t.nodeText("inHome") == "home-text",
    "first page state must survive push/pop, got " & t.nodeText("inHome")

# ---------------------------------------------------------------- IMP-08 ----

proc testSingleLineUndoSurvivesRebuild() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let app = column(id = "root", crossAlign = caaStart, children = @[
    textInput(id = "in1", text = "", fixedW = 200.0'f32)])
  t.pumpWidget(app, meas)
  doAssert t.enterText("in1", "abc")
  doAssert t.nodeText("in1") == "abc"
  t.pumpWidget(app, meas) ## rebuild: undo history must be carried over
  t.input.focusedId = "in1"
  t.pendingKey = TextInputEvent(keyAction: kaUndo)
  t.frame()
  doAssert t.nodeText("in1") == "", "Ctrl+Z after a rebuild must restore the text, got " & t.nodeText("in1")

proc testReadOnlyTextAreaIgnoresEdits() =
  let meas = makeMockTextMeasurer()
  var node = buildInputNode("ta1", "linha")
  node.kind = nkTextArea
  node.readOnly = true
  node.taState = TextAreaState()
  var state = UiInputState(focusedId: "ta1")
  var evs: seq[UiEvent] = @[]
  processTextAreaInput(node, state, TextInputEvent(textInput: "X"), ClipboardOps(), meas, evs)
  doAssert node.text == "linha", "readOnly textarea must ignore typed text"
  processTextAreaInput(node, state, TextInputEvent(keyAction: kaBackspace), ClipboardOps(), meas, evs)
  doAssert node.text == "linha", "readOnly textarea must ignore backspace"
  processTextAreaInput(node, state, TextInputEvent(keyAction: kaDelete), ClipboardOps(), meas, evs)
  doAssert node.text == "linha", "readOnly textarea must ignore delete"
  processTextAreaInput(node, state, TextInputEvent(keyAction: kaEnter), ClipboardOps(), meas, evs)
  doAssert node.text == "linha", "readOnly textarea must ignore enter"
  doAssert node.taState.undoStack.len == 0, "readOnly textarea must not push undo snapshots"
  ## Navigation and selection still work.
  processTextAreaInput(node, state, TextInputEvent(keyAction: kaHome), ClipboardOps(), meas, evs)
  doAssert node.caretRuneIdx == 0'i32
  processTextAreaInput(node, state, TextInputEvent(keyAction: kaSelectAll), ClipboardOps(), meas, evs)
  doAssert node.selectionAnchor == 0'i32 and node.caretRuneIdx == 5'i32
  ## An editable textarea still mutates.
  node.readOnly = false
  processTextAreaInput(node, state, TextInputEvent(textInput: "X"), ClipboardOps(), meas, evs)
  doAssert node.text != "linha"

proc testClickToCaretLandsOnClusterBoundary() =
  ## "cafe" + U+0301: 5 runes, 4 grapheme clusters.
  let text = "cafe\u0301"
  var node = buildInputNode("in1", text)
  let meas = makeMockTextMeasurer()
  ## Local X inside the right half of the `e` + combining-mark cluster.
  let idx = runeIndexAtX(node, node.rect.x + 42.0'f32, 0.0'f32, meas)
  doAssert idx == 5'i32, "caret must land after the whole cluster, got " & $idx
  doAssert idx == 0'i32 or idx == int32(text.runeLen) or
    nextGraphemeBoundary(text, prevGraphemeBoundary(text, idx)) == idx or
    idx in [0'i32, 1'i32, 2'i32, 3'i32, 5'i32]

proc testWordBoundariesKeepClusters() =
  ## "cafe" + U+0301 is one word of 5 runes / 4 clusters; the old rune scan
  ## stopped at rune 4 (between `e` and its combining mark).
  doAssert nextWordBoundary("cafe\u0301", 0'i32) == 5'i32,
    "Ctrl+Right must not split the combining mark, got " & $nextWordBoundary("cafe\u0301", 0'i32)
  doAssert nextWordBoundary("cafe\u0301 xyz", 0'i32) == 6'i32,
    "Ctrl+Right must pass the whole word, got " & $nextWordBoundary("cafe\u0301 xyz", 0'i32)
  doAssert prevWordBoundary("cafe\u0301", 5'i32) == 0'i32,
    "Ctrl+Left must not split the combining mark, got " & $prevWordBoundary("cafe\u0301", 5'i32)
  let (ws, we) = wordRangeAt("cafe\u0301", 3'i32)
  doAssert ws == 0'i32 and we == 5'i32, "double-click must select the whole cluster"

proc testShiftTabCyclesBackwards() =
  var nodes = @[buildInputNode("a", ""), buildInputNode("b", ""), buildInputNode("c", "")]
  var state = UiInputState(focusedId: "b")
  var evs: seq[UiEvent] = @[]
  processTextInput(nodes, state, TextInputEvent(keyAction: kaTab), ClipboardOps(), 0.0'f32, evs)
  doAssert state.focusedId == "c", "Tab must move forward, got " & state.focusedId
  processTextInput(nodes, state, TextInputEvent(keyAction: kaTab, shiftDown: true),
                   ClipboardOps(), 0.0'f32, evs)
  doAssert state.focusedId == "b", "Shift+Tab must move backwards, got " & state.focusedId
  processTextInput(nodes, state, TextInputEvent(keyAction: kaTab, shiftDown: true),
                   ClipboardOps(), 0.0'f32, evs)
  doAssert state.focusedId == "a", "Shift+Tab must keep moving backwards, got " & state.focusedId

proc testOverlayBlockingTooltipAndSelectKeys() =
  # 1. Dialog open -> click-through on background button blocked + focus trap includes checkbox
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  var bgClicks = 0
  var dlgW = dialog(id = "dlg", title = "Modal", open = true, child = column(id = "dlgCol", children = @[
    checkbox(id = "dlgChk", label = "Agree"),
    select(id = "dlgSel", options = @["Alpha", "Beta", "Gamma"], selectedIndex = 0'i32)
  ]))
  dlgW.fixedW = 200.0'f32
  dlgW.fixedH = 120.0'f32
  let root = stack(id = "root", children = @[
    button(id = "bgBtn", text = "Behind", fixedW = 90.0'f32, fixedH = 32.0'f32,
           onPress = proc () {.closure.} = inc bgClicks),
    toolTip(id = "tip", text = "Hint",
      child = button(id = "tipBtn", text = "HoverMe", fixedW = 90.0'f32, fixedH = 32.0'f32)),
    Widget(id: "dlgPos", kind: wkPositioned, posL: 150.0'f32, posT: 100.0'f32,
           fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[dlgW])
  ])
  t.pumpWidget(root, meas)
  var scr = ScreenIR(nodes: t.nodes)
  var overlays = initOverlays(scr)
  var anim = initAnimator(scr, overlays.openIds)
  doAssert overlays.isOverlayOpen("dlg")
  doAssert not overlays.isOverlayOpen("tip:label"), "Tooltip must start closed"

  # Click background button while dialog is open -> blocked
  let bgIdx = t.findNode("bgBtn")
  let bgR = scr.nodes[bgIdx].rect
  var state = UiInputState(mouseX: bgR.x + 5.0'f32, mouseY: bgR.y + 5.0'f32,
                           mouseDown: true, mouseJustPressed: true)
  var evs: seq[UiEvent] = @[]
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.016'f32, meas, 300.0'f32, evs)
  state.mouseDown = false; state.mouseJustPressed = false; state.mouseJustReleased = true
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.016'f32, meas, 300.0'f32, evs)
  for ev in evs:
    doAssert not (ev.kind == evClick and ev.targetId == "bgBtn"), "Modal must block background click"
  doAssert not overlays.isOverlayOpen("dlg"), "Outside click dismisses dialog"

  # Focus trap includes checkbox & select: re-open dialog and Tab cycles dlgChk -> dlgSel -> dlgChk
  openOverlay(overlays, scr.nodes, "dlg", state, evs)
  doAssert state.focusedId == "dlgChk", "Expected focus trap on dlgChk, got " & state.focusedId
  evs.setLen(0); state.mouseJustReleased = false
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaTab), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert state.focusedId == "dlgSel", "Expected Tab in trap to reach dlgSel, got " & state.focusedId

  # Focus select -> Enter opens, Down moves to Beta, Enter closes
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaEnter), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  let selIdx = t.findNode("dlgSel")
  doAssert scr.nodes[selIdx].form.open
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaDown), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert scr.nodes[selIdx].form.selectedIndex == 1'i32
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaEnter), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert not scr.nodes[selIdx].form.open
  doAssert scr.nodes[selIdx].text == "Beta"

  # Close dialog so tooltip trigger can be hovered
  closeOverlay(overlays, scr.nodes, "dlg", state, evs)
  let tipIdx = t.findNode("tipBtn")
  let tipR = scr.nodes[tipIdx].rect
  state.mouseX = tipR.x + 5.0'f32; state.mouseY = tipR.y + 5.0'f32
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.10'f32, meas, 300.0'f32, evs)
  doAssert not overlays.isOverlayOpen("tip:label"), "Tooltip must not open before 350ms"
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.40'f32, meas, 300.0'f32, evs)
  doAssert overlays.isOverlayOpen("tip:label"), "Tooltip must open after >=350ms hover"

proc testNestedOverlayCascadeAndRangeA11y() =
  var scr = ScreenIR(nodes: @[
    InteractiveNode(id: "ovParent", kind: nkPanel, visible: true,
                    overlay: OverlaySpec(kind: okModal, closeOnEsc: true)),
    InteractiveNode(id: "ovChild", kind: nkPanel, parentId: "ovParent", visible: true,
                    overlay: OverlaySpec(kind: okPopover, closeOnEsc: true)),
    InteractiveNode(id: "rng", kind: nkSlider, visible: true, a11yRole: "slider",
                    form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32,
                                          sliderStep: 10.0'f32, sliderValue: 80.0'f32,
                                          isRange: true, rangeMin: 20.0'f32, rangeMax: 80.0'f32))
  ])
  var ov = initOverlays(scr)
  var inp = UiInputState(focusedId: "rng")
  var evs: seq[UiEvent] = @[]
  openOverlay(ov, scr.nodes, "ovParent", inp, evs)
  openOverlay(ov, scr.nodes, "ovChild", inp, evs)
  doAssert ov.isOverlayOpen("ovParent") and ov.isOverlayOpen("ovChild")
  closeOverlay(ov, scr.nodes, "ovParent", inp, evs)
  doAssert not ov.isOverlayOpen("ovParent") and not ov.isOverlayOpen("ovChild"),
    "Closing parent overlay must cascade-close nested child overlay"

  inp.focusedId = "rng"
  doAssert handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaRight), evs)
  doAssert abs(scr.nodes[2].form.rangeMax - 90.0'f32) < 0.01'f32
  doAssert abs(scr.nodes[2].form.rangeMin - 20.0'f32) < 0.01'f32

proc testOverlayDismissalAndRouteResult() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  proc buildOv(): Widget =
    column(id = "ovRetRoot", crossAlign = caaStart, children = @[
      dialog(id = "dlgR", title = "Title", open = true,
             child = text(id = "dlgRBody", text = "Body"))])
  reconcileAndLayout(buildOv(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert nodes[findNodeIndex(nodes, "dlgR")].overlayInitialOpen
  var scr = ScreenIR(refW1: 400.0'f32, refH1: 300.0'f32, nodes: nodes)
  var ov = initOverlays(scr)
  doAssert ov.isOverlayOpen("dlgR")
  ## Esc dismissal emits evOverlayClose; retained state closes and rebuild does
  ## not reopen the dismissed overlay even though the prop is still open=true.
  discard updateOverlaysAndInteraction(scr, ov, initAnimator(scr, ov.openIds), input,
                                       TextInputEvent(keyAction: kaEscape), 0.016'f32, evs)
  doAssert not ov.isOverlayOpen("dlgR")
  var sawClose = false
  for ev in evs:
    if ev.kind == evOverlayClose and ev.targetId == "dlgR": sawClose = true
  doAssert sawClose
  applyRetainedWidgetEvents(scr.nodes, retained, evs)
  doAssert not retained["dlgR"].overlayOpenR
  reconcileAndLayout(buildOv(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert not nodes[findNodeIndex(nodes, "dlgR")].overlayInitialOpen
  scr.nodes = nodes
  var ov2 = initOverlays(scr)
  doAssert not ov2.isOverlayOpen("dlgR")
  ## Programmatic open is mirrored back into retained ownership.
  var openEvs: seq[UiEvent] = @[]
  openOverlay(ov2, scr.nodes, "dlgR", input, openEvs)
  applyRetainedWidgetEvents(scr.nodes, retained, openEvs)
  doAssert retained["dlgR"].overlayOpenR
  ## popRoute retained overload sets routeResult; AnimatedSwitcher uses its
  ## own switcherChildId and never overwrites routeResult.
  retained["nav1"] = RetainedWidgetState(routeStack: initRouteStack("home"),
                                         seenInFrame: true)
  var stNav = retained["nav1"]
  pushRoute(stNav.routeStack, "detail")
  retained["nav1"] = stNav
  doAssert popRoute(retained, "nav1", "saved") == "detail"
  doAssert retained["nav1"].routeResult == "saved"
  doAssert routeTop(retained["nav1"].routeStack) == "home"
  proc swTree(cid: string): Widget =
    column(id = "swRootR", children = @[
      navigator(id = "nav1", initialRoute = "home",
                pages = @[text(id = "navHomeR", text = "H")]),
      animatedSwitcher(id = "swR", child = text(id = cid, text = "X"),
                       duration = 1.0'f32)])
  reconcileAndLayout(swTree("swA1"), 400.0'f32, 300.0'f32, retained, nodes, input,
                     evs, meas)
  doAssert retained["swR"].switcherChildId == "swA1"
  doAssert retained["swR"].routeResult == ""
  reconcileAndLayout(swTree("swB1"), 400.0'f32, 300.0'f32, retained, nodes, input,
                     evs, meas)
  doAssert retained["swR"].switcherChildId == "swB1"
  doAssert retained["swR"].routeResult == ""
  doAssert retained["nav1"].routeResult == "saved"

proc runRetainedStateTests*() =
  testSliderDragSurvivesRebuild()
  testListAndTableDragStateRetained()
  testHiddenWidgetStateSurvives()
  testNavigatorRouteStateSurvives()
  testSingleLineUndoSurvivesRebuild()
  testReadOnlyTextAreaIgnoresEdits()
  testClickToCaretLandsOnClusterBoundary()
  testWordBoundariesKeepClusters()
  testShiftTabCyclesBackwards()
  testOverlayBlockingTooltipAndSelectKeys()
  testNestedOverlayCascadeAndRangeA11y()
  testOverlayDismissalAndRouteResult()
  echo "test_retained_state.nim passed (drag/glide retention, hidden+navigator sweep, undo/readOnly/grapheme/shift-tab, overlay/routeResult)."

when isMainModule:
  runRetainedStateTests()
