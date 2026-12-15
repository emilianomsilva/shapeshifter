## Pure deterministic gesture recognizers (tap/double-tap/long-press/pan/pinch).
## Layer 2 (core): imports contracts/events + std/math ONLY; frame dt is explicit.

import std/[math, tables]
import contracts/events
import ./gesture_arena

const
  TapSlop* = 12.0'f32 ## px of movement tolerated before a press becomes a pan
  DoubleTapWindow* = 0.30'f32 ## seconds between tap releases for a double-tap
  LongPressHold* = 0.50'f32 ## seconds held (within slop) before a long-press
  ScaleEpsilon* = 0.0001'f32 ## pinch factor deadband around 1.0

type
  RegisteredArenaMember* = object
    pointerId*: int32
    member*: GestureArenaMember

  GestureTracker* = object
    pressId*: string ## hit id captured at press; pan/scale keep targeting it
    isDown*: bool
    pressX*: float32
    pressY*: float32
    lastX*: float32
    lastY*: float32
    hasLast*: bool
    holdTime*: float32 ## accumulated dt while down (press frame excluded)
    longFired*: bool
    panActive*: bool
    prevDist*: float32 ## previous two-pointer distance (pinch baseline)
    hasPrevDist*: bool
    secondDown*: bool ## secondary pointer active (pinch/multi-touch)
    lastTapId*: string
    lastTapAgo*: float32 ## seconds since last tap release (dt-accumulated)
    hasLastTap*: bool
    arena*: GestureArenaManager
    externalMembers*: seq[RegisteredArenaMember] ## persisted registrations (WF-14)
    tapEntry, longEntry, panEntry: GestureArenaEntry
    arenaWinner*: string

proc initGestureTracker*(): GestureTracker =
  GestureTracker(pressId: "", isDown: false, pressX: 0.0'f32, pressY: 0.0'f32,
                 lastX: 0.0'f32, lastY: 0.0'f32, hasLast: false, holdTime: 0.0'f32,
                 longFired: false, panActive: false, prevDist: 0.0'f32,
                 hasPrevDist: false, secondDown: false, lastTapId: "", lastTapAgo: 0.0'f32,
                 hasLastTap: false, arena: initGestureArenaManager(),
                 externalMembers: @[], arenaWinner: "")

proc registerArenaMember*(t: var GestureTracker; pointerId: int32;
                          member: GestureArenaMember): GestureArenaEntry =
  ## Registers an external competing recognizer into `t.arena` for `pointerId`.
  ## The registration is remembered across presses (press reset only replaces
  ## the internal recognizer entries and re-adds external members).
  if t.arena == nil: t.arena = initGestureArenaManager()
  t.externalMembers.add(RegisteredArenaMember(pointerId: pointerId, member: member))
  t.arena.add(pointerId, member)

proc resetGestureTracker*(t: var GestureTracker) =
  t = initGestureTracker()

proc resetArena(m: GestureArenaManager; pointerId: int32) =
  if pointerId notin m.arenas:
    m.arenas[pointerId] = GestureArena(pointerId: pointerId)
  else:
    let ar = m.arenas[pointerId]
    ar.members.setLen(0)
    ar.isClosed = false
    ar.isHeld = false
    ar.hasWinner = false
    ar.sweepPending = false

