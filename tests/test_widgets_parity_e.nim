## Wave E (Phases 9/11/12) headless tests: ValueNotifier + snapshot-lite
## hosts, semantics wrappers + a11y tree form values/activation, headless
## WidgetTester harness, and inspector tree dump.
## Mock measurer per tests/mocks/mock_backends; imports mirror parity_a.

import std/[math, strutils, tables]
import contracts/[events, geometry, nodes, os_types, widget_types]
import core/[a11y_tree, inspector, interaction, overlay, widgets_forms]
import widgets/widgets
import ./mocks/mock_backends
import ./widget_tester
import ./widgets_parity_e_helpers


proc testNotifierAndSnapshot() =
  # ValueNotifier[int]: initial, listeners, always-notify, clear, update.
  var n = newValueNotifier(0)
  doAssert n.getValue() == 0
  var c1 = 0
  var c2 = 0
  var lastSeen = -1
  let l1 = proc (v: int) {.closure.} =
    inc c1
    lastSeen = v
  n.addListener(l1)
  n.setValue(5)
  doAssert c1 == 1 and lastSeen == 5 and n.getValue() == 5
  let l2 = proc (v: int) {.closure.} =
    inc c2
  n.addListener(l2)
  doAssert n.listenerCount() == 2
  n.setValue(6)
  doAssert c1 == 2 and c2 == 1 and n.getValue() == 6
  n.clearListeners()
  doAssert n.listenerCount() == 0
  n.setValue(7)
  doAssert c1 == 2 and c2 == 1 and n.getValue() == 7
  var c3 = 0
  let l3 = proc (v: int) {.closure.} =
    inc c3
  n.addListener(l3)
  n.addListener(nil)
  doAssert n.listenerCount() == 1
  n.updateValue(proc (v: int): int {.closure.} = v + 10)
  doAssert n.getValue() == 17 and c3 == 1
  n.updateValue(nil)
  doAssert n.getValue() == 17 and c3 == 1
  # Nil notifier guards.
  var nilN: ValueNotifier[int]
  doAssert nilN.getValue() == 0 and nilN.listenerCount() == 0
  nilN.setValue(1)
  nilN.clearListeners()
  # String notifier with multi-byte UTF-8 payload.
  var ns = newValueNotifier("a")
  var seenS = ""
  let ls = proc (v: string) {.closure.} =
    seenS = v
  ns.addListener(ls)
  ns.setValue("ação")
  doAssert seenS == "ação" and ns.getValue() == "ação"
  # Snapshot[T] constructors.
  doAssert loadingSnapshot[string]().kind == skLoading
  doAssert dataSnapshot("payload").kind == skData
  doAssert dataSnapshot("payload").data == "payload"
  let errSnap = errorSnapshot[string]("boom")
  doAssert errSnap.kind == skError and errSnap.error == "boom"
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  # snapshotHost kind=1 preselects the content child at construction.
  let host = snapshotHost("snap1", 1'i32,
                          loading = text(id = "snapLoad", text = "Loading"),
                          content = text(id = "snapData", text = "DataHere"),
                          error = text(id = "snapErr", text = "Err"))
  doAssert host.kind == wkSnapshot and host.snapKind == 1'i32
  doAssert host.children.len == 1 and host.children[0].id == "snapData"
  recE(host, retained, nodes)
  doAssert findNodeIndex(nodes, "snapData") >= 0
  doAssert findNodeIndex(nodes, "snapLoad") < 0
  doAssert findNodeIndex(nodes, "snapErr") < 0
  # snapshotHost out-of-range kind falls back to loading.
  let host0 = snapshotHost("snap0", 9'i32,
                           loading = text(id = "snapLoad0", text = "Loading"),
                           content = text(id = "snapData0", text = "Data"),
                           error = text(id = "snapErr0", text = "Err"))
  var retained0 = initRetainedStore()
  var nodes0: seq[InteractiveNode] = @[]
  recE(host0, retained0, nodes0)
  doAssert findNodeIndex(nodes0, "snapLoad0") >= 0
  doAssert findNodeIndex(nodes0, "snapData0") < 0
  # snapshotString data node carries the payload text.
  let ss = snapshotString("snapS", dataSnapshot("Payload"))
  doAssert ss.snapKind == 1'i32 and ss.children.len == 1
  doAssert ss.children[0].id == "snapS:data"
  var retainedS = initRetainedStore()
  var nodesS: seq[InteractiveNode] = @[]
  recE(ss, retainedS, nodesS)
  doAssert nodeE(nodesS, "snapS:data").displayText == "Payload"
  doAssert nodeE(nodesS, "snapS:data").text == "Payload"
  # snapshotString loading/error children (AUDIT §5.2: spinner row + danger).
  let sl = snapshotString("snapL", loadingSnapshot[string]())
  doAssert sl.snapKind == 0'i32 and sl.children[0].id == "snapL:loadingrow"
  doAssert sl.children[0].children.len == 2
  doAssert sl.children[0].children[0].id == "snapL:spinner"
  doAssert sl.children[0].children[0].kind == wkProgress
  doAssert sl.children[0].children[1].text == "Loading..."
  let se = snapshotString("snapE", errorSnapshot[string]("falha"))
  doAssert se.snapKind == 2'i32 and se.children[0].id == "snapE:error"
  doAssert se.children[0].text == "falha"
  doAssert se.children[0].styleNormal.textColor == defaultDarkTheme().danger

