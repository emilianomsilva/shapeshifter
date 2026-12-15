## Retained-state reconciliation + baked-node offsetting + retained sync (split from reconciler.nim for the audit line cap).
## Layer 2.5 (widgets): imports contracts/*, core/*, ./[animation, widget_types] ONLY.

import std/[math, strutils, tables, unicode]
import contracts/[animation_types, geometry, nodes, style]
import core/[virtual_list, widgets_table]
import ./[animation, flex_leaf, theme, widget_types]

proc initRetainedStore*(): RetainedStateStore =
  initTable[string, RetainedWidgetState]()

func emptyIconSpec*(): IconSpec {.inline.} =
  ## Placeholder payload for non-icon nodes (nkPanel/nkIcon hit wrappers).
  IconSpec(kind: ikNone, source: iksVector, codepoint: 0'i32, fontRole: 0'i32,
           paths: @[], viewBoxW: 1.0'f32, viewBoxH: 1.0'f32, imageId: "",
           useCurrentColor: false, mirrorRtl: false)

proc scaleVisualForFit(st: var VisualStyle; sc: float32) =
  st.fontSize = max(9.0'f32, st.fontSize * sc)
  st.lineHeight = max(11.0'f32, st.lineHeight * sc)
  st.padding.top *= sc; st.padding.right *= sc; st.padding.bottom *= sc; st.padding.left *= sc
  st.radius *= sc

proc clampVirtualListState(n: var InteractiveNode; hostH: float32) =
  let rh = max(16.0'f32, n.viewport.rowHeight)
  let m = computeVirtualListMetrics(Rect(w: n.rect.w, h: hostH), rh, n.list.itemCount, n.list.scrollY,
                                    if n.viewport.scrollbarWidth > 0.0'f32: n.viewport.scrollbarWidth else: ScrollbarWidth)
  n.list.scrollY = clampScrollOffset(n.list.scrollY, m.maxScroll, n.list.physics)
  if n.list.selectedIndex >= n.list.itemCount: n.list.selectedIndex = NoRow
  if n.list.hoveredIndex >= n.list.itemCount: n.list.hoveredIndex = NoRow

proc reconcileTextAndCheckProps*(n: var InteractiveNode; id, propText: string; propChecked: bool;
                                propRows: seq[seq[string]];
                                ownerScope: string; retained: var RetainedStateStore;
                                mountHook: proc () {.closure.} = nil;
                                unmountHook: proc () {.closure.} = nil) =
  if id in retained:
    var st = retained[id]
    st.ownerScope = ownerScope
    st.seenInFrame = true
    if n.kind in {nkTextInput, nkTextArea}:
      if st.hasTextInit and propText == st.lastWidgetText: n.text = st.textValue
      else: st.textValue = propText; st.lastWidgetText = propText; st.hasTextInit = true
      let maxR = int32(n.text.runeLen)
      n.caretRuneIdx = clamp(st.caretRuneIdx, 0'i32, maxR)
      n.selectionAnchor = clamp(st.selectionAnchor, 0'i32, maxR)
      n.scrollOffsetX = st.scrollOffsetX
      ## AUDIT IMP-08: single-line undo/redo survives rebuilds too (was
      ## textarea-only, so Ctrl+Z died on every widget rebuild).
      n.taState.undoStack = st.taUndo
      n.taState.redoStack = st.taRedo
      if n.kind == nkTextArea:
        n.taState.scrollY = st.scrollY
        n.taState.scrollX = st.scrollOffsetX
    elif n.kind == nkTable:
      if st.hasTableInit and propRows == st.lastWidgetRows:
        n.tableState.rows = st.tableRows
        n.tableState.scrollY = st.scrollY
        n.tableState.selectedRow = st.selectedRow
        n.tableState.hoveredRow = st.hoveredRow
        n.tableState.sortCol = st.sortCol
        n.tableState.sortDescending = st.sortDescending
        ## AUDIT IMP-06: table scrollbar drag in flight survives the rebuild.
        n.tableState.draggingScrollbar = st.draggingTableScrollbar
        n.tableState.scrollbarGrabOffsetY = st.tableGrabOffsetY
      else:
        st.lastWidgetRows = propRows
        st.hasTableInit = true
        initTableRows(n, propRows)
        st.tableRows = n.tableState.rows
        st.scrollY = n.tableState.scrollY
        st.selectedRow = n.tableState.selectedRow
        st.hoveredRow = n.tableState.hoveredRow
        st.sortCol = n.tableState.sortCol
        st.sortDescending = n.tableState.sortDescending
    elif n.kind == nkCheckbox or n.kind == nkRadio or n.kind == nkSwitch:
      if st.hasCheckedInit and propChecked == st.lastWidgetChecked: n.form.checked = st.checked
      else: st.checked = propChecked; st.lastWidgetChecked = propChecked; st.hasCheckedInit = true
    elif n.kind == nkSelect:
      if st.hasFormInit:
        n.form.selectedIndex = st.selectedIndex
        ## BUGFIX (showcase report): persist popup open across rebuilds —
        ## without this the fresh node closed the dropdown every frame.
        n.form.open = st.selectOpen
        if n.form.selectedIndex >= 0'i32 and int(n.form.selectedIndex) < n.form.options.len:
          n.text = n.form.options[int(n.form.selectedIndex)]
          n.displayText = n.text
      else:
        st.selectedIndex = n.form.selectedIndex
        st.selectOpen = n.form.open
        st.hasFormInit = true
    elif n.kind == nkSlider:
      if st.hasFormInit:
        n.form.sliderValue = st.sliderValue
        ## AUDIT IMP-06: a thumb drag in flight must survive the rebuild.
        n.form.draggingSlider = st.draggingSlider
        if n.form.isRange:
          ## AUDIT §5.2: range thumbs survive rebuilds (was reset to props).
          n.form.rangeMin = st.rangeLo
          n.form.rangeMax = st.rangeHi
          n.rangeLowActive = st.rangeLowActive
      else:
        st.sliderValue = n.form.sliderValue
        st.rangeLo = n.form.rangeMin
        st.rangeHi = n.form.rangeMax
        st.rangeLowActive = n.rangeLowActive
        st.hasFormInit = true
    elif n.kind == nkViewport:
      n.list.scrollY = st.scrollY
      n.list.selectedIndex = st.selectedRow
      n.list.hoveredIndex = st.hoveredRow
      ## AUDIT IMP-06: scrollbar drag + smooth-wheel glide survive the rebuild.
      n.list.draggingScrollbar = st.draggingListScrollbar
      n.list.dragGrabOffsetY = st.listGrabOffsetY
      n.list.scrollTargetY = st.listScrollTargetY
      n.list.scrollTargetX = st.listScrollTargetX
      n.list.hasScrollTarget = st.listHasScrollTarget
      if n.list.isPageView:
        let pageW = max(1.0'f32, n.rect.w)
        let maxPage = max(0'i32, n.list.itemCount - 1'i32)
        var pIdx = if st.hasPageCtrlInit: st.pageIdx else: n.list.pageIndex
        pIdx = clamp(pIdx, 0'i32, maxPage)
        n.list.pageIndex = pIdx
        n.list.scrollX = float32(pIdx) * pageW
        n.list.scrollTargetX = n.list.scrollX
        n.list.hasScrollTarget = false
        n.list.draggingPage = false
      else:
        n.list.scrollX = st.scrollX
      if n.list.itemCount > 0:
        clampVirtualListState(n, n.rect.h)
    st.unmountHook = unmountHook # latest closure wins; mount fired at creation
    st.mountHook = nil
    retained[id] = st
  else:
    let initCaret = int32(n.text.runeLen)
    retained[id] = RetainedWidgetState(
      ownerScope: ownerScope, caretRuneIdx: initCaret, selectionAnchor: initCaret,
      selectedRow: NoRow, hoveredRow: NoRow, checked: propChecked, lastWidgetChecked: propChecked,
      hasCheckedInit: (n.kind in {nkCheckbox, nkRadio, nkSwitch}),
      selectedIndex: n.form.selectedIndex, sliderValue: n.form.sliderValue,
      hasFormInit: (n.kind in {nkSelect, nkSlider}),
      textValue: n.text, lastWidgetText: propText,
      hasTextInit: (n.kind in {nkTextInput, nkTextArea}), seenInFrame: true,
      tableRows: (if n.kind == nkTable: n.tableState.rows else: @[]),
      lastWidgetRows: (if n.kind == nkTable: propRows else: @[]),
      hasTableInit: n.kind == nkTable,
      sortCol: (if n.kind == nkTable: n.tableState.sortCol else: -1'i32),
      sortDescending: (if n.kind == nkTable: n.tableState.sortDescending else: false),
      taUndo: (if n.kind in {nkTextArea, nkTextInput}: n.taState.undoStack else: @[]),
      taRedo: (if n.kind in {nkTextArea, nkTextInput}: n.taState.redoStack else: @[]),
      mountHook: mountHook, unmountHook: unmountHook
    )
    if n.kind == nkTable and n.tableState.rows.len == 0 and propRows.len > 0:
      initTableRows(n, propRows)
      var rec = retained[id]
      rec.tableRows = n.tableState.rows
      rec.scrollY = n.tableState.scrollY
      rec.selectedRow = n.tableState.selectedRow
      rec.hoveredRow = n.tableState.hoveredRow
      retained[id] = rec
    n.caretRuneIdx = initCaret; n.selectionAnchor = initCaret
    if mountHook != nil:
      mountHook() # fire once per entry lifetime, then consume the stored hook
      var recM = retained[id]
      recM.mountHook = nil
      retained[id] = recM

proc offsetBakedNodes*(bs: var ScreenIR; hostId: string; hostRect: Rect; effW, effH: float32;
                      ownerScope: string; retained: var RetainedStateStore; outNodes: var seq[InteractiveNode]) =
  let fitS = if hostRect.w < effW or hostRect.h < effH:
               min(hostRect.w / max(1.0'f32, effW), hostRect.h / max(1.0'f32, effH))
             else: 1.0'f32
  for i in 0 .. bs.nodes.high:
    var n = bs.nodes[i]
    let rawPropText = n.text
    n.id = hostId & "__" & n.id
    n.parentClipId = if n.parentClipId.len > 0: hostId & "__" & n.parentClipId else: hostId
    n.parentId = if n.parentId.len > 0: hostId & "__" & n.parentId else: hostId
    n.rect.x = hostRect.x + n.rect.x * fitS
    n.rect.y = hostRect.y + n.rect.y * fitS
    n.rect.w *= fitS; n.rect.h *= fitS
    if fitS < 0.999'f32:
      scaleVisualForFit(n.styleNormal, fitS); scaleVisualForFit(n.styleHover, fitS)
      scaleVisualForFit(n.styleActive, fitS); scaleVisualForFit(n.styleFocus, fitS)
      n.viewport.rowHeight *= fitS
      n.table.headerHeight *= fitS; n.table.rowHeight *= fitS; n.table.cellPaddingX *= fitS
    n.baseRect = n.rect; n.zOrder = int32(outNodes.len)
    if n.kind in {nkButton, nkTextInput, nkTextArea, nkViewport, nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch}:
      reconcileTextAndCheckProps(n, n.id, rawPropText, n.form.checked, n.tableState.rows, ownerScope, retained)
    outNodes.add(n)

proc syncRetainedState*(nodes: openArray[InteractiveNode]; retained: var RetainedStateStore;
                        hoveredId = ""; dt = 0.016'f32) =
  ## Copies caret, text, checkbox, VirtualList scroll, and smooth hoverT back into retained store.
  ## Also advances retained implicit animations (incl. no-panel switchers
  ## and nkPanel animated-opacity entries) by explicit `dt` seconds.
  var animKeys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.animActive or (v.hasCtrlInit and v.ctrlPlaying): animKeys.add(k)
  for k in animKeys:
    var stA = retained[k]
    stepAnimState(stA, dt)
    stepRetainedController(stA, dt)
    retained[k] = stA
  for n in nodes:
    if n.kind in {nkButton, nkTextInput, nkTextArea, nkViewport, nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch, nkDocument} and
       n.id in retained:
      var st = retained[n.id]
      st.textValue = n.text; st.hasTextInit = n.kind in {nkTextInput, nkTextArea}
      st.caretRuneIdx = n.caretRuneIdx; st.selectionAnchor = n.selectionAnchor
      st.scrollOffsetX = n.scrollOffsetX
      st.scrollY = n.list.scrollY; st.selectedRow = n.list.selectedIndex; st.hoveredRow = n.list.hoveredIndex
      if n.kind in {nkCheckbox, nkRadio, nkSwitch}: st.checked = n.form.checked; st.hasCheckedInit = true
      elif n.kind in {nkSelect, nkSlider}:
        st.selectedIndex = n.form.selectedIndex; st.sliderValue = n.form.sliderValue; st.hasFormInit = true
        st.selectOpen = n.form.open
        st.rangeLo = n.form.rangeMin; st.rangeHi = n.form.rangeMax
        st.rangeLowActive = n.rangeLowActive
        st.draggingSlider = n.form.draggingSlider ## AUDIT IMP-06
      if n.kind == nkViewport:
        ## AUDIT IMP-06: transient list drag/glide state.
        st.draggingListScrollbar = n.list.draggingScrollbar
        st.listGrabOffsetY = n.list.dragGrabOffsetY
        st.listScrollTargetY = n.list.scrollTargetY
        st.listScrollTargetX = n.list.scrollTargetX
        st.listHasScrollTarget = n.list.hasScrollTarget
        st.scrollX = n.list.scrollX
        if n.list.isPageView:
          st.pageIdx = n.list.pageIndex
          st.hasPageCtrlInit = true
      if n.kind == nkTable:
        st.tableRows = n.tableState.rows
        st.hasTableInit = true
        st.scrollY = n.tableState.scrollY
        st.selectedRow = n.tableState.selectedRow
        st.hoveredRow = n.tableState.hoveredRow
        st.sortCol = n.tableState.sortCol
        st.sortDescending = n.tableState.sortDescending
        st.draggingTableScrollbar = n.tableState.draggingScrollbar ## AUDIT IMP-06
        st.tableGrabOffsetY = n.tableState.scrollbarGrabOffsetY
      if n.kind in {nkTextArea, nkTextInput}:
        ## AUDIT IMP-08: undo history for single-line inputs too.
        st.taUndo = n.taState.undoStack
        st.taRedo = n.taState.redoStack
      if n.kind == nkTextArea:
        st.scrollY = n.taState.scrollY
        st.scrollOffsetX = n.taState.scrollX
      if n.kind == nkDocument:
        st.scrollY = st.docHost.scrollY
      let targetHov = if hoveredId == n.id and not n.disabled: 1.0'f32 else: 0.0'f32
      let step = clamp(dt * 8.0'f32, 0.0'f32, 1.0'f32)
      st.hoverT = st.hoverT + (targetHov - st.hoverT) * step
      retained[n.id] = st

proc defaultWidgetTransitions*(): seq[TransitionSpec] =
  ## AUDIT §6.1: declarative widgets get 160ms ease-out state transitions
  ## (the reconciler previously populated none, so everything hard-snapped).
  let spec = CubicBezier(x1: 0.0'f32, y1: 0.0'f32, x2: 0.58'f32, y2: 1.0'f32) ## ease-out
  result = @[]
  for p in [tpBackgroundColor, tpBorderColor, tpColor, tpOpacity, tpBorderRadius, tpBoxShadow, tpTransform]:
    result.add(TransitionSpec(property: p, durationSec: 0.16'f32, delaySec: 0.0'f32, timing: spec))

proc markTreeRetainedSeen*(w: Widget; path: string; ownerScope: string;
                           retained: var RetainedStateStore) =
  ## AUDIT IMP-07: retained entries of widgets that are still in the tree but
  ## are not emitted this frame (visible=false, wkOffstage, non-top navigator
  ## route, non-selected tab/page) must survive the sweep. Ids mirror the
  ## layout path convention (`w.id` when set, else `path & "_" & childIndex`;
  ## scaffold slots use `_top/_side/_body/_status`).
  let aid = if w.id.len > 0: w.id else: path
  if aid in retained:
    var st = retained[aid]
    if st.ownerScope == ownerScope:
      st.seenInFrame = true
      retained[aid] = st
  if w.kind == wkBakedView:
    ## Baked-view children are keyed `host__node`; keep them while the host lives.
    let prefix = aid & "__"
    var bakedKeys: seq[string] = @[]
    for k in retained.keys:
      if k.startsWith(prefix): bakedKeys.add(k)
    for k in bakedKeys:
      var bakedState = retained[k]
      if bakedState.ownerScope == ownerScope:
        bakedState.seenInFrame = true
        retained[k] = bakedState
  if w.kind == wkScaffold:
    const SlotPaths = ["_top", "_side", "_body", "_status"]
    for i, ch in w.children:
      if i < SlotPaths.len:
        markTreeRetainedSeen(ch, path & SlotPaths[i], ownerScope, retained)
    return
  for i, ch in w.children:
    markTreeRetainedSeen(ch, path & "_" & $i, ownerScope, retained)

proc shiftSubtreeY*(ln: var LaidOutNode; dy: float32) =
  ## Offsets a laid-out subtree vertically (singleChildScroll scrolling):
  ## descendant rects are absolute after layout, so the whole subtree must
  ## move together — shifting only the direct child left it unchanged.
  ln.rect.y += dy
  for i in 0 .. ln.children.high:
    shiftSubtreeY(ln.children[i], dy)

proc shiftSubtreeX*(ln: var LaidOutNode; dx: float32) =
  ln.rect.x += dx
  for i in 0 .. ln.children.high:
    shiftSubtreeX(ln.children[i], dx)

proc laidContentBottom*(ln: LaidOutNode): float32 =
  ## Lowest descendant bottom edge (recursive): laid-out container rects are
  ## clamped to their slot, so scroll extents must walk the whole subtree.
  result = ln.rect.y + ln.rect.h
  for ch in ln.children:
    result = max(result, laidContentBottom(ch))

proc laidContentRight*(ln: LaidOutNode): float32 =
  result = ln.rect.x + ln.rect.w
  for ch in ln.children:
    result = max(result, laidContentRight(ch))

proc emitPostChildChrome*(w: Widget; ln: LaidOutNode; theme: ThemeData;
                            ownerScope, nextClip: string;
                            retained: var RetainedStateStore;
                            outNodes: var seq[InteractiveNode]) =
  ## --- Post-child chrome nodes (drawn on top, parented to this widget) ---
  if w.kind == wkExpansionTile and ln.children.len > 0:
    ## Retained `expanded` drives body layout (WF-06); chevron is a clickable
    ## button toggling the retained state via applyRetainedWidgetEvents.
    let hdr = ln.children[0]
    let expandedNow = w.expandedInit and ln.children.len > 1
    let chevRect = Rect(x: ln.rect.x + ln.rect.w - 28.0'f32, y: hdr.rect.y,
                        w: 24.0'f32, h: min(24.0'f32, hdr.rect.h))
    var chev = InteractiveNode(
      id: ln.autoId & ":chevron", kind: nkButton, zOrder: int32(outNodes.len),
      parentClipId: nextClip, parentId: ln.autoId, baseRect: chevRect, rect: chevRect,
      visible: true, baseVisible: true, text: (if expandedNow: "▾" else: "▸"),
      displayText: (if expandedNow: "▾" else: "▸"), textVAlign: tvCenter,
      cursor: ckPointer, excludeSemantics: true,
      styleNormal: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32,
                                   14.0'f32, 0.0'f32, 0.0'f32, EdgeInsets(), taCenter))
    chev.icon = emptyIconSpec()
    outNodes.add(chev)
    var stE = if ln.autoId in retained: retained[ln.autoId]
              else: RetainedWidgetState(ownerScope: ownerScope)
    stE.ownerScope = ownerScope
    stE.expanded = expandedNow; stE.hasExpandedInitR = true; stE.seenInFrame = true
    retained[ln.autoId] = stE
  if w.kind == wkTabBar and ln.children.len > 0:
    ## AUDIT §5.2: sliding-style active underline under the selected tab
    ## (drawn at the selected tab's final rect; transitions animate it via
    ## the animator's transform track on rebuilds).
    var selIdx = if w.hasTabSel: w.tabSel else: 0'i32
    if ln.autoId in retained:
      selIdx = retained[ln.autoId].tabIndex
    if selIdx >= 0'i32 and int(selIdx) < ln.children.len:
      let selId = ln.children[int(selIdx)].autoId
      for nn in outNodes:
        if nn.id == selId:
          let indRect = Rect(x: nn.rect.x, y: nn.rect.y + nn.rect.h - 3.0'f32,
                             w: nn.rect.w, h: 3.0'f32)
          var ind = InteractiveNode(
            id: ln.autoId & ":tabind", kind: nkPanel, zOrder: int32(outNodes.len),
            parentClipId: nextClip, parentId: ln.autoId, baseRect: indRect, rect: indRect,
            visible: true, baseVisible: true,
            styleNormal: baseVisualStyle(theme, theme.accent, Color(), theme.onAccent,
                                         400'i32, 0.0'f32, 0.0'f32, 0.0'f32))
          ind.icon = emptyIconSpec()
          outNodes.add(ind)
          break
  if w.kind == wkBottomSheet:
    ## AUDIT §5.2: drag handle pill at the sheet's top center.
    let hRect = Rect(x: ln.rect.x + max(0.0'f32, (ln.rect.w - 40.0'f32) * 0.5'f32),
                     y: ln.rect.y + 6.0'f32, w: 40.0'f32, h: 4.0'f32)
    var handle = InteractiveNode(
      id: ln.autoId & ":handle", kind: nkPanel, zOrder: int32(outNodes.len),
      parentClipId: nextClip, parentId: ln.autoId, baseRect: hRect, rect: hRect,
      visible: true, baseVisible: true,
      styleNormal: baseVisualStyle(theme, theme.border, Color(), theme.textMain,
                                   400'i32, 0.0'f32, 0.0'f32, 2.0'f32))
    handle.icon = emptyIconSpec()
    outNodes.add(handle)
  if w.kind == wkTooltip and w.text.len > 0:
    ## AUDIT §5.2: tooltip label draws AFTER (above) its child, just below it.
    let tipRect = Rect(x: ln.rect.x, y: ln.rect.y + ln.rect.h + 4.0'f32,
                       w: ln.rect.w, h: 22.0'f32)
    let trigId =
      if w.triggerId.len > 0: w.triggerId
      elif ln.children.len > 0: ln.children[0].autoId
      else: ""
    var tip = InteractiveNode(
      id: ln.autoId & ":label", kind: nkPanel, zOrder: int32(outNodes.len),
      parentClipId: nextClip, parentId: ln.autoId, baseRect: tipRect, rect: tipRect,
      visible: true, baseVisible: true, text: w.text, displayText: w.text,
      textVAlign: tvCenter,
      overlay: OverlaySpec(kind: okTooltip, triggerId: trigId,
                           closeOnClickOutside: false, closeOnEsc: false,
                           trapFocus: false, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                           openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                      scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                      rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                           closedTransform: Transform2D(translateX: 0.0'f32, translateY: 4.0'f32,
                                                        scaleX: 0.95'f32, scaleY: 0.95'f32,
                                                        rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32)),
      overlayInitialOpen: (if ln.autoId in retained and retained[ln.autoId].hasOverlayInit:
                             retained[ln.autoId].overlayOpenR
                           elif w.hasOverlayOpen: w.overlayOpen
                           else: false),
      styleNormal: baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                                   500'i32, 12.0'f32, 0.0'f32, theme.radiusSm,
                                   EdgeInsets(top: 2.0'f32, right: 8.0'f32, bottom: 2.0'f32, left: 8.0'f32),
                                   taCenter))
    tip.icon = emptyIconSpec()
    outNodes.add(tip)
