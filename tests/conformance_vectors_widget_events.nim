## Conformance vector extensions for Phase 4 gestures/arena/dispatch and
## Phase 17 widget event/navigator vectors.

import std/[json, tables]
import contracts/[events, geometry, nodes]
import core/[gesture_arena, gesture_recognizers, interaction]
import widgets/widgets
import ./mocks/mock_backends
import ./conformance_vectors_common
import ./conformance_vectors_events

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
