## Conformance vector extensions for STEP-14 accessibility and ADR-017
## OS appearance / native popup / extended input contracts (pure deterministic).

import std/json
import contracts/[events, nodes, os_types, style, typography_types]
import core/[a11y_tree, animator, interaction, overlay, virtual_list, widgets_forms]
import backends/popup_math
import ./conformance_vectors_common
import ./conformance_vectors_events

proc parseAnchorEdge(s: string): PopupAnchorEdge =
  case s
  of "paTopLeft": paTopLeft
  of "paBottomLeft": paBottomLeft
  of "paTopRight": paTopRight
  of "paBottomRight": paBottomRight
  else: raise newException(ValueError, "Unknown popup anchor: " & s)

proc runA11yOsVectorExtensions*(suite: JsonNode) =
  let ext = suite["extensions"]

  for c in ext["roleCases"]:
    var n = InteractiveNode(id: "r", kind: parseNodeKind(c["kind"].getStr("panel")),
                            visible: true)
    if c.hasKey("label"): n.a11yRole = c["label"].getStr()
    if c.hasKey("overlay"): n.overlay = jOverlaySpec(c["overlay"])
    if c.hasKey("href") and c["href"].getBool():
      n.spans = @[RichSpan(text: "docs", href: "https://shapeshifter.dev/docs")]
    doAssert roleLabel(inferA11yRole(n)) == c["expected"].getStr(),
      "role mismatch for " & c["kind"].getStr()

  let sem = ext["semanticsCase"]
  var semNodes: seq[InteractiveNode] = @[]
  for jn in sem["nodes"]: semNodes.add(jNode(jn))
  let semScr = buildScreen(semNodes)
  let df = sem["describeFocused"]
  let semInp = UiInputState(focusedId: df["focusedId"].getStr())
  let tree = buildA11yTree(semScr, semInp, initOverlays(semScr))
  for k, v in sem["expectedRoles"].pairs:
    var found = false
    for an in tree.nodes:
      if an.id == k:
        doAssert roleLabel(an.role) == v.getStr(), "a11y role " & k
        found = true
    doAssert found, "missing a11y node " & k
  for k, v in sem["expectedNames"].pairs:
    var found = false
    for an in tree.nodes:
      if an.id == k:
        doAssert an.name == v.getStr(), "a11y name " & k & ": " & an.name
        found = true
    doAssert found
  for k, v in sem["expectedHints"].pairs:
    for an in tree.nodes:
      if an.id == k:
        doAssert an.hint == v.getStr(), "a11y hint " & k
  for k, v in sem["expectedValues"].pairs:
    for an in tree.nodes:
      if an.id == k:
        doAssert an.value == v.getStr(), "a11y value " & k
  for exId in sem["excludedIds"]:
    for an in tree.nodes:
      doAssert an.id != exId.getStr(), "excluded semantics leaked: " & exId.getStr()
  doAssert describeFocusedA11y(tree) == df["expected"].getStr()

  let act = ext["activationCase"]
  for step in act["steps"]:
    let nm = step["name"].getStr()
    var nodes: seq[InteractiveNode] = @[]
    for jn in act["nodes"]: nodes.add(jNode(jn))
    if step.hasKey("initialSelectedIndex"):
      let idx = findNodeIndex(nodes, step["focusedId"].getStr())
      if idx >= 0:
        nodes[idx].list.selectedIndex = int32(step["initialSelectedIndex"].getInt())
    var scr = buildScreen(nodes)
    var ov = initOverlays(scr)
    var inp = UiInputState(focusedId: step["focusedId"].getStr())
    let keyEv = TextInputEvent(textInput: step["textInput"].getStr(),
      keyAction: parseKeyAction(step["keyAction"].getStr()))
    var evs: seq[UiEvent] = @[]
    let handled = handleA11yKeyActivation(scr, ov, inp, keyEv, evs)
    if step.hasKey("applyForms") and step["applyForms"].getBool():
      discard updateFormWidgets(scr.nodes, inp, TextInputEvent(), evs)
    doAssert handled == step["expectedHandled"].getBool(), nm & " handled"
    assertUiEvents(evs, step["expectedEvents"], nm)
    if step.hasKey("expectedSliderValue"):
      let idx = findNodeIndex(scr.nodes, step["focusedId"].getStr())
      doAssert idx >= 0 and near(scr.nodes[idx].form.sliderValue,
                                 jF(step["expectedSliderValue"])), nm & " slider"
    if step.hasKey("expectedSelectedIndex"):
      let idx = findNodeIndex(scr.nodes, step["focusedId"].getStr())
      doAssert idx >= 0 and scr.nodes[idx].list.selectedIndex ==
        int32(step["expectedSelectedIndex"].getInt()), nm & " selected"
    if step.hasKey("expectedScrollY"):
      let idx = findNodeIndex(scr.nodes, step["focusedId"].getStr())
      doAssert idx >= 0 and near(scr.nodes[idx].list.scrollY,
                                 jF(step["expectedScrollY"])), nm & " scrollY"
    if step.hasKey("expectedChecked"):
      for k, v in step["expectedChecked"].pairs:
        let idx = findNodeIndex(scr.nodes, k)
        doAssert idx >= 0 and scr.nodes[idx].form.checked == v.getBool(), nm & " checked"

  let fg = ext["focusGroupCase"]
  var fgNodes: seq[InteractiveNode] = @[]
  for jn in fg["nodes"]: fgNodes.add(jNode(jn))
  let fgScr = buildScreen(fgNodes)
  var fgOv = initOverlays(fgScr)
  var fgSt = UiInputState(focusedId: fg["startFocus"].getStr())
  var fgEvs: seq[UiEvent] = @[]
  for i in 0 ..< fg["steps"].len:
    let step = fg["steps"][i]
    let got = focusNextA11yNode(fgScr, fgSt, fgOv, step["backwards"].getBool(), fgEvs)
    doAssert got == step["expectedId"].getStr(),
      "focus group step " & $i & ": got " & got

  let oc = ext["osAppearanceCase"]
  let osNode = jNode(oc["node"])
  var osScr = buildScreen(@[osNode])
  let osInp = UiInputState(hoveredId: "osBtn")
  var anim = initAnimator(osScr)
  stepAnimations(anim, osScr, osInp, @[], jF(oc["dt"]))
  let mid = resolveNodeMotion(anim, osScr, 0, osInp)
  doAssert abs(int(mid.style.bgColor.r) - oc["expectedMidR"].getInt()) <= 2,
    "mid transition r=" & $int(mid.style.bgColor.r)
  doAssert near(mid.effOpacity, jF(oc["expectedMidOpacity"]), 0.02'f32)
  var animRed = initAnimator(osScr)
  animRed.reducedMotion = true
  stepAnimations(animRed, osScr, osInp, @[], jF(oc["dt"]))
  let snap = resolveNodeMotion(animRed, osScr, 0, osInp)
  doAssert abs(int(snap.style.bgColor.r) - oc["expectedReducedSnapR"].getInt()) <= 2,
    "reduced-motion snap r=" & $int(snap.style.bgColor.r)
  doAssert near(snap.effOpacity, jF(oc["expectedReducedSnapOpacity"]), 0.02'f32)
  doAssert not animRed.tracks[0].bg.active and not animRed.tracks[0].opacity.active

  for c in ext["nativePopupCases"]:
    let spec = NativePopupSpec(
      anchorRect: jRect(c["anchorRect"]),
      width: int32(c["width"].getInt()), height: int32(c["height"].getInt()),
      anchor: parseAnchorEdge(c["anchor"].getStr()),
      offsetX: int32(c["offsetX"].getInt()), offsetY: int32(c["offsetY"].getInt()),
      grab: false)
    let got = computePopupOrigin(spec)
    doAssert got.x == int32(c["expectedX"].getInt()) and
      got.y == int32(c["expectedY"].getInt()), c["name"].getStr()

  let ic = ext["inputContract"]
  let cursorPairs: seq[tuple[name: string, kind: CursorKind]] = @[
    ("ckDefault", ckDefault), ("ckPointer", ckPointer), ("ckText", ckText),
    ("ckResizeEW", ckResizeEW), ("ckResizeNS", ckResizeNS),
    ("ckResizeNWSE", ckResizeNWSE), ("ckResizeNESW", ckResizeNESW),
    ("ckGrab", ckGrab), ("ckGrabbing", ckGrabbing), ("ckNotAllowed", ckNotAllowed),
    ("ckWait", ckWait), ("ckCrosshair", ckCrosshair), ("ckMove", ckMove)]
  doAssert cursorPairs.len == ic["cursorOrdinals"].len
  for pair in cursorPairs:
    doAssert ord(pair.kind) == ic["cursorOrdinals"][pair.name].getInt(),
      "cursor ordinal " & pair.name
  let inputContract = UiInputState(
    rightMouseDown: ic["rightMouseDown"].getBool(),
    middleMouseDown: ic["middleMouseDown"].getBool(),
    wheelDeltaX: jF(ic["wheelDeltaX"]))
  doAssert inputContract.rightMouseDown == ic["rightMouseDown"].getBool() and
    inputContract.middleMouseDown == ic["middleMouseDown"].getBool() and
    near(inputContract.wheelDeltaX, jF(ic["wheelDeltaX"]))
  for c in ic["horizontalWheelCases"]:
    let nm = c["name"].getStr()
    var node = jNode(c["node"])
    var evs: seq[UiEvent] = @[]
    let st = UiInputState(hoveredId: c["hoveredId"].getStr(),
                          wheelDeltaX: jF(c["wheelDeltaX"]))
    updateVirtualList(node, st, evs, jF(c["dt"]))
    doAssert near(node.list.scrollX, jF(c["expectedScrollX"])), nm & " scrollX=" & $node.list.scrollX
    doAssert near(node.list.scrollY, jF(c, "expectedScrollY", 0.0'f32)), nm & " scrollY"
    if c.hasKey("expectedPageIndex"):
      doAssert node.list.pageIndex == int32(c["expectedPageIndex"].getInt()), nm & " pageIndex"
  echo "  a11y_and_os_v2 extension vectors passed"
