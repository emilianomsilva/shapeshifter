## Generic per-frame core step sequence shared by demo apps and the WASM
## engine (auditor C10 dedupe): interaction -> text-mouse -> per-key
## focus-nav/form/text -> focused textarea -> virtual lists. App-specific
## event handling stays in src/app/. Deterministic: explicit dt, no clock.

import contracts/[events, i18n_types, nodes]
import ./[interaction, multiline_text, text_input, virtual_list, widgets_forms]

proc stepCoreFrame*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                    keys: openArray[TextInputEvent]; clipboard: ClipboardOps;
                    dt: float32; measure: TextMeasurer; maxWinH: float32;
                    events: var seq[UiEvent]):
                    tuple[navHandled, formsChanged, viewportsChanged: bool] =
  ## Runs one frame of core input processing. `keys` may be empty (a single
  ## empty event synthesizes the caret-blink/forms tick, matching demo apps).
  ## `dt` applies to the first key event only; later events get dt=0.
  updateInteraction(nodes, state, events)
  for i in 0 .. nodes.high:
    if nodes[i].kind == nkTextInput:
      updateTextMouseSelection(nodes[i], state, nodes[i].styleNormal.padding.left, measure)
  let evCount = max(1, keys.len)
  for idx in 0 ..< evCount:
    let keyEv = if keys.len > 0: keys[idx] else: TextInputEvent()
    let navHandled = stepFocusNavigation(nodes, state, keyEv, events)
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

proc stepCoreFrame*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                    keyEv: TextInputEvent; clipboard: ClipboardOps;
                    dt: float32; measure: TextMeasurer; maxWinH: float32;
                    events: var seq[UiEvent]):
                    tuple[navHandled, formsChanged, viewportsChanged: bool] =
  ## Single-key convenience overload used by the desktop demo apps.
  stepCoreFrame(nodes, state, [keyEv], clipboard, dt, measure, maxWinH, events)
