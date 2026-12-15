## Leaf Widget Layout (intrinsic sizing for non-container kinds).
## Layer 2.5 (widgets): imports contracts/*, core/[i18n], ./[constraints, theme, widget_types] ONLY.
## Extracted from flex_layout.nim in Phase 16 so new leaf forms/table widgets
## stay under the 350-line file cap.

import std/[math, tables]
import contracts/[geometry, i18n_types, nodes, style, widget_types]
import core/[document_view, i18n, multiline_text]
import ./[constraints, theme, widget_types]

type
  LaidOutNode* = object
    autoId*: string
    widget*: Widget
    rect*: Rect
    resolvedText*: string
    resolvedPlaceholder*: string
    children*: seq[LaidOutNode]

var argsScratch {.threadvar.}: seq[(string, string)]
var richJoinedScratch {.threadvar.}: string

proc resolveWidgetText(key, fallback: string; args: Table[string, string];
                       store: I18nStore): string =
  if key.len == 0 or store.catalogs.len == 0: return fallback
  if args.len == 0: return store.resolveText(key, [], fallback)
  argsScratch.setLen(0)
  for k, v in args.pairs: argsScratch.add((k, v))
  result = store.resolveText(key, argsScratch, fallback)

proc resolveWidgetLabel*(w: Widget; store: I18nStore): string =
  resolveWidgetText(w.i18nKey, w.text, w.i18nArgs, store)

proc resolveWidgetPlaceholder*(w: Widget; store: I18nStore): string =
  resolveWidgetText(w.placeholderI18nKey, w.placeholder, w.i18nArgs, store)

var currentTextMetrics*: TextMetricsMeasurer = nil
  ## Set by layoutWidgetTree for the duration of one layout pass (ADR-016);
  ## nil => baselineOf falls back to Inter-like EM proportions.
var currentRetainedStore*: ptr RetainedStateStore = nil
  ## Optional retained store during layout so `wkDocument` reuses its cached
  ## host layout instead of recomputing a throwaway DocViewState (WF-13).
var currentDocDirection*: LayoutDirection = ldLtr
  ## Active scope direction for retained document layout during one pass.

type
  DocHeightKey = object
    id: string
    blocksVersion, styleKey: int32
    width: float32
    dir: LayoutDirection
    procPtr, envPtr: uint

const DocHeightCap = 64
var docHeightCache {.threadvar.}: Table[DocHeightKey, float32]
var docHeightOrder {.threadvar.}: seq[DocHeightKey]
var docHeightHead {.threadvar.}: int
var docHeightInit {.threadvar.}: bool

proc docHeightCacheGet(key: DocHeightKey; hit: var bool): float32 =
  if not docHeightInit:
    docHeightCache = initTable[DocHeightKey, float32]()
    docHeightOrder = @[]
    docHeightHead = 0
    docHeightInit = true
  docHeightCache.withValue(key, v):
    hit = true
    result = v[]

proc docHeightCachePut(key: DocHeightKey; h: float32) =
  if docHeightOrder.len < DocHeightCap:
    docHeightOrder.add(key)
  else:
    docHeightCache.del(docHeightOrder[docHeightHead])
    docHeightOrder[docHeightHead] = key
    docHeightHead = (docHeightHead + 1) mod DocHeightCap
  docHeightCache[key] = h

