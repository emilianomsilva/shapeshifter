## Pure Flutter Single-Pass BoxConstraints Layout Solver (Constraints-Down / Sizes-Up / Position).
## Layer 2.5 (widgets): imports contracts/*, core/[i18n], ./[constraints, theme, widget_types], std/* ONLY.

import std/[math, tables]
import contracts/[geometry, i18n_types, nodes]
import core/i18n
import ./[constraints, flex_leaf, flex_layout_ext, widget_types]

func childFlexWeight(w: Widget): int32 {.inline.} =
  if w.flex > 0'i32: w.flex
  elif w.kind in {wkExpanded, wkFlexible}: 1'i32
  else: 0'i32

func isTightFlex(w: Widget): bool {.inline.} =
  if w.kind == wkFlexible: false
  else: w.kind == wkExpanded or w.flex > 0'i32

func clampExplicitConstraints(w: Widget; c: BoxConstraints): BoxConstraints =
  result = c
  if w.hasExplicitWidth():
    let fw = clamp(w.fixedW, c.minW, max(c.minW, c.maxW))
    result.minW = fw; result.maxW = fw
  if w.hasExplicitHeight():
    let fh = clamp(w.fixedH, c.minH, max(c.minH, c.maxH))
    result.minH = fh; result.maxH = fh

