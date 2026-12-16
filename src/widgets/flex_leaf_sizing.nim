## Shared natural-size (intrinsic) formulas for leaf widgets (CL-01).
## Layer 2.5 (widgets): imports contracts/*, core/[document_view, i18n], sibling
## constraints/theme/widget_types, and pure stdlib ONLY. Both flex_leaf's
## layoutLeaf and flex_layout_ext's intrinsicSize consume these formulas so
## leaf dimensions have a single source of truth.

import std/tables
import contracts/[geometry, i18n_types, nodes, style]
import core/[document_view, i18n]
import ./[constraints, theme, widget_types]

var argsScratch {.threadvar.}: seq[(string, string)]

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
    hostPtr: uint
    blockCount: int32
    blocksVersion, styleKey: int32
    width: float32
    dir: LayoutDirection
    procPtr, envPtr: uint
  DocHeightEntry = object
    height: float32
    host: DocViewHost ## pins host identity so freed-pointer reuse cannot alias

const DocHeightCap = 64
var docHeightCache {.threadvar.}: Table[DocHeightKey, DocHeightEntry]
var docHeightOrder {.threadvar.}: seq[DocHeightKey]
var docHeightHead {.threadvar.}: int
var docHeightInit {.threadvar.}: bool

proc docHeightCacheGet(key: DocHeightKey; hit: var bool): float32 =
  if not docHeightInit:
    docHeightCache = initTable[DocHeightKey, DocHeightEntry]()
    docHeightOrder = @[]
    docHeightHead = 0
    docHeightInit = true
  docHeightCache.withValue(key, entry):
    hit = true
    result = entry[].height

proc docHeightCachePut(key: DocHeightKey; h: float32; host: DocViewHost) =
  if docHeightOrder.len < DocHeightCap:
    docHeightOrder.add(key)
  else:
    docHeightCache.del(docHeightOrder[docHeightHead])
    docHeightOrder[docHeightHead] = key
    docHeightHead = (docHeightHead + 1) mod DocHeightCap
  docHeightCache[key] = DocHeightEntry(height: h, host: host)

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
    let key = DocHeightKey(id: w.id, hostPtr: cast[uint](host),
      blockCount: int32(host.blocks.len), blocksVersion: host.blocksVersion,
      styleKey: host.styleKey, width: cw, dir: currentDocDirection,
      procPtr: cast[uint](rawProc(measure)), envPtr: cast[uint](rawEnv(measure)))
    var hit = false
    let cached = docHeightCacheGet(key, hit)
    if hit:
      return cached
    discard ensureDocLayout(host.view, host.blocks, cw, host.styles, currentDocDirection,
                            host.blocksVersion, host.styleKey, measure)
    let h = host.view.totalHeight
    docHeightCachePut(key, h, host)
    return h
  var tmp = DocViewState()
  discard ensureDocLayout(tmp, w.docBlocks, cw, w.docStyles, currentDocDirection,
                          w.docBlocksVersion, w.docStyleKey, measure)
  result = tmp.totalHeight

proc leafStyleOf*(w: Widget): VisualStyle {.inline.} =
  if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()

proc leafFontSize*(st: VisualStyle): float32 {.inline.} =
  if st.fontSize > 0.0'f32: st.fontSize else: 14.0'f32

proc leafLineHeight*(st: VisualStyle; fs: float32): float32 {.inline.} =
  if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32

type
  LeafTextInfo* = object
    st*: VisualStyle
    txt*: string
    fs*, lh*, padH*, padV*, tw*: float32
    base*: Size

proc leafTextInfo*(w: Widget; measure: TextMeasurer; store: I18nStore): LeafTextInfo =
  result.st = leafStyleOf(w)
  result.txt = resolveWidgetLabel(w, store)
  result.fs = leafFontSize(result.st)
  result.lh = leafLineHeight(result.st, result.fs)
  result.padH = result.st.padding.left + result.st.padding.right
  result.padV = result.st.padding.top + result.st.padding.bottom
  result.tw = if result.txt.len > 0:
    measure(result.txt, result.fs, result.st.fontWeight)
  else: 0.0'f32
  result.base = Size(w: result.tw + result.padH, h: result.lh + result.padV)

