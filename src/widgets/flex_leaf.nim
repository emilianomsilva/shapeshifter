## Leaf Widget Layout (intrinsic sizing for non-container kinds).
## Layer 2.5 (widgets): imports contracts/*, core/[i18n, multiline_text],
## ./[constraints, flex_leaf_sizing, widget_types] ONLY. Extracted from
## flex_layout.nim in Phase 16 so new leaf forms/table widgets stay under the
## 350-line file cap; natural sizing lives in flex_leaf_sizing.nim (CL-01).

import std/tables
import contracts/[geometry, i18n_types, nodes]
import core/[i18n, multiline_text]
import ./[constraints, flex_leaf_sizing, widget_types]

export flex_leaf_sizing.resolveWidgetLabel, flex_leaf_sizing.resolveWidgetPlaceholder,
       flex_leaf_sizing.currentTextMetrics, flex_leaf_sizing.currentRetainedStore,
       flex_leaf_sizing.currentDocDirection, flex_leaf_sizing.docContentHeight

type
  LaidOutNode* = object
    autoId*: string
    widget*: Widget
    rect*: Rect
    resolvedText*: string
    resolvedPlaceholder*: string
    children*: seq[LaidOutNode]

proc baselineOf*(w: Widget; childH: float32; store: I18nStore): float32 =
  ## Distance from the child's top edge to its text baseline (AUDIT §7:
  ## caaBaseline was silently top-aligned). Matches draw centering:
  ## line box centered in the rect, baseline at (lh-(asc-desc))/2 + asc.
  if w.kind == wkBaseline and w.children.len > 0:
    return w.padding.top + baselineOf(w.children[0],
               max(0.0'f32, childH - w.padding.top - w.padding.bottom), store)
  let st = leafStyleOf(w)
  let fs = leafFontSize(st)
  let lh = leafLineHeight(st, fs)
  var asc = 0.97'f32 * fs
  var desc = -0.24'f32 * fs
  if currentTextMetrics != nil:
    let m = currentTextMetrics(resolveWidgetLabel(w, store), fs, st.fontWeight, st.monospace)
    if m.ascent > 0.01'f32:
      asc = m.ascent; desc = m.descent
  result = (childH - lh) * 0.5'f32 + (lh - (asc - desc)) * 0.5'f32 + asc

proc leafNode(w: Widget; aid: string; sz: Size; resolvedText = "";
              resolvedPlaceholder = ""): LaidOutNode {.inline.} =
  LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h),
              resolvedText: resolvedText, resolvedPlaceholder: resolvedPlaceholder)

