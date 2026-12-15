## Tail overlay coverage for tests/test_retained_state.nim.

import std/[tables]
import contracts/[animation_types, events, geometry, i18n_types, nodes, widget_types]
import core/[a11y_tree, animator, frame_step, interaction, overlay]
import widgets/widgets
import ./mocks/mock_backends
import ./widget_tester

proc testOverlayBlockingTooltipAndSelectKeys() =
  # 1. Dialog open -> click-through on background button blocked + focus trap includes checkbox
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  var bgClicks = 0
  var dlgW = dialog(id = "dlg", title = "Modal", open = true, child = column(id = "dlgCol", children = @[
    checkbox(id = "dlgChk", label = "Agree"),
    select(id = "dlgSel", options = @["Alpha", "Beta", "Gamma"], selectedIndex = 0'i32)
  ]))
  dlgW.fixedW = 200.0'f32
  dlgW.fixedH = 120.0'f32
  let root = stack(id = "root", children = @[
    button(id = "bgBtn", text = "Behind", fixedW = 90.0'f32, fixedH = 32.0'f32,
           onPress = proc () {.closure.} = inc bgClicks),
    toolTip(id = "tip", text = "Hint",
      child = button(id = "tipBtn", text = "HoverMe", fixedW = 90.0'f32, fixedH = 32.0'f32)),
    Widget(id: "dlgPos", kind: wkPositioned, posL: 150.0'f32, posT: 100.0'f32,
           fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[dlgW])
  ])
  t.pumpWidget(root, meas)
  var scr = ScreenIR(nodes: t.nodes)
  var overlays = initOverlays(scr)
  var anim = initAnimator(scr, overlays.openIds)
  doAssert overlays.isOverlayOpen("dlg")
  doAssert not overlays.isOverlayOpen("tip:label"), "Tooltip must start closed"

  # Click background button while dialog is open -> blocked
  let bgIdx = t.findNode("bgBtn")
  let bgR = scr.nodes[bgIdx].rect
  var state = UiInputState(mouseX: bgR.x + 5.0'f32, mouseY: bgR.y + 5.0'f32,
                           mouseDown: true, mouseJustPressed: true)
  var evs: seq[UiEvent] = @[]
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.016'f32, meas, 300.0'f32, evs)
  state.mouseDown = false; state.mouseJustPressed = false; state.mouseJustReleased = true
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.016'f32, meas, 300.0'f32, evs)
  for ev in evs:
    doAssert not (ev.kind == evClick and ev.targetId == "bgBtn"), "Modal must block background click"
  doAssert not overlays.isOverlayOpen("dlg"), "Outside click dismisses dialog"

  # Focus trap includes checkbox & select: re-open dialog and Tab cycles dlgChk -> dlgSel -> dlgChk
  openOverlay(overlays, scr.nodes, "dlg", state, evs)
  doAssert state.focusedId == "dlgChk", "Expected focus trap on dlgChk, got " & state.focusedId
  evs.setLen(0); state.mouseJustReleased = false
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaTab), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert state.focusedId == "dlgSel", "Expected Tab in trap to reach dlgSel, got " & state.focusedId

  # Focus select -> Enter opens, Down moves to Beta, Enter closes
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaEnter), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  let selIdx = t.findNode("dlgSel")
  doAssert scr.nodes[selIdx].form.open
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaDown), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert scr.nodes[selIdx].form.selectedIndex == 1'i32
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state,
                                   TextInputEvent(keyAction: kaEnter), ClipboardOps(), 0.016'f32,
                                   meas, 300.0'f32, evs)
  doAssert not scr.nodes[selIdx].form.open
  doAssert scr.nodes[selIdx].text == "Beta"

  # Close dialog so tooltip trigger can be hovered
  closeOverlay(overlays, scr.nodes, "dlg", state, evs)
  let tipIdx = t.findNode("tipBtn")
  let tipR = scr.nodes[tipIdx].rect
  state.mouseX = tipR.x + 5.0'f32; state.mouseY = tipR.y + 5.0'f32
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.10'f32, meas, 300.0'f32, evs)
  doAssert not overlays.isOverlayOpen("tip:label"), "Tooltip must not open before 350ms"
  discard stepCoreFrameWithOverlays(scr, overlays, anim, state, TextInputEvent(),
                                   ClipboardOps(), 0.40'f32, meas, 300.0'f32, evs)
  doAssert overlays.isOverlayOpen("tip:label"), "Tooltip must open after >=350ms hover"

