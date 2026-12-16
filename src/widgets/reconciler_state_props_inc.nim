proc reconcileTextAndCheckProps*(n: var InteractiveNode; id, propText: string; propChecked: bool;
                                propRows: seq[seq[string]];
                                ownerScope: string; retained: var RetainedStateStore;
                                mountHook: proc () {.closure.} = nil;
                                unmountHook: proc () {.closure.} = nil) =
  if id in retained:
    let st = addr retained[id]
    st[].ownerScope = ownerScope
    st[].seenInFrame = true
    if n.kind in {nkTextInput, nkTextArea}:
      if not st[].hasTextInit or propText != st[].lastWidgetText:
        st[].textValue = propText; st[].lastWidgetText = propText; st[].hasTextInit = true
        if n.kind == nkTextArea: inc st[].taRevision
      else:
        n.text = st[].textValue
      let maxR = int32(n.text.runeLen)
      n.caretRuneIdx = clamp(st[].caretRuneIdx, 0'i32, maxR)
      n.selectionAnchor = clamp(st[].selectionAnchor, 0'i32, maxR)
      n.scrollOffsetX = st[].scrollOffsetX
      ## AUDIT IMP-08: single-line undo/redo survives rebuilds too (was
      ## textarea-only, so Ctrl+Z died on every widget rebuild).
      n.taState.undoStack = st[].taUndo
      n.taState.redoStack = st[].taRedo
      if n.kind == nkTextArea:
        n.taState.scrollY = st[].scrollY
        n.taState.scrollX = st[].scrollOffsetX
        n.taState.textRevision = st[].taRevision
        if st[].taWrapValid:
          n.taState.wrapCacheLines = st[].taWrapLines
          n.taState.wrapCacheValid = true
          n.taState.wrapCacheTextBytes = int32(n.text.len)
          n.taState.wrapCacheTextPtr = if n.text.len > 0: cast[uint64](n.text[0].addr) else: 0'u64
          n.taState.wrapCacheTextRevision = st[].taWrapTextRevision
          n.taState.wrapCacheWidth = st[].taWrapWidth
          n.taState.wrapCacheFontSize = st[].taWrapFontSize
          n.taState.wrapCacheFontWeight = st[].taWrapFontWeight
          n.taState.wrapCacheMono = st[].taWrapMono
          n.taState.wrapCacheWordWrap = st[].taWrapWordWrap
    elif n.kind == nkTable:
      if st[].hasTableInit and propRows == st[].lastWidgetRows:
        n.tableState.rows = st[].tableRows
        n.tableState.scrollY = st[].scrollY
        n.tableState.selectedRow = st[].selectedRow
        n.tableState.hoveredRow = st[].hoveredRow
        n.tableState.sortCol = st[].sortCol
        n.tableState.sortDescending = st[].sortDescending
        ## AUDIT IMP-06: table scrollbar drag in flight survives the rebuild.
        n.tableState.draggingScrollbar = st[].draggingTableScrollbar
        n.tableState.scrollbarGrabOffsetY = st[].tableGrabOffsetY
      else:
        st[].lastWidgetRows = propRows
        st[].hasTableInit = true
        initTableRows(n, propRows)
        st[].tableRows = n.tableState.rows
        st[].scrollY = n.tableState.scrollY
        st[].selectedRow = n.tableState.selectedRow
        st[].hoveredRow = n.tableState.hoveredRow
        st[].sortCol = n.tableState.sortCol
        st[].sortDescending = n.tableState.sortDescending
    elif n.kind == nkCheckbox or n.kind == nkRadio or n.kind == nkSwitch:
      if st[].hasCheckedInit and propChecked == st[].lastWidgetChecked: n.form.checked = st[].checked
      else: st[].checked = propChecked; st[].lastWidgetChecked = propChecked; st[].hasCheckedInit = true
    elif n.kind == nkSelect:
      if st[].hasFormInit:
        n.form.selectedIndex = st[].selectedIndex
        ## BUGFIX (showcase report): persist popup open across rebuilds —
        ## without this the fresh node closed the dropdown every frame.
        n.form.open = st[].selectOpen
        if n.form.selectedIndex >= 0'i32 and int(n.form.selectedIndex) < n.form.options.len:
          n.text = n.form.options[int(n.form.selectedIndex)]
          n.displayText = n.text
      else:
        st[].selectedIndex = n.form.selectedIndex
        st[].selectOpen = n.form.open
        st[].hasFormInit = true
    elif n.kind == nkSlider:
      if st[].hasFormInit:
        n.form.sliderValue = st[].sliderValue
        ## AUDIT IMP-06: a thumb drag in flight must survive the rebuild.
        n.form.draggingSlider = st[].draggingSlider
        if n.form.isRange:
          ## AUDIT §5.2: range thumbs survive rebuilds (was reset to props).
          n.form.rangeMin = st[].rangeLo
          n.form.rangeMax = st[].rangeHi
          n.rangeLowActive = st[].rangeLowActive
      else:
        st[].sliderValue = n.form.sliderValue
        st[].rangeLo = n.form.rangeMin
        st[].rangeHi = n.form.rangeMax
        st[].rangeLowActive = n.rangeLowActive
        st[].hasFormInit = true
    elif n.kind == nkViewport:
      n.list.scrollY = st[].scrollY
      n.list.selectedIndex = st[].selectedRow
      n.list.hoveredIndex = st[].hoveredRow
      ## AUDIT IMP-06: scrollbar drag + smooth-wheel glide survive the rebuild.
      n.list.draggingScrollbar = st[].draggingListScrollbar
      n.list.dragGrabOffsetY = st[].listGrabOffsetY
      n.list.scrollTargetY = st[].listScrollTargetY
      n.list.scrollTargetX = st[].listScrollTargetX
      n.list.hasScrollTarget = st[].listHasScrollTarget
      if n.list.isPageView:
        let pageW = max(1.0'f32, n.rect.w)
        let maxPage = max(0'i32, n.list.itemCount - 1'i32)
        var pIdx = if st[].hasPageCtrlInit: st[].pageIdx else: n.list.pageIndex
        pIdx = clamp(pIdx, 0'i32, maxPage)
        n.list.pageIndex = pIdx
        n.list.scrollX = float32(pIdx) * pageW
        n.list.scrollTargetX = n.list.scrollX
        n.list.hasScrollTarget = false
        n.list.draggingPage = false
      else:
        n.list.scrollX = st[].scrollX
      if n.list.itemCount > 0:
        clampVirtualListState(n, n.rect.h)
    st[].unmountHook = unmountHook # latest closure wins; mount fired at creation
    st[].mountHook = nil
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
      retained.withValue(id, rec):
        rec.tableRows = n.tableState.rows
        rec.scrollY = n.tableState.scrollY
        rec.selectedRow = n.tableState.selectedRow
        rec.hoveredRow = n.tableState.hoveredRow
    n.caretRuneIdx = initCaret; n.selectionAnchor = initCaret
    if mountHook != nil:
      mountHook() # fire once per entry lifetime, then consume the stored hook
      retained.withValue(id, recM):
        recM.mountHook = nil

