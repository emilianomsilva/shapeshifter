## Conformance vector extensions for Phase 5-6 motion/overlay, Phase 3 scroll
## physics, Phase 4 gestures/arena/dispatch, navigator route stack, and
## Phase 17 catalog/notifier vectors.

import std/[json, tables]
import contracts/[events, geometry, layout_ext_types, nodes]
import core/[animator, gesture_arena, gesture_recognizers, interaction, overlay,
             physics, virtual_list]
import widgets/widgets
import ./mocks/mock_backends
import ./conformance_vectors_common
import ./conformance_vectors_events

proc parsePhys(s: string): ScrollPhysics =
  case s
  of "spClamping": spClamping
  of "spBouncing": spBouncing
  of "spNeverScroll": spNeverScroll
  else: raise newException(ValueError, "Unknown physics: " & s)

proc buildAoTree(opacity, duration: float32): Widget =
  column(id = "aoRoot", crossAlign = caaStart, children = @[
    animatedOpacity(id = "ao",
      child = sizedBox(w = 50.0'f32, h = 20.0'f32, id = "aoBox",
                       child = text(id = "aoTxt", text = "AO")),
      opacity = opacity, duration = duration)])

proc nodeOpacity(nodes: seq[InteractiveNode]; id: string): float32 =
  let idx = findNodeIndex(nodes, id)
  doAssert idx >= 0, "missing node " & id
  nodes[idx].styleNormal.opacity