proc testNestedOverlayCascadeAndRangeA11y() =
  var scr = ScreenIR(nodes: @[
    InteractiveNode(id: "ovParent", kind: nkPanel, visible: true,
                    overlay: OverlaySpec(kind: okModal, closeOnEsc: true)),
    InteractiveNode(id: "ovChild", kind: nkPanel, parentId: "ovParent", visible: true,
                    overlay: OverlaySpec(kind: okPopover, closeOnEsc: true)),
    InteractiveNode(id: "rng", kind: nkSlider, visible: true, a11yRole: "slider",
                    form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32,
                                          sliderStep: 10.0'f32, sliderValue: 80.0'f32,
                                          isRange: true, rangeMin: 20.0'f32, rangeMax: 80.0'f32))
  ])
  var ov = initOverlays(scr)
  var inp = UiInputState(focusedId: "rng")
  var evs: seq[UiEvent] = @[]
  openOverlay(ov, scr.nodes, "ovParent", inp, evs)
  openOverlay(ov, scr.nodes, "ovChild", inp, evs)
  doAssert ov.isOverlayOpen("ovParent") and ov.isOverlayOpen("ovChild")
  closeOverlay(ov, scr.nodes, "ovParent", inp, evs)
  doAssert not ov.isOverlayOpen("ovParent") and not ov.isOverlayOpen("ovChild"),
    "Closing parent overlay must cascade-close nested child overlay"

  inp.focusedId = "rng"
  doAssert handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaRight), evs)
  doAssert abs(scr.nodes[2].form.rangeMax - 90.0'f32) < 0.01'f32
  doAssert abs(scr.nodes[2].form.rangeMin - 20.0'f32) < 0.01'f32

proc testOverlayDismissalAndRouteResult() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  proc buildOv(): Widget =
    column(id = "ovRetRoot", crossAlign = caaStart, children = @[
      dialog(id = "dlgR", title = "Title", open = true,
             child = text(id = "dlgRBody", text = "Body"))])
  reconcileAndLayout(buildOv(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert nodes[findNodeIndex(nodes, "dlgR")].overlayInitialOpen
  var scr = ScreenIR(refW1: 400.0'f32, refH1: 300.0'f32, nodes: nodes)
  var ov = initOverlays(scr)
  doAssert ov.isOverlayOpen("dlgR")
  ## Esc dismissal emits evOverlayClose; retained state closes and rebuild does
  ## not reopen the dismissed overlay even though the prop is still open=true.
  discard updateOverlaysAndInteraction(scr, ov, initAnimator(scr, ov.openIds), input,
                                       TextInputEvent(keyAction: kaEscape), 0.016'f32, evs)
  doAssert not ov.isOverlayOpen("dlgR")
  var sawClose = false
  for ev in evs:
    if ev.kind == evOverlayClose and ev.targetId == "dlgR": sawClose = true
  doAssert sawClose
  applyRetainedWidgetEvents(scr.nodes, retained, evs)
  doAssert not retained["dlgR"].overlayOpenR
  reconcileAndLayout(buildOv(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert not nodes[findNodeIndex(nodes, "dlgR")].overlayInitialOpen
  scr.nodes = nodes
  var ov2 = initOverlays(scr)
  doAssert not ov2.isOverlayOpen("dlgR")
  ## Programmatic open is mirrored back into retained ownership.
  var openEvs: seq[UiEvent] = @[]
  openOverlay(ov2, scr.nodes, "dlgR", input, openEvs)
  applyRetainedWidgetEvents(scr.nodes, retained, openEvs)
  doAssert retained["dlgR"].overlayOpenR
  ## popRoute retained overload sets routeResult; AnimatedSwitcher uses its
  ## own switcherChildId and never overwrites routeResult.
  retained["nav1"] = RetainedWidgetState(routeStack: initRouteStack("home"),
                                         seenInFrame: true)
  var stNav = retained["nav1"]
  pushRoute(stNav.routeStack, "detail")
  retained["nav1"] = stNav
  doAssert popRoute(retained, "nav1", "saved") == "detail"
  doAssert retained["nav1"].routeResult == "saved"
  doAssert routeTop(retained["nav1"].routeStack) == "home"
  proc swTree(cid: string): Widget =
    column(id = "swRootR", children = @[
      navigator(id = "nav1", initialRoute = "home",
                pages = @[text(id = "navHomeR", text = "H")]),
      animatedSwitcher(id = "swR", child = text(id = cid, text = "X"),
                       duration = 1.0'f32)])
  reconcileAndLayout(swTree("swA1"), 400.0'f32, 300.0'f32, retained, nodes, input,
                     evs, meas)
  doAssert retained["swR"].switcherChildId == "swA1"
  doAssert retained["swR"].routeResult == ""
  reconcileAndLayout(swTree("swB1"), 400.0'f32, 300.0'f32, retained, nodes, input,
                     evs, meas)
  doAssert retained["swR"].switcherChildId == "swB1"
  doAssert retained["swR"].routeResult == ""
  doAssert retained["nav1"].routeResult == "saved"


proc runRetainedStateTail*() =
  testOverlayBlockingTooltipAndSelectKeys()
  testNestedOverlayCascadeAndRangeA11y()
  testOverlayDismissalAndRouteResult()
