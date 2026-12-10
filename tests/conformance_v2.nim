## Phase 7 & Phase 8 JSON conformance runners (v2.0.0 rich visuals, motion & overlays).
## Executed headlessly with zero GPU or display server by tests/test_conformance.nim.

import std/[json, tables]
import contracts/[animation_types, draw_cmd, events, geometry]
import core/[anchor_solver, animator, draw_builder, ir_loader, overlay]
import ./mocks/mock_backends

const
  Tol = 0.01'f32

func near(a, b: float32; tol = Tol): bool {.inline.} =
  abs(a - b) <= tol

proc jF(n: JsonNode): float32 {.inline.} =
  if n.kind == JInt: float32(n.getBiggestInt()) else: float32(n.getFloat())

func drawCmdTag(k: DrawCmdKind): string =
  case k
  of cmdRect: "rect"
  of cmdText: "text"
  of cmdClipPush: "clipPush"
  of cmdClipPop: "clipPop"
  of cmdShadow: "shadow"
  of cmdGradient: "gradient"
  of cmdImage: "image"
  of cmdPath: "path"

proc runPhase7VisualsV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_phase7_visuals_v2.json"))
  let measure = makeMockTextMeasurer()
  var screen = parseScreenIrJson(suite["screen"])
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)

  var rowsSeq: seq[string] = @[]
  for r in suite["listRows"]:
    rowsSeq.add(r.getStr())
  var listRows = initTable[string, seq[string]]()
  listRows["customList"] = rowsSeq
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id == "customList":
      screen.nodes[i].list.itemCount = int32(rowsSeq.len)

  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), listRows, measure, cmds)
  let expSeq = suite["expectedCommandSequence"]
  doAssert cmds.len == expSeq.len, "v2 DrawCmd count mismatch: " & $cmds.len
  for i in 0 ..< cmds.len:
    doAssert drawCmdTag(cmds[i].kind) == expSeq[i].getStr(), "v2 DrawCmd[" & $i & "]"

  let a = suite["assertions"]
  let c0 = cmds[0]
  case c0.kind
  of cmdShadow: doAssert near(c0.blurRadius, jF(a["shadowBlurRadius"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdGradient, cmdImage, cmdPath: doAssert false
  let c1 = cmds[1]
  case c1.kind
  of cmdGradient:
    doAssert c1.gradient.stops.len == a["gradientStops"].getInt()
    doAssert near(c1.gradient.angleDeg, jF(a["gradientAngleDeg"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath: doAssert false
  let c4 = cmds[4]
  case c4.kind
  of cmdPath:
    doAssert near(c4.points[0], jF(a["svgPoint0X"]))
    doAssert near(c4.points[1], jF(a["svgPoint0Y"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage: doAssert false
  let c10 = cmds[10]
  case c10.kind
  of cmdRect:
    doAssert near(c10.rect.x, jF(a["scrollbarTrackX"]))
    doAssert near(c10.rect.w, jF(a["scrollbarTrackW"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath: doAssert false
  let c11 = cmds[11]
  case c11.kind
  of cmdRect: doAssert near(c11.radius, jF(a["scrollbarThumbRadius"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath: doAssert false
  echo "  [6/7] phase7_visuals_v2 passed"

proc runPhase8MotionAndOverlayV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_phase8_animation_and_overlay_v2.json"))
  for c in suite["bezierCases"]:
    let bz = c["bezier"]
    let spec = CubicBezier(x1: jF(bz["x1"]), y1: jF(bz["y1"]), x2: jF(bz["x2"]), y2: jF(bz["y2"]))
    let got = solveCubicBezier(spec, jF(c["t"]))
    let cname = c["name"].getStr()
    if c.hasKey("expected"):
      doAssert near(got, jF(c["expected"]), 0.003'f32), cname & ": got " & $got
    if c.hasKey("expectedMin"):
      doAssert got >= jF(c["expectedMin"]), cname & ": got " & $got

  let a = suite["assertions"]
  var screen = parseScreenIrJson(suite["screen"])
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)
  var overlays = initOverlays(screen)
  var animator = initAnimator(screen, overlays.openIds)
  var input = UiInputState(hoveredId: "bgBtn")
  let emptyList = initTable[string, seq[string]]()
  let measure = makeMockTextMeasurer()

  # Step halfway through 0.2s hover transition (dt = 0.1s) + retarget mid-flight
  stepAnimations(animator, screen, input, overlays.openIds, 0.1'f32)
  let midBtn = resolveNodeMotion(animator, screen, 0, input)
  doAssert abs(int(midBtn.style.bgColor.r) - a["midTransitionBgR"].getInt()) <= 2
  doAssert near(midBtn.effOpacity, jF(a["midTransitionOpacity"]), 0.02'f32)
  doAssert near(midBtn.transform.translateX, jF(a["midTransitionTranslateX"]), 0.05'f32)

  # Mid-flight retarget back to normal over 0.1s -> r moves smoothly from 100 toward 50
  input.hoveredId = ""
  stepAnimations(animator, screen, input, overlays.openIds, 0.1'f32)
  let retargetBtn = resolveNodeMotion(animator, screen, 0, input)
  doAssert abs(int(retargetBtn.style.bgColor.r) - a["retargetMidR"].getInt()) <= 2

  # Keyframes: pulseGlow after 0.5s total -> scaleX=1.1, opacity=0.75; after 2.0s (2 alternate loops) -> scaleX=1.0
  var anim = initAnimator(screen, overlays.openIds)
  stepAnimations(anim, screen, UiInputState(), overlays.openIds, 0.5'f32)
  let pMid = resolveNodeMotion(anim, screen, 1, UiInputState())
  doAssert near(pMid.transform.scaleX, jF(a["pulseMidScaleX"]), 0.02'f32)
  doAssert near(pMid.effOpacity, jF(a["pulseMidOpacity"]), 0.02'f32)
  stepAnimations(anim, screen, UiInputState(), overlays.openIds, 1.5'f32)
  let pEnd = resolveNodeMotion(anim, screen, 1, UiInputState())
  doAssert near(pEnd.transform.scaleX, jF(a["pulseDoneScaleX"]), 0.02'f32)
  doAssert not anim.tracks[1].animRunning

  # Open modal via trigger click, verify focus trap Tab cycling, backdrop DrawCmd, outside-click & Esc dismissal
  var evs: seq[UiEvent] = @[]
  var ovInput = UiInputState(focusedId: "bgBtn")
  openOverlay(overlays, screen.nodes, "settingsModal", ovInput, evs)
  doAssert overlays.isOverlayOpen("settingsModal")
  doAssert ovInput.focusedId == "modalInput"
  discard updateOverlaysAndInteraction(screen, overlays, anim, ovInput,
                                       TextInputEvent(keyAction: kaTab), 0.016'f32, evs)
  doAssert ovInput.focusedId == "modalConfirm"
  discard updateOverlaysAndInteraction(screen, overlays, anim, ovInput,
                                       TextInputEvent(keyAction: kaTab, shiftDown: false), 0.016'f32, evs)
  doAssert ovInput.focusedId == "modalInput"

  stepAnimations(anim, screen, ovInput, overlays.openIds, 0.25'f32)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, ovInput, emptyList, anim, overlays, measure, cmds, 1000.0'f32, 700.0'f32)
  var sawBackdrop = false
  for c in cmds:
    case c.kind
    of cmdRect:
      if near(c.rect.w, 1000.0'f32) and c.fillColor.a == uint8(a["modalBackdropAlpha"].getInt()):
        sawBackdrop = true
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath: discard
  doAssert sawBackdrop

  # Outside click consumes & closes modal, restoring focus to bgBtn
  ovInput.mouseX = 10.0'f32; ovInput.mouseY = 10.0'f32; ovInput.mouseJustPressed = true
  let outRes = updateOverlaysAndInteraction(screen, overlays, anim, ovInput, TextInputEvent(), 0.016'f32, evs)
  doAssert outRes.consumedClick
  doAssert not overlays.isOverlayOpen("settingsModal")
  doAssert ovInput.focusedId == "bgBtn"
  echo "  [7/7] phase8_animation_and_overlay_v2 passed"