proc docContentHeight*(w: Widget; contentWidth: float32; measure: TextMeasurer): float32 =
  ## Natural document content height, reusing the retained DocViewHost view and
  ## a bounded (props,width,dir) height cache so intrinsic probing at another
  ## width never thrashes the retained host layout.
  let cw = max(16.0'f32, contentWidth)
  if currentRetainedStore != nil and w.id.len > 0 and w.id in currentRetainedStore[]:
    let st = addr currentRetainedStore[][w.id]
    if st[].docHost == nil:
      st[].docHost = DocViewHost()
    let host = st[].docHost
    if not st[].hasDocInit or host.blocksVersion != w.docBlocksVersion or
       host.styleKey != w.docStyleKey or (host.blocks.len == 0 and w.docBlocks.len > 0):
      host.blocks = w.docBlocks
      host.styles = w.docStyles
      host.blocksVersion = w.docBlocksVersion
      host.styleKey = w.docStyleKey
      host.hover = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
      st[].hasDocInit = true
    let key = DocHeightKey(id: w.id, blocksVersion: host.blocksVersion,
      styleKey: host.styleKey, width: cw, dir: currentDocDirection,
      procPtr: cast[uint](rawProc(measure)), envPtr: cast[uint](rawEnv(measure)))
    var hit = false
    let cached = docHeightCacheGet(key, hit)
    if hit:
      return cached
    discard ensureDocLayout(host.view, host.blocks, cw, host.styles, currentDocDirection,
                            host.blocksVersion, host.styleKey, measure)
    let h = host.view.totalHeight
    docHeightCachePut(key, h)
    return h
  var tmp = DocViewState()
  discard ensureDocLayout(tmp, w.docBlocks, cw, w.docStyles, currentDocDirection,
                          w.docBlocksVersion, w.docStyleKey, measure)
  result = tmp.totalHeight

proc baselineOf*(w: Widget; childH: float32; store: I18nStore): float32 =
  ## Distance from the child's top edge to its text baseline (AUDIT §7:
  ## caaBaseline was silently top-aligned). Matches draw centering:
  ## line box centered in the rect, baseline at (lh-(asc-desc))/2 + asc.
  if w.kind == wkBaseline and w.children.len > 0:
    return w.padding.top + baselineOf(w.children[0],
               max(0.0'f32, childH - w.padding.top - w.padding.bottom), store)
  let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
  let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
  let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
  var asc = 0.97'f32 * fs
  var desc = -0.24'f32 * fs
  if currentTextMetrics != nil:
    let m = currentTextMetrics(resolveWidgetLabel(w, store), fs, st.fontWeight, st.monospace)
    if m.ascent > 0.01'f32:
      asc = m.ascent; desc = m.descent
  result = (childH - lh) * 0.5'f32 + (lh - (asc - desc)) * 0.5'f32 + asc

proc layoutLeaf*(w: Widget; path: string; aid: string; ec: BoxConstraints; measure: TextMeasurer;
                 store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  ## Intrinsic-size layout for leaf kinds (no child recursion). Caller handles
  ## container kinds and visibility; `ec` is already explicit-size clamped.
  case w.kind
  of wkDivider:
    let dw = if ec.isBoundedW(): ec.maxW else: 120.0'f32
    let sz = constrain(ec, Size(w: dw, h: max(1.0'f32, w.fixedH)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkText, wkButton, wkSelectableText:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    if w.kind in {wkText, wkSelectableText} and w.wrapText and ec.isBoundedW() and txt.len > 0:
      let padH = st.padding.left + st.padding.right
      let availW = max(8.0'f32, ec.maxW - padH)
      let lines = wrapTextLines(txt, availW, fs, st.fontWeight, true, measure)
      let natH = float32(max(1, lines.len)) * lh + st.padding.top + st.padding.bottom
      let sz = constrain(ec, Size(w: ec.maxW, h: natH))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let natH = lh + st.padding.top + st.padding.bottom
    var sz = constrain(ec, Size(w: tw + st.padding.left + st.padding.right, h: natH))
    if w.kind == wkButton and w.iconPaths.len > 0 and txt.len > 0:
      let iconBox = min(max(0.0'f32, sz.h * 0.62'f32), 20.0'f32)
      sz = constrain(ec, Size(w: sz.w + iconBox + 6.0'f32, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkTextInput, wkTextField, wkSearchBar:
    let ph = resolveWidgetPlaceholder(w, store)
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text, resolvedPlaceholder: ph)
  of wkCheckbox:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let sz = constrain(ec, Size(w: 28.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(24.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkVirtualList:
    let rh = max(16.0'f32, w.listRowHeight)
    let natW = if ec.isBoundedW(): ec.maxW else: 280.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: float32(max(1'i32, w.listItemCount)) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkBakedView:
    var natW = 300.0'f32; var natH = 200.0'f32
    if w.bakedScreenId in bakedScreens:
      let bs = bakedScreens[w.bakedScreenId]
      natW = bs.refW1; natH = bs.refH1
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkCustomViewport, wkScene2D, wkScene3D:
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: 220.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRadio:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let sz = constrain(ec, Size(w: 28.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(24.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkSelect:
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    var maxOpt = 0.0'f32
    for opt in w.options:
      maxOpt = max(maxOpt, measure(opt, fs, st.fontWeight))
    let natW = max(120.0'f32, maxOpt + st.padding.left + st.padding.right + 28.0'f32)
    let sz = constrain(ec, Size(w: natW,
                                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkSlider:
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkTextArea:
    let ph = resolveWidgetPlaceholder(w, store)
    let natW = if ec.isBoundedW(): ec.maxW else: 280.0'f32
    let sz = constrain(ec, Size(w: natW,
                                h: if w.hasExplicitHeight(): w.fixedH else: 120.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text, resolvedPlaceholder: ph)
  of wkDocument:
    # Natural height reuses the retained host layout when present (WF-13).
    let stD = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    var natH = if w.hasExplicitHeight(): w.fixedH elif ec.isBoundedH(): ec.maxH else: 0.0'f32
    if natH <= 0.0'f32 and w.docBlocks.len > 0:
      let availW = max(16.0'f32, natW - stD.padding.left - stD.padding.right)
      natH = docContentHeight(w, availW, measure) + stD.padding.top + stD.padding.bottom
    if natH <= 0.0'f32: natH = 120.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRichText:
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    var tw = 0.0'f32
    richJoinedScratch.setLen(0)
    for span in w.spans:
      let stxt = if span.i18nKey.len > 0 and store.catalogs.len > 0:
                   store.resolveText(span.i18nKey, [], span.text)
                 else: span.text
      let wt = if span.bold: 700'i32 else: st.fontWeight
      tw += measure(stxt, fs, wt)
      richJoinedScratch.add(stxt)
    var natH = lh + st.padding.top + st.padding.bottom
    var natW = tw + st.padding.left + st.padding.right
    if ec.isBoundedW() and tw > 0.0'f32:
      ## AUDIT §7: multi-line rich text wraps (was measured single-line only,
      ## overflowing/clipping in bounded parents).
      let availW = max(8.0'f32, ec.maxW - st.padding.left - st.padding.right)
      if tw > availW:
        let lines = wrapTextLines(richJoinedScratch, availW, fs, st.fontWeight, true, measure)
        natH = float32(max(1, lines.len)) * lh + st.padding.top + st.padding.bottom
        natW = ec.maxW
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text)
  of wkTable:
    var sumW = 0.0'f32
    for col in w.tableSpec.columns:
      sumW += max(1.0'f32, col.width)
    let hdrH = if w.tableSpec.headerHeight > 0.0'f32: w.tableSpec.headerHeight else: 30.0'f32
    let rh = max(16.0'f32, if w.tableSpec.rowHeight > 0.0'f32: w.tableSpec.rowHeight else: 24.0'f32)
    let natW = if ec.isBoundedW(): ec.maxW else: (if sumW > 0.0'f32: sumW else: 280.0'f32)
    let natH = hdrH + float32(w.tableSpec.initialRows.len) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkIcon:
    let d = if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32
    let sz = constrain(ec, Size(w: d, h: d))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkIconButton:
    let d0 = if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32
    let d = max(48.0'f32, d0)
    let sz = constrain(ec, Size(w: d, h: d))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h),
                       resolvedText: resolveWidgetLabel(w, store))
  of wkSwitch:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    ## +8 label gap: the renderer places the label at track(52) + 8px
    ## (widgets_forms nkSwitch); omitting it ellipsized the label by 4px.
    let sz = constrain(ec, Size(w: 52.0'f32 + 8.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(28.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkProgress:
    let natW = if ec.isBoundedW(): ec.maxW else: 180.0'f32
    let sz = constrain(ec, Size(w: natW, h: if w.hasExplicitHeight(): w.fixedH else: 16.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRangeSlider:
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 200.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkImage:
    let natW = if w.hasExplicitWidth(): w.fixedW elif ec.isBoundedW(): min(ec.maxW, 240.0'f32) else: 240.0'f32
    let natH = if w.hasExplicitHeight(): w.fixedH elif ec.isBoundedH(): min(ec.maxH, 180.0'f32) else: 180.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkAvatar:
    let d = if w.hasExplicitWidth(): w.fixedW elif w.hasExplicitHeight(): w.fixedH else: 40.0'f32
    let sz = constrain(ec, Size(w: d, h: d))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h),
                       resolvedText: resolveWidgetLabel(w, store))
  of wkBadge:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let sz = constrain(ec, Size(w: max(20.0'f32, tw + 12.0'f32), h: 20.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkChip:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let sz = constrain(ec, Size(w: tw + 24.0'f32 + st.padding.left + st.padding.right,
                                h: max(32.0'f32, lh + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkDatePicker:
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 320.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkTimePicker:
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 220.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkListView, wkGridView, wkPageView, wkCarousel:
    let rh = max(16.0'f32, w.listRowHeight)
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: float32(max(1'i32, w.listItemCount)) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkRow, wkColumn, wkStack, wkExpanded, wkFlexible, wkPadding, wkAlign,
     wkSizedBox, wkContainer, wkScaffold, wkWrap,
     wkPositioned, wkConstrainedBox, wkAspectRatio, wkFittedBox,
     wkFractionallySized, wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight,
     wkOffstage, wkBaseline, wkSingleChildScroll, wkGestureDetector,
     wkAbsorbPointer, wkIgnorePointer, wkMouseRegion, wkFocusScope,
     wkAnimatedBuilder, wkAnimatedContainer, wkAnimatedOpacity,
     wkAnimatedSwitcher, wkNavigator, wkDialog, wkBottomSheet, wkPopupMenu,
     wkTooltip, wkAppBar, wkNavigationBar, wkNavigationRail, wkTabBar,
     wkTabView, wkListTile, wkCard, wkExpansionTile, wkSegmented, wkStepper,
     wkSemantics, wkSnapshot:
    # Container kinds are laid out by flex_layout.layoutRel, never here.
    let sz = constrain(ec, Size())
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