proc layoutRel*(w: Widget; path: string; c: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode

proc layoutFlex(w: Widget; path: string; outerC: BoxConstraints; isRow: bool;
                measure: TextMeasurer; store: I18nStore;
                bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let c = clampExplicitConstraints(w, outerC)
  let innerC = deflate(c, w.padding)
  let padH = w.padding.left + w.padding.right
  let padV = w.padding.top + w.padding.bottom
  let maxMain = if isRow: innerC.maxW else: innerC.maxH
  let maxCross = if isRow: innerC.maxH else: innerC.maxW
  let mainBounded = maxMain < Unbounded * 0.5'f32
  let crossBounded = maxCross < Unbounded * 0.5'f32

  var laid = newSeq[LaidOutNode](w.children.len)
  var visIndices: seq[int] = @[]
  for i, ch in w.children:
    if ch.visible: visIndices.add(i)

  var usedMain = 0.0'f32
  var maxChildCross = 0.0'f32
  var totalFlex = 0'i32
  for i in visIndices:
    let ch = w.children[i]
    let fw = childFlexWeight(ch)
    if fw > 0'i32:
      totalFlex += fw
    else:
      let cc =
        if w.crossAlign == caaStretch and crossBounded:
          (if isRow: tightHeight(Unbounded, maxCross) else: tightWidth(maxCross, Unbounded))
        else:
          (if isRow: loose(Unbounded, maxCross) else: loose(maxCross, Unbounded))
      let res = layoutRel(ch, path & "_" & $i, cc, measure, store, bakedScreens)
      laid[i] = res
      let mSz = if isRow: res.rect.w else: res.rect.h
      let xSz = if isRow: res.rect.h else: res.rect.w
      usedMain += mSz
      maxChildCross = max(maxChildCross, xSz)

  let n = visIndices.len
  let totalGaps = if n > 1: w.gap * float32(n - 1) else: 0.0'f32
  let availMain = if mainBounded: max(0.0'f32, maxMain - usedMain - totalGaps) else: 0.0'f32

  if totalFlex > 0'i32:
    for i in visIndices:
      let ch = w.children[i]
      let fw = childFlexWeight(ch)
      if fw > 0'i32:
        let share = if mainBounded: availMain * (float32(fw) / float32(totalFlex)) else: Unbounded
        let minMain = if mainBounded and isTightFlex(ch): share else: 0.0'f32
        let stretchC = w.crossAlign == caaStretch and crossBounded
        let minCross = if stretchC: maxCross else: 0.0'f32
        let cc = if isRow: BoxConstraints(minW: minMain, maxW: share, minH: minCross, maxH: maxCross)
                 else: BoxConstraints(minW: minCross, maxW: maxCross, minH: minMain, maxH: share)
        let res = layoutRel(ch, path & "_" & $i, cc, measure, store, bakedScreens)
        laid[i] = res
        let mSz = if isRow: res.rect.w else: res.rect.h
        let xSz = if isRow: res.rect.h else: res.rect.w
        usedMain += mSz
        maxChildCross = max(maxChildCross, xSz)

  let minContCross = if isRow: innerC.minH else: innerC.minW
  if w.crossAlign == caaStretch and not crossBounded and n > 0:
    let targetCross = max(minContCross, maxChildCross)
    for i in visIndices:
      let mSz = if isRow: laid[i].rect.w else: laid[i].rect.h
      let cc = if isRow: tight(mSz, targetCross) else: tight(targetCross, mSz)
      laid[i] = layoutRel(w.children[i], path & "_" & $i, cc, measure, store, bakedScreens)
    maxChildCross = targetCross

  let rawMain = usedMain + totalGaps
  let contSize = constrain(c, Size(
    w: (if isRow: rawMain else: max(minContCross, maxChildCross)) + padH,
    h: (if isRow: max(minContCross, maxChildCross) else: rawMain) + padV
  ))
  let innerMain = max(0.0'f32, (if isRow: contSize.w - padH else: contSize.h - padV))
  let innerCross = max(0.0'f32, (if isRow: contSize.h - padV else: contSize.w - padH))
  let leftover = max(0.0'f32, innerMain - rawMain)

  var cursor = 0.0'f32
  var extraGap = 0.0'f32
  case w.mainAlign
  of maaStart: cursor = 0.0'f32
  of maaCenter: cursor = leftover * 0.5'f32
  of maaEnd: cursor = leftover
  of maaSpaceBetween:
    if n > 1: extraGap = leftover / float32(n - 1)
  of maaSpaceAround:
    if n > 0:
      let step = leftover / float32(n)
      cursor = step * 0.5'f32; extraGap = step
  of maaSpaceEvenly:
    if n > 0:
      let step = leftover / float32(n + 1)
      cursor = step; extraGap = step

  ## AUDIT §7: baseline alignment (rows only) via flex_leaf.baselineOf.
  var rowBaselines: seq[float32] = @[]
  var maxBase = 0.0'f32
  if isRow and w.crossAlign == caaBaseline:
    rowBaselines.setLen(laid.len)
    for i in visIndices:
      rowBaselines[i] = baselineOf(laid[i].widget, laid[i].rect.h, store)
      maxBase = max(maxBase, rowBaselines[i])

  var outChildren = newSeqOfCap[LaidOutNode](n)
  for idxPos, i in visIndices:
    var ch = laid[i]
    let mSz = if isRow: ch.rect.w else: ch.rect.h
    let xSz = if isRow: ch.rect.h else: ch.rect.w
    let crossOff =
      case w.crossAlign
      of caaStart, caaStretch: 0.0'f32
      of caaBaseline: (if rowBaselines.len > 0: maxBase - rowBaselines[i] else: 0.0'f32)
      of caaCenter: (innerCross - xSz) * 0.5'f32
      of caaEnd: innerCross - xSz
    ch.rect.x = w.padding.left + (if isRow: cursor else: crossOff)
    ch.rect.y = w.padding.top + (if isRow: crossOff else: cursor)
    cursor += mSz + (if idxPos + 1 < n: w.gap + extraGap else: 0.0'f32)
    outChildren.add(ch)

  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: contSize.w, h: contSize.h),
              children: outChildren)

proc layoutScaffold(w: Widget; path: string; outerC: BoxConstraints; measure: TextMeasurer;
                    store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let c = clampExplicitConstraints(w, outerC)
  let totalW = if c.isBoundedW(): c.maxW else: max(c.minW, 1000.0'f32)
  let totalH = if c.isBoundedH(): c.maxH else: max(c.minH, 700.0'f32)
  let innerW = max(0.0'f32, totalW - w.padding.left - w.padding.right)
  let innerH = max(0.0'f32, totalH - w.padding.top - w.padding.bottom)
  let padL = w.padding.left; let padT = w.padding.top
  var slots = w.children
  while slots.len < 4: slots.add(Widget(visible: false))
  var outChildren: seq[LaidOutNode] = @[]
  var topH = 0.0'f32; var botH = 0.0'f32
  if slots[0].visible:
    var topN = layoutRel(slots[0], path & "_top", tightWidth(innerW, innerH), measure, store, bakedScreens)
    topN.rect.x = padL; topN.rect.y = padT
    topH = topN.rect.h; outChildren.add(topN)
  var statusN: LaidOutNode; var hasStatus = false
  if slots[3].visible:
    statusN = layoutRel(slots[3], path & "_status", tightWidth(innerW, max(0.0'f32, innerH - topH)),
                        measure, store, bakedScreens)
    botH = min(statusN.rect.h, max(0.0'f32, innerH - topH)); hasStatus = true
  let midH = max(0.0'f32, innerH - topH - botH)
  var sideW = 0.0'f32
  if slots[1].visible:
    var sideN = layoutRel(slots[1], path & "_side", tightHeight(innerW, midH), measure, store, bakedScreens)
    sideN.rect.x = padL; sideN.rect.y = padT + topH
    sideW = min(sideN.rect.w, innerW); outChildren.add(sideN)
  if slots[2].visible:
    let bodyW = max(0.0'f32, innerW - sideW)
    var bodyN = layoutRel(slots[2], path & "_body", tight(bodyW, midH), measure, store, bakedScreens)
    bodyN.rect.x = padL + sideW; bodyN.rect.y = padT + topH
    outChildren.add(bodyN)
  if hasStatus:
    statusN.rect.x = padL; statusN.rect.y = padT + max(topH, innerH - botH)
    outChildren.add(statusN)
  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: totalW, h: totalH),
              children: outChildren)

proc layoutWrap(w: Widget; path: string; outerC: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  ## Greedy flow layout (Phase 17, docs/13 §5.2): children fill lines along the
  ## main (horizontal) axis, wrapping when the next child would exceed the
  ## bounded inner width. Unbounded width never wraps (single line).
  let c = clampExplicitConstraints(w, outerC)
  let innerC = deflate(c, w.padding)
  let padH = w.padding.left + w.padding.right
  let padV = w.padding.top + w.padding.bottom
  let boundedW = innerC.isBoundedW()
  let maxMain = innerC.maxW
  let childC = loose(innerC.maxW, innerC.maxH)
  var laid: seq[LaidOutNode] = @[]
  for i, ch in w.children:
    if ch.visible:
      laid.add(layoutRel(ch, path & "_" & $i, childC, measure, store, bakedScreens))
  var lines: seq[seq[int]] = @[]
  var lineMains: seq[float32] = @[]
  var lineCrosses: seq[float32] = @[]
  for idx in 0 ..< laid.len:
    let cw = laid[idx].rect.w
    if lines.len == 0 or lines[^1].len == 0:
      if lines.len == 0:
        lines.add(@[]); lineMains.add(0.0'f32); lineCrosses.add(0.0'f32)
    elif boundedW and lineMains[^1] + w.gap + cw > maxMain + 0.01'f32:
      lines.add(@[]); lineMains.add(0.0'f32); lineCrosses.add(0.0'f32)
    if lines[^1].len > 0:
      lineMains[^1] += w.gap
    lineMains[^1] += cw
    lineCrosses[^1] = max(lineCrosses[^1], laid[idx].rect.h)
    lines[^1].add(idx)
  var maxLineMain = 0.0'f32
  var totalCross = 0.0'f32
  for li in 0 ..< lines.len:
    maxLineMain = max(maxLineMain, lineMains[li])
    totalCross += lineCrosses[li] + (if li > 0: w.gap else: 0.0'f32)
  let natW = if boundedW: min(maxMain, maxLineMain) else: maxLineMain
  let contSize = constrain(c, Size(w: natW + padH, h: totalCross + padV))
  let innerMain = max(0.0'f32, contSize.w - padH)
  var lineY = w.padding.top
  for li in 0 ..< lines.len:
    let n = lines[li].len
    let leftover = max(0.0'f32, innerMain - lineMains[li])
    var cursor = 0.0'f32
    var extraGap = 0.0'f32
    case w.mainAlign
    of maaStart: cursor = 0.0'f32
    of maaCenter: cursor = leftover * 0.5'f32
    of maaEnd: cursor = leftover
    of maaSpaceBetween:
      if n > 1: extraGap = leftover / float32(n - 1)
    of maaSpaceAround:
      if n > 0:
        let step = leftover / float32(n)
        cursor = step * 0.5'f32; extraGap = step
    of maaSpaceEvenly:
      if n > 0:
        let step = leftover / float32(n + 1)
        cursor = step; extraGap = step
    var lineMaxBase = 0.0'f32
    if w.crossAlign == caaBaseline:
      for idx in lines[li]:
        lineMaxBase = max(lineMaxBase, baselineOf(laid[idx].widget, laid[idx].rect.h, store))
    for pos, idx in lines[li]:
      let crossOff =
        case w.crossAlign
        of caaStart, caaStretch: 0.0'f32
        of caaBaseline: lineMaxBase - baselineOf(laid[idx].widget, laid[idx].rect.h, store)
        of caaCenter: (lineCrosses[li] - laid[idx].rect.h) * 0.5'f32
        of caaEnd: lineCrosses[li] - laid[idx].rect.h
      laid[idx].rect.x = w.padding.left + cursor
      laid[idx].rect.y = lineY + crossOff
      cursor += laid[idx].rect.w + (if pos + 1 < n: w.gap + extraGap else: 0.0'f32)
    lineY += lineCrosses[li] + w.gap
  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: contSize.w, h: contSize.h),
              children: laid)

proc layoutRel*(w: Widget; path: string; c: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let ec = clampExplicitConstraints(w, c)
  let aid = if w.id.len > 0: w.id else: path
  if not w.visible:
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: ec.minW, h: ec.minH))

  let parity = layoutParityKind(w, path, aid, ec, measure, store, bakedScreens,
                                  layoutRel, layoutFlex)
  if parity.handled: return parity.node
  case w.kind
  of wkRow: return layoutFlex(w, path, ec, true, measure, store, bakedScreens)
  of wkColumn: return layoutFlex(w, path, ec, false, measure, store, bakedScreens)
  of wkWrap: return layoutWrap(w, path, ec, measure, store, bakedScreens)
  of wkScaffold: return layoutScaffold(w, path, ec, measure, store, bakedScreens)
  of wkExpanded, wkFlexible:
    if w.children.len > 0:
      var ch = layoutRel(w.children[0], path & "_0", ec, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size())
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkPadding, wkContainer:
    let pad = w.padding
    let innerC = deflate(ec, pad)
    let padH = pad.left + pad.right; let padV = pad.top + pad.bottom
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", innerC, measure, store, bakedScreens)
      ch.rect.x = pad.left; ch.rect.y = pad.top
      let sz = constrain(ec, Size(w: ch.rect.w + padH, h: ch.rect.h + padV))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let defW = if w.hasExplicitWidth(): w.fixedW else: padH
    let defH = if w.hasExplicitHeight(): w.fixedH else: padV
    let sz = constrain(ec, Size(w: defW, h: defH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkAlign:
    let innerC = deflate(ec, w.padding)
    let padH = w.padding.left + w.padding.right; let padV = w.padding.top + w.padding.bottom
    let outerW = if innerC.isBoundedW(): innerC.maxW else: innerC.minW
    let outerH = if innerC.isBoundedH(): innerC.maxH else: innerC.minH
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", loose(innerC.maxW, innerC.maxH), measure, store, bakedScreens)
      let cw = if innerC.isBoundedW(): max(outerW, ch.rect.w) else: max(innerC.minW, ch.rect.w)
      let chH = if innerC.isBoundedH(): max(outerH, ch.rect.h) else: max(innerC.minH, ch.rect.h)
      let sz = constrain(ec, Size(w: cw + padH, h: chH + padV))
      let avW = max(0.0'f32, sz.w - padH); let avH = max(0.0'f32, sz.h - padV)
      ch.rect.x = w.padding.left + clamp(w.alignX, 0.0'f32, 1.0'f32) * max(0.0'f32, avW - ch.rect.w)
      ch.rect.y = w.padding.top + clamp(w.alignY, 0.0'f32, 1.0'f32) * max(0.0'f32, avH - ch.rect.h)
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size(w: outerW + padH, h: outerH + padV))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkSizedBox:
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", ec, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 0.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 0.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkStack:
    let innerC = deflate(ec, w.padding)
    let looseC = loose(innerC.maxW, innerC.maxH)
    var outCh: seq[LaidOutNode] = @[]
    var maxW = 0.0'f32; var maxH = 0.0'f32
    for i, ch in w.children:
      if not ch.visible: continue
      var cc2 = looseC
      if ch.kind == wkPositioned:
        if ch.posL >= 0.0'f32 and ch.posR >= 0.0'f32 and innerC.isBoundedW():
          let tw3 = max(0.0'f32, innerC.maxW - ch.posL - ch.posR)
          cc2.minW = tw3; cc2.maxW = tw3
        if ch.posT >= 0.0'f32 and ch.posB >= 0.0'f32 and innerC.isBoundedH():
          let th3 = max(0.0'f32, innerC.maxH - ch.posT - ch.posB)
          cc2.minH = th3; cc2.maxH = th3
      let lc = layoutRel(ch, path & "_" & $i, cc2, measure, store, bakedScreens)
      maxW = max(maxW, lc.rect.w); maxH = max(maxH, lc.rect.h)
      outCh.add(lc)
    let sz = constrain(ec, Size(w: maxW + w.padding.left + w.padding.right,
                                h: maxH + w.padding.top + w.padding.bottom))
    let availW = max(0.0'f32, sz.w - w.padding.left - w.padding.right)
    let availH = max(0.0'f32, sz.h - w.padding.top - w.padding.bottom)
    for j in 0 .. outCh.high:
      ## AUDIT §7: index the laid-out child (visible only), not w.children —
      ## an invisible earlier sibling used to shift every Positioned rect.
      let cw2 = outCh[j].widget
      if cw2.kind == wkPositioned:
        outCh[j].rect.x = w.padding.left + (if cw2.posL >= 0.0'f32: cw2.posL
          elif cw2.posR >= 0.0'f32: max(0.0'f32, availW - cw2.posR - outCh[j].rect.w) else: 0.0'f32)
        outCh[j].rect.y = w.padding.top + (if cw2.posT >= 0.0'f32: cw2.posT
          elif cw2.posB >= 0.0'f32: max(0.0'f32, availH - cw2.posB - outCh[j].rect.h) else: 0.0'f32)
      else:
        outCh[j].rect.x = w.padding.left + clamp(w.alignX, 0.0'f32, 1.0'f32) * max(0.0'f32, availW - outCh[j].rect.w)
        outCh[j].rect.y = w.padding.top + clamp(w.alignY, 0.0'f32, 1.0'f32) * max(0.0'f32, availH - outCh[j].rect.h)
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: outCh)
  of wkPositioned, wkConstrainedBox, wkAspectRatio, wkFittedBox,
     wkFractionallySized, wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight,
     wkOffstage, wkBaseline, wkSingleChildScroll, wkGestureDetector,
     wkAbsorbPointer, wkIgnorePointer, wkMouseRegion, wkFocusScope,
     wkAnimatedBuilder, wkAnimatedContainer, wkAnimatedOpacity,
     wkAnimatedSwitcher, wkNavigator, wkDialog, wkBottomSheet, wkPopupMenu,
     wkTooltip, wkAppBar, wkNavigationBar, wkNavigationRail, wkTabBar,
     wkTabView, wkListTile, wkCard, wkExpansionTile, wkSegmented, wkStepper,
     wkDatePicker, wkTimePicker, wkSemantics, wkSnapshot:
    return layoutLeaf(w, path, aid, ec, measure, store, bakedScreens)
  of wkDivider, wkText, wkButton, wkTextInput, wkCheckbox, wkVirtualList,
     wkBakedView, wkCustomViewport, wkScene2D, wkScene3D,
     wkTable, wkTextArea, wkRichText, wkRadio, wkSelect, wkSlider, wkDocument,
     wkSwitch, wkProgress, wkRangeSlider, wkSelectableText, wkTextField,
     wkSearchBar, wkImage, wkAvatar, wkBadge, wkChip,
     wkListView, wkGridView, wkPageView, wkCarousel, wkIcon, wkIconButton:
    return layoutLeaf(w, path, aid, ec, measure, store, bakedScreens)
proc shiftAbsoluteRects(ln: var LaidOutNode; offX, offY: float32) =
  ln.rect.x += offX; ln.rect.y += offY
  for i in 0 .. ln.children.high:
    shiftAbsoluteRects(ln.children[i], ln.rect.x, ln.rect.y)

proc layoutWidgetTree*(root: Widget; rootConstraints: BoxConstraints; measure: TextMeasurer;
                       store = initI18nStore();
                       bakedScreens = initTable[string, ScreenIR]();
                       rootPath = "__w";
                       metrics: TextMetricsMeasurer = nil;
                       retained: ptr RetainedStateStore = nil;
                       direction: LayoutDirection = ldLtr): LaidOutNode =
  ## Runs Flutter 3-pass layout from rootConstraints and resolves window-space Rects.
  ## `metrics` (ADR-016) enables true caaBaseline alignment; nil uses the EM
  ## fallback. `retained`/`direction` let `wkDocument` reuse its retained host
  ## layout during intrinsic sizing (WF-13).
  let prevMetrics = currentTextMetrics
  let prevRetained = currentRetainedStore
  let prevDir = currentDocDirection
  currentTextMetrics = metrics
  currentRetainedStore = retained
  currentDocDirection = direction
  defer:
    currentTextMetrics = prevMetrics
    currentRetainedStore = prevRetained
    currentDocDirection = prevDir
  result = layoutRel(root, rootPath, rootConstraints, measure, store, bakedScreens)
  shiftAbsoluteRects(result, 0.0'f32, 0.0'f32)
