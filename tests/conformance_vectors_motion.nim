## Conformance vector extensions for Phase 5-6 motion/overlay and Phase 3
## scroll physics. Gesture/arena/dispatch/navigator vectors live in
## conformance_vectors_widget_events.nim.

import std/json
import contracts/[events, layout_ext_types, nodes]
import core/[animator, interaction, overlay, physics, virtual_list]
import widgets/widgets
import ./mocks/mock_backends
import ./conformance_vectors_common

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
