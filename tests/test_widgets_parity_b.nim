## Wave B (Phases 3-4) headless tests: scroll physics, gesture recognizers,
## gesture dispatch on reconciled trees, and scroll-widget constructors.
## Mock measurer: runeLen(text) * fontSize * 0.5 (see tests/mocks/mock_backends).

import std/[math, tables, unicode]
import contracts/[events, geometry, layout_ext_types, nodes, style]
import core/[gesture_recognizers, i18n, interaction, virtual_list]
import widgets/widgets
import ./mocks/mock_backends

type
  HitCounter = ref object
    count: int

proc mkInput(x, y, prevX, prevY: float32; down = false; justPressed = false;
             justReleased = false; pointerCount = 1'i32; secondX = 0.0'f32;
             secondY = 0.0'f32; cancelled = false): UiInputState =
  UiInputState(mouseX: x, mouseY: y, mouseDown: down,
               mouseJustPressed: justPressed, mouseJustReleased: justReleased,
               pointerKind: 0'i32, pointerCount: pointerCount,
               secondX: secondX, secondY: secondY, pointerCancelled: cancelled,
               prevMouseX: prevX, prevMouseY: prevY)

proc countKind(evs: seq[UiEvent]; kind: UiEventKind): int =
  for ev in evs:
    if ev.kind == kind: inc result

proc nthKind(evs: seq[UiEvent]; kind: UiEventKind; n: int): UiEvent =
  var seen = 0
  for ev in evs:
    if ev.kind == kind:
      if seen == n: return ev
      inc seen
  result = UiEvent(kind: kind, targetId: "", rowIndex: NoRow)

proc doTap(t: var GestureTracker; evs: var seq[UiEvent]; hitId: string;
           x, y: float32) =
  updateGestures(t, mkInput(x, y, x, y, down = true, justPressed = true),
                 0.016'f32, hitId, evs)
  updateGestures(t, mkInput(x, y, x, y, justReleased = true),
                 0.016'f32, hitId, evs)

proc testScrollPhysics() =
  doAssert abs(clampScrollOffset(-5.0'f32, 100.0'f32, spClamping) - 0.0'f32) < 0.001'f32
  doAssert abs(clampScrollOffset(150.0'f32, 100.0'f32, spClamping) - 100.0'f32) < 0.001'f32
  doAssert abs(clampScrollOffset(50.0'f32, 100.0'f32, spClamping) - 50.0'f32) < 0.001'f32
  doAssert abs(clampScrollOffset(-5.0'f32, 100.0'f32, spBouncing) - (-5.0'f32)) < 0.001'f32
  doAssert abs(clampScrollOffset(-200.0'f32, 100.0'f32, spBouncing) - (-64.0'f32)) < 0.001'f32
  doAssert abs(clampScrollOffset(200.0'f32, 100.0'f32, spBouncing) - 164.0'f32) < 0.001'f32
  doAssert abs(clampScrollOffset(-200.0'f32, 100.0'f32, spNeverScroll) - (-200.0'f32)) < 0.001'f32
  doAssert abs(clampScrollOffset(999.0'f32, 100.0'f32, spNeverScroll) - 999.0'f32) < 0.001'f32
  # Wheel sign matches updateVirtualList: +1 notch away from user scrolls up.
  let w1 = applyWheelScroll(100.0'f32, 1.0'f32, 1000.0'f32, spClamping)
  doAssert w1.consumed and abs(w1.offset - 72.0'f32) < 0.001'f32
  let w2 = applyWheelScroll(100.0'f32, -1.0'f32, 1000.0'f32, spClamping)
  doAssert w2.consumed and abs(w2.offset - 128.0'f32) < 0.001'f32
  let w3 = applyWheelScroll(0.0'f32, 1.0'f32, 1000.0'f32, spClamping)
  doAssert not w3.consumed and abs(w3.offset) < 0.001'f32
  let w4 = applyWheelScroll(100.0'f32, 1.0'f32, 1000.0'f32, spNeverScroll)
  doAssert not w4.consumed and abs(w4.offset - 100.0'f32) < 0.001'f32
  let w5 = applyWheelScroll(0.0'f32, 1.0'f32, 1000.0'f32, spBouncing)
  doAssert w5.consumed and abs(w5.offset - (-28.0'f32)) < 0.001'f32
  # Overscroll decay: exact first step, then deterministic convergence.
  doAssert abs(decayOverscroll(-100.0'f32, 500.0'f32, 0.0'f32) - (-100.0'f32)) < 0.001'f32
  doAssert abs(decayOverscroll(-100.0'f32, 500.0'f32, 0.016'f32) - (-84.0'f32)) < 0.001'f32
  doAssert abs(decayOverscroll(600.0'f32, 500.0'f32, 0.016'f32) - 584.0'f32) < 0.001'f32
  doAssert abs(decayOverscroll(250.0'f32, 500.0'f32, 0.016'f32) - 250.0'f32) < 0.001'f32
  var offA = -100.0'f32
  var offB = -100.0'f32
  for i in 0 ..< 200:
    offA = decayOverscroll(offA, 500.0'f32, 0.016'f32)
    offB = decayOverscroll(offB, 500.0'f32, 0.016'f32)
  doAssert offA == offB and abs(offA) < 0.01'f32

proc testTapAndDoubleTap() =
  var tr = initGestureTracker()
  var evs: seq[UiEvent] = @[]
  doTap(tr, evs, "btnB", 50.0'f32, 50.0'f32)
  doAssert evs.len == 1 and evs[0].kind == evTap and evs[0].targetId == "btnB"
  doAssert abs(evs[0].px - 50.0'f32) < 0.001'f32 and evs[0].pointerId == 0'i32
  # Immediate second tap on the same id: evTap + evDoubleTap.
  doTap(tr, evs, "btnB", 50.0'f32, 50.0'f32)
  doAssert countKind(evs, evTap) == 2 and countKind(evs, evDoubleTap) == 1
  # After the window lapses (dt-accumulated idle frames) no double-tap.
  var tr2 = initGestureTracker()
  var evs2: seq[UiEvent] = @[]
  doTap(tr2, evs2, "btnB", 50.0'f32, 50.0'f32)
  updateGestures(tr2, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32),
                 0.2'f32, "btnB", evs2)
  updateGestures(tr2, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32),
                 0.2'f32, "btnB", evs2)
  doTap(tr2, evs2, "btnB", 50.0'f32, 50.0'f32)
  doAssert countKind(evs2, evTap) == 2 and countKind(evs2, evDoubleTap) == 0

proc testPanGesture() =
  var tr = initGestureTracker()
  var evs: seq[UiEvent] = @[]
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                             down = true, justPressed = true),
                 0.016'f32, "panB", evs)
  doAssert evs.len == 0
  updateGestures(tr, mkInput(80.0'f32, 50.0'f32, 50.0'f32, 50.0'f32, down = true),
                 0.016'f32, "panB", evs)
  doAssert countKind(evs, evPanStart) == 1 and countKind(evs, evPanUpdate) == 1
  doAssert abs(nthKind(evs, evPanUpdate, 0).deltaX - 30.0'f32) < 0.001'f32
  updateGestures(tr, mkInput(95.0'f32, 50.0'f32, 80.0'f32, 50.0'f32, down = true),
                 0.016'f32, "otherB", evs)
  doAssert countKind(evs, evPanUpdate) == 2
  doAssert abs(nthKind(evs, evPanUpdate, 1).deltaX - 15.0'f32) < 0.001'f32
  doAssert nthKind(evs, evPanUpdate, 1).targetId == "panB" # press id kept
  updateGestures(tr, mkInput(95.0'f32, 50.0'f32, 95.0'f32, 50.0'f32,
                             justReleased = true),
                 0.016'f32, "panB", evs)
  doAssert countKind(evs, evPanEnd) == 1 and countKind(evs, evTap) == 0

proc testLongPressAndCancel() =
  var tr = initGestureTracker()
  var evs: seq[UiEvent] = @[]
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                             down = true, justPressed = true),
                 0.016'f32, "lpB", evs)
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32, down = true),
                 0.25'f32, "lpB", evs)
  doAssert countKind(evs, evLongPress) == 0
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32, down = true),
                 0.25'f32, "lpB", evs)
  doAssert countKind(evs, evLongPress) == 1
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32, down = true),
                 0.25'f32, "lpB", evs)
  doAssert countKind(evs, evLongPress) == 1 # fires once per press
  updateGestures(tr, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                             justReleased = true),
                 0.016'f32, "lpB", evs)
  doAssert countKind(evs, evTap) == 0
  # Cancel resets the press: no tap afterwards.
  var tr2 = initGestureTracker()
  var evs2: seq[UiEvent] = @[]
  updateGestures(tr2, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                              down = true, justPressed = true),
                 0.016'f32, "cxB", evs2)
  updateGestures(tr2, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                              down = true, cancelled = true),
                 0.016'f32, "cxB", evs2)
  doAssert countKind(evs2, evPointerCancel) == 1
  doAssert nthKind(evs2, evPointerCancel, 0).targetId == "cxB"
  updateGestures(tr2, mkInput(50.0'f32, 50.0'f32, 50.0'f32, 50.0'f32,
                              justReleased = true),
                 0.016'f32, "cxB", evs2)
  doAssert countKind(evs2, evTap) == 0

proc testScaleAndMove() =
  var tr = initGestureTracker()
  var evs: seq[UiEvent] = @[]
  updateGestures(tr, mkInput(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32,
                             down = true, justPressed = true),
                 0.016'f32, "pinchB", evs)
  updateGestures(tr, mkInput(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, down = true,
                             pointerCount = 2'i32, secondX = 100.0'f32),
                 0.016'f32, "pinchB", evs)
  doAssert countKind(evs, evScaleUpdate) == 0 # baseline frame only
  updateGestures(tr, mkInput(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, down = true,
                             pointerCount = 2'i32, secondX = 150.0'f32),
                 0.016'f32, "pinchB", evs)
  doAssert countKind(evs, evScaleUpdate) == 1
  doAssert abs(nthKind(evs, evScaleUpdate, 0).scaleFactor - 1.5'f32) < 0.001'f32
  doAssert nthKind(evs, evScaleUpdate, 0).targetId == "pinchB"
  updateGestures(tr, mkInput(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, down = true,
                             pointerCount = 2'i32, secondX = 150.0'f32),
                 0.016'f32, "pinchB", evs)
  doAssert countKind(evs, evScaleUpdate) == 1 # factor 1.0 skipped
  # Hover move without a press still emits evPointerMove.
  var tr2 = initGestureTracker()
  var evs2: seq[UiEvent] = @[]
  updateGestures(tr2, mkInput(60.0'f32, 50.0'f32, 50.0'f32, 50.0'f32),
                 0.016'f32, "mvB", evs2)
  doAssert countKind(evs2, evPointerMove) == 1
  doAssert abs(nthKind(evs2, evPointerMove, 0).px - 60.0'f32) < 0.001'f32

proc pressRelease(root: Widget; rects: Table[string, Rect];
                  tracker: var GestureTracker; router: var WidgetEventRouter;
                  events: var seq[UiEvent]; x, y: float32): int =
  discard dispatchGestures(root, rects, tracker,
                           mkInput(x, y, x, y, down = true, justPressed = true),
                           0.016'f32, router, events)
  result = dispatchGestures(root, rects, tracker,
                            mkInput(x, y, x, y, justReleased = true),
                            0.016'f32, router, events)

proc testDispatchTap() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  let taps = HitCounter(count: 0)
  let gestures = HitCounter(count: 0)
  let tapFn: proc () {.closure.} = proc () {.closure.} = inc taps.count
  let gestureFn: proc (ev: UiEvent) {.closure.} =
    proc (ev: UiEvent) {.closure.} = inc gestures.count
  let gd = gestureDetector(id = "gdCoração",
                           child = sizedBox(w = 100.0'f32, h = 40.0'f32, id = "btnBoxB"),
                           onGesture = gestureFn, onTap = tapFn)
  doAssert abs(intrinsicWidth(gd, meas, store) - 100.0'f32) < 0.01'f32
  let tree = column(id = "rootColB", crossAlign = caaStart, children = @[
    gd, text(id = "corLbl", text = "coração")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var reconEvs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, reconEvs,
                     meas, layoutRects = addr rects)
  doAssert "gdCoração" in rects and abs(rects["gdCoração"].w - 100.0'f32) < 0.01'f32
  doAssert abs(rects["corLbl"].w - 49.0'f32) < 0.01'f32 # 7 runes * 14 * 0.5
  var tracker = initGestureTracker()
  var router = initWidgetEventRouter()
  var evs: seq[UiEvent] = @[]
  let handled = pressRelease(tree, rects, tracker, router, evs, 50.0'f32, 20.0'f32)
  doAssert handled == 1 and taps.count == 1 and gestures.count == 0
  doAssert countKind(evs, evTap) == 1 and evs[0].targetId == "gdCoração"

proc testDispatchAbsorbIgnore() =
  let meas = makeMockTextMeasurer()
  # Absorb wrapping a detector suppresses its tap entirely.
  let tapsAbs = HitCounter(count: 0)
  let tapAbsFn: proc () {.closure.} = proc () {.closure.} = inc tapsAbs.count
  let absTree = absorbPointer(id = "absB",
      child = gestureDetector(id = "gdAbsB",
          child = sizedBox(w = 100.0'f32, h = 40.0'f32, id = "absBoxB"),
          onTap = tapAbsFn))
  let absRoot = column(id = "absRootB", crossAlign = caaStart, children = @[absTree])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var reconEvs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(absRoot, 400.0'f32, 300.0'f32, retained, nodes, input, reconEvs,
                     meas, layoutRects = addr rects)
  doAssert "absB" in rects and "gdAbsB" in rects
  var tracker = initGestureTracker()
  var router = initWidgetEventRouter()
  var evs: seq[UiEvent] = @[]
  discard pressRelease(absRoot, rects, tracker, router, evs, 50.0'f32, 20.0'f32)
  doAssert tapsAbs.count == 0 and countKind(evs, evTap) == 0
  # IgnorePointer on top is transparent: the detector below still taps.
  let tapsIgn = HitCounter(count: 0)
  let tapIgnFn: proc () {.closure.} = proc () {.closure.} = inc tapsIgn.count
  let ignTree = stack(id = "ignStackB", children = @[
    gestureDetector(id = "gdIgnB",
        child = sizedBox(w = 100.0'f32, h = 40.0'f32, id = "ignBoxB"),
        onTap = tapIgnFn),
    ignorePointer(id = "ignWrapB",
        child = sizedBox(w = 100.0'f32, h = 40.0'f32, id = "ignTopB"))])
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  var input2 = UiInputState()
  var reconEvs2: seq[UiEvent] = @[]
  var rects2 = initTable[string, Rect]()
  reconcileAndLayout(ignTree, 400.0'f32, 300.0'f32, retained2, nodes2, input2,
                     reconEvs2, meas, layoutRects = addr rects2)
  doAssert "ignWrapB" in rects2 and "gdIgnB" in rects2
  var tracker2 = initGestureTracker()
  var router2 = initWidgetEventRouter()
  var evs2: seq[UiEvent] = @[]
  let handled2 = pressRelease(ignTree, rects2, tracker2, router2, evs2,
                              50.0'f32, 20.0'f32)
  doAssert handled2 == 1 and tapsIgn.count == 1
  doAssert countKind(evs2, evTap) == 1 and evs2[0].targetId == "gdIgnB"

proc testScrollConstructors() =
  let meas = makeMockTextMeasurer()
  let lv = listView(id = "lvB", itemCount = 20'i32, rowHeight = 28.0'f32,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert lv.kind == wkListView and lv.listItemCount == 20'i32
  doAssert abs(lv.listRowHeight - 28.0'f32) < 0.001'f32 and lv.scrollPhys == spClamping
  let gv = gridView(id = "gvB", itemCount = 24'i32, crossCount = 4'i32,
                    childAspect = 1.5'f32, spacing = 8.0'f32, axis = axHorizontal,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert gv.kind == wkGridView and gv.crossCount == 4'i32
  doAssert abs(gv.childAspect - 1.5'f32) < 0.001'f32
  doAssert abs(gv.crossSpacing - 8.0'f32) < 0.001'f32 and abs(gv.gap - 8.0'f32) < 0.001'f32
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var reconEvs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  let tree = column(id = "scrollRootB", crossAlign = caaStart, children = @[lv, gv])
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, reconEvs,
                     meas, layoutRects = addr rects)
  let lvIdx = findNodeIndex(nodes, "lvB")
  let gvIdx = findNodeIndex(nodes, "gvB")
  doAssert lvIdx >= 0 and nodes[lvIdx].kind == nkViewport
  doAssert nodes[lvIdx].list.itemCount == 20'i32 and not nodes[lvIdx].list.axisHorizontal
  doAssert abs(nodes[lvIdx].viewport.rowHeight - 28.0'f32) < 0.001'f32
  doAssert gvIdx >= 0 and nodes[gvIdx].list.crossCount == 4'i32
  doAssert nodes[gvIdx].list.axisHorizontal and nodes[gvIdx].list.itemCount == 24'i32
  # PageView constructor selects only pageIndex; frozen flex_leaf lays
  # wkPageView out as a leaf, so neither page subtree reaches the node stream.
  let pages = @[text(id = "page0Txt", text = "P0"), text(id = "page1Txt", text = "P1")]
  let pv = pageView(id = "pvB", pageIndex = 1'i32, pages = pages,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert pv.kind == wkPageView and pv.listItemCount == 2'i32
  doAssert pv.children.len == 1 and pv.children[0].id == "page1Txt"
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  var input2 = UiInputState()
  var reconEvs2: seq[UiEvent] = @[]
  var rects2 = initTable[string, Rect]()
  let pvTree = column(id = "pvRootB", crossAlign = caaStart, children = @[pv])
  reconcileAndLayout(pvTree, 400.0'f32, 300.0'f32, retained2, nodes2, input2,
                     reconEvs2, meas, layoutRects = addr rects2)
  let pvIdx = findNodeIndex(nodes2, "pvB")
  doAssert pvIdx >= 0 and nodes2[pvIdx].kind == nkViewport
  doAssert nodes2[pvIdx].list.itemCount == 2'i32 and nodes2[pvIdx].list.axisHorizontal
  doAssert findNodeIndex(nodes2, "page0Txt") < 0
  doAssert findNodeIndex(nodes2, "page1Txt") >= 0  ## selected page subtree reaches node stream (orchestrator integration fix) # frozen leaf: no child recursion
  # SingleChildScroll passthrough: rect equals the child's size.
  let sc = singleChildScroll(id = "scB",
      child = sizedBox(w = 120.0'f32, h = 60.0'f32, id = "scChildB"))
  doAssert sc.kind == wkSingleChildScroll and sc.children.len == 1
  var retained3 = initRetainedStore()
  var nodes3: seq[InteractiveNode] = @[]
  var input3 = UiInputState()
  var reconEvs3: seq[UiEvent] = @[]
  var rects3 = initTable[string, Rect]()
  let scTree = column(id = "scRootB", crossAlign = caaStart, children = @[sc])
  reconcileAndLayout(scTree, 400.0'f32, 300.0'f32, retained3, nodes3, input3,
                     reconEvs3, meas, layoutRects = addr rects3)
  doAssert "scB" in rects3 and "scChildB" in rects3
  doAssert abs(rects3["scB"].w - rects3["scChildB"].w) < 0.001'f32
  doAssert abs(rects3["scB"].h - rects3["scChildB"].h) < 0.001'f32
  doAssert abs(rects3["scB"].w - 120.0'f32) < 0.001'f32
  doAssert abs(rects3["scB"].h - 60.0'f32) < 0.001'f32
  # MouseRegion/FocusScope constructor payloads.
  let mr = mouseRegion(id = "mrB", child = sizedBox(w = 10.0'f32, h = 10.0'f32),
                       cursor = ckPointer)
  doAssert mr.kind == wkMouseRegion and mr.cursor == ckPointer
  let fs1 = focusScope(id = "fsB1", child = sizedBox(w = 10.0'f32, h = 10.0'f32),
                       group = "grpB")
  doAssert fs1.kind == wkFocusScope and fs1.focusGroup == "grpB"
  let fs2 = focusScope(id = "fsB2", child = sizedBox(w = 10.0'f32, h = 10.0'f32))
  doAssert fs2.focusGroup == "fsB2"

proc testUtf8Sanity() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  doAssert "coração".runeLen == 7 and "€100".runeLen == 4 and "日本語".runeLen == 3
  doAssert abs(intrinsicWidth(text(id = "uCorB", text = "coração"), meas, store) - 49.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uEurB", text = "€100"), meas, store) - 28.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uJpnB", text = "日本語"), meas, store) - 21.0'f32) < 0.01'f32

proc runWidgetsParityBTests*() =
  testScrollPhysics()
  testTapAndDoubleTap()
  testPanGesture()
  testLongPressAndCancel()
  testScaleAndMove()
  testDispatchTap()
  testDispatchAbsorbIgnore()
  testScrollConstructors()
  testUtf8Sanity()
  echo "test_widgets_parity_b.nim passed (scroll physics/wheel/decay, tap/double-tap/pan/long-press/scale/cancel/move recognizers, gesture dispatch incl. absorb/ignore, scroll constructors + page selection, UTF-8 widths)."

when isMainModule:
  runWidgetsParityBTests()
