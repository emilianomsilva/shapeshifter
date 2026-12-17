## Pure HTML Form Controls Engine (nkCheckbox, nkRadio, nkSelect, nkSlider).
## Layer 2 (core): imports contracts/*, interaction, i18n, and std/math ONLY.

import std/math
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import ./[draw_primitives, interaction]
export interaction

const
  OptionRowHeight* = 32.0'f32

proc selectPopupRect*(node: InteractiveNode; maxWinH = 900.0'f32): Rect =
  let rawH = float32(max(1, node.form.options.len)) * OptionRowHeight
  let h = min(rawH, max(OptionRowHeight, maxWinH - 8.0'f32))
  let downY = node.rect.y + node.rect.h + 4.0'f32
  var y = if downY + h <= maxWinH or node.rect.y - h - 4.0'f32 < 0.0'f32: downY
          else: node.rect.y - h - 4.0'f32
  y = clamp(y, 4.0'f32, max(4.0'f32, maxWinH - h - 4.0'f32))
  result = Rect(x: node.rect.x, y: y, w: max(120.0'f32, node.rect.w), h: h)

proc commitSelectPopupClick(nodes: var openArray[InteractiveNode]; idx: int;
                            mouseX, mouseY, maxWinH: float32;
                            events: var seq[UiEvent]): bool =
  ## Closes open select popup `idx`; when the press lands on a row, commits it
  ## (text/displayText/selectedIndex + evChange). Returns true iff a row was chosen.
  let popR = selectPopupRect(nodes[idx], maxWinH)
  if rectContains(popR, mouseX, mouseY) and nodes[idx].form.options.len > 0:
    let row = clamp(int32(floor((mouseY - popR.y) / OptionRowHeight)),
                    0'i32, int32(nodes[idx].form.options.len - 1))
    nodes[idx].form.selectedIndex = row
    nodes[idx].text = nodes[idx].form.options[int(row)]
    nodes[idx].displayText = nodes[idx].text
    nodes[idx].form.open = false
    events.add(UiEvent(kind: evChange, targetId: nodes[idx].id, rowIndex: row))
    return true
  nodes[idx].form.open = false
  result = false

proc routeFormPopupPreHit*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                           events: var seq[UiEvent]; maxWinH = 900.0'f32): bool =
  ## Intercepts pointer events when a <select> dropdown popup is open to stop click-through and re-open.
  for i in countdown(nodes.high, 0):
    if nodes[i].kind == nkSelect and nodes[i].form.open and
       not nodes[i].disabled and nodes[i].visible:
      if state.mouseJustPressed:
        discard commitSelectPopupClick(nodes, i, state.mouseX, state.mouseY, maxWinH, events)
        state.activeId = ""
        state.hoveredId = ""
        return true
      if rectContains(selectPopupRect(nodes[i], maxWinH), state.mouseX, state.mouseY):
        state.hoveredId = ""
        return true
      return false
  result = false

proc updateFormWidgets*(nodes: var openArray[InteractiveNode]; state: UiInputState;
                        keyEv: TextInputEvent; events: var seq[UiEvent];
                        maxWinH = 900.0'f32; clickStart = 0): bool =
  ## Handles Checkbox, Radio group exclusivity, Slider dragging/keys, and Select dropdown popups.
  if state.mouseJustPressed:
    for i in countdown(nodes.high, 0):
      if nodes[i].kind == nkSelect and nodes[i].form.open and
         not nodes[i].disabled and nodes[i].visible:
        if commitSelectPopupClick(nodes, i, state.mouseX, state.mouseY, maxWinH, events):
          return true
        result = true

  for i in 0 .. nodes.high:
    if nodes[i].disabled or not nodes[i].visible:
      nodes[i].form.draggingSlider = false
      continue
    if nodes[i].kind == nkSlider:
      let padX = 10.0'f32
      let trackW = max(16.0'f32, nodes[i].rect.w - padX * 2.0'f32)
      if state.mouseJustPressed and rectContains(nodes[i].rect, state.mouseX, state.mouseY):
        nodes[i].form.draggingSlider = true
        let ratio = (state.mouseX - (nodes[i].rect.x + padX)) / trackW
        if nodes[i].form.isRange:
          let upd = updateRangeThumb(nodes[i], ratio)
          if upd.changed:
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(upd.value * 1000.0'f32))))
        elif quantizeSliderValue(nodes[i], ratio):
          events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(sliderRatio(nodes[i]) * 1000.0'f32))))
        result = true
      elif nodes[i].form.draggingSlider:
        if state.mouseDown:
          let ratio = (state.mouseX - (nodes[i].rect.x + padX)) / trackW
          if nodes[i].form.isRange:
            let upd = updateRangeThumb(nodes[i], ratio)
            if upd.changed:
              events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(upd.value * 1000.0'f32))))
              result = true
          elif quantizeSliderValue(nodes[i], ratio):
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(sliderRatio(nodes[i]) * 1000.0'f32))))
            result = true
        else:
          nodes[i].form.draggingSlider = false
      elif state.focusedId == nodes[i].id and keyEv.keyAction in {kaLeft, kaRight}:
        if stepSliderKeyboard(nodes[i], keyEv, events):
          result = true
    elif nodes[i].kind == nkSelect and state.focusedId == nodes[i].id:
      if keyEv.keyAction == kaEnter or keyEv.textInput == " ":
        let nextOpen = not nodes[i].form.open
        for j in 0 .. nodes.high:
          if nodes[j].kind == nkSelect: nodes[j].form.open = false
        nodes[i].form.open = nextOpen
        result = true
      elif keyEv.keyAction == kaEscape and nodes[i].form.open:
        nodes[i].form.open = false
        result = true
      elif keyEv.keyAction in {kaUp, kaDown, kaPageUp, kaPageDown} and nodes[i].form.options.len > 0:
        if not nodes[i].form.open:
          for j in 0 .. nodes.high:
            if nodes[j].kind == nkSelect: nodes[j].form.open = false
          nodes[i].form.open = true
          result = true
        else:
          let step = if keyEv.keyAction in {kaPageUp, kaPageDown}: 5'i32 else: 1'i32
          let delta = if keyEv.keyAction in {kaDown, kaPageDown}: step else: -step
          let cur = if nodes[i].form.selectedIndex < 0'i32: 0'i32 else: nodes[i].form.selectedIndex
          let nextIdx = clamp(cur + delta, 0'i32, int32(nodes[i].form.options.len - 1))
          if nextIdx != nodes[i].form.selectedIndex:
            nodes[i].form.selectedIndex = nextIdx
            nodes[i].text = nodes[i].form.options[int(nextIdx)]
            nodes[i].displayText = nodes[i].text
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: nextIdx))
          result = true

  let clickEnd = events.len
  for eIdx in max(0, clickStart) ..< clickEnd:
    if events[eIdx].kind != evClick: continue
    let cid = events[eIdx].targetId
    let nIdx = findNodeIndex(nodes, cid)
    if nIdx < 0: continue
    case nodes[nIdx].kind
    of nkSwitch:
      nodes[nIdx].form.checked = not nodes[nIdx].form.checked
      events.add(UiEvent(kind: evChange, targetId: nodes[nIdx].id, rowIndex: if nodes[nIdx].form.checked: 1'i32 else: 0'i32))
      result = true
    of nkCheckbox:
      nodes[nIdx].form.checked = not nodes[nIdx].form.checked
      events.add(UiEvent(kind: evChange, targetId: nodes[nIdx].id, rowIndex: if nodes[nIdx].form.checked: 1'i32 else: 0'i32))
      result = true
    of nkRadio:
      let grp = nodes[nIdx].form.radioGroup
      if grp.len > 0:
        for j in 0 .. nodes.high:
          if j != nIdx and nodes[j].kind == nkRadio and nodes[j].form.radioGroup == grp:
            nodes[j].form.checked = false
      nodes[nIdx].form.checked = true
      events.add(UiEvent(kind: evChange, targetId: nodes[nIdx].id, rowIndex: 1'i32))
      result = true
    of nkSelect:
      let nextOpen = not nodes[nIdx].form.open
      for j in 0 .. nodes.high:
        if nodes[j].kind == nkSelect: nodes[j].form.open = false
      nodes[nIdx].form.open = nextOpen
      result = true
    of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText, nkTable, nkSlider, nkProgress, nkDocument, nkIcon, nkTerminal:
      discard


include ./widgets_forms_draw_inc
