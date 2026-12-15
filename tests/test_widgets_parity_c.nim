## Wave C (Phases 5-6) headless tests: spring/friction physics, animation
## controllers/curves/tweens, animated opacity/builder/switcher flow,
## navigator route stack, and dialog/sheet/popup/tooltip constructors.
## Mock measurer: runeLen(text) * fontSize * 0.5 (see tests/mocks/mock_backends).

import std/[math, tables, unicode]
import contracts/[events, geometry, nodes]
import core/[interaction, physics]
import widgets/widgets
import ./mocks/mock_backends
import ./widgets_parity_c_helpers

type
  FadeCapture = ref object
    v: float32

proc nodeOpacity(nodes: seq[InteractiveNode]; id: string): float32 =
  let idx = findNodeIndex(nodes, id)
  doAssert idx >= 0
  nodes[idx].styleNormal.opacity

proc hasNodeText(nodes: seq[InteractiveNode]; txt: string): bool =
  for n in nodes:
    if n.displayText == txt or n.text == txt:
      return true

proc testSpringPhysics() =
  var sp = initSpring(0.0'f32)
  doAssert abs(sp.value) < 0.001'f32 and abs(sp.target) < 0.001'f32
  doAssert abs(sp.stiffness - 120.0'f32) < 0.001'f32
  let spClamped = initSpring(5.0'f32, mass = 0.0'f32)
  doAssert abs(spClamped.mass - 0.01'f32) < 0.001'f32
  springTo(sp, 10.0'f32)
  doAssert abs(sp.target - 10.0'f32) < 0.001'f32
  var sp2 = initSpring(0.0'f32)
  springTo(sp2, 10.0'f32)
  for _ in 0 ..< 600:
    discard stepSpring(sp, 1.0'f32 / 60.0'f32)
    discard stepSpring(sp2, 1.0'f32 / 60.0'f32)
  doAssert abs(sp.value - 10.0'f32) < 0.05'f32
  doAssert abs(sp.velocity) < 0.05'f32
  doAssert sp.value == sp2.value and sp.velocity == sp2.velocity
  doAssert not stepSpring(sp, 1.0'f32 / 60.0'f32)
  # Huge dt is clamped to 0.05: one step cannot overshoot wildly.
  var sp3 = initSpring(0.0'f32)
  springTo(sp3, 10.0'f32)
  discard stepSpring(sp3, 10.0'f32)
  doAssert sp3.value > 0.0'f32 and sp3.value < 10.0'f32
  # Friction decay: velocity decays monotonically, position advances.
  var vel = 100.0'f32
  var pos = 0.0'f32
  var prevVel = vel
  for _ in 0 ..< 120:
    pos = decayFriction(pos, vel, 2.0'f32, 0.016'f32)
    doAssert vel <= prevVel and vel >= 0.0'f32
    prevVel = vel
  doAssert pos > 10.0'f32 and vel < 100.0'f32
  var velGone = 0.05'f32
  discard decayFriction(0.0'f32, velGone, 5.0'f32, 0.05'f32)
  doAssert abs(velGone) < 0.05'f32 # decayed toward the 0.01 snap floor
  # Ballistic closed form: friction=0 is exactly linear.
  doAssert abs(ballisticPosition(3.0'f32, 2.0'f32, 0.0'f32, 2.0'f32) - 7.0'f32) < 0.001'f32
  let slowed = ballisticPosition(0.0'f32, 100.0'f32, 1.0'f32, 1.0'f32)
  doAssert slowed > 60.0'f32 and slowed < 65.0'f32 and slowed < 100.0'f32

proc testControllerAndCurves() =
  var c = initAnimationController(2.0'f32)
  doAssert abs(c.value) < 0.001'f32 and not c.playing
  doAssert not stepController(c, 1.0'f32) # not playing: no advance
  startController(c, 0'i32)
  doAssert c.playing and abs(c.value) < 0.001'f32
  doAssert stepController(c, 1.0'f32)
  doAssert abs(controllerValue(c) - 0.5'f32) < 0.001'f32
  doAssert not stepController(c, 1.0'f32) # reaches the end
  doAssert abs(controllerValue(c) - 1.0'f32) < 0.001'f32 and not c.playing
  stopController(c)
  doAssert not stepController(c, 1.0'f32)
  doAssert abs(initAnimationController(0.0'f32).duration - 0.0001'f32) < 0.001'f32
  doAssert abs(curveValue(0'i32, 0.5'f32) - 0.5'f32) < 0.001'f32
  doAssert abs(curveValue(1'i32, 0.5'f32) - 0.25'f32) < 0.001'f32
  doAssert abs(curveValue(2'i32, 0.5'f32) - 0.75'f32) < 0.001'f32
  doAssert abs(curveValue(3'i32, 0.5'f32) - 0.5'f32) < 0.001'f32
  doAssert abs(curveValue(0'i32, 2.0'f32) - 1.0'f32) < 0.001'f32
  doAssert abs(curveValue(99'i32, 0.3'f32) - 0.3'f32) < 0.001'f32
  doAssert abs(tweenFloat(10.0'f32, 20.0'f32, 0.25'f32) - 12.5'f32) < 0.001'f32
  doAssert abs(tweenFloat(10.0'f32, 20.0'f32, 2.0'f32) - 20.0'f32) < 0.001'f32
  let mid = tweenColor(Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                       Color(r: 100'u8, g: 200'u8, b: 255'u8, a: 255'u8), 0.5'f32)
  doAssert mid.r == 50'u8 and mid.g == 100'u8 and mid.b == 128'u8 and mid.a == 128'u8

proc buildAoTree(opacity: float32): Widget =
  column(id = "aoRoot", crossAlign = caaStart, children = @[
    animatedOpacity(id = "ao",
                    child = sizedBox(w = 50.0'f32, h = 20.0'f32, id = "aoBox",
                                     child = text(id = "aoTxt", text = "AO")),
                    opacity = opacity, duration = 1.0'f32)])

proc testAnimatedOpacity() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(buildAoTree(0.0'f32), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(nodeOpacity(nodes, "ao") - 0.0'f32) < 0.001'f32
  # Target change starts the transition from the current value (0).
  reconcileAndLayout(buildAoTree(1.0'f32), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(nodeOpacity(nodes, "ao") - 0.0'f32) < 0.001'f32
  syncRetainedState(nodes, retained, dt = 0.25'f32)
  syncRetainedState(nodes, retained, dt = 0.25'f32)
  reconcileAndLayout(buildAoTree(1.0'f32), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  let midOp = nodeOpacity(nodes, "ao")
  doAssert midOp > 0.2'f32 and midOp < 0.8'f32
  for _ in 0 ..< 4:
    syncRetainedState(nodes, retained, dt = 0.25'f32)
  reconcileAndLayout(buildAoTree(1.0'f32), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(nodeOpacity(nodes, "ao") - 1.0'f32) < 0.001'f32
  # AnimatedContainer shares the fields; duration 0 snaps instantly.
  let acTree = column(id = "acRoot", crossAlign = caaStart, children = @[
    animatedContainer(id = "ac", child = text(id = "acTxt", text = "AC"),
                      opacity = 0.5'f32, duration = 0.0'f32)])
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  var input2 = UiInputState()
  var evs2: seq[UiEvent] = @[]
  reconcileAndLayout(acTree, 400.0'f32, 300.0'f32, retained2, nodes2, input2, evs2, meas)
  doAssert abs(nodeOpacity(nodes2, "ac") - 0.5'f32) < 0.001'f32

proc testAnimatedBuilder() =
  let meas = makeMockTextMeasurer()
  var ctrl = initAnimationController(2.0'f32)
  startController(ctrl, 0'i32)
  discard stepController(ctrl, 1.0'f32)
  doAssert abs(controllerValue(ctrl) - 0.5'f32) < 0.001'f32
  let cap = FadeCapture(v: -1.0'f32)
  let builderFn: proc (v: float32): Widget {.closure.} =
    proc (v: float32): Widget {.closure.} =
      cap.v = v
      text(id = "abTxt", text = "AB")
  let ab = animatedBuilder(id = "ab", controller = ctrl, builder = builderFn)
  doAssert ab.kind == wkAnimatedBuilder
  doAssert abs(ab.animDuration - 2.0'f32) < 0.001'f32
  doAssert abs(cap.v - 0.5'f32) < 0.001'f32
  doAssert ab.children.len == 1 and ab.children[0].id == "abTxt"
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  let tree = column(id = "abRoot", crossAlign = caaStart, children = @[ab])
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "abTxt") >= 0

proc buildSwTree(childId: string; txt: string): Widget =
  column(id = "swRoot", crossAlign = caaStart, children = @[
    animatedSwitcher(id = "sw", child = text(id = childId, text = txt),
                     duration = 1.0'f32)])

proc testAnimatedSwitcher() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(buildSwTree("swA", "A"), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(nodeOpacity(nodes, "swA") - 1.0'f32) < 0.001'f32
  # Child change restarts the fade from 0 on the first frame.
  reconcileAndLayout(buildSwTree("swB", "B"), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert nodeOpacity(nodes, "swB") < 1.0'f32
  doAssert abs(nodeOpacity(nodes, "swB") - 0.0'f32) < 0.001'f32
  for _ in 0 ..< 3:
    syncRetainedState(nodes, retained, dt = 0.5'f32)
    reconcileAndLayout(buildSwTree("swB", "B"), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(nodeOpacity(nodes, "swB") - 1.0'f32) < 0.001'f32

proc testRouteStackUnits() =
  var stack = initRouteStack("home")
  doAssert stack.len == 1 and routeTop(stack) == "home"
  doAssert initRouteStack("").len == 0
  doAssert routeTop(initRouteStack("")) == ""
  pushRoute(stack, "detail")
  doAssert stack.len == 2 and routeTop(stack) == "detail"
  pushRoute(stack, "")
  doAssert stack.len == 2 # empty routes ignored
  doAssert popRoute(stack) == "detail"
  doAssert routeTop(stack) == "home"
  replaceRoute(stack, "settings")
  doAssert stack.len == 1 and routeTop(stack) == "settings"
  var emptyStack: seq[string] = @[]
  doAssert popRoute(emptyStack) == ""
  replaceRoute(emptyStack, "first")
  doAssert emptyStack.len == 1 and routeTop(emptyStack) == "first"
  doAssert popRoute(emptyStack) == "first"
  doAssert emptyStack.len == 0 # popping the last route is allowed

proc buildNavTree(): Widget =
  let pages = @[text(id = "pageHome", text = "Home"),
                text(id = "pageDetail", text = "Detail")]
  column(id = "navRoot", crossAlign = caaStart, children = @[
    navigator(id = "nav1", initialRoute = "pageHome", pages = pages)])

proc testNavigatorFlow() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(buildNavTree(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "pageHome") >= 0
  doAssert findNodeIndex(nodes, "pageDetail") < 0
  doAssert "nav1" in retained and routeTop(retained["nav1"].routeStack) == "pageHome"
  var stNav = retained["nav1"]
  pushRoute(stNav.routeStack, "pageDetail")
  retained["nav1"] = stNav
  reconcileAndLayout(buildNavTree(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "pageDetail") >= 0
  doAssert findNodeIndex(nodes, "pageHome") < 0
  var stPop = retained["nav1"]
  doAssert popRoute(stPop.routeStack) == "pageDetail"
  retained["nav1"] = stPop
  reconcileAndLayout(buildNavTree(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "pageHome") >= 0
  doAssert findNodeIndex(nodes, "pageDetail") < 0

proc testOverlayConstructors() =
  let meas = makeMockTextMeasurer()
  let dlg = dialog(id = "dlg1", child = text(id = "dlgTxt", text = "Body"), title = "Hello")
  doAssert dlg.kind == wkDialog and dlg.text == "Hello" and dlg.children.len == 1
  let sheet = bottomSheet(id = "sheet1", child = text(id = "sheetTxt", text = "SheetBody"))
  doAssert sheet.kind == wkBottomSheet and sheet.children.len == 1
  let pm = popupMenu(id = "pm", items = @["Open", "Save"])
  doAssert pm.kind == wkPopupMenu and pm.children.len == 1
  doAssert pm.children[0].kind == wkColumn and pm.children[0].children.len == 2
  doAssert pm.children[0].children[0].id == "pm:item:0"
  doAssert pm.children[0].children[1].id == "pm:item:1"
  let tip = toolTip(id = "tip1", child = text(id = "tipChild", text = "Hover"), text = "Hint")
  doAssert tip.kind == wkTooltip and tip.text == "Hint" and tip.children.len == 1
  let tree = column(id = "ovRoot", crossAlign = caaStart, children = @[dlg, sheet, pm, tip])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "dlgTxt") >= 0
  doAssert findNodeIndex(nodes, "sheetTxt") >= 0
  doAssert findNodeIndex(nodes, "pm:item:0") >= 0
  doAssert findNodeIndex(nodes, "pm:item:1") >= 0
  doAssert findNodeIndex(nodes, "tipChild") >= 0
  doAssert hasNodeText(nodes, "Hello") and hasNodeText(nodes, "Hint")

proc testUtf8DialogTitle() =
  let meas = makeMockTextMeasurer()
  doAssert "ação".runeLen == 4 and "coração".runeLen == 7 and "日本語".runeLen == 3
  let tree = column(id = "ovRootU", crossAlign = caaStart, children = @[
    dialog(id = "dlgU", child = text(id = "dlgUTxt", text = "BodyU"), title = "ação")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "dlgUTxt") >= 0
  doAssert hasNodeText(nodes, "ação")

proc testAnimatedBuilderLive() =
  let meas = makeMockTextMeasurer()
  var ctrl = initAnimationController(2.0'f32)
  startController(ctrl, 0'i32)
  var lastV = -1.0'f32
  let builderFn: proc (v: float32): Widget {.closure.} =
    proc (v: float32): Widget {.closure.} =
      lastV = v
      text(id = "abLiveTxt", text = "v=" & $int(round(v * 100.0'f32)))
  let ab = animatedBuilder(id = "abLive", controller = ctrl, builder = builderFn)
  proc build(): Widget = column(id = "abLiveRoot", crossAlign = caaStart, children = @[ab])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(build(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(lastV) < 0.001'f32
  doAssert nodes[findNodeIndex(nodes, "abLiveTxt")].displayText == "v=0"
  syncRetainedState(nodes, retained, dt = 1.0'f32) ## explicit dt -> 0.5
  reconcileAndLayout(build(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(lastV - 0.5'f32) < 0.001'f32
  doAssert nodes[findNodeIndex(nodes, "abLiveTxt")].displayText == "v=50"
  syncRetainedState(nodes, retained, dt = 2.0'f32) ## reaches end, stops
  reconcileAndLayout(build(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(lastV - 1.0'f32) < 0.001'f32
  doAssert nodes[findNodeIndex(nodes, "abLiveTxt")].displayText == "v=100"
  doAssert "abLive" in retained and not retained["abLive"].ctrlPlaying
  syncRetainedState(nodes, retained, dt = 1.0'f32)
  reconcileAndLayout(build(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert abs(lastV - 1.0'f32) < 0.001'f32

proc runWidgetsParityCTests*() =
  testSpringPhysics()
  testControllerAndCurves()
  testAnimatedOpacity()
  testAnimatedBuilder()
  testAnimatedBuilderLive()
  testAnimatedSwitcher()
  testRouteStackUnits()
  testNavigatorFlow()
  testOverlayConstructors()
  testUtf8DialogTitle()
  runWidgetsParityCTail()
  echo "test_widgets_parity_c.nim passed (spring/friction/ballistic physics, controllers/curves/tweens, animated opacity/container/live builder/switcher flow, route stack + navigator flow, dialog/bottom-sheet/popup-menu/tooltip constructors, ExpansionTile retained interactive, PageView/Carousel paging + bounce, UTF-8 dialog title)."

when isMainModule:
  runWidgetsParityCTests()