proc testSemanticsWidgets() =
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  # semantics(): stamps label/hint/value onto the emitted child node.
  let tree = semantics("sem1", button(id = "semBtn", text = "Save"),
                       label = "Save document", hint = "Saves now",
                       value = "ready")
  recE(tree, retained, nodes)
  let sb = nodeE(nodes, "semBtn")
  doAssert sb.a11yLabel == "Save document"
  doAssert sb.a11yHint == "Saves now"
  doAssert sb.a11yValue == "ready"
  # mergeSemantics(): container panel node carries the merged label.
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  let mtree = mergeSemantics("merge1", "Group label", @[
    text(id = "mTxt", text = "Inside"), button(id = "mBtn", text = "Go")])
  recE(mtree, retained2, nodes2)
  doAssert nodeE(nodes2, "merge1").a11yLabel == "Group label"
  doAssert findNodeIndex(nodes2, "mTxt") >= 0
  doAssert findNodeIndex(nodes2, "mBtn") >= 0
  # excludeSemantics(): layout-neutral — button stays laid out/emitted but is
  # flagged excluded and absent from the A11yTree.
  var retained3 = initRetainedStore()
  var nodes3: seq[InteractiveNode] = @[]
  let etree = column(id = "exRoot", children = @[
    excludeSemantics(button(id = "exBtn", text = "Hidden")),
    text(id = "exTxt", text = "Shown")])
  recE(etree, retained3, nodes3)
  doAssert findNodeIndex(nodes3, "exBtn") >= 0
  doAssert nodeE(nodes3, "exBtn").excludeSemantics
  doAssert nodeE(nodes3, "exBtn").rect.w > 0.0'f32
  doAssert findNodeIndex(nodes3, "exTxt") >= 0
  var exScr = ScreenIR(screenId: "exA11y", nodes: nodes3)
  let exTree = buildA11yTree(exScr, UiInputState(), initOverlays(exScr))
  for an in exTree.nodes:
    doAssert an.id != "exBtn"
  # Raw wkSemantics wrapper propagates label/hint/value to emitted children.
  var retained4 = initRetainedStore()
  var nodes4: seq[InteractiveNode] = @[]
  let rawSem = Widget(id: "semRaw", kind: wkSemantics, visible: true,
    semLabel: "Grupo ação", semHint: "dica 日本語", semValue: "€100",
    children: @[button(id = "rawBtn", text = "Go")])
  recE(rawSem, retained4, nodes4)
  let rb = nodeE(nodes4, "rawBtn")
  doAssert rb.a11yLabel == "Grupo ação" and rb.a11yHint == "dica 日本語" and
    rb.a11yValue == "€100"

