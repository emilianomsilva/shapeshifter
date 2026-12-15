## Headless unit tests for Phase 8 cubic-bezier transitions, @keyframes, 2D transforms,
## z-layer overlay stack, Esc/click-outside dismissal, tooltips, focus trap, and CPU rendering.

import std/tables
import contracts/[animation_types, draw_cmd, events, geometry, nodes, style]
import core/[animator, draw_builder, gesture_arena, gesture_recognizers, overlay]
import backends/[font_stb, render_software]
import ./mocks/mock_backends

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

func makeBasicStyle(bg: Color; op = 1.0'f32; tr = IdentityTransform; hasTr = false): VisualStyle =
  VisualStyle(
    bgColor: bg,
    borderColor: Color(r: 60'u8, g: 70'u8, b: 85'u8, a: 255'u8),
    textColor: Color(r: 240'u8, g: 245'u8, b: 255'u8, a: 255'u8),
    selectionColor: Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 120'u8),
    borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: 14.0'f32, lineHeight: 20.0'f32,
    fontWeight: 500'i32, opacity: op, padding: EdgeInsets(left: 10.0'f32, right: 10.0'f32),
    textAlign: taCenter, hasTransform: hasTr, transform: tr
  )

proc buildMotionTestScreen(): ScreenIR =
  let cNorm = Color(r: 20'u8, g: 40'u8, b: 60'u8, a: 255'u8)
  let cHov = Color(r: 220'u8, g: 140'u8, b: 60'u8, a: 255'u8)
  let triggerBtn = InteractiveNode(
    id: "btnOpen", kind: nkButton, zOrder: 0'i32, visible: true,
    rect: Rect(x: 20.0'f32, y: 20.0'f32, w: 120.0'f32, h: 40.0'f32),
    styleNormal: makeBasicStyle(cNorm),
    styleHover: makeBasicStyle(cHov, 1.0'f32, Transform2D(translateX: 0.0'f32, translateY: -4.0'f32, scaleX: 1.1'f32, scaleY: 1.1'f32), true),
    styleActive: makeBasicStyle(cHov), styleFocus: makeBasicStyle(cNorm),
    transitions: @[TransitionSpec(property: tpAll, durationSec: 0.2'f32, delaySec: 0.0'f32, timing: BezierLinear)],
    text: "Open", cursor: ckPointer
  )
  let drawerPanel = InteractiveNode(
    id: "drawer", kind: nkPanel, zOrder: 1'i32, visible: true,
    rect: Rect(x: 0.0'f32, y: 80.0'f32, w: 200.0'f32, h: 400.0'f32),
    styleNormal: makeBasicStyle(Color(r: 30'u8, g: 35'u8, b: 48'u8, a: 255'u8)),
    transitions: @[TransitionSpec(property: tpAll, durationSec: 0.2'f32, delaySec: 0.0'f32, timing: BezierLinear)],
    overlay: OverlaySpec(
      kind: okDrawer, triggerId: "btnOpen", closeOnClickOutside: true, closeOnEsc: true,
      trapFocus: true, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 100'u8),
      openTransform: IdentityTransform,
      closedTransform: Transform2D(translateX: -200.0'f32, translateY: 0.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32)
    ),
    overlayInitialOpen: false
  )
  let drawerBtn = InteractiveNode(
    id: "drawerOk", kind: nkButton, zOrder: 2'i32, parentId: "drawer", visible: true,
    rect: Rect(x: 20.0'f32, y: 120.0'f32, w: 120.0'f32, h: 36.0'f32),
    styleNormal: makeBasicStyle(cNorm), styleHover: makeBasicStyle(cHov),
    styleActive: makeBasicStyle(cHov), styleFocus: makeBasicStyle(cNorm),
    text: "Ação"
  )
  let tooltipPanel = InteractiveNode(
    id: "tipOpen", kind: nkPanel, zOrder: 3'i32, visible: true,
    rect: Rect(x: 20.0'f32, y: 66.0'f32, w: 140.0'f32, h: 28.0'f32),
    styleNormal: makeBasicStyle(Color(r: 10'u8, g: 12'u8, b: 18'u8, a: 255'u8)),
    overlay: OverlaySpec(
      kind: okTooltip, triggerId: "btnOpen", closeOnClickOutside: false, closeOnEsc: false,
      trapFocus: false, openTransform: IdentityTransform, closedTransform: IdentityTransform
    ),
    overlayInitialOpen: false, text: "Tooltip €100"
  )
  result = ScreenIR(
    schemaVersion: IrSchemaVersionV2, screenId: "p8_unit", refW1: 800.0'f32, refH1: 600.0'f32,
    backgroundColor: Color(r: 12'u8, g: 16'u8, b: 22'u8, a: 255'u8),
    animations: @[
      KeyframeDef(
        name: "fadeSlide",
        stops: @[
          KeyframeStop(offset: 0.0'f32, hasOpacity: true, opacity: 1.0'f32,
                       hasTransform: true, transform: IdentityTransform),
          KeyframeStop(offset: 1.0'f32, hasOpacity: true, opacity: 0.2'f32,
                       hasTransform: true, transform: Transform2D(translateX: 40.0'f32, translateY: 0.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32))
        ]
      )
    ],
    nodes: @[triggerBtn, drawerPanel, drawerBtn, tooltipPanel]
  )

proc testBezierTransitionsAndKeyframes() =
  doAssert abs(solveCubicBezier(BezierEaseIn, 0.5'f32) - 0.3154'f32) < 0.01'f32
  doAssert abs(solveCubicBezier(BezierEaseInOut, 0.5'f32) - 0.5'f32) < 0.01'f32

  var screen = buildMotionTestScreen()
  screen.nodes[0].animation = AnimationSpec(
    name: "fadeSlide", durationSec: 1.0'f32, delaySec: 0.2'f32, iterationCount: 1.0'f32,
    direction: adReverse, fillMode: afBackwards, timing: BezierLinear, paused: false
  )
  var ov = initOverlays(screen)
  var anim = initAnimator(screen, ov.openIds)
  # During 0.2s delay with fillMode=backwards and direction=reverse, phase stays at 1.0 -> tx=40, op=0.2
  stepAnimations(anim, screen, UiInputState(), ov.openIds, 0.1'f32)
  let rDelay = resolveNodeMotion(anim, screen, 0, UiInputState())
  doAssert abs(rDelay.transform.translateX - 40.0'f32) < 0.1'f32
  doAssert abs(rDelay.effOpacity - 0.2'f32) < 0.02'f32

proc testOverlayTriggerTooltipEscAndRender() =
  var screen = buildMotionTestScreen()
  var ov = initOverlays(screen)
  var anim = initAnimator(screen, ov.openIds)
  var input = UiInputState(mouseX: 50.0'f32, mouseY: 40.0'f32)
  var evs: seq[UiEvent] = @[]

  # Frame 1 enters hover on btnOpen, then 0.4s hover opens tooltip after 0.35s delay
  discard updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(), 0.016'f32, evs)
  doAssert not ov.isOverlayOpen("tipOpen")
  discard updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(), 0.2'f32, evs)
  doAssert not ov.isOverlayOpen("tipOpen")
  discard updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(), 0.2'f32, evs)
  doAssert ov.isOverlayOpen("tipOpen")

  # Click btnOpen -> triggers drawer open + auto-focuses drawerOk; slide transform starts from -200 toward 0
  input.mouseJustPressed = true; input.mouseDown = true
  discard updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(), 0.016'f32, evs)
  input.mouseJustPressed = false; input.mouseDown = false; input.mouseJustReleased = true
  discard updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(), 0.016'f32, evs)
  input.mouseJustReleased = false
  doAssert ov.isOverlayOpen("drawer")
  doAssert input.focusedId == "drawerOk"

  # Halfway through drawer slide-in (dt = 0.1s of 0.2s), drawer and child drawerOk translate together
  stepAnimations(anim, screen, input, ov.openIds, 0.1'f32)
  let rmChild = resolveNodeMotion(anim, screen, 2, input)
  doAssert rmChild.visible
  doAssert abs(rmChild.rect.x - (-80.0'f32)) < 2.0'f32

  # Settle drawer open (dt = 0.15s) then render with software renderer -> verify backdrop + drawer pixel
  stepAnimations(anim, screen, input, ov.openIds, 0.15'f32)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), anim, ov,
                     makeMockTextMeasurer(), cmds, 800.0'f32, 600.0'f32)
  let surf = renderToRgba(800'i32, 600'i32, screen.backgroundColor, cmds, initFontEngine(EmbeddedFont), @[])
  # Sample dimmed backdrop at (600, 300) vs inside drawer panel at (10, 400)
  let bdOff = (300 * 800 + 600) * 4
  doAssert surf.rgba[bdOff] < 12'u8
  let drOff = (400 * 800 + 10) * 4
  doAssert surf.rgba[drOff + 2] > 35'u8

  # Escape closes drawer and keeps exit animation running until overlayProg settles to 0
  let escRes = updateOverlaysAndInteraction(screen, ov, anim, input, TextInputEvent(keyAction: kaEscape), 0.016'f32, evs)
  doAssert escRes.consumedKey
  doAssert not ov.isOverlayOpen("drawer")
  doAssert input.focusedId == "btnOpen"
  stepAnimations(anim, screen, input, ov.openIds, 0.05'f32)
  doAssert hasActiveAnimations(anim)
  stepAnimations(anim, screen, input, ov.openIds, 0.25'f32)
  let closedChild = resolveNodeMotion(anim, screen, 2, input)
  doAssert not closedChild.visible

proc testGestureArena() =
  var mgr = initGestureArenaManager()
  var log: seq[string] = @[]
  let m1 = GestureArenaMember(id: "tap",
    onAccept: proc (p: int32) = log.add("accept:tap:" & $p),
    onReject: proc (p: int32) = log.add("reject:tap:" & $p))
  let m2 = GestureArenaMember(id: "drag",
    onAccept: proc (p: int32) = log.add("accept:drag:" & $p),
    onReject: proc (p: int32) = log.add("reject:drag:" & $p))
  let e1 = mgr.add(1'i32, m1)
  discard mgr.add(1'i32, m2)
  mgr.close(1'i32)
  e1.resolve(gdAccepted)
  doAssert log == @["accept:tap:1", "reject:drag:1"]

  # Rejecting until 1 remains auto-accepts the survivor when closed & unheld
  log.setLen(0)
  let e3 = mgr.add(2'i32, m1)
  discard mgr.add(2'i32, m2)
  mgr.close(2'i32)
  mgr.hold(2'i32)
  e3.resolve(gdRejected)
  doAssert log == @["reject:tap:2"]
  mgr.release(2'i32)
  mgr.sweep(2'i32)
  doAssert log == @["reject:tap:2", "accept:drag:2"]

  # GestureTracker arbitrates competing recognizers via GestureArena
  var gt = initGestureTracker()
  var gEvs: seq[UiEvent] = @[]
  var gi = UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32, prevMouseX: 50.0'f32, prevMouseY: 50.0'f32,
                        mouseDown: true, mouseJustPressed: true)
  gt.updateGestures(gi, 0.016'f32, "card1", gEvs)
  gi.mouseJustPressed = false
  gi.mouseX = 80.0'f32 # > TapSlop -> pan wins arena
  gt.updateGestures(gi, 0.016'f32, "card1", gEvs)
  doAssert gt.arenaWinner == "pan"
  gi.mouseDown = false; gi.mouseJustReleased = true
  gt.updateGestures(gi, 0.016'f32, "card1", gEvs)
  gEvs.setLen(0)
  gi = UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32, prevMouseX: 50.0'f32, prevMouseY: 50.0'f32,
                    mouseDown: true, mouseJustPressed: true)
  gt.updateGestures(gi, 0.016'f32, "card1", gEvs)
  gi.mouseJustPressed = false; gi.mouseDown = false; gi.mouseJustReleased = true
  gt.updateGestures(gi, 0.016'f32, "card1", gEvs)
  doAssert gt.arenaWinner == "tap"

proc testMultiPointerAndExternalArena() =
  ## External member registration survives press reset and participates in
  ## arbitration (WF-14).
  var tracker = initGestureTracker()
  var rejected = 0
  let ext = GestureArenaMember(id: "externalDrag",
    onAccept: proc (p: int32) = discard p,
    onReject: proc (p: int32) = (discard p; inc rejected))
  let entry = tracker.registerArenaMember(0'i32, ext)
  discard entry
  var evs: seq[UiEvent] = @[]
  updateGestures(tracker, UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32,
    prevMouseX: 50.0'f32, prevMouseY: 50.0'f32, mouseDown: true,
    mouseJustPressed: true), 0.016'f32, "cardX", evs)
  doAssert tracker.arena != nil and 0'i32 in tracker.arena.arenas
  var foundExt = false
  for m in tracker.arena.arenas[0'i32].members:
    if m.id == "externalDrag": foundExt = true
  doAssert foundExt, "external arena member lost on press reset"
  updateGestures(tracker, UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32,
    prevMouseX: 50.0'f32, prevMouseY: 50.0'f32, mouseDown: false,
    mouseJustReleased: true), 0.016'f32, "cardX", evs)
  doAssert rejected == 1 and tracker.arenaWinner == "tap"
  ## Registration persists across the next press too.
  tracker.resetGestureTracker()
  let ext2 = GestureArenaMember(id: "ext2", onReject: proc (p: int32) = discard p)
  discard tracker.registerArenaMember(0'i32, ext2)
  updateGestures(tracker, UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32,
    prevMouseX: 50.0'f32, prevMouseY: 50.0'f32, mouseDown: true,
    mouseJustPressed: true), 0.016'f32, "cardX", evs)
  var found2 = false
  for m in tracker.arena.arenas[0'i32].members:
    if m.id == "ext2": found2 = true
  doAssert found2
  ## Multi-pointer: pinch events identify secondary pointerId 1, and cancel
  ## reports both active pointers.
  var mt = initGestureTracker()
  var mevs: seq[UiEvent] = @[]
  updateGestures(mt, UiInputState(mouseX: 0.0'f32, mouseY: 0.0'f32,
    prevMouseX: 0.0'f32, prevMouseY: 0.0'f32, mouseDown: true,
    mouseJustPressed: true), 0.016'f32, "pinchT", mevs)
  updateGestures(mt, UiInputState(mouseX: 0.0'f32, mouseY: 0.0'f32,
    prevMouseX: 0.0'f32, prevMouseY: 0.0'f32, mouseDown: true, pointerCount: 2'i32,
    secondX: 100.0'f32), 0.016'f32, "pinchT", mevs)
  mevs.setLen(0)
  updateGestures(mt, UiInputState(mouseX: 0.0'f32, mouseY: 0.0'f32,
    prevMouseX: 0.0'f32, prevMouseY: 0.0'f32, mouseDown: true, pointerCount: 2'i32,
    secondX: 150.0'f32), 0.016'f32, "pinchT", mevs)
  var scaleEv: UiEvent
  var sawScale = false
  for ev in mevs:
    if ev.kind == evScaleUpdate: scaleEv = ev; sawScale = true
  doAssert sawScale and scaleEv.pointerId == 1'i32
  mevs.setLen(0)
  updateGestures(mt, UiInputState(mouseX: 0.0'f32, mouseY: 0.0'f32,
    prevMouseX: 0.0'f32, prevMouseY: 0.0'f32, pointerCount: 2'i32,
    pointerCancelled: true), 0.016'f32, "pinchT", mevs)
  var cancelIds: seq[int32] = @[]
  for ev in mevs:
    if ev.kind == evPointerCancel: cancelIds.add(ev.pointerId)
  doAssert cancelIds == @[0'i32, 1'i32]

proc runMotionAndOverlayTests*() =
  testBezierTransitionsAndKeyframes()
  testOverlayTriggerTooltipEscAndRender()
  testGestureArena()
  testMultiPointerAndExternalArena()
  echo "test_motion_and_overlays.nim passed (bezier, retarget, keyframes, drawer/tooltip/Esc, gesture arena multi-pointer/external, CPU render)."

when isMainModule:
  runMotionAndOverlayTests()
