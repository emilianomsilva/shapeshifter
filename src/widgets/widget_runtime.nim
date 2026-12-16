## Retained widget pre-pass + interaction transitions (WF-05/06/07/08/16/17).
## Layer 2.5 (widgets): imports contracts/*, core/*, sibling widget modules.
##
## `prepareRetainedWidgets` resolves retained-owned state into a fresh widget
## copy before layout (animated-builder children, expansion-tile visibility,
## page/tab selection, overlay initial-open, tab selection styling, textScale
## and RTL mirroring). `applyRetainedWidgetEvents` turns emitted click/open/close
## events into retained-state mutations used by the next reconcile.

import std/[math, strutils, tables]
import contracts/[events, nodes, style]
import core/interaction
import ./[animation, catalog, document_widget, theme, widget_types]

proc ensureSeenPtr(retained: var RetainedStateStore; id, ownerScope: string): ptr RetainedWidgetState {.inline.} =
  if id notin retained:
    retained[id] = RetainedWidgetState()
  result = addr retained[id]
  result[].ownerScope = ownerScope
  result[].seenInFrame = true

proc scaleStyle(st: var VisualStyle; textScale: float32; rtl: bool): bool {.inline.} =
  if textScale != 1.0'f32:
    if st.fontSize > 0.0'f32:
      let fs = max(1.0'f32, st.fontSize * textScale)
      if fs != st.fontSize:
        st.fontSize = fs
        result = true
      let lh = max(1.0'f32, st.lineHeight * textScale)
      if lh != st.lineHeight:
        st.lineHeight = lh
        result = true
  if rtl:
    if st.textAlign == taLeft:
      st.textAlign = taRight; result = true
    elif st.textAlign == taRight:
      st.textAlign = taLeft; result = true

proc applyTextScale(w: var Widget; textScale: float32; rtl: bool): bool {.inline.} =
  if textScale == 1.0'f32 and not rtl:
    return false
  result = scaleStyle(w.styleNormal, textScale, rtl)
  result = scaleStyle(w.styleHover, textScale, rtl) or result
  result = scaleStyle(w.styleActive, textScale, rtl) or result
  result = scaleStyle(w.styleFocus, textScale, rtl) or result
  if textScale != 1.0'f32 and w.minFontSize > 0.0'f32:
    let mfs = max(1.0'f32, w.minFontSize * textScale)
    if mfs != w.minFontSize:
      w.minFontSize = mfs; result = true

proc cloneWidgetTree(w: Widget): Widget =
  result = w
  if w.children.len > 0:
    result.children = newSeq[Widget](w.children.len)
    for i in 0 ..< w.children.len:
      result.children[i] = cloneWidgetTree(w.children[i])

proc tabPrefixOf(w: Widget): string {.inline.} =
  if w.tabStyle == tgSegmented: ":opt:" else: ":tab:"

proc countTabsOf(w: Widget): int =
  let pre = w.id & tabPrefixOf(w)
  var n = 0
  proc walk(x: Widget) =
    if x.id.startsWith(pre): inc n
    for ch in x.children: walk(ch)
  walk(w)
  n

proc restyleTabButtons(w: var Widget; containerId: string; selIdx: int32;
                       style: TabGroupStyle; theme: ThemeData) =
  let baseVariant = if style == tgNavRail: bvNav else: bvDefault
  let pre = containerId & (if style == tgSegmented: ":opt:" else: ":tab:")
  var tabIdx = 0
  var total = 0
  proc countTabs(x: Widget) =
    if x.id.startsWith(pre): inc total
    for ch in x.children: countTabs(ch)
  countTabs(w)
  proc walkButtons(x: var Widget) =
    if x.id.startsWith(pre):
      let selected = tabIdx == int(selIdx)
      let variant = if selected: bvPrimary else: baseVariant
      let (sn, sh, sa) = buttonThemeStyles(theme, variant)
      x.styleNormal = sn; x.styleHover = sh; x.styleActive = sa
      var sf = sh
      sf.borderWidth = 2.0'f32
      sf.borderColor = theme.accent
      x.styleFocus = sf
      x.variant = variant
      if style == tgSegmented and total > 0:
        applyJoinedTabStyle(x.styleNormal, tabIdx, total, theme)
        applyJoinedTabStyle(x.styleHover, tabIdx, total, theme)
        applyJoinedTabStyle(x.styleActive, tabIdx, total, theme)
        applyJoinedTabStyle(x.styleFocus, tabIdx, total, theme)
      inc tabIdx
    for i in 0 ..< x.children.len:
      var ch = x.children[i]
      walkButtons(ch)
      x.children[i] = ch
  walkButtons(w)

proc prepareRetainedImpl(w: Widget; retained: var RetainedStateStore;
                         ownerScope: string; theme: ThemeData;
                         direction: LayoutDirection; textScale: float32;
                         changed: var bool): Widget =
  changed = false
  var res = w
  var local = false
  let rtl = direction == ldRtl
  case w.kind
  of wkAnimatedBuilder:
    if w.animBuilder != nil and w.id.len > 0:
      let v = syncBuilderController(retained, ownerScope, w)
      res.children = @[w.animBuilder(v)]
      local = true
  of wkExpansionTile:
    if w.id.len > 0:
      let st = ensureSeenPtr(retained, w.id, ownerScope)
      if not st[].hasExpandedInitR:
        st[].expanded = if w.hasExpandedInit: w.expandedInit else: false
        st[].hasExpandedInitR = true
      let expandedNow = st[].expanded
      if res.expandedInit != expandedNow or not res.hasExpandedInit:
        res.expandedInit = expandedNow
        res.hasExpandedInit = true
        local = true
  of wkPageView:
    let st = ensureSeenPtr(retained, w.id, ownerScope)
    let total = if w.pages.len > 0: w.pages.len else: max(1, w.children.len)
    if not st[].hasPageCtrlInit:
      st[].pageIdx = clamp(w.pageIndex, 0'i32, int32(max(0, total - 1)))
      st[].hasPageCtrlInit = true
    st[].pageIdx = clamp(st[].pageIdx, 0'i32, int32(max(0, total - 1)))
    if w.pages.len > 0:
      res.children = @[w.pages[int(st[].pageIdx)]]
      local = true
  of wkTabBar:
    let total = countTabsOf(w)
    let st = ensureSeenPtr(retained, w.id, ownerScope)
    if not st[].hasTabInit:
      st[].tabIndex = if w.hasTabSel: w.tabSel else: 0'i32
      st[].hasTabInit = true
    st[].tabIndex = clamp(st[].tabIndex, 0'i32, int32(max(0, total - 1)))
    res = cloneWidgetTree(w)
    restyleTabButtons(res, w.id, st[].tabIndex, w.tabStyle, theme)
    local = true
  of wkTabView:
    let total = if w.pages.len > 0: w.pages.len else: max(1, w.children.len)
    let st = ensureSeenPtr(retained, w.id, ownerScope)
    if not st[].hasTabInit:
      st[].tabIndex = if w.hasTabSel: w.tabSel else: 0'i32
      st[].hasTabInit = true
    st[].tabIndex = clamp(st[].tabIndex, 0'i32, int32(max(0, total - 1)))
    if w.pages.len > 0:
      res.children = @[w.pages[int(st[].tabIndex)]]
      local = true
  of wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip:
    if w.id.len > 0:
      let st = ensureSeenPtr(retained, w.id, ownerScope)
      if not st[].hasOverlayInit:
        st[].overlayOpenR = if w.hasOverlayOpen: w.overlayOpen else: w.kind != wkTooltip
        st[].hasOverlayInit = true
  of wkDocument:
    if w.id.len > 0: adoptDocumentProps(retained, w.id, ownerScope, w)
  of wkRow, wkColumn, wkStack, wkExpanded, wkFlexible, wkPadding, wkAlign, wkSizedBox, wkContainer,
     wkScaffold, wkDivider, wkText, wkButton, wkTextInput, wkCheckbox, wkBakedView,
     wkCustomViewport, wkScene2D, wkScene3D, wkTable, wkTextArea, wkRichText, wkRadio, wkSelect,
     wkSlider, wkWrap, wkPositioned, wkConstrainedBox, wkAspectRatio, wkFittedBox,
     wkFractionallySized, wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight, wkOffstage,
     wkBaseline, wkListView, wkGridView, wkSingleChildScroll, wkGestureDetector, wkAbsorbPointer,
     wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedContainer, wkAnimatedSwitcher,
     wkNavigator, wkAppBar, wkSwitch, wkChip, wkProgress, wkListTile, wkCard, wkAvatar, wkBadge,
     wkStepper, wkDatePicker, wkTimePicker, wkSelectableText, wkTextField, wkImage, wkSemantics,
     wkSnapshot, wkIcon, wkTerminal:
    discard
  # Layout-direction mirroring for RTL scopes.
  if rtl:
    case w.kind
    of wkAlign:
      let ax = 1.0'f32 - clamp(w.alignX, 0.0'f32, 1.0'f32)
      if ax != res.alignX: res.alignX = ax; local = true
    of wkPositioned:
      let newL = if w.posL >= 0.0'f32 and w.posR < 0.0'f32: -1.0'f32
                 elif w.posR >= 0.0'f32 and w.posL < 0.0'f32: w.posR else: w.posR
      let newR = if w.posL >= 0.0'f32 and w.posR < 0.0'f32: w.posL
                 elif w.posR >= 0.0'f32 and w.posL < 0.0'f32: -1.0'f32 else: w.posL
      if newL != res.posL or newR != res.posR:
        res.posL = newL; res.posR = newR; local = true
    of wkRow, wkColumn, wkStack, wkExpanded, wkFlexible, wkPadding, wkSizedBox, wkContainer,
       wkScaffold, wkDivider, wkText, wkButton, wkTextInput, wkCheckbox, wkBakedView,
       wkCustomViewport, wkScene2D, wkScene3D, wkTable, wkTextArea, wkRichText, wkRadio, wkSelect,
       wkSlider, wkWrap, wkConstrainedBox, wkAspectRatio, wkFittedBox, wkFractionallySized,
       wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight, wkOffstage, wkBaseline, wkListView,
       wkGridView, wkPageView, wkSingleChildScroll, wkGestureDetector, wkAbsorbPointer,
       wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedBuilder, wkAnimatedContainer,
       wkAnimatedSwitcher, wkNavigator, wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip, wkAppBar,
       wkTabBar, wkTabView, wkSwitch, wkChip, wkProgress, wkListTile, wkCard, wkExpansionTile,
       wkAvatar, wkBadge, wkStepper, wkDatePicker, wkTimePicker, wkSelectableText, wkTextField,
       wkImage, wkSemantics, wkSnapshot, wkIcon, wkDocument, wkTerminal:
      discard
    if w.kind == wkRow or (w.kind == wkTabBar and w.tabStyle == tgSegmented):
      if res.children.len > 1:
        var rev = newSeqOfCap[Widget](res.children.len)
        for i in countdown(res.children.high, 0): rev.add(res.children[i])
        res.children = rev
        local = true
  if applyTextScale(res, textScale, rtl): local = true
  # Recurse over res.children (which may be a freshly built/restyled tree).
  if res.children.len > 0:
    var newChildren: seq[Widget]
    for i in 0 ..< res.children.len:
      var chChanged = false
      let pc = prepareRetainedImpl(res.children[i], retained, ownerScope, theme,
                                   direction, textScale, chChanged)
      if chChanged:
        if newChildren.len == 0:
          newChildren = newSeq[Widget](res.children.len)
          for j in 0 ..< i: newChildren[j] = res.children[j]
        newChildren[i] = pc
        local = true
      elif newChildren.len > 0:
        newChildren[i] = pc
    if newChildren.len > 0: res.children = newChildren
  changed = local
  if local: res else: w

proc prepareRetainedWidgets*(w: Widget; retained: var RetainedStateStore;
                             ownerScope: string; theme: ThemeData;
                             direction: LayoutDirection; textScale: float32): Widget =
  ## Resolves retained-owned widget props before layout. Subtrees with no
  ## retained/RTL/text-scale transformation are returned unchanged (zero
  ## per-node children seq allocations on the common LTR scale=1 path).
  var changed = false
  result = prepareRetainedImpl(w, retained, ownerScope, theme, direction,
                               textScale, changed)

proc parseTabTarget(id: string): tuple[ok: bool, container: string, idx: int32] =
  for marker in [":tab:", ":opt:"]:
    let p = id.rfind(marker)
    if p >= 0:
      let numPart = id[p + marker.len .. ^1]
      if numPart.len > 0:
        var allDigits = true
        for c in numPart:
          if c notin {'0'..'9'}: allDigits = false; break
        if allDigits:
          try:
            return (true, id[0 ..< p], int32(parseInt(numPart)))
          except CatchableError:
            return (false, "", 0'i32)
  result = (false, "", 0'i32)

proc applyRetainedWidgetEvents*(nodes: openArray[InteractiveNode];
                                retained: var RetainedStateStore;
                                events: var seq[UiEvent]) =
  ## Applies click/open/close events into retained ownership state (expansion
  ## tile toggle, tab/nav/segmented selection, overlay open bits) and appends
  ## the derived `evChange` events for callbacks.
  let initialLen = events.len
  for ei in 0 ..< initialLen:
    let ev = events[ei]
    if ev.kind == evOverlayOpen or ev.kind == evOverlayClose:
      var id = ev.targetId
      if id.len > 0 and id.endsWith(":label") and id notin retained:
        let pref = id[0 ..< id.len - ":label".len]
        if pref in retained: id = pref
      retained.withValue(id, st):
        st.overlayOpenR = ev.kind == evOverlayOpen
        st.hasOverlayInit = true
        st.seenInFrame = true
      continue
    if ev.kind != evClick: continue
    let idx = findNodeIndex(nodes, ev.targetId)
    if idx < 0 or nodes[idx].disabled: continue
    # ExpansionTile header/chevron toggle (header subtree nodes are parented to
    # `<tile>:header`; the chevron itself is `<tile>:chevron`).
    var cur = ev.targetId
    var steps = 0
    var toggled = false
    while cur.len > 0 and steps <= nodes.len:
      var tileId = ""
      if cur.endsWith(":chevron"):
        tileId = cur[0 ..< cur.len - ":chevron".len]
      elif cur.endsWith(":header"):
        tileId = cur[0 ..< cur.len - ":header".len]
      if tileId.len > 0 and tileId in retained:
        var expandedNow = false
        retained.withValue(tileId, st):
          st.expanded = not st.expanded
          st.hasExpandedInitR = true
          st.seenInFrame = true
          expandedNow = st.expanded
        events.add(UiEvent(kind: evChange, targetId: tileId, rowIndex:
          if expandedNow: 1'i32 else: 0'i32))
        toggled = true
        break
      let nIdx = findNodeIndex(nodes, cur)
      if nIdx < 0: break
      cur = nodes[nIdx].parentId
      inc steps
    if toggled: continue
    # Tab/navigation/segmented selection lives in the container retained entry.
    let target = parseTabTarget(ev.targetId)
    if target.ok and target.container.len > 0:
      if target.container in retained and findNodeIndex(nodes, target.container) >= 0:
        retained.withValue(target.container, st):
          st.tabIndex = max(0'i32, target.idx)
          st.hasTabInit = true
          st.seenInFrame = true
        events.add(UiEvent(kind: evChange, targetId: target.container,
                           rowIndex: target.idx))