proc makeGestureEvent(kind: UiEventKind; targetId: string; x, y: float32;
                      deltaX, deltaY: float32; scaleFactor: float32;
                      pointerKind: int32; pointerId = 0'i32): UiEvent {.inline.} =
  UiEvent(kind: kind, targetId: targetId, rowIndex: NoRow, payload: "",
          px: x, py: y, deltaX: deltaX, deltaY: deltaY,
          scaleFactor: scaleFactor, pointerId: pointerId, pointerKind: pointerKind)

proc clearPress(t: var GestureTracker) =
  ## Ends the current press; the double-tap memory survives until its window lapses.
  t.pressId = ""
  t.isDown = false
  t.holdTime = 0.0'f32
  t.longFired = false
  t.panActive = false
  t.prevDist = 0.0'f32
  t.hasPrevDist = false

proc dist2(x1, y1, x2, y2: float32): float32 {.inline.} =
  let dx = x1 - x2
  let dy = y1 - y2
  sqrt(dx * dx + dy * dy)

proc updateGestures*(t: var GestureTracker; input: UiInputState; dt: float32;
                     hitId: string; events: var seq[UiEvent]) =
  ## Advances every recognizer by one frame. `hitId` is the widget under the
  ## primary pointer this frame ("" = none); pan/scale keep the press hit id.
  if t.hasLastTap:
    t.lastTapAgo += dt

  if input.pointerCancelled:
    if t.arena != nil:
      t.tapEntry.resolve(gdRejected)
      t.longEntry.resolve(gdRejected)
      t.panEntry.resolve(gdRejected)
      resetArena(t.arena, 0'i32)
    events.add(makeGestureEvent(evPointerCancel, t.pressId, input.mouseX, input.mouseY,
                                0.0'f32, 0.0'f32, 0.0'f32, input.pointerKind, 0'i32))
    if t.secondDown:
      events.add(makeGestureEvent(evPointerCancel, t.pressId, input.mouseX, input.mouseY,
                                  0.0'f32, 0.0'f32, 0.0'f32, input.pointerKind, 1'i32))
    t.secondDown = false
    clearPress(t)
    t.lastX = input.mouseX
    t.lastY = input.mouseY
    t.hasLast = true
    return

  if input.mouseJustPressed and not t.isDown:
    t.pressId = hitId
    t.isDown = true
    t.pressX = input.mouseX
    t.pressY = input.mouseY
    t.holdTime = 0.0'f32
    t.longFired = false
    t.panActive = false
    t.prevDist = 0.0'f32
    t.hasPrevDist = false
    if t.arena == nil: t.arena = initGestureArenaManager()
    resetArena(t.arena, 0'i32)
    t.arenaWinner = ""
    for reg in t.externalMembers:
      if reg.pointerId == 0'i32:
        discard t.arena.add(0'i32, reg.member)
    let tr = addr t
    t.tapEntry = t.arena.add(0'i32, GestureArenaMember(id: "tap",
      onAccept: proc (p: int32) = (discard p; tr[].arenaWinner = "tap")))
    t.longEntry = t.arena.add(0'i32, GestureArenaMember(id: "longPress",
      onAccept: proc (p: int32) = (discard p; tr[].arenaWinner = "longPress")))
    t.panEntry = t.arena.add(0'i32, GestureArenaMember(id: "pan",
      onAccept: proc (p: int32) = (discard p; tr[].arenaWinner = "pan")))
    t.arena.close(0'i32)
    if t.hasLastTap and t.lastTapId == hitId and t.lastTapAgo <= DoubleTapWindow:
      t.arena.hold(0'i32)

  let deltaX = if t.hasLast: input.mouseX - t.lastX else: input.mouseX - input.prevMouseX
  let deltaY = if t.hasLast: input.mouseY - t.lastY else: input.mouseY - input.prevMouseY

  if t.isDown and not input.mouseJustPressed and not input.mouseJustReleased:
    t.holdTime += dt
    let moveDist = dist2(input.mouseX, input.mouseY, t.pressX, t.pressY)
    if moveDist <= TapSlop:
      if t.holdTime >= LongPressHold and not t.longFired and not t.panActive and
          t.pressId.len > 0:
        t.longFired = true
        if t.arena != nil:
          t.arena.release(0'i32)
          t.longEntry.resolve(gdAccepted)
        events.add(makeGestureEvent(evLongPress, t.pressId, input.mouseX, input.mouseY,
                                    0.0'f32, 0.0'f32, 0.0'f32, input.pointerKind))
    else:
      if t.pressId.len > 0:
        if not t.panActive:
          t.panActive = true
          if t.arena != nil:
            t.arena.release(0'i32)
            t.panEntry.resolve(gdAccepted)
          events.add(makeGestureEvent(evPanStart, t.pressId, input.mouseX, input.mouseY,
                                      deltaX, deltaY, 0.0'f32, input.pointerKind))
        events.add(makeGestureEvent(evPanUpdate, t.pressId, input.mouseX, input.mouseY,
                                    deltaX, deltaY, 0.0'f32, input.pointerKind))

  if input.pointerCount >= 2'i32:
    t.secondDown = true
    let pinchDist = dist2(input.secondX, input.secondY, input.mouseX, input.mouseY)
    if t.hasPrevDist and t.prevDist > 0.001'f32:
      let factor = pinchDist / t.prevDist
      let target = if t.isDown and t.pressId.len > 0: t.pressId else: hitId
      if target.len > 0 and abs(factor - 1.0'f32) > ScaleEpsilon:
        events.add(makeGestureEvent(evScaleUpdate, target, input.mouseX, input.mouseY,
                                    0.0'f32, 0.0'f32, factor, input.pointerKind, 1'i32))
    t.prevDist = pinchDist
    t.hasPrevDist = true
  else:
    t.secondDown = false
    t.prevDist = 0.0'f32
    t.hasPrevDist = false

  if input.mouseJustReleased and t.isDown:
    if t.panActive:
      if t.pressId.len > 0:
        events.add(makeGestureEvent(evPanEnd, t.pressId, input.mouseX, input.mouseY,
                                    deltaX, deltaY, 0.0'f32, input.pointerKind))
    elif t.pressId.len > 0 and hitId == t.pressId and not t.longFired:
      let moveDist = dist2(input.mouseX, input.mouseY, t.pressX, t.pressY)
      if moveDist <= TapSlop and t.holdTime < LongPressHold:
        if t.arena != nil:
          t.arena.release(0'i32)
          t.tapEntry.resolve(gdAccepted)
        events.add(makeGestureEvent(evTap, t.pressId, input.mouseX, input.mouseY,
                                    0.0'f32, 0.0'f32, 0.0'f32, input.pointerKind))
        if t.hasLastTap and t.lastTapId == t.pressId and t.lastTapAgo <= DoubleTapWindow:
          events.add(makeGestureEvent(evDoubleTap, t.pressId, input.mouseX, input.mouseY,
                                      0.0'f32, 0.0'f32, 0.0'f32, input.pointerKind))
        t.lastTapId = t.pressId
        t.lastTapAgo = 0.0'f32
        t.hasLastTap = true
    clearPress(t)

  if hitId.len > 0 and (input.mouseX != input.prevMouseX or input.mouseY != input.prevMouseY):
    events.add(makeGestureEvent(evPointerMove, hitId, input.mouseX, input.mouseY,
                                input.mouseX - input.prevMouseX,
                                input.mouseY - input.prevMouseY,
                                0.0'f32, input.pointerKind))

  t.lastX = input.mouseX
  t.lastY = input.mouseY
  t.hasLast = true
