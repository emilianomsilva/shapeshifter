## Gesture boundary constructors + hit-testing dispatch to the core recognizer.
## Layer 2.5 (widgets): imports contracts/*, core/gesture_recognizers, ./[catalog,
## event_router, widget_types], std/tables ONLY.

import std/tables
import contracts/[events, geometry, style]
import core/gesture_recognizers
import ./[catalog, event_router, widget_types]

type
  GestureTarget* = object
    id*: string
    kind*: WidgetKind
    rect*: Rect
    onGesture*: proc (ev: UiEvent) {.closure.}
    onTap*: proc () {.closure.}

proc gestureDetector*(id: string; child: Widget;
                      onGesture: proc (ev: UiEvent) {.closure.} = nil;
                      onTap: proc () {.closure.} = nil): Widget =
  requireWidgetId(id, "gestureDetector")
  Widget(id: id, kind: wkGestureDetector, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, onGesture: onGesture, onTap: onTap, children: @[child])

proc absorbPointer*(id: string; child: Widget): Widget =
  requireWidgetId(id, "absorbPointer")
  Widget(id: id, kind: wkAbsorbPointer, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc ignorePointer*(id: string; child: Widget): Widget =
  requireWidgetId(id, "ignorePointer")
  Widget(id: id, kind: wkIgnorePointer, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc mouseRegion*(id: string; child: Widget; cursor: CursorKind = ckDefault): Widget =
  requireWidgetId(id, "mouseRegion")
  Widget(id: id, kind: wkMouseRegion, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, cursor: cursor, children: @[child])

proc focusScope*(id: string; child: Widget; group = ""): Widget =
  requireWidgetId(id, "focusScope")
  Widget(id: id, kind: wkFocusScope, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, focusGroup: (if group.len > 0: group else: id),
         children: @[child])

proc collectGestureTargets*(w: Widget; rects: Table[string, Rect];
                            outTargets: var seq[GestureTarget]) =
  ## Pre-order walk: detector/absorb/ignore boundaries are targets when laid
  ## out; children are always recursed (nested detectors allowed).
  if w.kind in {wkGestureDetector, wkAbsorbPointer, wkIgnorePointer} and
      w.id.len > 0 and w.id in rects:
    outTargets.add(GestureTarget(id: w.id, kind: w.kind, rect: rects[w.id],
                                 onGesture: w.onGesture, onTap: w.onTap))
  for ch in w.children:
    collectGestureTargets(ch, rects, outTargets)

proc containsPoint(rect: Rect; x, y: float32): bool {.inline.} =
  x >= rect.x and x <= rect.x + rect.w and y >= rect.y and y <= rect.y + rect.h

proc collectAncestry(w: Widget; absorbAnc: var seq[string]; ignoreAnc: bool;
                     absorbMap: var Table[string, seq[string]];
                     ignoreMap: var Table[string, bool]) =
  ## Records, per detector id, its absorb ancestors and ignore-ancestor flag.
  if w.kind == wkGestureDetector and w.id.len > 0:
    absorbMap[w.id] = absorbAnc
    ignoreMap[w.id] = ignoreAnc
  let pushed = w.kind == wkAbsorbPointer and w.id.len > 0
  if pushed:
    absorbAnc.add(w.id)
  let nextIgnore = ignoreAnc or w.kind == wkIgnorePointer
  for ch in w.children:
    collectAncestry(ch, absorbAnc, nextIgnore, absorbMap, ignoreMap)
  if pushed:
    discard absorbAnc.pop()

proc dispatchGestures*(root: Widget; rects: Table[string, Rect];
                       tracker: var GestureTracker; input: UiInputState;
                       dt: float32; router: var WidgetEventRouter;
                       events: var seq[UiEvent]): int =
  ## Hit-tests reverse (topmost first), runs the core recognizer, then routes
  ## each frame event: onTap (evTap only, exclusive) > onGesture > router.
  var targets: seq[GestureTarget] = @[]
  collectGestureTargets(root, rects, targets)
  var absorbMap = initTable[string, seq[string]]()
  var ignoreMap = initTable[string, bool]()
  var absorbAnc: seq[string] = @[]
  collectAncestry(root, absorbAnc, false, absorbMap, ignoreMap)

  var hitId = ""
  var absorbAbove = false
  var candidateIdx = -1
  var i = targets.high
  while i >= 0:
    let tgt = targets[i]
    if containsPoint(tgt.rect, input.mouseX, input.mouseY) and
        tgt.kind != wkIgnorePointer:
      if tgt.kind == wkAbsorbPointer:
        absorbAbove = true
      elif tgt.kind == wkGestureDetector:
        let ignored = tgt.id in ignoreMap and ignoreMap[tgt.id]
        if not ignored:
          candidateIdx = i
          hitId = tgt.id
          break
    dec i
  if absorbAbove:
    hitId = ""
  elif candidateIdx >= 0 and hitId in absorbMap:
    for absorbId in absorbMap[hitId]:
      if absorbId in rects and
          containsPoint(rects[absorbId], input.mouseX, input.mouseY):
        hitId = ""
        break

  var frameEvents: seq[UiEvent] = @[]
  updateGestures(tracker, input, dt, hitId, frameEvents)
  for ev in frameEvents:
    events.add(ev)
    var tgtIdx = -1
    for j in 0 .. targets.high:
      if targets[j].id == ev.targetId:
        tgtIdx = j
        break
    if tgtIdx >= 0:
      let tgt = targets[tgtIdx]
      if tgt.kind == wkIgnorePointer:
        discard tgt.id # ignore targets never receive events
      elif tgt.kind == wkGestureDetector and ev.kind == evTap and tgt.onTap != nil:
        tgt.onTap()
        inc result
      elif tgt.kind == wkGestureDetector and tgt.onGesture != nil:
        tgt.onGesture(ev)
        inc result
      elif router.dispatchEvent(ev):
        inc result
    elif router.dispatchEvent(ev):
      inc result
