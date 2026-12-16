var textSliceA, textSliceB {.threadvar.}: string
proc transformedPathPoints(opKind: int32; points: openArray[float32];
                           ox, oy, sx, sy: float32): seq[float32] =
  ## ADR-015 flattening fused with the affine map: one owned seq per path.
  template put(x, y: float32) =
    result.add(ox + x * sx); result.add(oy + y * sy)
  template curve(steps: int; body: untyped) =
    result = newSeqOfCap[float32](steps * 2 + 2)
    for i {.inject.} in 0 .. steps:
      let t {.inject.} = float32(i) / float32(steps)
      let u {.inject.} = 1.0'f32 - t
      body
  case opKind
  of 1'i32:
    if points.len < 6: return @[]
    curve(16):
      put(u * u * points[0] + 2.0'f32 * u * t * points[2] + t * t * points[4],
          u * u * points[1] + 2.0'f32 * u * t * points[3] + t * t * points[5])
  of 2'i32:
    if points.len < 8: return @[]
    curve(24):
      put(u * u * u * points[0] + 3.0'f32 * u * u * t * points[2] + 3.0'f32 * u * t * t * points[4] + t * t * t * points[6],
          u * u * u * points[1] + 3.0'f32 * u * u * t * points[3] + 3.0'f32 * u * t * t * points[5] + t * t * t * points[7])
  of 3'i32:
    if points.len < 6: return @[]
    curve(32):
      let deg = points[4] + (points[5] - points[4]) * float32(i) / float32(32)
      let rad = deg * (PI / 180.0'f32)
      discard u; put(float32(points[0] + points[2] * cos(rad)), float32(points[1] + points[3] * sin(rad)))
  else:
    if points.len < 4: return @[]
    result = newSeqOfCap[float32]((points.len div 2) * 2)
    for pi in countup(0, points.len - 2, 2):
      put(points[pi], points[pi + 1])
proc emitPanelOrButton(node: InteractiveNode; style: VisualStyle;
                       effOpacity: float32; images: openArray[ImageAsset];
                       measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  let radii = effRadii(style)
  let ew = effEdgeWidths(style)
  let ec = effEdgeColors(style, effOpacity)
  ## Legacy + multi shadows and the exterior outline (ADR-015); emitted by the
  ## shared helper so panels/buttons/text inputs share one code path.
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)

  if style.gradient.kind != gkNone and style.gradient.stops.len >= 2:
    cmds.add(DrawCmd(kind: cmdGradient, gradRect: node.rect, gradRadii: radii,
      gradient: scaleGradient(style.gradient, effOpacity),
      gradEdgeWidths: ew, gradEdgeColors: ec))
  elif scaleAlpha(style.bgColor, effOpacity).a > 0'u8 or hasAnyBorder(ew, ec):
    emitBoxRect(node.rect, style, effOpacity, cmds)

  if node.imageId.len > 0:
    ## AUDIT bug #6: photos keep their true colors — tint is white × opacity,
    ## never the (dark) text color keyed off a11yRole="image". Monochrome
    ## icon images go through nkIcon/icon_draw instead.
    let tintAlpha = uint8(clamp(int(round(255.0'f32 * clamp(effOpacity, 0.0'f32, 1.0'f32))), 0, 255))
    let imgTint = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: tintAlpha)
    ## WF-01: BoxFit draw rect + UV srcRect crop from baked image dimensions.
    let imgDims = cachedImageDimsById(images, node.imageId)
    let fitted = fitImageRect(node.rect, imgDims.w, imgDims.h, node.fit)
    cmds.add(DrawCmd(kind: cmdImage, imageRect: fitted.rect, imageRadii: radii,
      imageId: node.imageId, tint: imgTint, srcRect: fitted.srcRect,
      hasSrcRect: fitted.hasSrcRect))

  let label = if node.displayText.len > 0: node.displayText else: node.text
  ## nkButton icon slot (ADR-014 + AUDIT #4/#12): svgPaths, else the nkButton
  ## `icon` IconSpec vector payload. Other kinds keep full-rect scaling.
  let hasSvgPaths = node.svgPaths.len > 0
  let fromIconSpec = node.kind == nkButton and not hasSvgPaths and
                     node.icon.source == iksVector and node.icon.paths.len > 0
  let hasButtonIcon = node.kind == nkButton and (hasSvgPaths or fromIconSpec)
  let buttonIconBox = if hasButtonIcon:
                        min(max(0.0'f32, node.rect.h * 0.62'f32), 20.0'f32)
                      else: 0.0'f32
  let contentX = node.rect.x + style.padding.left
  let contentW = max(0.0'f32, node.rect.w - style.padding.left - style.padding.right)
  ## Icon + gap reserve applies for every alignment (AUDIT #12): on taRight
  ## the label is fitted into the space remaining after the icon so the two
  ## never overlap; on taCenter the [icon+gap+label] unit is centered.
  let buttonLabelShift = if hasButtonIcon: buttonIconBox + 6.0'f32 else: 0.0'f32
  let availTextW = max(0.0'f32, contentW - buttonLabelShift)

  let fittedLabel = if label.len > 0 and not node.wrappedText:
                      fitTextToWidthCached(label, availTextW, style.fontSize, style.fontWeight,
                                           node.overflowPolicy, node.minFontSize, measure,
                                           style.letterSpacing, style.monospace)
                    else: (fittedText: "", fittedFontSize: style.fontSize, needsClip: false,
                           fittedWidth: 0.0'f32)
  let unitTextW = if fittedLabel.fittedText.len > 0:
                    measure(fittedLabel.fittedText, fittedLabel.fittedFontSize,
                            style.fontWeight, style.monospace) +
                    (if style.letterSpacing != 0.0'f32:
                       float32(max(0, fittedLabel.fittedText.runeLen - 1)) * style.letterSpacing
                     else: 0.0'f32)
                  else: 0.0'f32
  var buttonIconX = node.rect.x
  if hasButtonIcon:
    if label.len == 0:
      buttonIconX = node.rect.x + max(0.0'f32, (node.rect.w - buttonIconBox) * 0.5'f32)
    elif style.textAlign == taCenter and not node.wrappedText:
      buttonIconX = contentX + max(0.0'f32, (contentW - buttonLabelShift - unitTextW) * 0.5'f32)
    else:
      buttonIconX = contentX
  let buttonIconY = if hasButtonIcon:
                      node.rect.y + max(0.0'f32, (node.rect.h - buttonIconBox) * 0.5'f32)
                    else: node.rect.y
  let pathW = if hasButtonIcon: buttonIconBox else: node.rect.w
  let pathH = if hasButtonIcon: buttonIconBox else: node.rect.h
  template emitPathOp(op: VectorPathOp) =
    let worldPts = transformedPathPoints(int32(op.opKind), op.points,
      buttonIconX, buttonIconY, pathW, pathH)
    if worldPts.len >= 4:
      ## AUDIT #4: normalized stroke fractions (<=0.5, e.g. icon_vec 0.075)
      ## scale by the icon box; baked absolute widths (>0.5) pass through.
      let effStrokeW = if hasButtonIcon and op.strokeWidth <= 0.5'f32 and op.strokeWidth > 0.0'f32:
                         op.strokeWidth * buttonIconBox
                       else: op.strokeWidth
      let fillC = if fromIconSpec and node.icon.useCurrentColor and op.fillColor.a > 0'u8:
                    scaleAlpha(style.textColor, effOpacity)
                  else: scaleAlpha(op.fillColor, effOpacity)
      let strokeC = if fromIconSpec and node.icon.useCurrentColor and op.strokeColor.a > 0'u8:
                      scaleAlpha(style.textColor, effOpacity)
                    else: scaleAlpha(op.strokeColor, effOpacity)
      cmds.add(DrawCmd(kind: cmdPath, points: worldPts, closed: op.closed,
        pathFillColor: fillC, strokeColor: strokeC, strokeWidth: effStrokeW,
        strokeCap: strokeCapOf(op.strokeCap),
        strokeJoin: strokeJoinOf(op.strokeJoin)))
  if hasSvgPaths:
    for op in node.svgPaths: emitPathOp(op)
  elif fromIconSpec:
    for op in node.icon.paths: emitPathOp(op)
  if label.len == 0:
    return

  if node.wrappedText:
    # Phase 17: word-wrap the label across the rect width, one cmdText per line.
    let wLines = wrapTextLines(label, max(8.0'f32, availTextW), style.fontSize, style.fontWeight, true, measure)
    let baseY = node.rect.y + style.padding.top
    for li, wline in wLines:
      let lw = measure(wline.text, style.fontSize, style.fontWeight, style.monospace)
      var lx = contentX + buttonLabelShift
      case style.textAlign
      of taLeft: lx = contentX + buttonLabelShift
      of taCenter: lx = contentX + buttonLabelShift + max(0.0'f32, (availTextW - lw) * 0.5'f32)
      of taRight: lx = contentX + buttonLabelShift + max(0.0'f32, availTextW - lw)
      if wline.text.len > 0:
        emitTextLine(lx, baseY + float32(li) * style.lineHeight, style, wline.text,
                     style.fontSize, scaleAlpha(style.textColor, effOpacity), cmds)
    return
  let fitted = fittedLabel.fittedText
  let fittedSize = fittedLabel.fittedFontSize
  let needsClip = fittedLabel.needsClip
  let measuredW = unitTextW
  var textX = contentX + buttonLabelShift
  case style.textAlign
  of taLeft:
    textX = contentX + buttonLabelShift
  of taCenter:
    textX = contentX + buttonLabelShift + max(0.0'f32, (availTextW - measuredW) * 0.5'f32)
  of taRight:
    textX = contentX + buttonLabelShift + max(0.0'f32, availTextW - measuredW)

  var textY = node.rect.y
  case node.textVAlign
  of tvCenter:
    textY = node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32
  of tvTop:
    textY = node.rect.y + style.padding.top

  if needsClip:
    cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
      x: contentX + buttonLabelShift, y: node.rect.y,
      w: max(0.0'f32, contentW - buttonLabelShift), h: node.rect.h
    )))
  if fitted.len > 0:
    emitTextLine(textX, textY, style, fitted, fittedSize, scaleAlpha(style.textColor, effOpacity), cmds)
  if needsClip:
    cmds.add(DrawCmd(kind: cmdClipPop))
proc emitTextInput(node: var InteractiveNode; state: UiInputState;
                   style: VisualStyle; effOpacity: float32;
                   measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)
  emitBoxRect(node.rect, style, effOpacity, cmds)
  let effText = scaleAlpha(style.textColor, effOpacity)

  let contentX = node.rect.x + style.padding.left
  let contentW = max(0.0'f32, node.rect.w - style.padding.left - style.padding.right)
  ## AUDIT #11: caret/selection measurement honors style.monospace, and the
  ## scrollback keeps the 1.5px caret (plus 0.5px slack) inside the clip.
  let isFocused = (state.focusedId == node.id) and not node.disabled
  setRuneRange(textSliceB, node.text, 0'i32, node.caretRuneIdx)
  let preeditVis = if isFocused and node.preeditText.len > 0: node.preeditText else: ""
  if preeditVis.len > 0 and node.preeditCursor > 0'i32:
    discard copyRuneRange(textSliceB, textSliceB.len, preeditVis, 0'i32, node.preeditCursor)
  var caretPx = measure(textSliceB, style.fontSize, style.fontWeight, style.monospace)
  if style.letterSpacing != 0.0'f32 and textSliceB.len > 0:
    caretPx += float32(max(0, textSliceB.runeLen - 1)) * style.letterSpacing
  let caretSlack = 2.0'f32
  if caretPx - node.scrollOffsetX > contentW - caretSlack:
    node.scrollOffsetX = caretPx - (contentW - caretSlack)
  elif caretPx - node.scrollOffsetX < 0.0'f32:
    node.scrollOffsetX = caretPx
  node.scrollOffsetX = max(0.0'f32, node.scrollOffsetX)

  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
    x: contentX, y: node.rect.y, w: contentW + caretSlack, h: node.rect.h
  )))

  let textY =
    case node.textVAlign
    of tvCenter: node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32
    of tvTop: node.rect.y + style.padding.top
  let bandH = max(2.0'f32, style.lineHeight - 4.0'f32)

  if isFocused and node.hasSelection():
    let (sRune, eRune) = node.selectionRange()
    setRuneRange(textSliceB, node.text, 0'i32, sRune)
    var startPx = measure(textSliceB, style.fontSize, style.fontWeight, style.monospace)
    setRuneRange(textSliceB, node.text, 0'i32, eRune)
    var endPx = measure(textSliceB, style.fontSize, style.fontWeight, style.monospace)
    if style.letterSpacing != 0.0'f32:
      if sRune > 1'i32: startPx += float32(sRune - 1'i32) * style.letterSpacing
      if eRune > 1'i32: endPx += float32(eRune - 1'i32) * style.letterSpacing
    emitFlatRect(Rect(x: contentX + startPx - node.scrollOffsetX, y: textY + 2.0'f32,
                      w: max(2.0'f32, endPx - startPx), h: bandH),
                 scaleAlpha(style.selectionColor, effOpacity), 2.0'f32, cmds)

  if preeditVis.len > 0:
    setRuneRange(textSliceB, node.text, 0'i32, node.caretRuneIdx)
    textSliceB.add(preeditVis)
    discard copyRuneRange(textSliceB, textSliceB.len, node.text,
                          node.caretRuneIdx, int32(node.text.runeLen))
    emitTextLine(contentX - node.scrollOffsetX, textY, style, textSliceB,
                 style.fontSize, effText, cmds)
    setRuneRange(textSliceA, node.text, 0'i32, node.caretRuneIdx)
    let preStartRunes = textSliceA.runeLen
    var preStartPx = measure(textSliceA, style.fontSize, style.fontWeight, style.monospace)
    textSliceA.add(preeditVis)
    var preEndPx = measure(textSliceA, style.fontSize, style.fontWeight, style.monospace)
    if style.letterSpacing != 0.0'f32:
      if preStartRunes > 1: preStartPx += float32(preStartRunes - 1) * style.letterSpacing
      if textSliceA.runeLen > 1:
        preEndPx += float32(textSliceA.runeLen - 1) * style.letterSpacing
    emitFlatRect(Rect(x: contentX + preStartPx - node.scrollOffsetX,
                      y: textY + style.lineHeight - 2.0'f32,
                      w: max(2.0'f32, preEndPx - preStartPx), h: 1.5'f32),
                 effText, 0.0'f32, cmds)
  elif node.text.len > 0:
    emitTextLine(contentX - node.scrollOffsetX, textY, style, node.text,
                 style.fontSize, effText, cmds)
  else:
    let ph = if node.displayPlaceholder.len > 0: node.displayPlaceholder else: node.placeholder
    if ph.len > 0:
      emitTextLine(contentX, textY, style, ph, style.fontSize, scaleAlpha(node.placeholderColor, effOpacity), cmds)

  if isFocused and state.caretVisible and not node.readOnly:
    emitFlatRect(Rect(x: contentX + caretPx - node.scrollOffsetX, y: textY + 2.0'f32,
                      w: 1.5'f32, h: bandH),
                 effText, 0.0'f32, cmds)

  cmds.add(DrawCmd(kind: cmdClipPop))
