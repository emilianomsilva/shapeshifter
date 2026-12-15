## Retained widget pre-pass + interaction transitions (WF-05/06/07/08/16/17).
## Layer 2.5 (widgets): imports contracts/*, core/*, sibling widget modules.
##
## `prepareRetainedWidgets` resolves retained-owned state into a fresh widget
## copy before layout (animated-builder children, expansion-tile visibility,
## page/tab selection, overlay initial-open, tab selection styling, textScale
## and RTL mirroring). `applyRetainedWidgetEvents` turns emitted click/open/close
## events into retained-state mutations used by the next reconcile.

import std/[math, strutils, tables]
import contracts/[events, geometry, nodes, style]
import core/interaction
import ./[animation, document_widget, theme, widget_types]

proc ensureSeen(retained: var RetainedStateStore; id, ownerScope: string): RetainedWidgetState =
  if id in retained:
    result = retained[id]
  else:
    result = RetainedWidgetState()
  result.ownerScope = ownerScope
  result.seenInFrame = true

proc scaleStyle(st: var VisualStyle; textScale: float32; rtl: bool) =
  if textScale != 1.0'f32:
    if st.fontSize > 0.0'f32:
      st.fontSize = max(1.0'f32, st.fontSize * textScale)
      st.lineHeight = max(1.0'f32, st.lineHeight * textScale)
  if rtl:
    if st.textAlign == taLeft: st.textAlign = taRight
    elif st.textAlign == taRight: st.textAlign = taLeft

proc applyTextScale(w: var Widget; textScale: float32; rtl: bool) =
  scaleStyle(w.styleNormal, textScale, rtl)
  scaleStyle(w.styleHover, textScale, rtl)
  scaleStyle(w.styleActive, textScale, rtl)
  scaleStyle(w.styleFocus, textScale, rtl)
  if textScale != 1.0'f32 and w.minFontSize > 0.0'f32:
    w.minFontSize = max(1.0'f32, w.minFontSize * textScale)

proc countTabsOf(w: Widget; kind: WidgetKind): int =
  let shortPre = if kind == wkSegmented: w.id & ":opt:" else: w.id & ":tab:"
  var n = 0
  proc walk(x: Widget) =
    if x.id.startsWith(shortPre): inc n
    for ch in x.children: walk(ch)
  walk(w)
  n

proc restyleTabButtons(w: var Widget; containerId: string; selIdx: int32;
                       kind: WidgetKind; theme: ThemeData) =
  let baseVariant = if kind == wkNavigationRail: bvNav else: bvDefault
  let pre = if kind == wkSegmented: containerId & ":opt:" else: containerId & ":tab:"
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
      if kind == wkSegmented and total > 0:
        let r = theme.radiusMd
        let tl = if tabIdx == 0: r else: 0.0'f32
        let tr = if tabIdx == total - 1: r else: 0.0'f32
        let radii = CornerRadii(topLeft: tl, topRight: tr, bottomRight: tr, bottomLeft: tl)
        proc joinify(st: var VisualStyle; dropLeft: bool) =
          st.hasRadii = true; st.radii = radii; st.radius = r
          if dropLeft:
            let bc = st.borderColor
            st.hasEdgeBorders = true
            st.edgeWidths = EdgeInsets(top: st.borderWidth, right: st.borderWidth,
                                       bottom: st.borderWidth, left: 0.0'f32)
            st.edgeColors = EdgeColors(top: bc, right: bc, bottom: bc, left: bc)
        joinify(x.styleNormal, tabIdx > 0)
        joinify(x.styleHover, tabIdx > 0)
        joinify(x.styleActive, tabIdx > 0)
        joinify(x.styleFocus, tabIdx > 0)
      inc tabIdx
    for i in 0 ..< x.children.len:
      var ch = x.children[i]
      walkButtons(ch)
      x.children[i] = ch
  walkButtons(w)

proc prepareRetainedWidgets*(w: Widget; retained: var RetainedStateStore;
                             ownerScope: string; theme: ThemeData;
                             direction: LayoutDirection; textScale: float32): Widget =
  ## Resolves retained-owned widget props into a fresh copy before layout.
  result = w
  result.children = @[]
  for c in w.children: result.children.add(c)
  let rtl = direction == ldRtl
  if w.kind == wkAnimatedBuilder:
    if w.animBuilder != nil and w.id.len > 0:
      let v = syncBuilderController(retained, ownerScope, w)
      result.children = @[w.animBuilder(v)]
  elif w.kind == wkExpansionTile:
    if w.id.len > 0:
      var st = ensureSeen(retained, w.id, ownerScope)
      if not st.hasExpandedInitR:
        st.expanded = if w.hasExpandedInit: w.expandedInit else: false
        st.hasExpandedInitR = true
      result.expandedInit = st.expanded
      result.hasExpandedInit = true
      retained[w.id] = st
  elif w.kind in {wkPageView, wkCarousel}:
    var st = ensureSeen(retained, w.id, ownerScope)
    let total = if w.pages.len > 0: w.pages.len else: max(1, w.children.len)
    if not st.hasPageCtrlInit:
      st.pageIdx = clamp(w.pageIndex, 0'i32, int32(max(0, total - 1)))
      st.hasPageCtrlInit = true
    st.pageIdx = clamp(st.pageIdx, 0'i32, int32(max(0, total - 1)))
    retained[w.id] = st
    if w.pages.len > 0:
      result.children = @[w.pages[int(st.pageIdx)]]
  elif w.kind in {wkTabBar, wkNavigationBar, wkNavigationRail, wkSegmented}:
    let total = countTabsOf(w, w.kind)
    var st = ensureSeen(retained, w.id, ownerScope)
    if not st.hasTabInit:
      st.tabIndex = if w.hasTabSel: w.tabSel else: 0'i32
      st.hasTabInit = true
    st.tabIndex = clamp(st.tabIndex, 0'i32, int32(max(0, total - 1)))
    retained[w.id] = st
    restyleTabButtons(result, w.id, st.tabIndex, w.kind, theme)
  elif w.kind == wkTabView:
    let total = if w.pages.len > 0: w.pages.len else: max(1, w.children.len)
    var st = ensureSeen(retained, w.id, ownerScope)
    if not st.hasTabInit:
      st.tabIndex = if w.hasTabSel: w.tabSel else: 0'i32
      st.hasTabInit = true
    st.tabIndex = clamp(st.tabIndex, 0'i32, int32(max(0, total - 1)))
    retained[w.id] = st
    if w.pages.len > 0:
      result.children = @[w.pages[int(st.tabIndex)]]
  elif w.kind in {wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip}:
    if w.id.len > 0:
      var st = ensureSeen(retained, w.id, ownerScope)
      if not st.hasOverlayInit:
        st.overlayOpenR = if w.hasOverlayOpen: w.overlayOpen else: w.kind != wkTooltip
        st.hasOverlayInit = true
      retained[w.id] = st
  elif w.kind == wkDocument:
    ## Adopt document props before layout so retained layout can be reused.
    if w.id.len > 0: adoptDocumentProps(retained, w.id, ownerScope, w)

  # Layout-direction mirroring for RTL scopes.
  if rtl:
    if w.kind == wkAlign:
      result.alignX = 1.0'f32 - clamp(w.alignX, 0.0'f32, 1.0'f32)
    elif w.kind == wkPositioned:
      if w.posL >= 0.0'f32 and w.posR < 0.0'f32:
        result.posR = w.posL; result.posL = -1.0'f32
      elif w.posR >= 0.0'f32 and w.posL < 0.0'f32:
        result.posL = w.posR; result.posR = -1.0'f32
      else:
        result.posL = w.posR; result.posR = w.posL
    if w.kind in {wkRow, wkSegmented}:
      var rev: seq[Widget] = @[]
      for i in countdown(result.children.high, 0): rev.add(result.children[i])
      result.children = rev
  applyTextScale(result, textScale, rtl)
  for i in 0 ..< result.children.len:
    result.children[i] = prepareRetainedWidgets(result.children[i], retained,
                                                ownerScope, theme, direction, textScale)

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
      if id in retained:
        var st = retained[id]
        st.overlayOpenR = ev.kind == evOverlayOpen
        st.hasOverlayInit = true
        st.seenInFrame = true
        retained[id] = st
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
        var st = retained[tileId]
        st.expanded = not st.expanded
        st.hasExpandedInitR = true
        st.seenInFrame = true
        retained[tileId] = st
        events.add(UiEvent(kind: evChange, targetId: tileId, rowIndex:
          if st.expanded: 1'i32 else: 0'i32))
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
        var st = retained[target.container]
        st.tabIndex = max(0'i32, target.idx)
        st.hasTabInit = true
        st.seenInFrame = true
        retained[target.container] = st
        events.add(UiEvent(kind: evChange, targetId: target.container,
                           rowIndex: target.idx))
