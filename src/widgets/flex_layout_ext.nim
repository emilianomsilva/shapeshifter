## Parity layout branches extracted from flex_layout.nim (Phase 2/21) to keep
## every file under the 350-line soft cap. Layer 2.5 (widgets): pure only.
## Baseline alignment (`caaBaseline` / `wkBaseline`) uses ADR-016
## `TextMetricsMeasurer` when supplied and EM proportions otherwise; `wkBaseline`
## applies its padding consistently with `baselineOf`. `wkFittedBox` scaling by
## `BoxFit` is a draw-time concern, layout keeps the child's natural size.

import std/[math, tables]
import contracts/[geometry, i18n_types, nodes, style]
import core/i18n
import ./[constraints, flex_leaf, theme, widget_types]

type
  LayoutRelFn* = proc (w: Widget; path: string; c: BoxConstraints;
                      measure: TextMeasurer; store: I18nStore;
                      bakedScreens: Table[string, ScreenIR]): LaidOutNode
  LayoutFlexFn* = proc (w: Widget; path: string; outerC: BoxConstraints;
                        isRow: bool; measure: TextMeasurer; store: I18nStore;
                        bakedScreens: Table[string, ScreenIR]): LaidOutNode

proc intrinsicSize(w: Widget; measure: TextMeasurer; store: I18nStore): Size

proc textW(measure: TextMeasurer; txt: string; fs: float32; fw: int32): float32 {.inline.} =
  if txt.len > 0: measure(txt, fs, fw) else: 0.0'f32

proc firstVisibleChild(w: Widget): int =
  result = -1
  for i in 0 .. w.children.high:
    if w.children[i].visible:
      result = i
      break

proc leafStyleOf(w: Widget): VisualStyle {.inline.} =
  if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()

proc childExtents(w: Widget; measure: TextMeasurer; store: I18nStore):
    tuple[sumW, sumH, maxW, maxH: float32; cnt: int32] =
  for ch in w.children:
    if ch.visible:
      let cs = intrinsicSize(ch, measure, store)
      result.sumW += cs.w; result.sumH += cs.h
      result.maxW = max(result.maxW, cs.w); result.maxH = max(result.maxH, cs.h)
      inc result.cnt

proc singleChildSize(w: Widget; measure: TextMeasurer; store: I18nStore): Size =
  let idx = firstVisibleChild(w)
  if idx >= 0: intrinsicSize(w.children[idx], measure, store) else: Size()

proc gapsTotal(w: Widget; cnt: int32): float32 {.inline.} =
  if cnt > 1'i32: w.gap * float32(cnt - 1'i32) else: 0.0'f32