proc layoutLeaf*(w: Widget; path: string; aid: string; ec: BoxConstraints; measure: TextMeasurer;
                 store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  ## Intrinsic-size layout for leaf kinds (no child recursion). Caller handles
  ## container kinds and visibility; `ec` is already explicit-size clamped.
  discard path
  case w.kind
  of wkDivider:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkText, wkSelectableText:
    let info = leafTextInfo(w, measure, store)
    if w.wrapText and ec.isBoundedW() and info.txt.len > 0:
      let availW = max(8.0'f32, ec.maxW - info.padH)
      let lines = wrapTextLines(info.txt, availW, info.fs, info.st.fontWeight, true, measure)
      let natH = float32(max(1, lines.len)) * info.lh + info.padV
      let sz = constrain(ec, Size(w: ec.maxW, h: natH))
      return leafNode(w, aid, sz, resolvedText = info.txt)
    let sz = constrain(ec, info.base)
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkButton:
    let info = leafTextInfo(w, measure, store)
    var sz = constrain(ec, info.base)
    if w.iconPaths.len > 0 and info.txt.len > 0:
      let iconBox = min(max(0.0'f32, sz.h * 0.62'f32), 20.0'f32)
      sz = constrain(ec, Size(w: sz.w + iconBox + 6.0'f32, h: info.base.h))
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkTextInput, wkTextField, wkSearchBar:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    let ph = resolveWidgetPlaceholder(w, store)
    return leafNode(w, aid, sz, resolvedText = w.text, resolvedPlaceholder = ph)
  of wkCheckbox, wkRadio:
    let info = leafTextInfo(w, measure, store)
    let sz = constrain(ec, leafNaturalLabeled(w, info))
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkVirtualList:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    if ec.isBoundedH(): nat.h = ec.maxH
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkBakedView:
    var nat = leafNaturalSize(w, measure, store)
    if w.bakedScreenId in bakedScreens:
      let bs = bakedScreens[w.bakedScreenId]
      nat.w = bs.refW1; nat.h = bs.refH1
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkCustomViewport, wkScene2D, wkScene3D:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    if ec.isBoundedH(): nat.h = ec.maxH
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkSelect:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz)
  of wkSlider, wkRangeSlider:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz)
  of wkTextArea:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    let sz = constrain(ec, nat)
    let ph = resolveWidgetPlaceholder(w, store)
    return leafNode(w, aid, sz, resolvedText = w.text, resolvedPlaceholder = ph)
  of wkDocument:
    # Natural height reuses the retained host layout when present (WF-13).
    let stD = leafStyleOf(w)
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    var natH = if w.hasExplicitHeight(): w.fixedH
               elif ec.isBoundedH(): ec.maxH
               else: 0.0'f32
    if natH <= 0.0'f32 and w.docBlocks.len > 0:
      let availW = max(16.0'f32, natW - stD.padding.left - stD.padding.right)
      natH = docContentHeight(w, availW, measure) + stD.padding.top + stD.padding.bottom
    if natH <= 0.0'f32: natH = 120.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return leafNode(w, aid, sz)
  of wkTerminal:
    # Fill bounded constraints; otherwise the natural 640x400 terminal size.
    let natW = if ec.isBoundedW(): ec.maxW
               elif w.hasExplicitWidth(): w.fixedW else: 640.0'f32
    let natH = if ec.isBoundedH(): ec.maxH
               elif w.hasExplicitHeight(): w.fixedH else: 400.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return leafNode(w, aid, sz)
  of wkRichText:
    let info = richTextInfo(w, measure, store)
    var natW = info.size.w
    var natH = info.size.h
    if ec.isBoundedW() and info.tw > 0.0'f32:
      let availW = max(8.0'f32, ec.maxW - info.padH)
      if info.tw > availW:
        let lines = wrapTextLines(info.joined, availW, info.fs, info.st.fontWeight, true, measure)
        natH = float32(max(1, lines.len)) * info.lh + info.padV
        natW = ec.maxW
    let sz = constrain(ec, Size(w: natW, h: natH))
    return leafNode(w, aid, sz, resolvedText = w.text)
  of wkTable:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkIcon:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz)
  of wkIconButton:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz, resolvedText = resolveWidgetLabel(w, store))
  of wkSwitch:
    let info = leafTextInfo(w, measure, store)
    let sz = constrain(ec, leafNaturalLabeled(w, info))
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkProgress:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkImage:
    var nat = leafNaturalSize(w, measure, store)
    if not w.hasExplicitWidth() and ec.isBoundedW():
      nat.w = min(ec.maxW, nat.w)
    if not w.hasExplicitHeight() and ec.isBoundedH():
      nat.h = min(ec.maxH, nat.h)
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkAvatar:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz, resolvedText = resolveWidgetLabel(w, store))
  of wkBadge:
    let info = leafTextInfo(w, measure, store)
    let sz = constrain(ec, leafNaturalLabeled(w, info))
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkChip:
    let info = leafTextInfo(w, measure, store)
    let sz = constrain(ec, leafNaturalLabeled(w, info))
    return leafNode(w, aid, sz, resolvedText = info.txt)
  of wkDatePicker, wkTimePicker:
    let sz = constrain(ec, leafNaturalSize(w, measure, store))
    return leafNode(w, aid, sz)
  of wkListView, wkGridView, wkPageView, wkCarousel:
    var nat = leafNaturalSize(w, measure, store)
    if ec.isBoundedW(): nat.w = ec.maxW
    if ec.isBoundedH(): nat.h = ec.maxH
    let sz = constrain(ec, nat)
    return leafNode(w, aid, sz)
  of wkRow, wkColumn, wkStack, wkExpanded, wkFlexible, wkPadding, wkAlign,
     wkSizedBox, wkContainer, wkScaffold, wkWrap, wkPositioned,
     wkConstrainedBox, wkAspectRatio, wkFittedBox, wkFractionallySized,
     wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight, wkOffstage,
     wkBaseline, wkSingleChildScroll, wkGestureDetector, wkAbsorbPointer,
     wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedBuilder,
     wkAnimatedContainer, wkAnimatedOpacity, wkAnimatedSwitcher, wkNavigator,
     wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip, wkAppBar,
     wkNavigationBar, wkNavigationRail, wkTabBar, wkTabView, wkListTile,
     wkCard, wkExpansionTile, wkSegmented, wkStepper, wkSemantics, wkSnapshot:
    # Container kinds are laid out by flex_layout.layoutRel, never here.
    let sz = constrain(ec, Size())
    return leafNode(w, aid, sz)
