## Pure painter's-order DrawCmd stream emitter (zero steady-state allocations).
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 4 & spec/draw_cmd_schema_v1.json.

import std/[math, tables, unicode]
import contracts/[animation_types, draw_cmd, events, geometry, i18n_types, nodes, style]
import ./[animator, document_view, i18n, interaction, multiline_text, overlay, rich_text,
          text_input, text_utf8, widgets_forms, widgets_table]
import ./[draw_primitives, draw_viewport, icon_draw]
export draw_primitives ## canonical emit helpers (single home: draw_primitives.nim)

proc scaleGradient(g: GradientSpec; effOpacity: float32): GradientSpec =
  var scaled = newSeqOfCap[GradientStop](g.stops.len)
  for s in g.stops:
    scaled.add(GradientStop(offset: s.offset, color: scaleAlpha(s.color, effOpacity)))
  result = GradientSpec(
    kind: g.kind, angleDeg: g.angleDeg, cx: g.cx, cy: g.cy, stops: scaled
  )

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
    let imgDims = imageDimsById(images, node.imageId)
    let fitted = fitImageRect(node.rect, imgDims.w, imgDims.h, node.fit)
    cmds.add(DrawCmd(kind: cmdImage, imageRect: fitted.rect, imageRadii: radii,
      imageId: node.imageId, tint: imgTint, srcRect: fitted.srcRect,
      hasSrcRect: fitted.hasSrcRect))

  let label = if node.displayText.len > 0: node.displayText else: node.text
  ## nkButton icon slot (ADR-014 + AUDIT #4/#12): svgPaths, else the nkButton
  ## `icon` IconSpec vector payload. Other kinds keep full-rect scaling.
  let fromIconSpec = node.kind == nkButton and node.svgPaths.len == 0 and
                     node.icon.source == iksVector and node.icon.paths.len > 0
  let buttonPaths: seq[VectorPathOp] = if node.svgPaths.len > 0: node.svgPaths
                    elif fromIconSpec: node.icon.paths
                    else: @[]
  let hasButtonIcon = node.kind == nkButton and buttonPaths.len > 0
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
                      fitTextToWidth(label, availTextW, style.fontSize, style.fontWeight,
                                     node.overflowPolicy, node.minFontSize, measure,
                                     style.letterSpacing)
                    else: (fittedText: "", fittedFontSize: style.fontSize, needsClip: false)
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
  for op in buttonPaths:
    let flatPts = flattenVectorOp(int32(op.opKind), op.points, op.closed)
    if flatPts.len >= 4:
      var worldPts = newSeqOfCap[float32](flatPts.len)
      var pi = 0
      while pi + 1 < flatPts.len:
        worldPts.add(buttonIconX + flatPts[pi] * pathW)
        worldPts.add(buttonIconY + flatPts[pi + 1] * pathH)
        pi += 2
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
  let caretPrefix = runeSlice(node.text, 0'i32, node.caretRuneIdx)
  let preeditVis = if isFocused and node.preeditText.len > 0: node.preeditText else: ""
  let preeditBeforeCaret = if preeditVis.len > 0: runeSlice(preeditVis, 0'i32, node.preeditCursor) else: ""
  let caretStr = caretPrefix & preeditBeforeCaret
  var caretPx = measure(caretStr, style.fontSize, style.fontWeight, style.monospace)
  if style.letterSpacing != 0.0'f32 and caretStr.len > 0:
    caretPx += float32(max(0, caretStr.runeLen - 1)) * style.letterSpacing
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
    let sStr = runeSlice(node.text, 0'i32, sRune)
    let eStr = runeSlice(node.text, 0'i32, eRune)
    var startPx = measure(sStr, style.fontSize, style.fontWeight, style.monospace)
    var endPx = measure(eStr, style.fontSize, style.fontWeight, style.monospace)
    if style.letterSpacing != 0.0'f32:
      if sRune > 1'i32: startPx += float32(sRune - 1'i32) * style.letterSpacing
      if eRune > 1'i32: endPx += float32(eRune - 1'i32) * style.letterSpacing
    emitFlatRect(Rect(x: contentX + startPx - node.scrollOffsetX, y: textY + 2.0'f32,
                      w: max(2.0'f32, endPx - startPx), h: bandH),
                 scaleAlpha(style.selectionColor, effOpacity), 2.0'f32, cmds)

  let displayStr =
    if preeditVis.len > 0:
      caretPrefix & preeditVis & runeSlice(node.text, node.caretRuneIdx, int32(node.text.runeLen))
    else: node.text
  if displayStr.len > 0:
    emitTextLine(contentX - node.scrollOffsetX, textY, style, displayStr, style.fontSize, effText, cmds)
    if preeditVis.len > 0:
      var preStartPx = measure(caretPrefix, style.fontSize, style.fontWeight, style.monospace)
      var preEndPx = measure(caretPrefix & preeditVis, style.fontSize, style.fontWeight, style.monospace)
      if style.letterSpacing != 0.0'f32:
        if caretPrefix.runeLen > 1: preStartPx += float32(caretPrefix.runeLen - 1) * style.letterSpacing
        if (caretPrefix & preeditVis).runeLen > 1:
          preEndPx += float32((caretPrefix & preeditVis).runeLen - 1) * style.letterSpacing
      emitFlatRect(Rect(x: contentX + preStartPx - node.scrollOffsetX,
                        y: textY + style.lineHeight - 2.0'f32,
                        w: max(2.0'f32, preEndPx - preStartPx), h: 1.5'f32),
                   effText, 0.0'f32, cmds)
  else:
    let ph = if node.displayPlaceholder.len > 0: node.displayPlaceholder else: node.placeholder
    if ph.len > 0:
      emitTextLine(contentX, textY, style, ph, style.fontSize, scaleAlpha(node.placeholderColor, effOpacity), cmds)

  if isFocused and state.caretVisible and not node.readOnly:
    emitFlatRect(Rect(x: contentX + caretPx - node.scrollOffsetX, y: textY + 2.0'f32,
                      w: 1.5'f32, h: bandH),
                 effText, 0.0'f32, cmds)

  cmds.add(DrawCmd(kind: cmdClipPop))


type
  DrawFrame = object
    index: NodeIndex
    resolved: seq[ResolvedNode]
    roots: seq[string]
    clipIdxs: seq[int]

proc emitSingleNode(screen: var ScreenIR; i: int; state: UiInputState;
                    listRows: Table[string, seq[string]];
                    docHosts: Table[string, DocViewHost]; animator: AnimatorState;
                    measure: TextMeasurer; frame: var DrawFrame; cmds: var seq[DrawCmd]) =
  if not isAncestorTreeVisible(frame.index, screen.nodes, i):
    return
  let rm = frame.resolved[i]
  if not rm.visible:
    return
  frame.clipIdxs.setLen(0)
  var cid = screen.nodes[i].parentClipId
  var hops = 0
  while cid.len > 0 and hops <= screen.nodes.len:
    let ancIdx = findNodeIndex(frame.index, cid)
    if ancIdx < 0: return
    if not frame.resolved[ancIdx].visible: return
    frame.clipIdxs.add(ancIdx)
    cid = screen.nodes[ancIdx].parentClipId
    inc hops
  for ci in countdown(frame.clipIdxs.high, 0):
    cmds.add(DrawCmd(kind: cmdClipPush,
                     clipRect: frame.resolved[frame.clipIdxs[ci]].rect))

  let savedRect = screen.nodes[i].rect
  screen.nodes[i].rect = rm.rect
  case screen.nodes[i].kind
  of nkPanel, nkButton:
    emitPanelOrButton(screen.nodes[i], rm.style, rm.effOpacity, screen.images, measure, cmds)
  of nkTextInput:
    emitTextInput(screen.nodes[i], state, rm.style, rm.effOpacity, measure, cmds)
  of nkViewport:
    if screen.nodes[i].id in listRows:
      emitViewport(screen.nodes[i], rm.style, rm.effOpacity, listRows[screen.nodes[i].id], measure, cmds)
    else:
      let emptyRows: seq[string] = @[]
      emitViewport(screen.nodes[i], rm.style, rm.effOpacity, emptyRows, measure, cmds)
  of nkTextArea:
    emitTextAreaDrawCmds(screen.nodes[i], state, rm.style, rm.effOpacity, measure, cmds)
  of nkRichText:
    emitRichTextDrawCmds(screen.nodes[i], rm.style, screen.direction, rm.effOpacity, measure, cmds)
  of nkTable:
    emitTableDrawCmds(screen.nodes[i], rm.style, rm.effOpacity, measure, cmds)
  of nkIcon:
    emitIconDrawCmds(screen.nodes[i], rm.style, rm.effOpacity, screen.direction == ldRtl, cmds)
  of nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch, nkProgress:
    emitFormWidgetDrawCmds(screen.nodes[i], rm.style, state, rm.effOpacity, measure, cmds, animator.elapsed)
  of nkDocument:
    emitStyleShadowAndOutline(rm.rect, rm.style, rm.effOpacity, cmds)
    emitBoxRect(rm.rect, rm.style, rm.effOpacity, cmds)
    if screen.nodes[i].id in docHosts:
      var host = docHosts[screen.nodes[i].id]
      let pad = rm.style.padding
      let originX = screen.nodes[i].rect.x + pad.left
      let originY = screen.nodes[i].rect.y + pad.top
      let contentW = max(16.0'f32, screen.nodes[i].rect.w - pad.left - pad.right)
      let contentH = max(0.0'f32, screen.nodes[i].rect.h - pad.top - pad.bottom)
      discard ensureDocLayout(host.view, host.blocks, contentW, host.styles,
                              screen.direction, host.blocksVersion, host.styleKey, measure)
      host.scrollY = clampDocScrollY(host.view, host.scrollY, contentH)
      emitDocumentDrawCmds(host.view, originX, originY, host.scrollY, contentH, rm.effOpacity, cmds)
      if host.view.totalHeight > contentH and contentH > 6.0'f32:
        let barW = if screen.nodes[i].viewport.scrollbarWidth > 0.0'f32: screen.nodes[i].viewport.scrollbarWidth else: 8.0'f32
        let barRad = if screen.nodes[i].viewport.scrollbarRadius > 0.0'f32: screen.nodes[i].viewport.scrollbarRadius else: 4.0'f32
        let trackH = contentH - 6.0'f32
        let maxScroll = host.view.totalHeight - contentH
        let thumbH = clamp(trackH * (contentH / host.view.totalHeight), min(24.0'f32, trackH), trackH)
        let ratio = if maxScroll > 0.0'f32: host.scrollY / maxScroll else: 0.0'f32
        let trackX = screen.nodes[i].rect.x + screen.nodes[i].rect.w - barW - 3.0'f32
        let trackY = screen.nodes[i].rect.y + 3.0'f32
        if screen.nodes[i].viewport.scrollbarTrackColor.a > 0'u8:
          emitFlatRect(Rect(x: trackX, y: trackY, w: barW, h: trackH), scaleAlpha(screen.nodes[i].viewport.scrollbarTrackColor, rm.effOpacity), barRad, cmds)
        let thumbCol = if screen.nodes[i].viewport.scrollbarThumbColor.a > 0'u8: screen.nodes[i].viewport.scrollbarThumbColor else: rm.style.textColor
        emitFlatRect(Rect(x: trackX, y: trackY + ratio * (trackH - thumbH), w: barW, h: thumbH), scaleAlpha(thumbCol, rm.effOpacity), barRad, cmds)
  screen.nodes[i].rect = savedRect
  for _ in 0 ..< frame.clipIdxs.len:
    cmds.add(DrawCmd(kind: cmdClipPop))

proc backdropSize(screen: ScreenIR; wOverride, hOverride: float32): tuple[w, h: float32] =
  var bw = if wOverride > 0.0'f32: wOverride else: screen.refW1
  var bh = if hOverride > 0.0'f32: hOverride else: screen.refH1
  if wOverride <= 0.0'f32 or hOverride <= 0.0'f32:
    for n in screen.nodes:
      bw = max(bw, n.rect.x + n.rect.w)
      bh = max(bh, n.rect.y + n.rect.h)
  result = (bw, bh)

proc buildFrameDrawCmds*(screen: var ScreenIR; state: UiInputState;
                         listRows: Table[string, seq[string]];
                         animator: AnimatorState; overlays: OverlayState;
                         measure: TextMeasurer; cmds: var seq[DrawCmd];
                         viewportW = 0.0'f32; viewportH = 0.0'f32;
                         docHosts: Table[string, DocViewHost] = initTable[string, DocViewHost]()) =
  ## Rebuilds painter's-order DrawCmds with transitions, @keyframes, transforms, and overlays.
  ## `docHosts` carries nkDocument host snapshots keyed by node id (nkViewport
  ## listRows precedent); nodes without a host emit only their box.
  cmds.setLen(0)
  var frame = DrawFrame(index: buildNodeIndex(screen.nodes),
    resolved: newSeq[ResolvedNode](screen.nodes.len),
    roots: newSeq[string](screen.nodes.len))
  for i in 0 .. screen.nodes.high:
    frame.resolved[i] = resolveNodeMotion(animator, screen, i, state, frame.index)
    frame.roots[i] = rootOverlayForNode(frame.index, screen.nodes, i)
  for i in 0 .. screen.nodes.high:
    if frame.roots[i].len == 0:
      emitSingleNode(screen, i, state, listRows, docHosts, animator, measure, frame, cmds)

  var drawOverlays = overlays.openIds
  for i in 0 .. screen.nodes.high:
    let n = screen.nodes[i]
    if n.overlay.kind != okNone and n.id notin drawOverlays:
      let trk = findMotionTrackIdx(animator, n.id)
      if trk >= 0 and animator.tracks[trk].overlayProg.curVal > 0.002'f32:
        drawOverlays.add(n.id)

  let (bdW, bdH) = backdropSize(screen, viewportW, viewportH)
  for ovId in drawOverlays:
    let ovIdx = findNodeIndex(frame.index, ovId)
    if ovIdx < 0: continue
    let ov = screen.nodes[ovIdx].overlay
    let ovTrk = findMotionTrackIdx(animator, screen.nodes[ovIdx].id)
    let prog =
      if ovTrk >= 0: animator.tracks[ovTrk].overlayProg.curVal
      else: 1.0'f32
    if ov.backdropColor.a > 0'u8 and prog > 0.002'f32:
      cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: bdW, h: bdH),
        fillColor: scaleAlpha(ov.backdropColor, prog), borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 0.0'f32))
    for i in 0 .. screen.nodes.high:
      if frame.roots[i] == ovId:
        emitSingleNode(screen, i, state, listRows, docHosts, animator, measure, frame, cmds)
  let effWinH = if viewportH > 0.0'f32: viewportH else: screen.refH1
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].kind == nkSelect and screen.nodes[i].form.open and
       isAncestorTreeVisible(frame.index, screen.nodes, i):
      let rm = frame.resolved[i]
      if rm.visible:
        emitSelectPopupDrawCmds(screen.nodes[i], rm.style, state, rm.effOpacity, measure, effWinH, cmds)

proc buildFrameDrawCmds*(screen: var ScreenIR; state: UiInputState;
                         listRows: Table[string, seq[string]];
                         measure: TextMeasurer; cmds: var seq[DrawCmd];
                         viewportW = 0.0'f32; viewportH = 0.0'f32;
                         docHosts: Table[string, DocViewHost] = initTable[string, DocViewHost]()) =
  ## Rebuilds painter's-order DrawCmds into reusable buffer cmds (backward-compatible entrypoint).
  let emptyAnim = AnimatorState()
  let ov = initOverlays(screen)
  buildFrameDrawCmds(screen, state, listRows, emptyAnim, ov, measure, cmds, viewportW, viewportH, docHosts)