proc runPhase8VectorExtensions*(suite: JsonNode) =
  let ext = suite["extensions"]
  for c in ext["curveCases"]:
    let got = curveValue(int32(c["curve"].getInt()), jF(c["t"]))
    doAssert near(got, jF(c["expected"])), "curve mismatch"
  for c in ext["tweenCases"]:
    let got = tweenFloat(jF(c["a"]), jF(c["b"]), jF(c["t"]))
    doAssert near(got, jF(c["expected"])), "tween mismatch"
  for c in ext["tweenColorCases"]:
    let got = tweenColor(jColor(c["a"]), jColor(c["b"]), jF(c["t"]))
    doAssert got == jColor(c["expected"]), "tweenColor mismatch"

  for c in ext["controllerCases"]:
    let dur = jF(c["duration"])
    var ctrl = initAnimationController(dur)
    if c.hasKey("expectedDuration"):
      doAssert near(ctrl.duration, jF(c["expectedDuration"])), "controller duration min"
    if c.hasKey("steps"):
      startController(ctrl, int32(c["curve"].getInt()))
      for step in c["steps"]:
        let stillPlaying = stepController(ctrl, jF(step["dt"]))
        doAssert stillPlaying == step["expectedPlaying"].getBool(), "controller playing"
        doAssert near(controllerValue(ctrl), jF(step["expectedValue"])), "controller value"

  for c in ext["springCases"]:
    var sp = initSpring(jF(c["start"]), jF(c["stiffness"]), jF(c["damping"]), jF(c["mass"]))
    springTo(sp, jF(c["target"]))
    var lastRet = true
    for _ in 0 ..< int(c["steps"].getInt()):
      lastRet = stepSpring(sp, jF(c["dt"]))
    let tol = jF(c["tolerance"])
    doAssert near(sp.value, jF(c["expectedValue"]), tol),
      c["name"].getStr() & " value=" & $sp.value
    doAssert near(sp.velocity, jF(c["expectedVelocity"]), max(tol, 0.01'f32)),
      c["name"].getStr() & " velocity=" & $sp.velocity
    if c.hasKey("expectedLastStepStillRunning"):
      doAssert lastRet == c["expectedLastStepStillRunning"].getBool(),
        c["name"].getStr() & " last step return"

  let ia = ext["implicitAnimationCase"]
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var animNodes: seq[InteractiveNode] = @[]
  var animInp = UiInputState()
  var animEvs: seq[UiEvent] = @[]
  let dur = jF(ia["duration"])
  reconcileAndLayout(buildAoTree(jF(ia["startOpacity"]), dur), 400.0'f32, 300.0'f32,
                     retained, animNodes, animInp, animEvs, meas)
  doAssert near(nodeOpacity(animNodes, "ao"), jF(ia["startOpacity"]))
  reconcileAndLayout(buildAoTree(jF(ia["targetOpacity"]), dur), 400.0'f32, 300.0'f32,
                     retained, animNodes, animInp, animEvs, meas)
  for _ in 0 ..< int(ia["midSteps"].getInt()):
    syncRetainedState(animNodes, retained, dt = jF(ia["stepDt"]))
  reconcileAndLayout(buildAoTree(jF(ia["targetOpacity"]), dur), 400.0'f32, 300.0'f32,
                     retained, animNodes, animInp, animEvs, meas)
  doAssert near(nodeOpacity(animNodes, "ao"), jF(ia["expectedMidOpacity"]),
                jF(ia["tolerance"]))
  for _ in 0 ..< int(ia["settleSteps"].getInt()):
    syncRetainedState(animNodes, retained, dt = jF(ia["stepDt"]))
  reconcileAndLayout(buildAoTree(jF(ia["targetOpacity"]), dur), 400.0'f32, 300.0'f32,
                     retained, animNodes, animInp, animEvs, meas)
  doAssert near(nodeOpacity(animNodes, "ao"), jF(ia["expectedFinalOpacity"]))

  let oe = ext["overlayExtension"]
  var ovNodes: seq[InteractiveNode] = @[]
  for jn in oe["nodes"]: ovNodes.add(jNode(jn))
  let ovScr = buildScreen(ovNodes)
  let anim = initAnimator(ovScr)
  var ov = initOverlays(ovScr)
  doAssert ov.openIds.len == 0
  var inp = UiInputState(mouseX: 50.0'f32, mouseY: 35.0'f32)
  var evs: seq[UiEvent] = @[]
  discard updateOverlaysAndInteraction(ovScr, ov, anim, inp, TextInputEvent(), 0.2'f32, evs)
  discard updateOverlaysAndInteraction(ovScr, ov, anim, inp, TextInputEvent(), 0.2'f32, evs)
  doAssert not ov.isOverlayOpen("tip1") and hasPendingTooltip(ovScr, ov)
  discard updateOverlaysAndInteraction(ovScr, ov, anim, inp, TextInputEvent(), 0.15'f32, evs)
  doAssert ov.isOverlayOpen("tip1"), "tooltip should open at delay"
  inp.mouseX = 500.0'f32; inp.mouseY = 500.0'f32
  discard updateOverlaysAndInteraction(ovScr, ov, anim, inp, TextInputEvent(), 0.016'f32, evs)
  doAssert not ov.isOverlayOpen("tip1"), "tooltip should close on leave"

  ov = initOverlays(ovScr)
  inp = UiInputState()
  evs.setLen(0)
  openOverlay(ov, ovScr.nodes, "modalA", inp, evs)
  doAssert ov.isOverlayOpen("modalA") and inp.focusedId == "modalBtn"
  openOverlay(ov, ovScr.nodes, "nestedDrawer", inp, evs)
  doAssert ov.openIds.len == 2
  let escRes = updateOverlaysAndInteraction(ovScr, ov, anim, inp,
    TextInputEvent(keyAction: kaEscape), 0.016'f32, evs)
  doAssert escRes.consumedKey and not ov.isOverlayOpen("nestedDrawer") and
    ov.isOverlayOpen("modalA")
  let escRes2 = updateOverlaysAndInteraction(ovScr, ov, anim, inp,
    TextInputEvent(keyAction: kaEscape), 0.016'f32, evs)
  doAssert escRes2.consumedKey and ov.openIds.len == 0 and inp.focusedId.len == 0

  openOverlay(ov, ovScr.nodes, "modalA", inp, evs)
  openOverlay(ov, ovScr.nodes, "nestedDrawer", inp, evs)
  closeOverlay(ov, ovScr.nodes, "modalA", inp, evs)
  doAssert ov.openIds.len == 0, "closing parent overlay closes nested overlays"

  openOverlay(ov, ovScr.nodes, "modalA", inp, evs)
  inp.mouseX = 500.0'f32; inp.mouseY = 500.0'f32; inp.mouseJustPressed = true
  let outRes = updateOverlaysAndInteraction(ovScr, ov, anim, inp, TextInputEvent(),
                                            0.016'f32, evs)
  doAssert outRes.consumedClick and not ov.isOverlayOpen("modalA"),
    "outside click closes modal"
  echo "  phase8 extension vectors passed"

proc runVirtualListVectorExtensions*(suite: JsonNode) =
  for c in suite["scrollPhysicsCases"]:
    let nm = c["name"].getStr()
    let kind = c["kind"].getStr()
    if kind == "clamp":
      let got = clampScrollOffset(jF(c["offset"]), jF(c["maxScroll"]),
                                  parsePhys(c["physics"].getStr()))
      doAssert near(got, jF(c["expected"])), nm & " got " & $got
    elif kind == "wheel":
      let res = applyWheelScroll(jF(c["offset"]), jF(c["wheelDelta"]),
                                 jF(c["maxScroll"]), parsePhys(c["physics"].getStr()),
                                 jF(c["notchStep"]))
      doAssert near(res.offset, jF(c["expectedOffset"])), nm & " offset"
      doAssert res.consumed == c["expectedConsumed"].getBool(), nm & " consumed"
    elif kind == "decay":
      let got = decayOverscroll(jF(c["offset"]), jF(c["maxScroll"]), jF(c["dt"]))
      doAssert near(got, jF(c["expected"])), nm & " got " & $got
    else:
      raise newException(ValueError, "Unknown scroll case kind: " & kind)

  for c in suite["scrollContextCases"]:
    let nm = c["name"].getStr()
    var nodes: seq[InteractiveNode] = @[]
    for jn in c["nodes"]: nodes.add(jNode(jn))
    let vpIdx = c["viewportIndex"].getInt()
    let st = UiInputState(hoveredId: c["hoveredId"].getStr(),
      mouseX: jF(c["mouseX"]), mouseY: jF(c["mouseY"]),
      wheelDeltaY: jF(c["wheelDeltaY"]))
    var evs: seq[UiEvent] = @[]
    updateVirtualListInContext(nodes, vpIdx, st, evs, jF(c["dt"]))
    doAssert nodes[vpIdx].list.scrollY >= jF(c["minExpectedScrollY"]),
      nm & " scrollY=" & $nodes[vpIdx].list.scrollY
  echo "  virtual_list scroll physics vectors passed"

proc assertGestureEvents(got: openArray[UiEvent]; exp: JsonNode; ctx: string) =
  doAssert got.len == exp.len, ctx & " gesture event count"
  for i in 0 ..< got.len:
    let e = exp[i]
    doAssert eventKindName(got[i].kind) == e["kind"].getStr(), ctx & " kind"
    doAssert got[i].targetId == e["targetId"].getStr(), ctx & " target"
    if e.hasKey("deltaX"): doAssert near(got[i].deltaX, jF(e["deltaX"])), ctx & " deltaX"
    if e.hasKey("deltaY"): doAssert near(got[i].deltaY, jF(e["deltaY"])), ctx & " deltaY"
    if e.hasKey("scaleFactor"):
      doAssert near(got[i].scaleFactor, jF(e["scaleFactor"])), ctx & " scale"
    if e.hasKey("px"): doAssert near(got[i].px, jF(e["px"])), ctx & " px"
    if e.hasKey("py"): doAssert near(got[i].py, jF(e["py"])), ctx & " py"

type
  ArenaLog = ref object
    accepted: seq[string]
    rejected: seq[string]

proc makeArenaMember(id: string; log: ArenaLog): GestureArenaMember =
  let memberId = id
  result = GestureArenaMember(
    id: memberId,
    onAccept: proc (pointerId: int32) {.closure.} =
      (discard pointerId; log.accepted.add(memberId)),
    onReject: proc (pointerId: int32) {.closure.} =
      (discard pointerId; log.rejected.add(memberId)))

type
  DispatchCalls = ref object
    taps: int
    gestures: int

proc runWidgetEventsVectorExtensions*(rootDoc: JsonNode) =
  for c in rootDoc["gestureCases"]:
    let nm = c["name"].getStr()
    var tracker = initGestureTracker()
    for si in 0 ..< c["steps"].len:
      let step = c["steps"][si]
      let inp = UiInputState(
        mouseX: jF(step["x"]), mouseY: jF(step["y"]),
        mouseDown: step.getOrDefault("down").getBool(false),
        mouseJustPressed: step.getOrDefault("justPressed").getBool(false),
        mouseJustReleased: step.getOrDefault("justReleased").getBool(false),
        pointerKind: 0'i32,
        pointerCount: int32(step.getOrDefault("pointerCount").getInt(1)),
        secondX: jF(step, "secondX"), secondY: jF(step, "secondY"),
        pointerCancelled: step.getOrDefault("pointerCancelled").getBool(false),
        prevMouseX: jF(step, "prevX"), prevMouseY: jF(step, "prevY"))
      var evs: seq[UiEvent] = @[]
      updateGestures(tracker, inp, jF(step["dt"]), step["hitId"].getStr(), evs)
      assertGestureEvents(evs, step["expectedEvents"], nm & " step " & $si)

  for c in rootDoc["arenaCases"]:
    let nm = c["name"].getStr()
    let log = ArenaLog(accepted: @[], rejected: @[])
    let mgr = initGestureArenaManager()
    var entries = initTable[string, GestureArenaEntry]()
    for op in c["ops"]:
      let pointerIdVal = int32(op.getOrDefault("pointer").getInt(0))
      case op["do"].getStr()
      of "add":
        let mid = op["member"].getStr()
        entries[mid] = mgr.add(pointerIdVal, makeArenaMember(mid, log))
      of "close": mgr.close(pointerIdVal)
      of "sweep": mgr.sweep(pointerIdVal)
      of "hold": mgr.hold(pointerIdVal)
      of "release": mgr.release(pointerIdVal)
      of "accept":
        let mid = op["member"].getStr()
        resolve(entries[mid], gdAccepted)
      of "reject":
        let mid = op["member"].getStr()
        resolve(entries[mid], gdRejected)
      else: raise newException(ValueError, "Unknown arena op")
    var expAccepted: seq[string] = @[]
    for v in c["expectedAccepted"]: expAccepted.add(v.getStr())
    var expRejected: seq[string] = @[]
    for v in c["expectedRejected"]: expRejected.add(v.getStr())
    doAssert log.accepted == expAccepted, nm & " accepted"
    doAssert log.rejected == expRejected, nm & " rejected"

  for c in rootDoc["dispatchCases"]:
    let nm = c["name"].getStr()
    let calls = DispatchCalls()
    var tapFn: proc () {.closure.} = nil
    if not (c.hasKey("noTap") and c["noTap"].getBool()):
      tapFn = proc () {.closure.} = inc calls.taps
    let gestureFn: proc (ev: UiEvent) {.closure.} =
      proc (ev: UiEvent) {.closure.} =
        discard ev
        inc calls.gestures
    let det = gestureDetector(id = c["detectorId"].getStr(), onGesture = gestureFn,
      onTap = tapFn, child = sizedBox(w = jF(c["rect"]["w"]), h = jF(c["rect"]["h"]),
                                      id = c["childId"].getStr()))
    var root: Widget
    case c["layout"].getStr()
    of "plain":
      root = column(id = "dRoot", crossAlign = caaStart, children = @[det])
    of "absorb":
      root = column(id = "dRoot", crossAlign = caaStart,
                    children = @[absorbPointer(id = c["absId"].getStr(), child = det)])
    of "ignore":
      root = stack(id = "dRoot", children = @[det,
        ignorePointer(id = c["ignId"].getStr(),
          child = sizedBox(w = jF(c["rect"]["w"]), h = jF(c["rect"]["h"]), id = "ignChild"))])
    else: raise newException(ValueError, "Unknown dispatch layout")
    var retained = initRetainedStore()
    var dNodes: seq[InteractiveNode] = @[]
    var dInp = UiInputState()
    var dEvs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    reconcileAndLayout(root, 400.0'f32, 300.0'f32, retained, dNodes, dInp, dEvs,
                       makeMockTextMeasurer(), layoutRects = addr rects)
    var tracker = initGestureTracker()
    var router = initWidgetEventRouter()
    var outEvs: seq[UiEvent] = @[]
    let px = jF(c["point"]["x"]); let py = jF(c["point"]["y"])
    let press = UiInputState(mouseX: px, mouseY: py, prevMouseX: px, prevMouseY: py,
      mouseDown: true, mouseJustPressed: true, pointerKind: 0'i32, pointerCount: 1'i32)
    let release = UiInputState(mouseX: px, mouseY: py, prevMouseX: px, prevMouseY: py,
      mouseJustReleased: true, pointerKind: 0'i32, pointerCount: 1'i32)
    discard dispatchGestures(root, rects, tracker, press, 0.016'f32, router, outEvs)
    let handled = dispatchGestures(root, rects, tracker, release, 0.016'f32, router, outEvs)
    doAssert handled == c["expectedHandled"].getInt(), nm & " handled=" & $handled
    doAssert calls.taps == c["expectedTapCalls"].getInt(), nm & " taps"
    doAssert calls.gestures == c["expectedGestureCalls"].getInt(), nm & " gestures"
    var expKinds: seq[string] = @[]
    for k in c["expectedEventKinds"]: expKinds.add(k.getStr())
    doAssert outEvs.len == expKinds.len, nm & " event kind count"
    for i in 0 ..< outEvs.len:
      doAssert eventKindName(outEvs[i].kind) == expKinds[i], nm & " event kind"

  for c in rootDoc["routeStackCases"]:
    let nm = c["name"].getStr()
    var stack = initRouteStack(c["initial"].getStr())
    var pops: seq[string] = @[]
    var tops: seq[string] = @[]
    for op in c["ops"]:
      case op["do"].getStr()
      of "push": pushRoute(stack, op["value"].getStr())
      of "pop": pops.add(popRoute(stack))
      of "replace": replaceRoute(stack, op["value"].getStr())
      of "top": tops.add(routeTop(stack))
      else: raise newException(ValueError, "Unknown route op")
    var expPops: seq[string] = @[]
    for v in c["expectedPopResults"]: expPops.add(v.getStr())
    var expTops: seq[string] = @[]
    for v in c["expectedTops"]: expTops.add(v.getStr())
    var expStack: seq[string] = @[]
    for v in c["expectedStack"]: expStack.add(v.getStr())
    doAssert pops == expPops, nm & " pops"
    doAssert tops == expTops, nm & " tops"
    doAssert stack == expStack, nm & " stack"

  let nf = rootDoc["navigatorFlow"]
  let navId = nf["navigatorId"].getStr()
  var pages: seq[Widget] = @[]
  for p in nf["pages"]:
    pages.add(text(id = p["id"].getStr(), text = p["text"].getStr()))
  let navRoot = column(id = "navRoot", crossAlign = caaStart,
    children = @[navigator(id = navId, initialRoute = nf["initialRoute"].getStr(),
                           pages = pages)])
  var navRetained = initRetainedStore()
  var navNodes: seq[InteractiveNode] = @[]
  var navInp = UiInputState()
  var navEvs: seq[UiEvent] = @[]
  let navMeas = makeMockTextMeasurer()
  reconcileAndLayout(navRoot, 400.0'f32, 300.0'f32, navRetained, navNodes, navInp,
                     navEvs, navMeas)
  doAssert findNodeIndex(navNodes, "pageHome") >= 0
  doAssert findNodeIndex(navNodes, "pageDetail") < 0
  doAssert navId in navRetained and routeTop(navRetained[navId].routeStack) == "pageHome"
  var navState = navRetained[navId]
  pushRoute(navState.routeStack, nf["pushRoute"].getStr())
  navRetained[navId] = navState
  reconcileAndLayout(navRoot, 400.0'f32, 300.0'f32, navRetained, navNodes, navInp,
                     navEvs, navMeas)
  doAssert findNodeIndex(navNodes, "pageDetail") >= 0
  doAssert findNodeIndex(navNodes, "pageHome") < 0
  navState = navRetained[navId]
  doAssert popRoute(navState.routeStack) == nf["pushRoute"].getStr()
  navRetained[navId] = navState
  reconcileAndLayout(navRoot, 400.0'f32, 300.0'f32, navRetained, navNodes, navInp,
                     navEvs, navMeas)
  doAssert findNodeIndex(navNodes, "pageHome") >= 0
  doAssert findNodeIndex(navNodes, "pageDetail") < 0
  echo "  widget_events gesture/arena/dispatch/navigator vectors passed"