proc leafNaturalLabeled*(w: Widget; info: LeafTextInfo): Size =
  ## Natural size for label-bearing leaf kinds from one resolved text measurement.
  if w.kind in {wkText, wkButton, wkSelectableText}:
    result = info.base
    if w.kind == wkButton and w.iconPaths.len > 0 and info.txt.len > 0:
      let iconBox = min(max(0.0'f32, result.h * 0.62'f32), 20.0'f32)
      result.w += iconBox + 6.0'f32
  elif w.kind in {wkCheckbox, wkRadio}:
    result = Size(w: 28.0'f32 + info.tw + info.padH,
                  h: max(24.0'f32, info.lh + info.padV))
  elif w.kind == wkSwitch:
    result = Size(w: 52.0'f32 + 8.0'f32 + info.tw + info.padH,
                  h: max(28.0'f32, info.lh + info.padV))
  elif w.kind == wkChip:
    result = Size(w: info.tw + 24.0'f32 + info.padH,
                  h: max(32.0'f32, info.lh + info.padV))
  elif w.kind == wkBadge:
    result = Size(w: max(20.0'f32, info.tw + 12.0'f32), h: 20.0'f32)

type
  RichTextInfo* = object
    st*: VisualStyle
    joined*: string
    fs*, lh*, padH*, padV*, tw*: float32
    size*: Size

proc richTextInfo*(w: Widget; measure: TextMeasurer; store: I18nStore): RichTextInfo =
  result.st = leafStyleOf(w)
  result.fs = leafFontSize(result.st)
  result.lh = leafLineHeight(result.st, result.fs)
  result.padH = result.st.padding.left + result.st.padding.right
  result.padV = result.st.padding.top + result.st.padding.bottom
  var tw = 0.0'f32
  for span in w.spans:
    let stxt = if span.i18nKey.len > 0 and store.catalogs.len > 0:
                 store.resolveText(span.i18nKey, [], span.text)
               else: span.text
    let wt = if span.bold: 700'i32 else: result.st.fontWeight
    tw += measure(stxt, result.fs, wt)
    result.joined.add(stxt)
  result.tw = tw
  result.size = Size(w: tw + result.padH, h: result.lh + result.padV)

proc leafNaturalSize*(w: Widget; measure: TextMeasurer; store: I18nStore): Size =
  ## Natural (unconstrained) leaf size, mirroring layoutLeaf formulas. Explicit
  ## fixedW/fixedH win over the natural formula (matching layout's tight clamp).
  let st = leafStyleOf(w)
  let fs = leafFontSize(st)
  let padH = st.padding.left + st.padding.right
  let padV = st.padding.top + st.padding.bottom
  case w.kind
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
    return Size()
  of wkDivider:
    result = Size(w: 120.0'f32, h: max(1.0'f32, w.fixedH))
  of wkText, wkButton, wkSelectableText, wkCheckbox, wkRadio, wkSwitch,
     wkChip, wkBadge:
    result = leafNaturalLabeled(w, leafTextInfo(w, measure, store))
  of wkTextInput, wkTextField, wkSearchBar:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32)
  of wkSelect:
    var maxOpt = 0.0'f32
    for opt in w.options:
      maxOpt = max(maxOpt, measure(opt, fs, st.fontWeight))
    result = Size(w: max(120.0'f32, maxOpt + padH + 28.0'f32),
                  h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32)
  of wkSlider:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32)
  of wkRangeSlider:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 200.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 28.0'f32)
  of wkProgress:
    result = Size(w: 180.0'f32, h: if w.hasExplicitHeight(): w.fixedH else: 16.0'f32)
  of wkRichText:
    result = richTextInfo(w, measure, store).size
  of wkTable:
    var sumW = 0.0'f32
    for col in w.tableSpec.columns:
      sumW += max(1.0'f32, col.width)
    let hdrH = if w.tableSpec.headerHeight > 0.0'f32: w.tableSpec.headerHeight else: 30.0'f32
    let rh = max(16.0'f32, if w.tableSpec.rowHeight > 0.0'f32: w.tableSpec.rowHeight else: 24.0'f32)
    result = Size(w: if sumW > 0.0'f32: sumW else: 280.0'f32,
                  h: hdrH + float32(w.tableSpec.initialRows.len) * rh)
  of wkTextArea:
    result = Size(w: 280.0'f32, h: if w.hasExplicitHeight(): w.fixedH else: 120.0'f32)
  of wkTerminal:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 640.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 400.0'f32)
  of wkDocument:
    let nw = if w.hasExplicitWidth(): w.fixedW else: 320.0'f32
    if w.hasExplicitHeight():
      result = Size(w: nw, h: w.fixedH)
    else:
      let availW = max(16.0'f32, nw - st.padding.left - st.padding.right)
      let contentH = docContentHeight(w, availW, measure)
      let natH = contentH + padV
      result = Size(w: nw, h: if natH > 0.0'f32: natH else: 120.0'f32)
  of wkVirtualList:
    let rh = max(16.0'f32, w.listRowHeight)
    result = Size(w: 280.0'f32, h: float32(max(1'i32, w.listItemCount)) * rh)
  of wkListView, wkGridView, wkPageView, wkCarousel:
    let rh = max(16.0'f32, w.listRowHeight)
    result = Size(w: 320.0'f32, h: float32(max(1'i32, w.listItemCount)) * rh)
  of wkIcon:
    let s = if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32
    result = Size(w: s, h: s)
  of wkIconButton:
    let s = max(48.0'f32, if w.iconSize > 0.0'f32: w.iconSize else: 24.0'f32)
    result = Size(w: s, h: s)
  of wkBakedView:
    result = Size(w: 300.0'f32, h: 200.0'f32)
  of wkCustomViewport, wkScene2D, wkScene3D:
    result = Size(w: 320.0'f32, h: 220.0'f32)
  of wkImage:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 240.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 180.0'f32)
  of wkAvatar:
    let d = if w.hasExplicitWidth(): w.fixedW elif w.hasExplicitHeight(): w.fixedH else: 40.0'f32
    result = Size(w: d, h: d)
  of wkDatePicker:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 320.0'f32)
  of wkTimePicker:
    result = Size(w: if w.hasExplicitWidth(): w.fixedW else: 300.0'f32,
                  h: if w.hasExplicitHeight(): w.fixedH else: 220.0'f32)
  if w.hasExplicitWidth(): result.w = w.fixedW
  if w.hasExplicitHeight(): result.h = w.fixedH
