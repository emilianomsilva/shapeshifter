## Phase 7 & Phase 8 JSON conformance runners (v2.0.0 rich visuals, motion & overlays).
## Executed headlessly with zero GPU or display server by tests/test_conformance.nim.

import std/[json, strutils, tables]
import contracts/[animation_types, draw_cmd, events, geometry, nodes, os_types]
import core/[a11y_tree, anchor_solver, animator, bidi, draw_builder, flex_solver, i18n, ir_loader,
             multiline_text, overlay, rich_text, text_utf8, virtual_list]
import ./mocks/mock_backends
import ./conformance_vectors_visual
import ./conformance_vectors_runtime
import ./conformance_vectors_motion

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
  of cmdLayerPush: "layerPush"
  of cmdLayerPop: "layerPop"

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
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: doAssert false
  let c1 = cmds[1]
  case c1.kind
  of cmdGradient:
    doAssert c1.gradient.stops.len == a["gradientStops"].getInt()
    doAssert near(c1.gradient.angleDeg, jF(a["gradientAngleDeg"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: doAssert false
  let c4 = cmds[4]
  case c4.kind
  of cmdPath:
    doAssert near(c4.points[0], jF(a["svgPoint0X"]))
    doAssert near(c4.points[1], jF(a["svgPoint0Y"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: doAssert false
  let c10 = cmds[10]
  case c10.kind
  of cmdRect:
    doAssert near(c10.rect.x, jF(a["scrollbarTrackX"]))
    doAssert near(c10.rect.w, jF(a["scrollbarTrackW"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: doAssert false
  let c11 = cmds[11]
  case c11.kind
  of cmdRect: doAssert near(c11.radius, jF(a["scrollbarThumbRadius"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: doAssert false
  runPhase7Adr015Vectors(suite)
  echo "  phase7_visuals_v2 passed"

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
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert sawBackdrop

  # Outside click consumes & closes modal, restoring focus to bgBtn
  ovInput.mouseX = 10.0'f32; ovInput.mouseY = 10.0'f32; ovInput.mouseJustPressed = true
  let outRes = updateOverlaysAndInteraction(screen, overlays, anim, ovInput, TextInputEvent(), 0.016'f32, evs)
  doAssert outRes.consumedClick
  doAssert not overlays.isOverlayOpen("settingsModal")
  doAssert ovInput.focusedId == "bgBtn"
  runPhase8VectorExtensions(suite)
  echo "  phase8_animation_and_overlay_v2 passed"

proc runPhase9TypographyBidiV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_phase9_typography_bidi_v2.json"))
  for c in suite["graphemeCases"]:
    let s = c["text"].getStr()
    let nm = c["name"].getStr()
    doAssert graphemeCount(s) == int32(c["expectedClusters"].getInt()), nm & " clusters"
    doAssert prevGraphemeBoundary(s, int32(c["caretStart"].getInt())) == int32(c["prev"].getInt()), nm & " prev"

  for c in suite["bidiCases"]:
    let dir = if c["baseDir"].getStr() == "rtl": ldRtl else: ldLtr
    let res = reorderBidiLine(c["text"].getStr(), dir)
    if c.hasKey("expectedFirstChar"):
      doAssert runeSlice(res.visualText, 0'i32, 1'i32) == c["expectedFirstChar"].getStr()
    if c.hasKey("expectedVisualText"):
      doAssert res.visualText == c["expectedVisualText"].getStr()
    if c.hasKey("mustContainSubstr"):
      doAssert c["mustContainSubstr"].getStr() in res.visualText

  for c in suite["cldrPluralCases"]:
    doAssert cldrPluralCategory(c["locale"].getStr(), int32(c["count"].getInt())) == c["expectedCat"].getStr()

  let mc = suite["rtlMirrorCase"]
  let mir = mirrorRectRtl(
    Rect(x: jF(mc["rect"]["x"]), y: jF(mc["rect"]["y"]), w: jF(mc["rect"]["w"]), h: jF(mc["rect"]["h"])),
    jF(mc["windowW"])
  )
  doAssert near(mir.x, jF(mc["expectedX"]))

  var screen = parseScreenIrJson(suite["richTextScreen"])
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)
  let measure = makeMockTextMeasurer()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), measure, cmds)
  var sawItalic, sawMono, sawUnderline = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.italic: sawItalic = true
      if c.monospace: sawMono = true
    of cmdRect:
      if near(c.rect.h, 1.0'f32): sawUnderline = true
    of cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert sawItalic and sawMono and sawUnderline
  let linkUrl = hitTestRichLink(screen.nodes[0], screen.nodes[0].styleNormal, ldLtr, measure, 180.0'f32, 36.0'f32)
  doAssert linkUrl == "https://shapeshifter.dev/docs"

  # Multi-line TextArea undo/redo + newline + BiDi RTL direction flip
  var evs: seq[UiEvent] = @[]
  var taState = UiInputState(focusedId: "notesArea")
  let (clipOps, _) = makeMockClipboard()
  processTextAreaInput(screen.nodes[1], taState, TextInputEvent(keyAction: kaEnter), clipOps, measure, evs)
  doAssert screen.nodes[1].text.endsWith("\n")
  processTextAreaInput(screen.nodes[1], taState, TextInputEvent(keyAction: kaUndo, ctrlDown: true), clipOps, measure, evs)
  doAssert not screen.nodes[1].text.endsWith("\n")
  processTextAreaInput(screen.nodes[1], taState, TextInputEvent(keyAction: kaRedo, ctrlDown: true), clipOps, measure, evs)
  doAssert screen.nodes[1].text.endsWith("\n")
  runPhase9Adr016Vectors(suite)
  echo "  phase9_typography_bidi_v2 passed"

proc findNode(screen: ScreenIR; id: string): InteractiveNode =
  for n in screen.nodes:
    if n.id == id: return n
  doAssert false, "missing node " & id

proc runFlexSolverV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_flex_solver_v2.json"))

  # 1. Flex row + grow + padding + gap
  var flexScreen = parseScreenIrJson(suite["flexRowGrowScreen"])
  resolveHybridLayout(flexScreen, 410.0'f32, 100.0'f32)
  let expFlex = suite["expectedFlexRow"]
  for id in ["a", "b", "c"]:
    let n = flexScreen.findNode(id)
    let e = expFlex[id]
    doAssert near(n.rect.x, jF(e["x"])), id & " x"
    doAssert near(n.rect.y, jF(e["y"])), id & " y"
    doAssert near(n.rect.w, jF(e["w"])), id & " w"
    doAssert near(n.rect.h, jF(e["h"])), id & " h"

  # 2. Wrapping chips + dynamic hide pushing sibling
  var wrapScreen = parseScreenIrJson(suite["wrapAccordionScreen"])
  resolveHybridLayout(wrapScreen, 400.0'f32, 300.0'f32)
  let expW3 = suite["expectedWrapWith3Chips"]
  doAssert near(wrapScreen.findNode("chipsBox").rect.h, jF(expW3["chipsHeight"])), "chips3 h"
  doAssert near(wrapScreen.findNode("chip3").rect.x, jF(expW3["chip3X"])), "chip3 x"
  doAssert near(wrapScreen.findNode("chip3").rect.y, jF(expW3["chip3Y"])), "chip3 y"
  doAssert near(wrapScreen.findNode("belowCard").rect.y, jF(expW3["belowCardY"])), "belowCard y3"

  for i in 0 ..< wrapScreen.nodes.len:
    if wrapScreen.nodes[i].id == "chip2":
      wrapScreen.nodes[i].visible = false
  resolveHybridLayout(wrapScreen, 400.0'f32, 300.0'f32)
  let expW2 = suite["expectedWrapCollapsed2Chips"]
  doAssert near(wrapScreen.findNode("chipsBox").rect.h, jF(expW2["chipsHeight"])), "chips2 h"
  doAssert near(wrapScreen.findNode("belowCard").rect.y, jF(expW2["belowCardY"])), "belowCard y2"

  # 3. CSS Grid + colSpan + @media max-width breakpoint collapse
  var gridScreen = parseScreenIrJson(suite["gridAndMediaScreen"])
  resolveHybridLayout(gridScreen, 900.0'f32, 600.0'f32)
  let expD = suite["expectedGridDesktop"]
  doAssert near(gridScreen.findNode("g0").rect.x, jF(expD["g0X"])), "gridD g0.x"
  doAssert near(gridScreen.findNode("g0").rect.w, jF(expD["g0W"])), "gridD g0.w"
  doAssert near(gridScreen.findNode("g1").rect.x, jF(expD["g1X"])), "gridD g1.x"
  doAssert near(gridScreen.findNode("g1").rect.w, jF(expD["g1W"])), "gridD g1.w"
  doAssert near(gridScreen.findNode("g2").rect.x, jF(expD["g2X"])), "gridD g2.x"
  doAssert near(gridScreen.findNode("g2").rect.y, jF(expD["g2Y"])), "gridD g2.y"

  resolveHybridLayout(gridScreen, 680.0'f32, 600.0'f32)
  let expM = suite["expectedGridMobile"]
  doAssert gridScreen.findNode("g1").visible == expM["g1Visible"].getBool(), "gridM g1.visible"
  doAssert near(gridScreen.findNode("g2").rect.x, jF(expM["g2X"])), "gridM g2.x"
  doAssert near(gridScreen.findNode("g2").rect.y, jF(expM["g2Y"])), "gridM g2.y"
  doAssert near(gridScreen.findNode("g2").rect.w, jF(expM["g2W"])), "gridM g2.w"

  # Restore back to desktop width verifies breakpoint reversal
  resolveHybridLayout(gridScreen, 900.0'f32, 600.0'f32)
  doAssert gridScreen.findNode("g1").visible == true
  doAssert near(gridScreen.findNode("g2").rect.y, jF(expD["g2Y"])), "gridD restore g2.y"
  echo "  flex_solver_v2 passed"

proc runA11yAndOsV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_a11y_and_os_v2.json"))
  var scr = parseScreenIrJson(suite["screen"])
  resolveHybridLayout(scr, 900.0'f32, 600.0'f32)
  var ov = initOverlays(scr)
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]

  for expId in suite["expectedFocusCycle"]:
    discard focusNextA11yNode(scr, inp, ov, false, evs)
    doAssert inp.focusedId == expId.getStr(), "focus cycle mismatch: " & inp.focusedId
  # Move once to filterInput
  discard focusNextA11yNode(scr, inp, ov, false, evs)
  let tree = buildA11yTree(scr, inp, ov)
  for k, v in suite["expectedRoles"]:
    var found = false
    for an in tree.nodes:
      if an.id == k:
        doAssert roleLabel(an.role) == v.getStr(), "role mismatch on " & k
        found = true
    doAssert found, "missing a11y node " & k
  doAssert describeFocusedA11y(tree) == suite["expectedFocusedDesc"].getStr()

  # Scrollbar thumb drag conformance check
  let sdc = suite["scrollbarDragCheck"]
  scr.nodes[3].list.itemCount = int32(sdc["itemCount"].getInt())
  inp = UiInputState(mouseX: 435.0'f32, mouseY: jF(sdc["dragStartY"]), hoveredId: "assetList",
                     mouseDown: true, mouseJustPressed: true)
  updateVirtualList(scr.nodes[3], inp, evs)
  doAssert scr.nodes[3].list.draggingScrollbar
  inp.mouseJustPressed = false; inp.mouseY = jF(sdc["dragEndY"])
  updateVirtualList(scr.nodes[3], inp, evs)
  doAssert scr.nodes[3].list.scrollY >= jF(sdc["minExpectedScrollY"])
  runA11yOsVectorExtensions(suite)
  echo "  a11y_and_os_v2 passed"