proc intrinsicSize(w: Widget; measure: TextMeasurer; store: I18nStore): Size =
  ## Natural (unconstrained) size mirroring `flex_leaf` formulas per kind;
  ## containers combine visible-child intrinsics (row: sum widths + gaps;
  ## column: sum heights + gaps; stack/wrap: max child; padding/container:
  ## child + padding). Unknown-by-construction kinds yield `Size()`.
  if not w.visible: return Size()
  let st = leafStyleOf(w)
  let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
  let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
  let padH = st.padding.left + st.padding.right
  let padV = st.padding.top + st.padding.bottom
  let wPadH = w.padding.left + w.padding.right
  let wPadV = w.padding.top + w.padding.bottom
  case w.kind
  of wkText, wkButton, wkSelectableText:
    let tw = textW(measure, resolveWidgetLabel(w, store), fs, st.fontWeight)
    var natW = tw + padH
    if w.kind == wkButton and w.iconPaths.len > 0 and tw > 0.0'f32:
      ## AUDIT §7: account for the leading icon box + gap (mirrors flex_leaf).
      let natH0 = lh + padV
      let iconBox = min(max(0.0'f32, natH0 * 0.62'f32), 20.0'f32)
      natW += iconBox + 6.0'f32
    return Size(w: natW, h: lh + padV)
  of wkTextInput, wkTextField, wkSearchBar:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32)
  of wkCheckbox, wkRadio:
    let tw = textW(measure, resolveWidgetLabel(w, store), fs, st.fontWeight)
    return Size(w: 28.0'f32 + tw + padH, h: max(24.0'f32, lh + padV))
  of wkSelect:
    var maxOpt = 0.0'f32
    for opt in w.options:
      maxOpt = max(maxOpt, measure(opt, fs, st.fontWeight))
    return Size(w: max(120.0'f32, maxOpt + padH + 28.0'f32),
                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32)
  of wkSlider:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32)
  of wkRangeSlider:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 200.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32)
  of wkSwitch:
    let tw = textW(measure, resolveWidgetLabel(w, store), fs, st.fontWeight)
    return Size(w: 52.0'f32 + 8.0'f32 + tw + padH, h: max(28.0'f32, lh + padV))
  of wkProgress:
    return Size(w: 180.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 16.0'f32)
  of wkChip:
    let tw = textW(measure, resolveWidgetLabel(w, store), fs, st.fontWeight)
    return Size(w: tw + 24.0'f32 + padH, h: max(32.0'f32, lh + padV))
  of wkBadge:
    let tw = textW(measure, resolveWidgetLabel(w, store), fs, st.fontWeight)
    return Size(w: max(20.0'f32, tw + 12.0'f32), h: 20.0'f32)
  of wkRichText:
    var tw = 0.0'f32
    for span in w.spans:
      let stxt = if span.i18nKey.len > 0 and store.catalogs.len > 0:
                   store.resolveText(span.i18nKey, [], span.text)
                 else: span.text
      tw += textW(measure, stxt, fs, if span.bold: 700'i32 else: st.fontWeight)
    return Size(w: tw + padH, h: lh + padV)
  of wkTable:
    var sumW = 0.0'f32
    for col in w.tableSpec.columns:
      sumW += max(1.0'f32, col.width)
    let hdrH = if w.tableSpec.headerHeight > 0.0'f32: w.tableSpec.headerHeight else: 30.0'f32
    let rh = max(16.0'f32, if w.tableSpec.rowHeight > 0.0'f32: w.tableSpec.rowHeight else: 24.0'f32)
    return Size(w: if sumW > 0.0'f32: sumW else: 280.0'f32,
                h: hdrH + float32(w.tableSpec.initialRows.len) * rh)
  of wkTextArea:
    return Size(w: 280.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 120.0'f32)
  of wkDocument:
    if w.hasExplicitHeight(): return Size(w: 320.0'f32, h: w.fixedH)
    let availW = max(16.0'f32, 320.0'f32 - st.padding.left - st.padding.right)
    let contentH = docContentHeight(w, availW, measure)
    let natH = contentH + st.padding.top + st.padding.bottom
    return Size(w: 320.0'f32, h: if natH > 0.0'f32: natH else: 120.0'f32)
  of wkVirtualList:
    let rh = max(16.0'f32, w.listRowHeight)
    return Size(w: 280.0'f32, h: float32(max(1'i32, w.listItemCount)) * rh)
  of wkListView, wkGridView, wkPageView, wkCarousel:
    let rh = max(16.0'f32, w.listRowHeight)
    return Size(w: 320.0'f32, h: float32(max(1'i32, w.listItemCount)) * rh)
  of wkIcon:
    ## AUDIT §7: icons are square leaves (was grouped with lists -> 320x16).
    let s = if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32
    return Size(w: s, h: s)
  of wkIconButton:
    let s = max(48.0'f32, if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32)
    return Size(w: s, h: s)
  of wkBakedView:
    return Size(w: 300.0'f32, h: 200.0'f32) # no bakedScreens in intrinsic API
  of wkCustomViewport, wkScene2D, wkScene3D:
    return Size(w: 320.0'f32, h: 220.0'f32)
  of wkImage:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 240.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 180.0'f32)
  of wkAvatar:
    let d = if w.hasExplicitWidth(): w.fixedW elif w.hasExplicitHeight(): w.fixedH else: 40.0'f32
    return Size(w: d, h: d)
  of wkDatePicker:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 320.0'f32)
  of wkTimePicker:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                h: if w.hasExplicitHeight(): w.fixedH else: 220.0'f32)
  of wkDivider:
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: 120.0'f32,
                h: max(1.0'f32, w.fixedH))
  of wkRow, wkSegmented:
    let ex = childExtents(w, measure, store)
    return Size(w: ex.sumW + gapsTotal(w, ex.cnt) + wPadH, h: ex.maxH + wPadV)
  of wkColumn, wkStepper:
    let ex = childExtents(w, measure, store)
    return Size(w: ex.maxW + wPadH, h: ex.sumH + gapsTotal(w, ex.cnt) + wPadV)
  of wkStack, wkWrap:
    let ex = childExtents(w, measure, store)
    return Size(w: ex.maxW + wPadH, h: ex.maxH + wPadV)
  of wkPadding, wkContainer, wkAlign:
    let cs = singleChildSize(w, measure, store)
    return Size(w: cs.w + wPadH, h: cs.h + wPadV)
  of wkSizedBox:
    let cs = singleChildSize(w, measure, store)
    return Size(w: if w.hasExplicitWidth(): w.fixedW else: cs.w,
                h: if w.hasExplicitHeight(): w.fixedH else: cs.h)
  of wkExpanded, wkFlexible:
    return singleChildSize(w, measure, store)
  of wkScaffold:
    let ex = childExtents(w, measure, store)
    return Size(w: ex.maxW + wPadH, h: ex.maxH + wPadV)
  of wkConstrainedBox:
    var cs = singleChildSize(w, measure, store)
    if w.minW > 0.0'f32: cs.w = max(cs.w, w.minW)
    if w.minH > 0.0'f32: cs.h = max(cs.h, w.minH)
    if w.maxW > 0.0'f32: cs.w = min(cs.w, max(w.minW, w.maxW))
    if w.maxH > 0.0'f32: cs.h = min(cs.h, max(w.minH, w.maxH))
    if w.hasExplicitWidth(): cs.w = w.fixedW
    if w.hasExplicitHeight(): cs.h = w.fixedH
    return cs
  of wkAspectRatio:
    let cs = singleChildSize(w, measure, store)
    let ar = if w.aspect > 0.0'f32: w.aspect else: 1.0'f32
    if cs.w > 0.0'f32: return Size(w: cs.w, h: cs.w / ar)
    if cs.h > 0.0'f32: return Size(w: cs.h * ar, h: cs.h)
    return cs
  of wkOffstage:
    if w.offstage: return Size()
    return singleChildSize(w, measure, store)
  of wkPositioned, wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight, wkBaseline,
     wkFittedBox, wkFractionallySized, wkSingleChildScroll, wkGestureDetector, wkAbsorbPointer,
     wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedBuilder, wkAnimatedContainer,
     wkAnimatedOpacity, wkAnimatedSwitcher, wkNavigator, wkDialog, wkBottomSheet, wkPopupMenu,
     wkTooltip, wkAppBar, wkNavigationBar, wkNavigationRail, wkTabBar, wkTabView, wkListTile,
     wkCard, wkExpansionTile, wkSemantics, wkSnapshot:
    return singleChildSize(w, measure, store)

proc intrinsicWidth*(w: Widget; measure: TextMeasurer; store: I18nStore): float32 =
  ## Natural width of `w` under no constraints (see `intrinsicSize`), >= 0.
  max(0.0'f32, intrinsicSize(w, measure, store).w)

proc intrinsicHeight*(w: Widget; measure: TextMeasurer; store: I18nStore): float32 =
  ## Natural height of `w` under no constraints (see `intrinsicSize`), >= 0.
  max(0.0'f32, intrinsicSize(w, measure, store).h)

proc layoutParityKind*(w: Widget; path: string; aid: string; ec: BoxConstraints;
                       measure: TextMeasurer; store: I18nStore;
                       bakedScreens: Table[string, ScreenIR];
                       recurse: LayoutRelFn; flexFn: LayoutFlexFn): tuple[handled: bool, node: LaidOutNode] =
  ## Handles parity-extension kinds; returns handled=false for core kinds.
  case w.kind
  of wkConstrainedBox:
    var cc = ec
    if w.minW > 0.0'f32: cc.minW = max(cc.minW, w.minW)
    if w.maxW > 0.0'f32: cc.maxW = min(cc.maxW, w.maxW)
    if cc.maxW < cc.minW: cc.maxW = cc.minW
    if w.minH > 0.0'f32: cc.minH = max(cc.minH, w.minH)
    if w.maxH > 0.0'f32: cc.maxH = min(cc.maxH, w.maxH)
    if cc.maxH < cc.minH: cc.maxH = cc.minH
    if w.hasExplicitWidth(): cc.maxW = min(cc.maxW, w.fixedW); cc.minW = min(cc.minW, cc.maxW)
    if w.hasExplicitHeight(): cc.maxH = min(cc.maxH, w.fixedH); cc.minH = min(cc.minH, cc.maxH)
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", cc, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    let sz = constrain(ec, Size(w: cc.minW, h: cc.minH))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkAspectRatio:
    let ar = if w.aspect > 0.0'f32: w.aspect else: 1.0'f32
    var szW = if ec.isBoundedW(): ec.maxW elif ec.isBoundedH(): ec.maxH * ar else: 160.0'f32
    var szH = szW / ar
    if ec.isBoundedH() and szH > ec.maxH:
      szH = ec.maxH; szW = szH * ar
    let sz = constrain(ec, Size(w: szW, h: szH))
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", tight(sz.w, sz.h), measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkFractionallySized:
    var cc = ec
    if w.fracW >= 0.0'f32 and ec.isBoundedW():
      let tw2 = clamp(ec.maxW * w.fracW, ec.minW, ec.maxW); cc.minW = tw2; cc.maxW = tw2
    if w.fracH >= 0.0'f32 and ec.isBoundedH():
      let th2 = clamp(ec.maxH * w.fracH, ec.minH, ec.maxH); cc.minH = th2; cc.maxH = th2
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", cc, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: ch.rect.w, h: ch.rect.h), children: @[ch]))
    let sz = constrain(ec, Size(w: cc.minW, h: cc.minH))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkPositioned:
    var cc = ec
    if w.posL >= 0.0'f32 and w.posR >= 0.0'f32 and cc.isBoundedW():
      let tw2 = max(0.0'f32, cc.maxW - w.posL - w.posR); cc.minW = tw2; cc.maxW = tw2
    if w.posT >= 0.0'f32 and w.posB >= 0.0'f32 and cc.isBoundedH():
      let th2 = max(0.0'f32, cc.maxH - w.posT - w.posB); cc.minH = th2; cc.maxH = th2
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", cc, measure, store, bakedScreens)
      ch.rect.x = if w.posL >= 0.0'f32: w.posL else: 0.0'f32
      ch.rect.y = if w.posT >= 0.0'f32: w.posT else: 0.0'f32
      let szC = constrain(ec, Size(w: ch.rect.w + ch.rect.x, h: ch.rect.h + ch.rect.y))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: szC.w, h: szC.h), children: @[ch]))
    let sz = constrain(ec, Size())
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkIntrinsicWidth:
    if w.children.len > 0 and w.children[0].visible:
      let iw = intrinsicWidth(w.children[0], measure, store)
      let tw2 = if ec.isBoundedW(): clamp(iw, ec.minW, max(ec.minW, ec.maxW)) else: iw
      var ch = recurse(w.children[0], path & "_0", tightWidth(tw2, ec.maxH),
                         measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    let sz = constrain(ec, Size())
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkIntrinsicHeight:
    if w.children.len > 0 and w.children[0].visible:
      let ih = intrinsicHeight(w.children[0], measure, store)
      let th2 = if ec.isBoundedH(): clamp(ih, ec.minH, max(ec.minH, ec.maxH)) else: ih
      var ch = recurse(w.children[0], path & "_0", tightHeight(ec.maxW, th2),
                         measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    let sz = constrain(ec, Size())
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkOverflowBox:
    if w.children.len > 0 and w.children[0].visible:
      let childC = loose(if w.maxW > 0.0'f32: w.maxW else: Unbounded,
                         if w.maxH > 0.0'f32: w.maxH else: Unbounded)
      var ch = recurse(w.children[0], path & "_0", childC, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    let sz = constrain(ec, Size())
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkBaseline:
    # Baseline-aligned wrapper: applies padding to the child (matching baselineOf).
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", loose(Unbounded, Unbounded),
                         measure, store, bakedScreens)
      ch.rect.x = w.padding.left; ch.rect.y = w.padding.top
      let sz = constrain(ec, Size(w: ch.rect.w + w.padding.left + w.padding.right,
                                  h: ch.rect.h + w.padding.top + w.padding.bottom))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    let sz = constrain(ec, Size(w: w.padding.left + w.padding.right,
                                h: w.padding.top + w.padding.bottom))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkOffstage:
    if w.offstage:
      let sz = constrain(ec, Size(w: ec.minW, h: ec.minH))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", ec, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: ch.rect.w, h: ch.rect.h), children: @[ch]))
    let sz = constrain(ec, Size())
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h)))
  of wkFittedBox:
    # Layout only: child at natural size, own size = constrain(ec, child).
    # BoxFit scaling (`w.fit`) is applied at draw time, not in layout.
    if w.children.len > 0 and w.children[0].visible:
      var ch = recurse(w.children[0], path & "_0", loose(Unbounded, Unbounded),
                         measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    return (true, layoutLeaf(w, path, aid, ec, measure, store, bakedScreens))
  of wkNavigator:
    var outCh: seq[LaidOutNode] = @[]; var maxW = 0.0'f32; var maxH = 0.0'f32
    for i, ch in w.children:
      if ch.visible:
        var lc = recurse(ch, path & "_" & $i, ec, measure, store, bakedScreens)
        lc.rect.x = 0.0'f32; lc.rect.y = 0.0'f32
        maxW = max(maxW, lc.rect.w); maxH = max(maxH, lc.rect.h); outCh.add(lc)
    let sz = constrain(ec, Size(w: maxW, h: maxH))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: outCh))
  of wkSingleChildScroll, wkGestureDetector, wkAbsorbPointer,
     wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedBuilder,
     wkAnimatedContainer, wkAnimatedOpacity, wkAnimatedSwitcher,
     wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip, wkAppBar,
     wkNavigationBar, wkNavigationRail, wkTabBar, wkTabView, wkListTile,
     wkCard, wkSemantics, wkSnapshot, wkDatePicker, wkTextField,
     wkTimePicker, wkPageView, wkCarousel:
    if w.children.len > 0:
      var firstVis = -1
      for i in 0 .. w.children.high:
        if w.children[i].visible: firstVis = i; break
      if firstVis >= 0:
        var ch = recurse(w.children[firstVis], path & "_" & $firstVis, ec,
                           measure, store, bakedScreens)
        ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
        let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
        return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch]))
    return (true, layoutLeaf(w, path, aid, ec, measure, store, bakedScreens))
  of wkExpansionTile:
    var outCh: seq[LaidOutNode] = @[]; var maxW = 0.0'f32; var totH = 0.0'f32
    for i, ch in w.children:
      if ch.visible and (i == 0 or w.expandedInit):
        var lc = recurse(ch, path & "_" & $i, ec, measure, store, bakedScreens)
        lc.rect.x = 0.0'f32; lc.rect.y = totH
        maxW = max(maxW, lc.rect.w); totH += lc.rect.h; outCh.add(lc)
    let sz = constrain(ec, Size(w: maxW, h: totH))
    return (true, LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: outCh))
  of wkSegmented:
    var seg = w; seg.kind = wkRow
    return (true, flexFn(seg, path, ec, true, measure, store, bakedScreens))
  of wkStepper:
    var stp = w; stp.kind = wkColumn
    return (true, flexFn(stp, path, ec, false, measure, store, bakedScreens))
  of wkDivider, wkText, wkButton, wkTextInput, wkCheckbox, wkVirtualList, wkBakedView,
     wkCustomViewport, wkScene2D, wkScene3D, wkTable, wkTextArea, wkRichText, wkRadio,
     wkSelect, wkSlider, wkDocument, wkSwitch, wkProgress, wkRangeSlider, wkSelectableText,
     wkSearchBar, wkImage, wkAvatar, wkBadge, wkChip, wkListView, wkGridView, wkIcon, wkIconButton, wkRow,
     wkColumn, wkWrap, wkScaffold, wkExpanded, wkFlexible, wkPadding, wkContainer,
     wkAlign, wkSizedBox, wkStack:
    discard
  result.handled = false
