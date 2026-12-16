type ArcCacheSlot = object
  valid: bool
  cx, cy, rad, startDeg, sweepDeg: float32
  lastUse: uint64
  pts: seq[float32]
var arcSlots {.threadvar.}: array[2, ArcCacheSlot]
var arcTick {.threadvar.}: uint64

proc prepareArc(cx, cy, rad, startDeg, sweepDeg: float32): int =
  inc arcTick
  for i in 0 .. arcSlots.high:
    if arcSlots[i].valid and arcSlots[i].cx == cx and arcSlots[i].cy == cy and
       arcSlots[i].rad == rad and arcSlots[i].startDeg == startDeg and
       arcSlots[i].sweepDeg == sweepDeg:
      arcSlots[i].lastUse = arcTick
      return i
  var slot = -1
  for i in 0 .. arcSlots.high:
    if not arcSlots[i].valid:
      slot = i
      break
  if slot < 0:
    slot = if arcSlots[0].lastUse <= arcSlots[1].lastUse: 0 else: 1
  let e = addr arcSlots[slot]
  e[].valid = true
  e[].cx = cx; e[].cy = cy; e[].rad = rad
  e[].startDeg = startDeg; e[].sweepDeg = sweepDeg
  e[].lastUse = arcTick
  e[].pts.setLen(0)
  let steps = max(1, int(ceil(sweepDeg / 6.0'f32)))
  for si in 0 .. steps:
    let ang = float64(startDeg + sweepDeg * float32(si) / float32(steps)) * (PI / 180.0)
    e[].pts.add(float32(float64(cx) + float64(rad) * cos(ang)))
    e[].pts.add(float32(float64(cy) + float64(rad) * sin(ang)))
  result = slot

proc addArcCmd(cmds: var seq[DrawCmd]; cx, cy, rad, startDeg, sweepDeg: float32;
               closed: bool; stroke: Color; width: float32) =
  let slot = prepareArc(cx, cy, rad, startDeg, sweepDeg)
  var pts = newSeqOfCap[float32](arcSlots[slot].pts.len)
  for p in arcSlots[slot].pts:
    pts.add(p)
  cmds.add(DrawCmd(kind: cmdPath, points: move(pts), closed: closed,
                   pathFillColor: TransparentColor, strokeColor: stroke, strokeWidth: width,
                   strokeCap: scRound, strokeJoin: sjRound))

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
    let fit = fitTextToWidthCached(node.displayText, avail, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure, mono = style.monospace)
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
    let fit = fitTextToWidthCached(label, avail, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure, mono = style.monospace)
    if fit.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + style.padding.left,
                       y: node.rect.y + max(0.0'f32, (node.rect.h - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit.fittedText, fontSize: fit.fittedFontSize, fontWeight: style.fontWeight, color: txtCol, letterSpacing: style.letterSpacing))
    ## AUDIT §5.1: chevron points up while the popup is open; respects the
    ## right padding instead of a hard-coded 18px inset.
    let cx = node.rect.x + node.rect.w - style.padding.right - 9.0'f32
    let midY = node.rect.y + node.rect.h * 0.5'f32
    let upY = midY - 2.5'f32; let dnY = midY + 2.5'f32
    var pts: seq[float32] = if node.form.open: @[cx, dnY, cx + 4.5'f32, upY, cx + 9.0'f32, dnY]
                            else: @[cx, upY, cx + 4.5'f32, dnY, cx + 9.0'f32, upY]
    cmds.add(DrawCmd(kind: cmdPath, points: move(pts),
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
    let fit6 = fitTextToWidthCached(node.displayText, avail6, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure, mono = style.monospace)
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
      if node.form.indeterminate:
        let trackCol = scaleAlpha(style.bgColor, effOpacity)
        if trackCol.a > 0'u8:
          addArcCmd(cmds, cx6, cy6, rad6, -90.0'f32, 360.0'f32, true, trackCol, 4.0'f32)
        let startDeg = -90.0'f32 + animTime * 180.0'f32
        addArcCmd(cmds, cx6, cy6, rad6, startDeg, 270.0'f32, false, accCol, 4.0'f32)
      else:
        let sweep6 = clamp(node.form.progressValue, 0.0'f32, 1.0'f32) * 360.0'f32
        if sweep6 > 0.5'f32:
          addArcCmd(cmds, cx6, cy6, rad6, -90.0'f32, sweep6, false, accCol, 4.0'f32)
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
  of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText, nkTable, nkDocument, nkIcon, nkTerminal:
    discard ## nkTerminal is drawn by draw_terminal (host snapshots), never here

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
    let fit = fitTextToWidthCached(opt, max(1.0'f32, popR.w - 34.0'f32), style.fontSize, style.fontWeight, opEllipsis, 10.0'f32, measure, mono = style.monospace)
    if fit.fittedText.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: popR.x + 10.0'f32, y: oy + max(0.0'f32, (OptionRowHeight - style.lineHeight) * 0.5'f32),
                       lineHeight: style.lineHeight, text: fit.fittedText, fontSize: fit.fittedFontSize, fontWeight: style.fontWeight,
                       color: scaleAlpha(style.textColor, effOpacity), letterSpacing: style.letterSpacing))
    if int32(oi) == node.form.selectedIndex:
      ## Selected-row checkmark (AUDIT §5.1), right-aligned inside the popup.
      let chkX = popR.x + popR.w - 24.0'f32
      let chkY = oy + OptionRowHeight * 0.5'f32
      var chkPts: seq[float32] = @[chkX, chkY, chkX + 4.0'f32, chkY + 4.0'f32, chkX + 9.0'f32, chkY - 5.0'f32]
      cmds.add(DrawCmd(kind: cmdPath, points: move(chkPts),
                       closed: false, pathFillColor: TransparentColor,
                       strokeColor: scaleAlpha(style.textColor, effOpacity), strokeWidth: 2.0'f32,
                       strokeCap: scRound, strokeJoin: sjRound))
  cmds.add(DrawCmd(kind: cmdClipPop))
