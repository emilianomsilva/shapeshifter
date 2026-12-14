## Generic per-frame core step sequence shared by demo apps and the WASM
## engine (auditor C10 dedupe): interaction -> text-mouse -> per-key
## focus-nav/form/text -> focused textarea -> virtual lists. App-specific
## event handling stays in src/app/. Deterministic: explicit dt, no clock.

import contracts/[events, i18n_types, nodes]
import ./[animator, interaction, multiline_text, overlay, text_input, virtual_list, widgets_forms, widgets_table]

proc stepTailNodes(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                   keys: openArray[TextInputEvent]; clipboard: ClipboardOps;
                   dt: float32; measure: TextMeasurer; maxWinH: float32;
                   events: var seq[UiEvent]; skipFirstNav: bool):
                   tuple[navHandled, formsChanged, viewportsChanged: bool] =
  for i in 0 .. nodes.high:
    if nodes[i].kind == nkTextInput:
      updateTextMouseSelection(nodes[i], state, nodes[i].styleNormal.padding.left, measure)
  let evCount = max(1, keys.len)
  for idx in 0 ..< evCount:
    let keyEv = if keys.len > 0: keys[idx] else: TextInputEvent()
    let navHandled =
      if idx == 0 and skipFirstNav: true
      else: stepFocusNavigation(nodes, state, keyEv, events)
    if navHandled:
      result.navHandled = true
    if updateFormWidgets(nodes, state, keyEv, events, maxWinH):
      result.formsChanged = true
    if not navHandled:
      processTextInput(nodes, state, keyEv, clipboard,
                       if idx == 0: dt else: 0.0'f32, events)
  for i in 0 .. nodes.high:
    if nodes[i].kind == nkTextArea and state.focusedId == nodes[i].id:
      for idx in 0 ..< evCount:
        let keyEv = if keys.len > 0: keys[idx] else: TextInputEvent()
        processTextAreaInput(nodes[i], state, keyEv, clipboard, measure, events)
    if nodes[i].kind == nkViewport:
      let ps = nodes[i].list.scrollY
      let pr = nodes[i].list.selectedIndex
      let ph = nodes[i].list.hoveredIndex
      let pb = nodes[i].list.scrollbarHovered
      updateVirtualListInContext(nodes, i, state, events, dt)
      if nodes[i].list.scrollY != ps or nodes[i].list.selectedIndex != pr or
         nodes[i].list.hoveredIndex != ph or nodes[i].list.scrollbarHovered != pb:
        result.viewportsChanged = true
    if nodes[i].kind == nkTable:
      let pr = nodes[i].tableState.selectedRow
      let ps = nodes[i].tableState.scrollY
      updateTable(nodes[i], state, events)
      if nodes[i].tableState.selectedRow != pr or nodes[i].tableState.scrollY != ps:
        result.viewportsChanged = true

proc stepCoreFrame*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                    keys: openArray[TextInputEvent]; clipboard: ClipboardOps;
                    dt: float32; measure: TextMeasurer; maxWinH: float32;
                    events: var seq[UiEvent]):
                    tuple[navHandled, formsChanged, viewportsChanged: bool] =
  ## Runs one frame of core input processing. `keys` may be empty (a single
  ## empty event synthesizes the caret-blink/forms tick, matching demo apps).
  ## `dt` applies to the first key event only; later events get dt=0.
  let popupHit = routeFormPopupPreHit(nodes, state, events, maxWinH)
  if not popupHit:
    updateInteraction(nodes, state, events)
  result = stepTailNodes(nodes, state, keys, clipboard, dt, measure, maxWinH, events, false)
  if popupHit:
    result.formsChanged = true

proc stepCoreFrame*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                    keyEv: TextInputEvent; clipboard: ClipboardOps;
                    dt: float32; measure: TextMeasurer; maxWinH: float32;
                    events: var seq[UiEvent]):
                    tuple[navHandled, formsChanged, viewportsChanged: bool] =
  ## Single-key convenience overload used by the desktop demo apps.
  stepCoreFrame(nodes, state, [keyEv], clipboard, dt, measure, maxWinH, events)

proc stepCoreFrameWithOverlays*(screen: var ScreenIR; overlays: var OverlayState;
                                animator: AnimatorState; state: var UiInputState;
                                keys: openArray[TextInputEvent]; clipboard: ClipboardOps;
                                dt: float32; measure: TextMeasurer; maxWinH: float32;
                                events: var seq[UiEvent]):
                                tuple[navHandled, formsChanged, viewportsChanged, consumedOverlay: bool] =
  ## Overlay-aware frame step for widget and hybrid apps: pre-hits open
  ## select popups, then routes through updateOverlaysAndInteraction (modal
  ## click-blocking, focus-trapping, Esc/outside-dismiss, hover tooltips).
  let firstKey = if keys.len > 0: keys[0] else: TextInputEvent()
  let popupHit = routeFormPopupPreHit(screen.nodes, state, events, maxWinH)
  var consumedKey = false
  var consumedClick = false
  if not popupHit:
    let ovRes = updateOverlaysAndInteraction(screen, overlays, animator, state, firstKey, dt, events)
    consumedKey = ovRes.consumedKey
    consumedClick = ovRes.consumedClick
  let tail = stepTailNodes(screen.nodes, state, keys, clipboard, dt, measure, maxWinH, events, consumedKey)
  result = (
    navHandled: tail.navHandled,
    formsChanged: tail.formsChanged or popupHit,
    viewportsChanged: tail.viewportsChanged,
    consumedOverlay: consumedKey or consumedClick
  )

proc stepCoreFrameWithOverlays*(screen: var ScreenIR; overlays: var OverlayState;
                                animator: AnimatorState; state: var UiInputState;
                                keyEv: TextInputEvent; clipboard: ClipboardOps;
                                dt: float32; measure: TextMeasurer; maxWinH: float32;
                                events: var seq[UiEvent]):
                                tuple[navHandled, formsChanged, viewportsChanged, consumedOverlay: bool] =
  stepCoreFrameWithOverlays(screen, overlays, animator, state, [keyEv], clipboard, dt, measure, maxWinH, events)
