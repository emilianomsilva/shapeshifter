## Animation controllers, curve/tween helpers, and implicit-animation
## retained-state helpers (Wave C, Phase 5).
## Layer 2.5 (widgets): imports contracts/*, ./[catalog, widget_types], std/*.

import std/[math, tables]
import contracts/geometry
import ./[catalog, widget_types]

type
  AnimationController* = object
    value*: float32   ## raw progress 0..1 (pre-curve)
    elapsed*: float32
    duration*: float32
    playing*: bool
    curve*: int32     ## 0=linear, 1=easeIn, 2=easeOut, 3=easeInOut

proc curveValue*(curve: int32; t: float32): float32 =
  let tc = clamp(t, 0.0'f32, 1.0'f32)
  if curve == 0'i32:
    tc
  elif curve == 1'i32:
    tc * tc
  elif curve == 2'i32:
    1.0'f32 - (1.0'f32 - tc) * (1.0'f32 - tc)
  elif curve == 3'i32:
    tc * tc * (3.0'f32 - 2.0'f32 * tc)
  else:
    tc

proc initAnimationController*(duration: float32): AnimationController =
  AnimationController(value: 0.0'f32, elapsed: 0.0'f32,
                      duration: max(0.0001'f32, duration),
                      playing: false, curve: 0'i32)

proc startController*(c: var AnimationController; curve = 0'i32) =
  c.elapsed = 0.0'f32
  c.value = 0.0'f32
  c.playing = true
  c.curve = curve

proc stopController*(c: var AnimationController) =
  c.playing = false

proc stepController*(c: var AnimationController; dt: float32): bool =
  if not c.playing:
    return false
  c.elapsed += max(0.0'f32, dt)
  c.value = clamp(c.elapsed / c.duration, 0.0'f32, 1.0'f32)
  if c.value >= 1.0'f32:
    c.playing = false
    return false
  true

proc controllerValue*(c: AnimationController): float32 =
  curveValue(c.curve, c.value)

proc tweenFloat*(a, b, t: float32): float32 =
  let tc = clamp(t, 0.0'f32, 1.0'f32)
  a + (b - a) * tc

proc lerpChannel(a, b: uint8; t: float32): uint8 =
  let v = tweenFloat(float32(a), float32(b), t)
  uint8(clamp(int(v + 0.5'f32), 0, 255))

proc tweenColor*(a, b: Color; t: float32): Color =
  Color(r: lerpChannel(a.r, b.r, t), g: lerpChannel(a.g, b.g, t),
        b: lerpChannel(a.b, b.b, t), a: lerpChannel(a.a, b.a, t))

proc currentAnimValue*(st: RetainedWidgetState): float32 =
  ## Current lerped implicit-animation value for a retained entry.
  ## AUDIT §6.1: eased (ease-out curve) — was raw linear tweenFloat.
  if st.animDurationR <= 0.0001'f32:
    return st.animTo
  let t = clamp(st.animElapsed / st.animDurationR, 0.0'f32, 1.0'f32)
  tweenFloat(st.animFrom, st.animTo, curveValue(2'i32, t))

proc animProgressEased*(st: RetainedWidgetState): float32 =
  ## Eased 0..1 progress shared by all channels of one implicit animation.
  if st.animDurationR <= 0.0001'f32:
    return 1.0'f32
  curveValue(2'i32, clamp(st.animElapsed / st.animDurationR, 0.0'f32, 1.0'f32))

proc touchAnimState*(retained: var RetainedStateStore; id: string;
                     ownerScope: string; targetOpacity: float32;
                     duration: float32): float32 =
  ## Ensures an anim retained entry for `id`, starts a transition when the
  ## target changes, and returns the opacity to apply this frame.
  ## `hasFormInit` doubles as the "anim initialized" flag for these entries.
  let target = clamp(targetOpacity, 0.0'f32, 1.0'f32)
  let dur = max(0.0'f32, duration)
  if id notin retained:
    retained[id] = RetainedWidgetState(
      ownerScope: ownerScope, seenInFrame: true, hasFormInit: true,
      animFrom: target, animTo: target, animElapsed: 0.0'f32,
      animDurationR: dur, animActive: false)
    return target
  var st = retained[id]
  st.ownerScope = ownerScope
  st.seenInFrame = true
  if not st.hasFormInit:
    st.hasFormInit = true
    st.animFrom = target
    st.animTo = target
    st.animElapsed = 0.0'f32
    st.animDurationR = dur
    st.animActive = false
  elif target != st.animTo:
    st.animFrom = currentAnimValue(st)
    st.animTo = target
    st.animElapsed = 0.0'f32
    st.animDurationR = dur
    st.animActive = dur > 0.0001'f32
    if not st.animActive:
      st.animFrom = target
  retained[id] = st
  currentAnimValue(st)

proc touchAnimStateContainer*(retained: var RetainedStateStore; id: string;
                              ownerScope: string; targetOpacity, targetW, targetH: float32;
                              targetBg: Color; duration: float32):
    tuple[opacity, w, h: float32, bg: Color] =
  ## AUDIT §6.1: wkAnimatedContainer interpolates opacity + size + background
  ## color (was opacity-only). All channels share one eased clock; retargeting
  ## snapshots the currently-displayed interpolated values as the new froms.
  let targetO = clamp(targetOpacity, 0.0'f32, 1.0'f32)
  let dur = max(0.0'f32, duration)
  if id notin retained:
    retained[id] = RetainedWidgetState(
      ownerScope: ownerScope, seenInFrame: true, hasFormInit: true,
      animFrom: targetO, animTo: targetO, animElapsed: 0.0'f32,
      animDurationR: dur, animActive: false,
      animWFrom: targetW, animWTo: targetW, animHFrom: targetH, animHTo: targetH,
      animBgFrom: targetBg, animBgTo: targetBg)
    return (targetO, targetW, targetH, targetBg)
  var st = retained[id]
  st.ownerScope = ownerScope
  st.seenInFrame = true
  if not st.hasFormInit:
    st.hasFormInit = true
    st.animFrom = targetO; st.animTo = targetO
    st.animWFrom = targetW; st.animWTo = targetW
    st.animHFrom = targetH; st.animHTo = targetH
    st.animBgFrom = targetBg; st.animBgTo = targetBg
    st.animElapsed = 0.0'f32; st.animDurationR = dur; st.animActive = false
  elif targetO != st.animTo or targetW != st.animWTo or targetH != st.animHTo or
       targetBg != st.animBgTo:
    let e = animProgressEased(st)
    st.animFrom = tweenFloat(st.animFrom, st.animTo, e)
    st.animWFrom = tweenFloat(st.animWFrom, st.animWTo, e)
    st.animHFrom = tweenFloat(st.animHFrom, st.animHTo, e)
    st.animBgFrom = tweenColor(st.animBgFrom, st.animBgTo, e)
    st.animTo = targetO; st.animWTo = targetW; st.animHTo = targetH; st.animBgTo = targetBg
    st.animElapsed = 0.0'f32; st.animDurationR = dur
    st.animActive = dur > 0.0001'f32
    if not st.animActive:
      st.animFrom = targetO; st.animWFrom = targetW; st.animHFrom = targetH
      st.animBgFrom = targetBg
  retained[id] = st
  let e2 = animProgressEased(st)
  result = (tweenFloat(st.animFrom, st.animTo, e2),
            tweenFloat(st.animWFrom, st.animWTo, e2),
            tweenFloat(st.animHFrom, st.animHTo, e2),
            tweenColor(st.animBgFrom, st.animBgTo, e2))

proc switcherOpacity*(retained: var RetainedStateStore; id: string;
                      ownerScope: string; childId: string;
                      duration: float32): float32 =
  ## Fade-in opacity for the switcher's current child; restarts from 0
  ## when the child id changes. `switcherChildId` stores the current child key
  ## (separate from navigator `routeResult`, WF-08).
  let dur = max(0.0'f32, duration)
  if id notin retained:
    retained[id] = RetainedWidgetState(
      ownerScope: ownerScope, seenInFrame: true, hasFormInit: true,
      switcherChildId: childId,
      animFrom: 1.0'f32, animTo: 1.0'f32, animElapsed: 0.0'f32,
      animDurationR: dur, animActive: false)
    return 1.0'f32
  var st = retained[id]
  st.ownerScope = ownerScope
  st.seenInFrame = true
  if not st.hasFormInit:
    st.hasFormInit = true
    st.switcherChildId = childId
    st.animFrom = 1.0'f32
    st.animTo = 1.0'f32
    st.animElapsed = 0.0'f32
    st.animDurationR = dur
    st.animActive = false
  elif st.switcherChildId != childId:
    st.switcherChildId = childId
    st.animTo = 1.0'f32
    st.animElapsed = 0.0'f32
    st.animDurationR = dur
    st.animActive = dur > 0.0001'f32
    st.animFrom = if st.animActive: 0.0'f32 else: 1.0'f32
  retained[id] = st
  currentAnimValue(st)

proc stepAnimState*(st: var RetainedWidgetState; dt: float32) =
  ## Advances one retained implicit animation by explicit `dt` seconds.
  if not st.animActive:
    return
  st.animElapsed += max(0.0'f32, dt)
  if st.animDurationR <= 0.0001'f32 or st.animElapsed >= st.animDurationR:
    st.animElapsed = st.animDurationR
    st.animActive = false

proc stepRetainedController*(st: var RetainedWidgetState; dt: float32) =
  ## Advances a retained wkAnimatedBuilder controller by explicit `dt` seconds.
  if not st.hasCtrlInit or not st.ctrlPlaying:
    return
  st.ctrlElapsed += max(0.0'f32, dt)
  let dur = max(0.0001'f32, st.ctrlDuration)
  st.ctrlValue = clamp(st.ctrlElapsed / dur, 0.0'f32, 1.0'f32)
  if st.ctrlValue >= 1.0'f32:
    st.ctrlValue = 1.0'f32
    st.ctrlPlaying = false

proc syncBuilderController*(retained: var RetainedStateStore; ownerScope: string;
                            w: Widget): float32 =
  ## Seeds/updates the retained controller for `wkAnimatedBuilder` and returns
  ## the curved value the builder should run with this reconcile. A changed
  ## widget controller snapshot wins (external controller driving); otherwise
  ## the retained controller keeps ticking via explicit `dt` in syncRetainedState.
  let id = w.id
  let dur = max(0.0001'f32, w.animDuration)
  if id notin retained or not retained[id].hasCtrlInit:
    var st = if id in retained: retained[id] else: RetainedWidgetState()
    st.ownerScope = ownerScope
    st.seenInFrame = true
    st.ctrlValue = clamp(w.ctrlValue, 0.0'f32, 1.0'f32)
    st.ctrlElapsed = max(0.0'f32, w.ctrlElapsed)
    st.ctrlDuration = dur
    st.ctrlPlaying = w.ctrlPlaying
    st.ctrlCurve = w.ctrlCurve
    st.ctrlPropValue = w.ctrlValue
    st.ctrlPropElapsed = w.ctrlElapsed
    st.ctrlPropDuration = w.animDuration
    st.ctrlPropPlaying = w.ctrlPlaying
    st.ctrlPropCurve = w.ctrlCurve
    st.hasCtrlInit = true
    retained[id] = st
    return curveValue(st.ctrlCurve, st.ctrlValue)
  var st = retained[id]
  st.ownerScope = ownerScope
  st.seenInFrame = true
  let propChanged = w.ctrlValue != st.ctrlPropValue or
                    w.ctrlElapsed != st.ctrlPropElapsed or
                    w.animDuration != st.ctrlPropDuration or
                    w.ctrlPlaying != st.ctrlPropPlaying or
                    w.ctrlCurve != st.ctrlPropCurve
  if propChanged:
    st.ctrlValue = clamp(w.ctrlValue, 0.0'f32, 1.0'f32)
    st.ctrlElapsed = max(0.0'f32, w.ctrlElapsed)
    st.ctrlDuration = dur
    st.ctrlPlaying = w.ctrlPlaying
    st.ctrlCurve = w.ctrlCurve
    st.ctrlPropValue = w.ctrlValue
    st.ctrlPropElapsed = w.ctrlElapsed
    st.ctrlPropDuration = w.animDuration
    st.ctrlPropPlaying = w.ctrlPlaying
    st.ctrlPropCurve = w.ctrlCurve
  retained[id] = st
  curveValue(st.ctrlCurve, st.ctrlValue)

proc animatedBuilder*(id: string; controller: AnimationController;
                      builder: proc (v: float32): Widget {.closure.}): Widget =
  requireWidgetId(id, "animatedBuilder")
  Widget(id: id, kind: wkAnimatedBuilder, fixedW: -1.0'f32, fixedH: -1.0'f32,
         animDuration: controller.duration, visible: true,
         animBuilder: builder, ctrlValue: controller.value,
         ctrlElapsed: controller.elapsed, ctrlPlaying: controller.playing,
         ctrlCurve: controller.curve,
         children: @[builder(controllerValue(controller))])

proc animatedOpacity*(id: string; child: Widget; opacity: float32;
                      duration = 0.25'f32): Widget =
  ## Opacity-only alias of `animatedContainer` (same wkAnimatedContainer kind).
  requireWidgetId(id, "animatedOpacity")
  Widget(id: id, kind: wkAnimatedContainer, fixedW: -1.0'f32, fixedH: -1.0'f32,
         progValue: clamp(opacity, 0.0'f32, 1.0'f32),
         animDuration: max(0.0'f32, duration), visible: true,
         children: @[child])

proc animatedContainer*(id: string; child: Widget; opacity: float32;
                        duration = 0.25'f32): Widget =
  ## Animates opacity + fixed size + background color across rebuilds
  ## (AUDIT §6.1; reconciler lerps via touchAnimStateContainer).
  requireWidgetId(id, "animatedContainer")
  Widget(id: id, kind: wkAnimatedContainer, fixedW: -1.0'f32, fixedH: -1.0'f32,
         progValue: clamp(opacity, 0.0'f32, 1.0'f32),
         animDuration: max(0.0'f32, duration), visible: true,
         children: @[child])

proc animatedSwitcher*(id: string; child: Widget;
                       duration = 0.25'f32): Widget =
  requireWidgetId(id, "animatedSwitcher")
  Widget(id: id, kind: wkAnimatedSwitcher, fixedW: -1.0'f32, fixedH: -1.0'f32,
         animDuration: max(0.0'f32, duration), visible: true,
         children: @[child])
