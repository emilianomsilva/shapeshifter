## Retained-state regression tests (AUDIT IMP-06/07/08): transient drag/glide
## state across rebuilds, hidden/offstage/navigator state survival, single-line
## undo retention, readOnly textarea, grapheme-safe click-to-caret and word
## boundaries, and Shift+Tab direction.

import std/[strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types, widget_types]
import core/[multiline_text, text_input, text_utf8]
import widgets/widgets
import ./mocks/mock_backends
import ./retained_state_helpers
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

proc testTextAreaWrapCacheSurvivesRebuild() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let app = column(id = "taWrapRoot", crossAlign = caaStart, children = @[
    textArea(id = "taWrap", text = "alpha beta gamma delta epsilon zeta",
             showLineNumbers = false, wordWrap = true,
             fixedW = 120.0'f32, fixedH = 80.0'f32)])
  t.pumpWidget(app, meas)
  let idx = t.findNode("taWrap")
  doAssert idx >= 0
  var state = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  emitTextAreaDrawCmds(t.nodes[idx], state, t.nodes[idx].styleNormal, 1.0'f32, meas, cmds)
  doAssert t.nodes[idx].taState.wrapCacheValid and t.nodes[idx].taState.wrapCacheLines.len > 1
  let wrappedLen = t.nodes[idx].taState.wrapCacheLines.len
  syncRetainedState(t.nodes, t.retained)
  doAssert t.retained["taWrap"].taWrapValid and
           t.retained["taWrap"].taWrapLines.len == wrappedLen
  t.pumpWidget(app, meas)
  let idx2 = t.findNode("taWrap")
  doAssert idx2 >= 0 and t.nodes[idx2].taState.wrapCacheValid
  var calls = 0
  let counting: TextMeasurer = proc (text: string; fs: float32; fw: int32; mono: bool): float32 =
    inc calls
    result = meas(text, fs, fw, mono)
  cmds.setLen(0)
  emitTextAreaDrawCmds(t.nodes[idx2], state, t.nodes[idx2].styleNormal, 1.0'f32, counting, cmds)
  doAssert calls == 0, "restored textarea wrap cache should not rewrap, calls=" & $calls
  ## Runtime edit: rebuild carries the edited text and its fresh wrap cache.
  var taInput = UiInputState(focusedId: "taWrap")
  var evs: seq[UiEvent] = @[]
  processTextAreaInput(t.nodes[idx2], taInput, TextInputEvent(textInput: "X"),
                       ClipboardOps(), meas, evs)
  doAssert t.nodes[idx2].text.contains("X") and t.nodes[idx2].taState.textRevision > 0'i32
  syncRetainedState(t.nodes, t.retained)
  t.pumpWidget(app, meas)
  let idx3 = t.findNode("taWrap")
  doAssert idx3 >= 0 and t.nodes[idx3].text.contains("X")
  doAssert t.nodes[idx3].taState.wrapCacheValid
  calls = 0
  cmds.setLen(0)
  emitTextAreaDrawCmds(t.nodes[idx3], state, t.nodes[idx3].styleNormal, 1.0'f32, counting, cmds)
  doAssert calls == 0, "edited textarea cache should survive rebuild, calls=" & $calls
  ## Changed prop text invalidates retained lines and rewraps on next draw.
  let changed = column(id = "taWrapRoot", crossAlign = caaStart, children = @[
    textArea(id = "taWrap", text = "short", showLineNumbers = false, wordWrap = true,
             fixedW = 120.0'f32, fixedH = 80.0'f32)])
  t.pumpWidget(changed, meas)
  let idx4 = t.findNode("taWrap")
  doAssert idx4 >= 0 and t.nodes[idx4].text == "short"
  doAssert t.nodes[idx4].taState.wrapCacheTextRevision != t.nodes[idx4].taState.textRevision
  cmds.setLen(0)
  emitTextAreaDrawCmds(t.nodes[idx4], state, t.nodes[idx4].styleNormal, 1.0'f32, meas, cmds)
  doAssert t.nodes[idx4].taState.wrapCacheLines.len == 1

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

proc runRetainedStateTests*() =
  testSliderDragSurvivesRebuild()
  testListAndTableDragStateRetained()
  testHiddenWidgetStateSurvives()
  testNavigatorRouteStateSurvives()
  testSingleLineUndoSurvivesRebuild()
  testReadOnlyTextAreaIgnoresEdits()
  testClickToCaretLandsOnClusterBoundary()
  testWordBoundariesKeepClusters()
  testTextAreaWrapCacheSurvivesRebuild()
  testShiftTabCyclesBackwards()
  runRetainedStateTail()
  echo "test_retained_state.nim passed (drag/glide retention, hidden+navigator sweep, undo/readOnly/grapheme/shift-tab, overlay/routeResult)."

when isMainModule:
  runRetainedStateTests()
