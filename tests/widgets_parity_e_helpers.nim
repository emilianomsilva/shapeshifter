## Shared helpers and tail coverage for tests/test_widgets_parity_e.nim.

import std/[math, tables]
import contracts/[animation_types, events, geometry, i18n_types, nodes, os_types, widget_types]
import core/[a11y_tree, animator, frame_step, interaction, overlay, widgets_forms]
import widgets/widgets
import ./mocks/mock_backends

proc recE*(root: Widget; retained: var RetainedStateStore;
          nodes: var seq[InteractiveNode]) =
  let meas = makeMockTextMeasurer()
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)

proc nodeE*(nodes: seq[InteractiveNode]; id: string): InteractiveNode =
  let idx = findNodeIndex(nodes, id)
  doAssert idx >= 0, "missing node " & id
  nodes[idx]

proc hasEvent*(events: seq[UiEvent]; kind: UiEventKind; targetId: string): bool =
  for ev in events:
    if ev.kind == kind and ev.targetId == targetId: return true

proc a11yById*(tree: A11yTree; id: string): A11yNode =
  for n in tree.nodes:
    if n.id == id: return n
  doAssert false, "missing a11y node " & id
  result = A11yNode()

proc testA11yRolesFocusAndFrameStep() =
  # All 14 explicit A11yRole labels parse; unknown values keep inferred fallback.
  let labels = [
    ("window", arWindow), ("group", arGroup), ("button", arButton),
    ("textbox", arTextBox), ("list", arList), ("listitem", arListItem),
    ("dialog", arDialog), ("link", arLink), ("heading", arHeading),
    ("slider", arSlider), ("switch", arSwitch), ("progressbar", arProgress),
    ("tab", arTab), ("image", arImage)]
  for (label, role) in labels:
    let n = InteractiveNode(id: "r", kind: nkPanel, a11yRole: label)
    doAssert inferA11yRole(n) == role, "role " & label
  doAssert inferA11yRole(InteractiveNode(id: "r", kind: nkButton, a11yRole: "bogus")) ==
    arButton
  # wkImage resolves arImage (explicit a11yRole="image" now parseable).
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recE(imageWidget(id = "img1", imgId = "hero", semanticLabel = "Foto ação"), retained, nodes)
  var imgNodes = nodes
  for i in 0 .. imgNodes.high:
    imgNodes[i].parentId = ""; imgNodes[i].parentClipId = ""
  var imgScr = ScreenIR(screenId: "imgA11y", refW1: 400.0'f32, refH1: 300.0'f32,
                        nodes: imgNodes)
  let imgTree = buildA11yTree(imgScr, UiInputState(), initOverlays(imgScr))
  doAssert a11yById(imgTree, "img1").role == arImage
  # tabBar buttons emit explicit role=tab.
  var retainedTab = initRetainedStore()
  var tabNodes: seq[InteractiveNode] = @[]
  recE(tabBar(id = "tabsA", labels = @["A", "B"]), retainedTab, tabNodes)
  doAssert nodeE(tabNodes, "tabsA:tab:0").a11yRole == "tab"
  doAssert nodeE(tabNodes, "tabsA:tab:1").a11yRole == "tab"
  for i in 0 .. tabNodes.high:
    tabNodes[i].parentId = ""; tabNodes[i].parentClipId = ""
  var tabScr = ScreenIR(screenId: "tabA11y", refW1: 400.0'f32, refH1: 300.0'f32,
                        nodes: tabNodes)
  let tabTree = buildA11yTree(tabScr, UiInputState(), initOverlays(tabScr))
  doAssert a11yById(tabTree, "tabsA:tab:0").role == arTab
  # expanded flag: only open overlays are expanded; plain panels are false.
  var expScr = ScreenIR(screenId: "exp", refW1: 400.0'f32, refH1: 300.0'f32, nodes: @[
    InteractiveNode(id: "plain", kind: nkPanel, visible: true, baseVisible: true,
                    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 50.0'f32, h: 20.0'f32)),
    InteractiveNode(id: "pop", kind: nkPanel, visible: true, baseVisible: true,
                    overlay: OverlaySpec(kind: okPopover, trapFocus: false),
                    overlayInitialOpen: true,
                    rect: Rect(x: 60.0'f32, y: 0.0'f32, w: 50.0'f32, h: 20.0'f32))])
  let expTree = buildA11yTree(expScr, UiInputState(), initOverlays(expScr))
  doAssert not a11yById(expTree, "plain").expanded
  doAssert a11yById(expTree, "pop").expanded
  # Focus scopes propagate groups to descendants and create retained entries;
  # skipFocus opts out of traversal; Tab stays inside the focused group.
  var skipBtn = button(id = "skip1", text = "Skip")
  skipBtn.skipFocus = true
  let scopeTree = column(id = "fgRoot", children = @[
    focusScope(id = "g1", child = column(id = "g1Col", children = @[
      button(id = "a1", text = "A1"), button(id = "a2", text = "A2")])),
    focusScope(id = "g2", child = button(id = "b1", text = "B1")),
    skipBtn,
    button(id = "free1", text = "Free")])
  var fgRetained = initRetainedStore()
  var fgNodes: seq[InteractiveNode] = @[]
  recE(scopeTree, fgRetained, fgNodes)
  doAssert "g1" in fgRetained and fgRetained["g1"].focusGroupR == "g1"
  doAssert nodeE(fgNodes, "a1").focusGroup == "g1"
  doAssert nodeE(fgNodes, "a2").focusGroup == "g1"
  doAssert nodeE(fgNodes, "b1").focusGroup == "g2"
  doAssert nodeE(fgNodes, "skip1").skipFocus
  var fgScr = ScreenIR(screenId: "fg", refW1: 400.0'f32, refH1: 300.0'f32, nodes: fgNodes)
  var fgOv = initOverlays(fgScr)
  var fgSt = UiInputState(focusedId: "a1")
  var fgEvs: seq[UiEvent] = @[]
  doAssert focusNextA11yNode(fgScr, fgSt, fgOv, false, fgEvs) == "a2"
  doAssert focusNextA11yNode(fgScr, fgSt, fgOv, false, fgEvs) == "a1"
  var navNodes = fgNodes
  var navSt = UiInputState(focusedId: "a1")
  var navEvs: seq[UiEvent] = @[]
  doAssert stepFocusNavigation(navNodes, navSt, TextInputEvent(keyAction: kaTab), navEvs)
  doAssert navSt.focusedId == "a2"
  doAssert stepFocusNavigation(navNodes, navSt, TextInputEvent(keyAction: kaTab), navEvs)
  doAssert navSt.focusedId == "a1"
  var freeScr = ScreenIR(screenId: "free", refW1: 400.0'f32, refH1: 300.0'f32, nodes: @[
    InteractiveNode(id: "skipN", kind: nkButton, visible: true, skipFocus: true),
    InteractiveNode(id: "freeN", kind: nkButton, visible: true)])
  var freeSt = UiInputState()
  var freeEvs: seq[UiEvent] = @[]
  doAssert focusNextA11yNode(freeScr, freeSt, initOverlays(freeScr), false, freeEvs) ==
    "freeN"
  # Frame step wires a11y traversal/activation: slider Right adjusts once,
  # range low thumb follows rangeLowActive, switch Enter toggles once.
  var frameScr = ScreenIR(screenId: "frame", refW1: 400.0'f32, refH1: 300.0'f32,
    nodes: @[
      InteractiveNode(id: "sld", kind: nkSlider, visible: true, baseVisible: true,
        rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 28.0'f32),
        form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32,
                              sliderValue: 25.0'f32, selectedIndex: -1'i32)),
      InteractiveNode(id: "sw", kind: nkSwitch, visible: true, baseVisible: true,
        rect: Rect(x: 0.0'f32, y: 40.0'f32, w: 100.0'f32, h: 28.0'f32),
        form: FormControlSpec(checked: false, selectedIndex: -1'i32)),
      InteractiveNode(id: "rng", kind: nkSlider, visible: true, baseVisible: true,
        rect: Rect(x: 0.0'f32, y: 80.0'f32, w: 200.0'f32, h: 28.0'f32),
        form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32,
          sliderStep: 10.0'f32, sliderValue: 80.0'f32, rangeMin: 20.0'f32,
          rangeMax: 80.0'f32, isRange: true, selectedIndex: -1'i32))])
  var frameOv = initOverlays(frameScr)
  var frameAnim = initAnimator(frameScr, frameOv.openIds)
  var frameSt = UiInputState(focusedId: "sld")
  var frameEvs: seq[UiEvent] = @[]
  discard stepCoreFrameWithOverlays(frameScr, frameOv, frameAnim, frameSt,
    TextInputEvent(keyAction: kaRight), ClipboardOps(), 0.016'f32,
    makeMockTextMeasurer(), 300.0'f32, frameEvs)
  doAssert abs(frameScr.nodes[0].form.sliderValue - 30.0'f32) < 0.01'f32
  var sliderChanges = 0
  for ev in frameEvs:
    if ev.kind == evChange and ev.targetId == "sld": inc sliderChanges
  doAssert sliderChanges == 1
  frameScr.nodes[2].rangeLowActive = true
  frameSt.focusedId = "rng"
  frameEvs.setLen(0)
  discard stepCoreFrameWithOverlays(frameScr, frameOv, frameAnim, frameSt,
    TextInputEvent(keyAction: kaRight), ClipboardOps(), 0.016'f32,
    makeMockTextMeasurer(), 300.0'f32, frameEvs)
  doAssert abs(frameScr.nodes[2].form.rangeMin - 30.0'f32) < 0.01'f32
  doAssert abs(frameScr.nodes[2].form.rangeMax - 80.0'f32) < 0.01'f32
  frameSt.focusedId = "sw"
  frameEvs.setLen(0)
  discard stepCoreFrameWithOverlays(frameScr, frameOv, frameAnim, frameSt,
    TextInputEvent(keyAction: kaEnter), ClipboardOps(), 0.016'f32,
    makeMockTextMeasurer(), 300.0'f32, frameEvs)
  doAssert frameScr.nodes[1].form.checked
  var switchClicks = 0
  for ev in frameEvs:
    if ev.kind == evClick and ev.targetId == "sw": inc switchClicks
  doAssert switchClicks == 1

proc runWidgetsParityETail*() =
  testA11yRolesFocusAndFrameStep()
