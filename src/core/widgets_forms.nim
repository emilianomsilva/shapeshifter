## Pure HTML Form Controls Engine (nkCheckbox, nkRadio, nkSelect, nkSlider).
## Layer 2 (core): imports contracts/*, interaction, i18n, and std/math ONLY.

import std/math
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import ./[draw_primitives, i18n, interaction]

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

proc sliderRatio*(node: InteractiveNode): float32 {.inline.} =
  let span = max(0.0001'f32, node.form.sliderMax - node.form.sliderMin)
  clamp((node.form.sliderValue - node.form.sliderMin) / span, 0.0'f32, 1.0'f32)

proc quantizeSliderValue*(node: var InteractiveNode; rawRatio: float32): bool =
  let r = clamp(rawRatio, 0.0'f32, 1.0'f32)
  let sMin = node.form.sliderMin
  let sMax = max(sMin + 0.0001'f32, node.form.sliderMax)
  var v = sMin + r * (sMax - sMin)
  if node.form.sliderStep > 0.0001'f32:
    v = sMin + round((v - sMin) / node.form.sliderStep) * node.form.sliderStep
  v = clamp(v, sMin, sMax)
  if abs(v - node.form.sliderValue) > 0.0001'f32:
    node.form.sliderValue = v
    return true
  result = false

proc rangeRatioOf(node: InteractiveNode; v: float32): float32 {.inline.} =
  let span = max(0.0001'f32, node.form.sliderMax - node.form.sliderMin)
  clamp((v - node.form.sliderMin) / span, 0.0'f32, 1.0'f32)

proc updateRangeThumb(node: var InteractiveNode; rawRatio: float32): tuple[changed: bool, value: float32] =
  ## Moves the thumb closer to `rawRatio` (ties go to the high thumb), keeping
  ## rangeMin <= rangeMax; `value` is the assigned thumb value (post-clamp).
  let r = clamp(rawRatio, 0.0'f32, 1.0'f32)
  let sMin = node.form.sliderMin
  let sMax = max(sMin + 0.0001'f32, node.form.sliderMax)
  var v = clamp(sMin + r * (sMax - sMin), sMin, sMax)
  if node.form.sliderStep > 0.0001'f32:
    v = sMin + round((v - sMin) / node.form.sliderStep) * node.form.sliderStep
  v = clamp(v, sMin, sMax)
  result.value = v
  if abs(r - rangeRatioOf(node, node.form.rangeMax)) <= abs(r - rangeRatioOf(node, node.form.rangeMin)):
    result.value = max(v, node.form.rangeMin)
    if abs(result.value - node.form.rangeMax) > 0.0001'f32:
      node.form.rangeMax = result.value
      node.form.sliderValue = result.value
      result.changed = true
  else:
    result.value = min(v, node.form.rangeMax)
    if abs(result.value - node.form.rangeMin) > 0.0001'f32:
      node.form.rangeMin = result.value
      result.changed = true

proc updateFormWidgets*(nodes: var openArray[InteractiveNode]; state: UiInputState;
                        keyEv: TextInputEvent; events: var seq[UiEvent]; maxWinH = 900.0'f32): bool =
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
        let span = max(0.0001'f32, nodes[i].form.sliderMax - nodes[i].form.sliderMin)
        let stepRatio = if nodes[i].form.sliderStep > 0.0001'f32: max(0.05'f32, nodes[i].form.sliderStep / span) else: 0.05'f32
        let stepDelta = if keyEv.keyAction == kaRight: stepRatio else: -stepRatio
        if nodes[i].form.isRange:
          # Keyboard on a range slider adjusts the high thumb (ratio starts at rangeMax).
          let upd = updateRangeThumb(nodes[i], rangeRatioOf(nodes[i], nodes[i].form.rangeMax) + stepDelta)
          if upd.changed:
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(upd.value * 1000.0'f32))))
            result = true
        elif quantizeSliderValue(nodes[i], sliderRatio(nodes[i]) + stepDelta):
          events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: int32(round(sliderRatio(nodes[i]) * 1000.0'f32))))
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
      elif keyEv.keyAction in {kaUp, kaDown} and nodes[i].form.options.len > 0:
        if not nodes[i].form.open:
          for j in 0 .. nodes.high:
            if nodes[j].kind == nkSelect: nodes[j].form.open = false
          nodes[i].form.open = true
          result = true
        else:
          let delta = if keyEv.keyAction == kaDown: 1'i32 else: -1'i32
          let cur = if nodes[i].form.selectedIndex < 0'i32: 0'i32 else: nodes[i].form.selectedIndex
          let nextIdx = clamp(cur + delta, 0'i32, int32(nodes[i].form.options.len - 1))
          if nextIdx != nodes[i].form.selectedIndex:
            nodes[i].form.selectedIndex = nextIdx
            nodes[i].text = nodes[i].form.options[int(nextIdx)]
            nodes[i].displayText = nodes[i].text
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id, rowIndex: nextIdx))
          result = true

  var clickIds: seq[string] = @[]
  for ev in events:
    if ev.kind == evClick: clickIds.add(ev.targetId)
  for cid in clickIds:
    let idx = findNodeIndex(nodes, cid)
    if idx < 0: continue
    case nodes[idx].kind
    of nkSwitch:
      nodes[idx].form.checked = not nodes[idx].form.checked
      events.add(UiEvent(kind: evChange, targetId: nodes[idx].id, rowIndex: if nodes[idx].form.checked: 1'i32 else: 0'i32))
      result = true
    of nkCheckbox:
      nodes[idx].form.checked = not nodes[idx].form.checked
      events.add(UiEvent(kind: evChange, targetId: nodes[idx].id, rowIndex: if nodes[idx].form.checked: 1'i32 else: 0'i32))
      result = true
    of nkRadio:
      let grp = nodes[idx].form.radioGroup
      if grp.len > 0:
        for j in 0 .. nodes.high:
          if j != idx and nodes[j].kind == nkRadio and nodes[j].form.radioGroup == grp:
            nodes[j].form.checked = false
      nodes[idx].form.checked = true
      events.add(UiEvent(kind: evChange, targetId: nodes[idx].id, rowIndex: 1'i32))
      result = true
    of nkSelect:
      let nextOpen = not nodes[idx].form.open
      for j in 0 .. nodes.high:
        if nodes[j].kind == nkSelect: nodes[j].form.open = false
      nodes[idx].form.open = nextOpen
      result = true
    of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText, nkTable, nkSlider, nkProgress, nkDocument, nkIcon:
      discard

proc emitFormWidgetDrawCmds*(node: InteractiveNode; style: VisualStyle; state: UiInputState;
                              effOpacity: float32; measure: TextMeasurer; cmds: var seq[DrawCmd];
                              animTime = 0.0'f32) =
  ## AUDIT §5.1: the emerald fallback is gone — accent comes from the node's
  ## form accentColor, else the style's border/text color (theme-derived).
  let accent = if node.form.accentColor.a > 0'u8: node.form.accentColor
               elif style.borderColor.a > 0'u8: style.borderColor
               else: style.textColor
  let accCol = scaleAlpha(accent, effOpacity)
  let txtCol = scaleAlpha(style.textColor, effOpacity)
  let brdCol = scaleAlpha(style.borderColor, effOpacity)
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)
  case node.kind
  of nkCheckbox, nkRadio:
    let boxS = 18.0'f32
    let bx = node.rect.x + style.padding.left
    let by = node.rect.y + max(0.0'f32, (node.rect.h - boxS) * 0.5'f32)
    let isRadio = node.kind == nkRadio
    let fallbackBrd = Color(r: txtCol.r, g: txtCol.g, b: txtCol.b, a: 150'u8)
    let boxBrd = if node.form.checked: accCol elif brdCol.a >= 20'u8: brdCol else: scaleAlpha(fallbackBrd, effOpacity)
    let boxFill = if node.form.checked and not isRadio: accCol else: scaleAlpha(style.bgColor, effOpacity)
    cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: bx, y: by, w: boxS, h: boxS),
                     fillColor: boxFill, borderColor: boxBrd,
                     borderWidth: 1.5'f32, radius: if isRadio: boxS * 0.5'f32 else: 4.0'f32))
    if node.form.checked:
      if isRadio:
        cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: bx + 5.0'f32, y: by + 5.0'f32, w: 8.0'f32, h: 8.0'f32),
                         fillColor: accCol, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 4.0'f32))
      else:
        cmds.add(DrawCmd(kind: cmdPath, points: @[bx + 4.0'f32, by + 9.0'f32, bx + 7.5'f32, by + 13.0'f32, bx + 14.0'f32, by + 5.0'f32],
                         closed: false, pathFillColor: TransparentColor,
                         strokeColor: scaleAlpha(Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), effOpacity),
                         strokeWidth: 2.2'f32))
    let lx = bx + boxS + 8.0'f32
    let avail = max(1.0'f32, node.rect.x + node.rect.w - lx - style.padding.right)
    let fit = fitTextToWidth(node.displayText, avail, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure)
    if fit.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: lx, y: node.rect.y + max(0.0'f32, (node.rect.h - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit.fittedText, fontSize: fit.fittedFontSize, fontWeight: style.fontWeight, color: txtCol, letterSpacing: style.letterSpacing))
  of nkSlider:
    let padX = 10.0'f32
    let trackW = max(16.0'f32, node.rect.w - padX * 2.0'f32)
    let tx = node.rect.x + padX
    let ty = node.rect.y + node.rect.h * 0.5'f32 - 3.0'f32
    let knobBrd = if state.hoveredId == node.id or node.form.draggingSlider or brdCol.a < 20'u8: accCol
                  elif int(txtCol.r) * 299 + int(txtCol.g) * 587 + int(txtCol.b) * 114 < 128000: txtCol
                  else: brdCol
    let knobFill = scaleAlpha(Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), effOpacity)
    cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: tx, y: ty, w: trackW, h: 6.0'f32),
                     fillColor: scaleAlpha(style.bgColor, effOpacity), borderColor: brdCol, borderWidth: 1.0'f32, radius: 3.0'f32))
    if node.form.isRange:
      let rLo = rangeRatioOf(node, node.form.rangeMin)
      let rHi = rangeRatioOf(node, node.form.rangeMax)
      let segW = max(0.0'f32, trackW * (rHi - rLo))
      if segW > 0.0'f32:
        cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: tx + trackW * rLo, y: ty, w: segW, h: 6.0'f32),
                         fillColor: accCol, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 3.0'f32))
      let kyR = node.rect.y + node.rect.h * 0.5'f32 - 8.0'f32
      for kr in [rLo, rHi]:
        cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: tx + trackW * kr - 8.0'f32, y: kyR, w: 16.0'f32, h: 16.0'f32),
                         fillColor: knobFill, borderColor: knobBrd, borderWidth: 2.0'f32, radius: 8.0'f32))
    else:
      let r = sliderRatio(node)
      ## AUDIT §5.1: no 4px stub at 0% — the fill grows from exactly zero.
      let fillW = trackW * r
      if fillW > 0.5'f32:
        cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: tx, y: ty, w: fillW, h: 6.0'f32),
                         fillColor: accCol, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 3.0'f32))
      let kx = tx + trackW * r - 8.0'f32
      let ky = node.rect.y + node.rect.h * 0.5'f32 - 8.0'f32
      cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: kx, y: ky, w: 16.0'f32, h: 16.0'f32),
                       fillColor: knobFill, borderColor: knobBrd, borderWidth: 2.0'f32, radius: 8.0'f32))
  of nkSelect:
    var boxStyle = style
    if node.form.open: boxStyle.borderColor = accent
    boxStyle.borderWidth = max(1.0'f32, style.borderWidth)
    emitBoxRect(node.rect, boxStyle, effOpacity, cmds)
    let label =
      if node.form.selectedIndex >= 0 and int(node.form.selectedIndex) < node.form.options.len:
        node.form.options[int(node.form.selectedIndex)]
      else: node.displayText
    let avail = max(1.0'f32, node.rect.w - style.padding.left - 28.0'f32)
    let fit = fitTextToWidth(label, avail, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure)
    if fit.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + style.padding.left,
                       y: node.rect.y + max(0.0'f32, (node.rect.h - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit.fittedText, fontSize: fit.fittedFontSize, fontWeight: style.fontWeight, color: txtCol, letterSpacing: style.letterSpacing))
    ## AUDIT §5.1: chevron points up while the popup is open; respects the
    ## right padding instead of a hard-coded 18px inset.
    let cx = node.rect.x + node.rect.w - style.padding.right - 9.0'f32
    let midY = node.rect.y + node.rect.h * 0.5'f32
    let upY = midY - 2.5'f32; let dnY = midY + 2.5'f32
    let pts = if node.form.open: @[cx, dnY, cx + 4.5'f32, upY, cx + 9.0'f32, dnY]
              else: @[cx, upY, cx + 4.5'f32, dnY, cx + 9.0'f32, upY]
    cmds.add(DrawCmd(kind: cmdPath, points: pts,
                     closed: false, pathFillColor: TransparentColor, strokeColor: txtCol, strokeWidth: 1.8'f32,
                     strokeCap: scRound, strokeJoin: sjRound))
  of nkSwitch:
    let tw6 = 52.0'f32
    let th6 = 28.0'f32
    let tx6 = node.rect.x
    let ty6 = node.rect.y + max(0.0'f32, (node.rect.h - th6) * 0.5'f32)
    let trackFill = if node.form.checked: accCol
                    else: scaleAlpha(style.bgColor, effOpacity)
    cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: tx6, y: ty6, w: tw6, h: th6),
                     fillColor: trackFill, borderColor: brdCol, borderWidth: 1.0'f32, radius: th6 * 0.5'f32))
    let knobD = th6 - 8.0'f32
    let kx6 = if node.form.checked: tx6 + tw6 - knobD - 4.0'f32 else: tx6 + 4.0'f32
    cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: kx6, y: ty6 + 4.0'f32, w: knobD, h: knobD),
                     fillColor: scaleAlpha(Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), effOpacity),
                     borderColor: TransparentColor, borderWidth: 0.0'f32, radius: knobD * 0.5'f32))
    let lx6 = tx6 + tw6 + 8.0'f32
    let avail6 = max(1.0'f32, node.rect.x + node.rect.w - lx6 - style.padding.right)
    let fit6 = fitTextToWidth(node.displayText, avail6, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure)
    if fit6.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: lx6, y: node.rect.y + max(0.0'f32, (node.rect.h - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit6.fittedText, fontSize: fit6.fittedFontSize, fontWeight: style.fontWeight, color: txtCol, letterSpacing: style.letterSpacing))
  of nkProgress:
    ## AUDIT §5.1: indeterminate indicators animate from the deterministic
    ## animator elapsed time (was frozen at 40% / a static 270° arc).
    if node.form.circular:
      let cx6 = node.rect.x + node.rect.w * 0.5'f32
      let cy6 = node.rect.y + node.rect.h * 0.5'f32
      let rad6 = max(1.0'f32, min(node.rect.w, node.rect.h) * 0.5'f32 - 4.0'f32)
      proc arcPts(startDeg, sweepDeg: float32): seq[float32] =
        let steps6 = max(1, int(ceil(sweepDeg / 6.0'f32)))
        result = newSeqOfCap[float32]((steps6 + 1) * 2)
        for si6 in 0 .. steps6:
          let ang6 = float64(startDeg + sweepDeg * float32(si6) / float32(steps6)) * (PI / 180.0)
          result.add(float32(float64(cx6) + float64(rad6) * cos(ang6)))
          result.add(float32(float64(cy6) + float64(rad6) * sin(ang6)))
      if node.form.indeterminate:
        let trackCol = scaleAlpha(style.bgColor, effOpacity)
        if trackCol.a > 0'u8:
          cmds.add(DrawCmd(kind: cmdPath, points: arcPts(-90.0'f32, 360.0'f32), closed: true,
                           pathFillColor: TransparentColor, strokeColor: trackCol, strokeWidth: 4.0'f32,
                           strokeCap: scRound, strokeJoin: sjRound))
        let startDeg = -90.0'f32 + animTime * 180.0'f32
        cmds.add(DrawCmd(kind: cmdPath, points: arcPts(startDeg, 270.0'f32), closed: false,
                         pathFillColor: TransparentColor, strokeColor: accCol, strokeWidth: 4.0'f32,
                         strokeCap: scRound, strokeJoin: sjRound))
      else:
        let sweep6 = clamp(node.form.progressValue, 0.0'f32, 1.0'f32) * 360.0'f32
        if sweep6 > 0.5'f32:
          cmds.add(DrawCmd(kind: cmdPath, points: arcPts(-90.0'f32, sweep6), closed: false,
                           pathFillColor: TransparentColor, strokeColor: accCol, strokeWidth: 4.0'f32,
                           strokeCap: scRound, strokeJoin: sjRound))
    else:
      let ph6 = min(8.0'f32, node.rect.h)
      let py6 = node.rect.y + max(0.0'f32, (node.rect.h - ph6) * 0.5'f32)
      cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: node.rect.x, y: py6, w: node.rect.w, h: ph6),
                       fillColor: scaleAlpha(style.bgColor, effOpacity), borderColor: brdCol,
                       borderWidth: 1.0'f32, radius: ph6 * 0.5'f32))
      if node.form.indeterminate:
        ## 40%-wide segment sweeps left->right over a 1.4s cycle (clipped to
        ## the track), replacing the old frozen 40% block.
        let phase = animTime / 1.4'f32 - floor(animTime / 1.4'f32)
        let segW6 = node.rect.w * 0.4'f32
        let segX0 = node.rect.x + (phase * 1.8'f32 - 0.4'f32) * node.rect.w
        let visX0 = max(node.rect.x, segX0)
        let visX1 = min(node.rect.x + node.rect.w, segX0 + segW6)
        if visX1 > visX0 + 0.5'f32:
          cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: visX0, y: py6, w: visX1 - visX0, h: ph6),
                           fillColor: accCol, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: ph6 * 0.5'f32))
      else:
        let frac6 = clamp(node.form.progressValue, 0.0'f32, 1.0'f32)
        let fw6 = max(0.0'f32, node.rect.w * frac6)
        if fw6 > 0.0'f32:
          cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: node.rect.x, y: py6, w: fw6, h: ph6),
                           fillColor: accCol, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: ph6 * 0.5'f32))
  of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText, nkTable, nkDocument, nkIcon:
    discard

proc emitSelectPopupDrawCmds*(node: InteractiveNode; style: VisualStyle; state: UiInputState;
                                effOpacity: float32; measure: TextMeasurer;
                                maxWinH: float32; cmds: var seq[DrawCmd]) =
  if node.kind != nkSelect or not node.form.open or not node.visible or node.form.options.len == 0: return
  let popR = selectPopupRect(node, maxWinH)
  ## AUDIT §5.1: popup colors derive from the node's style/form accent (the
  ## hardcoded emerald selection and slate background are gone), plus an
  ## elevation shadow and a rounded clip so rows never bleed square corners.
  let accentRaw = if node.form.accentColor.a > 0'u8: node.form.accentColor
                  elif style.borderColor.a > 0'u8: style.borderColor
                  else: style.textColor
  let accCol = scaleAlpha(accentRaw, effOpacity)
  let bgLum = int(style.bgColor.r) * 299 + int(style.bgColor.g) * 587 + int(style.bgColor.b) * 114
  let txtLum = int(style.textColor.r) * 299 + int(style.textColor.g) * 587 + int(style.textColor.b) * 114
  let isLightBg = if style.bgColor.a > 128'u8: bgLum > 128000 else: txtLum < 128000
  let popBg = if style.bgColor.a > 128'u8: style.bgColor
              elif isLightBg: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 252'u8)
              else: Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 252'u8)
  proc blendOver(base, tint: Color; t: float32; alpha: uint8): Color =
    Color(r: uint8(clamp(int(round(float32(base.r) * (1.0'f32 - t) + float32(tint.r) * t)), 0, 255)),
          g: uint8(clamp(int(round(float32(base.g) * (1.0'f32 - t) + float32(tint.g) * t)), 0, 255)),
          b: uint8(clamp(int(round(float32(base.b) * (1.0'f32 - t) + float32(tint.b) * t)), 0, 255)),
          a: alpha)
  let selBg = blendOver(popBg, accentRaw, if style.selectionColor.a > 20'u8: 0.0'f32 else: 0.28'f32, 245'u8)
  let selFill = if style.selectionColor.a > 20'u8: style.selectionColor else: selBg
  let hovBg = blendOver(popBg, accentRaw, 0.12'f32, 245'u8)
  let popRadius = max(4.0'f32, style.radius)
  let popRadii = CornerRadii(topLeft: popRadius, topRight: popRadius,
                             bottomRight: popRadius, bottomLeft: popRadius)
  cmds.add(DrawCmd(kind: cmdShadow, shadowRect: popR, shadowRadii: popRadii,
                   offsetX: 0.0'f32, offsetY: 4.0'f32, blurRadius: 16.0'f32, spreadRadius: 0.0'f32,
                   shadowColor: scaleAlpha(Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 90'u8), effOpacity),
                   inset: false))
  cmds.add(DrawCmd(kind: cmdRect, rect: popR, fillColor: scaleAlpha(popBg, effOpacity),
                   borderColor: accCol, borderWidth: 1.0'f32, radius: popRadius))
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: popR, clipRadii: popRadii, hasClipRadii: true))
  for oi, opt in node.form.options:
    let oy = popR.y + float32(oi) * OptionRowHeight
    let orRect = Rect(x: popR.x, y: oy, w: popR.w, h: OptionRowHeight)
    let hov = rectContains(orRect, state.mouseX, state.mouseY)
    if int32(oi) == node.form.selectedIndex or hov:
      let fill = if int32(oi) == node.form.selectedIndex: scaleAlpha(selFill, effOpacity) else: scaleAlpha(hovBg, effOpacity)
      cmds.add(DrawCmd(kind: cmdRect, rect: orRect, fillColor: fill, borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 0.0'f32))
    let fit = fitTextToWidth(opt, max(1.0'f32, popR.w - 34.0'f32), style.fontSize, style.fontWeight, opEllipsis, 10.0'f32, measure)
    if fit.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: popR.x + 10.0'f32, y: oy + max(0.0'f32, (OptionRowHeight - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit.fittedText, fontSize: fit.fittedFontSize, fontWeight: style.fontWeight,
                       color: scaleAlpha(style.textColor, effOpacity), letterSpacing: style.letterSpacing))
    if int32(oi) == node.form.selectedIndex:
      ## Selected-row checkmark (AUDIT §5.1), right-aligned inside the popup.
      let chkX = popR.x + popR.w - 24.0'f32
      let chkY = oy + OptionRowHeight * 0.5'f32
      cmds.add(DrawCmd(kind: cmdPath,
                       points: @[chkX, chkY, chkX + 4.0'f32, chkY + 4.0'f32, chkX + 9.0'f32, chkY - 5.0'f32],
                       closed: false, pathFillColor: TransparentColor,
                       strokeColor: scaleAlpha(style.textColor, effOpacity), strokeWidth: 2.0'f32,
                       strokeCap: scRound, strokeJoin: sjRound))
  cmds.add(DrawCmd(kind: cmdClipPop))