proc manualA11yScreen(): ScreenIR =
  result = ScreenIR(
    screenId: "a11yScreen", title: "A11y",
    refW1: 800.0'f32, refH1: 600.0'f32, refW2: 800.0'f32, refH2: 600.0'f32,
    minWindowW: 200.0'f32, minWindowH: 200.0'f32,
    nodes: @[
      InteractiveNode(id: "sw1", kind: nkSwitch, zOrder: 0'i32, visible: true,
                      baseVisible: true, text: "WiFi", a11yLabel: "WiFi toggle",
                      a11yHint: "Turns wireless on or off",
                      rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 120.0'f32, h: 30.0'f32),
                      form: FormControlSpec(checked: true, selectedIndex: -1'i32)),
      InteractiveNode(id: "sld1", kind: nkSlider, zOrder: 1'i32, visible: true,
                      baseVisible: true, text: "Volume", a11yLabel: "Volume",
                      rect: Rect(x: 10.0'f32, y: 50.0'f32, w: 200.0'f32, h: 28.0'f32),
                      form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32,
                                            sliderValue: 25.0'f32,
                                            selectedIndex: -1'i32)),
      InteractiveNode(id: "prg1", kind: nkProgress, zOrder: 2'i32, visible: true,
                      baseVisible: true, text: "Loading", a11yLabel: "Loading data",
                      rect: Rect(x: 10.0'f32, y: 90.0'f32, w: 200.0'f32, h: 16.0'f32),
                      form: FormControlSpec(progressValue: 0.5'f32,
                                            indeterminate: true,
                                            selectedIndex: -1'i32))])

proc testA11yTreeAndActivation() =
  var scr = manualA11yScreen()
  var ov = initOverlays(scr)
  var inp = UiInputState(focusedId: "sw1")
  let tree = buildA11yTree(scr, inp, ov)
  let swA = a11yById(tree, "sw1")
  doAssert swA.role == arSwitch and swA.value == "on"
  doAssert swA.hint == "Turns wireless on or off"
  doAssert swA.name == "WiFi toggle" and swA.focusable and swA.focused
  let sldA = a11yById(tree, "sld1")
  doAssert sldA.role == arSlider and sldA.value == "25%"
  let prgA = a11yById(tree, "prg1")
  doAssert prgA.role == arProgress and prgA.value == "indeterminate"
  let desc = describeFocusedA11y(tree)
  doAssert "WiFi toggle" in desc and ": on" in desc
  doAssert "Turns wireless on or off" in desc
  # Switch activation: Enter -> evClick; forms machinery toggles on evClick.
  var evs: seq[UiEvent] = @[]
  doAssert handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaEnter), evs)
  doAssert evs.len == 1 and evs[0].kind == evClick and evs[0].targetId == "sw1"
  discard updateFormWidgets(scr.nodes, inp, TextInputEvent(), evs)
  doAssert not scr.nodes[findNodeIndex(scr.nodes, "sw1")].form.checked
  # Slider activation: Right -> +5% default step, evChange payload round(ratio*1000).
  inp.focusedId = "sld1"
  var evs2: seq[UiEvent] = @[]
  doAssert handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaRight), evs2)
  let sldIdx = findNodeIndex(scr.nodes, "sld1")
  doAssert abs(scr.nodes[sldIdx].form.sliderValue - 30.0'f32) < 0.01'f32
  doAssert hasEvent(evs2, evChange, "sld1")
  var sldChangeRow = -99'i32
  for ev in evs2:
    if ev.kind == evChange and ev.targetId == "sld1": sldChangeRow = ev.rowIndex
  doAssert sldChangeRow == 300'i32
  # At max, Right is a no-op and reports false.
  scr.nodes[sldIdx].form.sliderValue = 100.0'f32
  var evs3: seq[UiEvent] = @[]
  doAssert not handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaRight), evs3)
  doAssert evs3.len == 0
  # Inspector dump over the same manual screen.
  let dump = describeScreenTree(scr)
  doAssert "screen a11yScreen nodes=3 window=800x600" in dump
  doAssert "sw1" in dump and "[nkSwitch]" in dump and "[nkSlider]" in dump
  doAssert "#0 sw1 [nkSwitch] x=10 y=10 w=120 h=30" in dump
  # Checkbox/radio form-state values on a separate tiny screen.
  var scr2 = ScreenIR(
    screenId: "chkScreen", refW1: 400.0'f32, refH1: 300.0'f32,
    refW2: 400.0'f32, refH2: 300.0'f32, minWindowW: 200.0'f32,
    minWindowH: 200.0'f32,
    nodes: @[
      InteractiveNode(id: "cb1", kind: nkCheckbox, visible: true, baseVisible: true,
                      text: "Agree",
                      rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 120.0'f32, h: 24.0'f32),
                      form: FormControlSpec(checked: true, selectedIndex: -1'i32)),
      InteractiveNode(id: "rd1", kind: nkRadio, visible: true, baseVisible: true,
                      text: "Choice",
                      rect: Rect(x: 0.0'f32, y: 30.0'f32, w: 120.0'f32, h: 24.0'f32),
                      form: FormControlSpec(checked: false, selectedIndex: -1'i32))])
  let tree2 = buildA11yTree(scr2, UiInputState(), initOverlays(scr2))
  doAssert a11yById(tree2, "cb1").value == "checked"
  doAssert a11yById(tree2, "rd1").value == "not checked"

proc testWidgetTester() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  let app = column(id = "appCol", crossAlign = caaStart, children = @[
    text(id = "t1", text = "Hello"),
    button(id = "b1", text = "Go", fixedW = 100.0'f32, fixedH = 36.0'f32),
    textInput(id = "in1", text = "")])
  t.pumpWidget(app, meas)
  doAssert t.findNode("t1") >= 0 and t.findNode("b1") >= 0
  doAssert t.findNode("missing") < 0
  doAssert t.rects["t1"].h > 10.0'f32
  let r1 = t.nodes[t.findNode("t1")].rect
  doAssert abs(r1.h - 17.5'f32) < 0.01'f32
  t.expectRect("t1", Rect(x: 0.0'f32, y: 0.0'f32, w: r1.w, h: r1.h))
  doAssert "b1" in t.dumpTree()
  doAssert t.events.len == 0
  # Tap the button: press+release frames emit evClick for b1.
  doAssert t.tapId("b1")
  doAssert hasEvent(t.events, evClick, "b1")
  doAssert not t.tapId("missing")
  # Type multi-byte UTF-8 into the text input through the focused node.
  doAssert t.enterText("in1", "ação")
  doAssert t.nodeText("in1") == "ação"
  doAssert t.nodeText("missing") == ""
  # Re-pump: events cleared, typed text retained via syncRetainedState.
  t.pumpWidget(app, meas)
  doAssert t.events.len == 0
  doAssert t.nodeText("in1") == "ação"


proc runWidgetsParityETests*() =
  testNotifierAndSnapshot()
  testSemanticsWidgets()
  testA11yTreeAndActivation()
  runWidgetsParityETail()
  testWidgetTester()
  echo "test_widgets_parity_e.nim passed (ValueNotifier/snapshot-lite, semantics + a11y roles/values/activation, focus groups, frame step wiring, WidgetTester, inspector dump, UTF-8 type-in)."

when isMainModule:
  runWidgetsParityETests()
