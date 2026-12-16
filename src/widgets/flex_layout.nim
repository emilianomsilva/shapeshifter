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

include ./flex_layout_sections_inc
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
     wkTable, wkTextArea, wkRichText, wkRadio, wkSelect, wkSlider, wkDocument, wkTerminal,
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
