## Pure Keyed Reconciler & Dual-Authoring Hybrid Bridges (BakedView + ViewportMount).
## Layer 2.5 (widgets): imports contracts/*, core/*, ./[constraints, flex_layout, theme, widget_types] ONLY.

import std/[math, tables, unicode]
import contracts/[events, geometry, i18n_types, nodes, style, widget_types]
import core/[flex_solver, i18n, interaction, virtual_list, widgets_table]
import ./[constraints, flex_layout, flex_leaf, theme, widget_types]

proc initRetainedStore*(): RetainedStateStore =
  initTable[string, RetainedWidgetState]()

proc scaleVisualForFit(st: var VisualStyle; sc: float32) =
  st.fontSize = max(9.0'f32, st.fontSize * sc)
  st.lineHeight = max(11.0'f32, st.lineHeight * sc)
  st.padding.top *= sc; st.padding.right *= sc; st.padding.bottom *= sc; st.padding.left *= sc
  st.radius *= sc

proc clampVirtualListState(n: var InteractiveNode; hostH: float32) =
  let rh = max(16.0'f32, n.viewport.rowHeight)
  let m = computeVirtualListMetrics(Rect(w: n.rect.w, h: hostH), rh, n.list.itemCount, n.list.scrollY,
                                    if n.viewport.scrollbarWidth > 0.0'f32: n.viewport.scrollbarWidth else: ScrollbarWidth)
  n.list.scrollY = clamp(n.list.scrollY, 0.0'f32, m.maxScroll)
  if n.list.selectedIndex >= n.list.itemCount: n.list.selectedIndex = NoRow
  if n.list.hoveredIndex >= n.list.itemCount: n.list.hoveredIndex = NoRow

proc reconcileTextAndCheckProps(n: var InteractiveNode; id, propText: string; propChecked: bool;
                                propRows: seq[seq[string]];
                                ownerScope: string; retained: var RetainedStateStore) =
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
      if n.kind == nkTextArea:
        n.taState.scrollY = st.scrollY
        n.taState.scrollX = st.scrollOffsetX
        n.taState.undoStack = st.taUndo
        n.taState.redoStack = st.taRedo
    elif n.kind == nkTable:
      if st.hasTableInit and propRows == st.lastWidgetRows:
        n.tableState.rows = st.tableRows
        n.tableState.scrollY = st.scrollY
        n.tableState.selectedRow = st.selectedRow
        n.tableState.hoveredRow = st.hoveredRow
        n.tableState.sortCol = st.sortCol
        n.tableState.sortDescending = st.sortDescending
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
    elif n.kind == nkCheckbox or n.kind == nkRadio:
      if st.hasCheckedInit and propChecked == st.lastWidgetChecked: n.form.checked = st.checked
      else: st.checked = propChecked; st.lastWidgetChecked = propChecked; st.hasCheckedInit = true
    elif n.kind == nkSelect:
      if st.hasFormInit:
        n.form.selectedIndex = st.selectedIndex
        if n.form.selectedIndex >= 0'i32 and int(n.form.selectedIndex) < n.form.options.len:
          n.text = n.form.options[int(n.form.selectedIndex)]
          n.displayText = n.text
      else: st.selectedIndex = n.form.selectedIndex; st.hasFormInit = true
    elif n.kind == nkSlider:
      if st.hasFormInit: n.form.sliderValue = st.sliderValue
      else: st.sliderValue = n.form.sliderValue; st.hasFormInit = true
    elif n.kind == nkViewport:
      n.list.scrollY = st.scrollY
      n.list.selectedIndex = st.selectedRow
      n.list.hoveredIndex = st.hoveredRow
      clampVirtualListState(n, n.rect.h)
    retained[id] = st
  else:
    let initCaret = int32(n.text.runeLen)
    retained[id] = RetainedWidgetState(
      ownerScope: ownerScope, caretRuneIdx: initCaret, selectionAnchor: initCaret,
      selectedRow: NoRow, hoveredRow: NoRow, checked: propChecked, lastWidgetChecked: propChecked,
      hasCheckedInit: (n.kind in {nkCheckbox, nkRadio}),
      selectedIndex: n.form.selectedIndex, sliderValue: n.form.sliderValue,
      hasFormInit: (n.kind in {nkSelect, nkSlider}),
      textValue: n.text, lastWidgetText: propText,
      hasTextInit: (n.kind in {nkTextInput, nkTextArea}), seenInFrame: true,
      tableRows: (if n.kind == nkTable: n.tableState.rows else: @[]),
      lastWidgetRows: (if n.kind == nkTable: propRows else: @[]),
      hasTableInit: n.kind == nkTable,
      sortCol: (if n.kind == nkTable: n.tableState.sortCol else: -1'i32),
      sortDescending: (if n.kind == nkTable: n.tableState.sortDescending else: false),
      taUndo: (if n.kind == nkTextArea: n.taState.undoStack else: @[]),
      taRedo: (if n.kind == nkTextArea: n.taState.redoStack else: @[])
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

proc offsetBakedNodes(bs: var ScreenIR; hostId: string; hostRect: Rect; effW, effH: float32;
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
    if n.kind in {nkButton, nkTextInput, nkTextArea, nkViewport, nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider}:
      reconcileTextAndCheckProps(n, n.id, rawPropText, n.form.checked, n.tableState.rows, ownerScope, retained)
    outNodes.add(n)

proc emitNodeFromWidget(ln: LaidOutNode; theme: ThemeData; ownerScope, curClip, curParent: string;
                        retained: var RetainedStateStore; store: I18nStore;
                        bakedScreens: Table[string, ScreenIR]; outNodes: var seq[InteractiveNode];
                        layoutRects: ptr Table[string, Rect]) =
  if not ln.widget.visible: return
  let w = ln.widget
  if layoutRects != nil: layoutRects[][ln.autoId] = ln.rect

  if w.kind == wkBakedView:
    if w.bakedScreenId in bakedScreens:
      var host = InteractiveNode(
        id: ln.autoId, kind: nkPanel, zOrder: int32(outNodes.len),
        parentClipId: curClip, parentId: curParent, baseRect: ln.rect, rect: ln.rect,
        visible: true, baseVisible: true,
        styleNormal: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
      )
      outNodes.add(host)
      var bs = bakedScreens[w.bakedScreenId]
      applyThemeToScreen(bs, theme)
      let effW = max(bs.minWindowW, ln.rect.w); let effH = max(bs.minWindowH, ln.rect.h)
      resolveHybridLayout(bs, effW, effH)
      for bi in 0 .. bs.nodes.high:
        let bn = bs.nodes[bi]
        if store.catalogs.len > 0 and bn.i18nKey.len > 0:
          bs.nodes[bi].displayText = store.resolveText(bn.i18nKey, [], bn.text)
        elif bn.text.len > 0 and bn.displayText.len == 0:
          bs.nodes[bi].displayText = bn.text
        if store.catalogs.len > 0 and bn.placeholderI18nKey.len > 0:
          bs.nodes[bi].displayPlaceholder = store.resolveText(bn.placeholderI18nKey, [], bn.placeholder)
        elif bn.placeholder.len > 0 and bn.displayPlaceholder.len == 0:
          bs.nodes[bi].displayPlaceholder = bn.placeholder
      offsetBakedNodes(bs, ln.autoId, ln.rect, effW, effH, ownerScope, retained, outNodes)
    return

  var nextClip = curClip; var emitPanel = true
  let nKind =
    case w.kind
    of wkButton: nkButton
    of wkTextInput: nkTextInput
    of wkCheckbox: nkCheckbox
    of wkTable: nkTable
    of wkTextArea: nkTextArea
    of wkRichText: nkRichText
    of wkRadio: nkRadio
    of wkSelect: nkSelect
    of wkSlider: nkSlider
    of wkVirtualList, wkCustomViewport, wkScene2D, wkScene3D: nkViewport
    of wkContainer, wkStack, wkScaffold, wkDivider, wkText, wkRow, wkColumn, wkExpanded,
       wkFlexible, wkPadding, wkAlign, wkSizedBox, wkBakedView, wkWrap: nkPanel
  if nKind == nkPanel and w.kind in {wkExpanded, wkFlexible, wkPadding, wkAlign, wkSizedBox} and
     not w.hasExplicitStyle and w.id.len == 0: emitPanel = false

  var nodeParent = curParent
  if emitPanel:
    let stN = if w.hasExplicitStyle: w.styleNormal
              else: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
    let hasStateSty = w.hasExplicitStyle and (nKind in {nkButton, nkTextInput, nkCheckbox, nkRadio, nkSelect, nkSlider, nkTextArea})
    var n = InteractiveNode(
      id: ln.autoId, kind: nKind, zOrder: int32(outNodes.len),
      parentClipId: curClip, parentId: curParent, baseRect: ln.rect, rect: ln.rect,
      styleNormal: stN,
      styleHover: if hasStateSty: w.styleHover else: stN,
      styleActive: if hasStateSty: w.styleActive else: stN,
      styleFocus: if hasStateSty: w.styleFocus else: stN,
      text: (if w.kind == wkTextInput: w.text else: ln.resolvedText),
      displayText: ln.resolvedText, i18nKey: w.i18nKey,
      placeholder: ln.resolvedPlaceholder, displayPlaceholder: ln.resolvedPlaceholder,
      placeholderI18nKey: w.placeholderI18nKey,
      placeholderColor: if w.placeholderColor.a > 0'u8: w.placeholderColor else: theme.textMuted,
      overflowPolicy: w.overflowPolicy, minFontSize: w.minFontSize,
      wrappedText: w.wrapText,
      textVAlign: tvCenter, cursor: w.cursor, disabled: w.disabled, visible: true, baseVisible: true
    )
    if w.kind == wkCheckbox:
      n.form = FormControlSpec(checked: w.checked, accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind == wkVirtualList:
      n.viewport = ViewportSpec(
        rowHeight: max(16.0'f32, w.listRowHeight), rowPaddingX: 10.0'f32,
        rowHoverColor: theme.bgElevated, rowSelectedColor: theme.selectionColor,
        scrollbarThumbColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent,
        scrollbarTrackColor: theme.bgApp, scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32
      )
      n.list = VirtualListState(itemCount: max(0'i32, w.listItemCount), selectedIndex: NoRow, hoveredIndex: NoRow)
    elif w.kind == wkTable:
      n.table = w.tableSpec
      n.tableState = TableState(selectedRow: NoRow, hoveredRow: NoRow, sortCol: -1'i32)
    elif w.kind == wkTextArea:
      n.textArea = w.textAreaSpec
      n.text = w.text
    elif w.kind == wkRichText:
      for span in w.spans:
        var sp = span
        if sp.i18nKey.len > 0 and store.catalogs.len > 0:
          sp.text = store.resolveText(sp.i18nKey, [], sp.text)
        n.spans.add(sp)
        n.text.add(sp.text)
      n.displayText = n.text
    elif w.kind == wkRadio:
      n.form = FormControlSpec(checked: w.checked, radioGroup: w.radioGroup,
                               accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind == wkSelect:
      let selIdx = clamp(w.selectedIndex, 0'i32, int32(max(0, w.options.len - 1)))
      n.form = FormControlSpec(options: w.options,
                               selectedIndex: if w.options.len > 0: selIdx else: NoRow,
                               accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
      if w.options.len > 0:
        n.text = w.options[int(selIdx)]
        n.displayText = n.text
    elif w.kind == wkSlider:
      let sMin = w.sliderMin
      let sMax = max(sMin + 0.0001'f32, w.sliderMax)
      n.form = FormControlSpec(sliderMin: sMin, sliderMax: sMax, sliderStep: max(0.0'f32, w.sliderStep),
                               sliderValue: clamp(w.sliderValue, sMin, sMax),
                               accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    if w.kind in {wkButton, wkTextInput, wkCheckbox, wkVirtualList, wkCustomViewport, wkScene2D, wkScene3D,
                  wkTable, wkTextArea, wkRadio, wkSelect, wkSlider}:
      reconcileTextAndCheckProps(n, ln.autoId, w.text, w.checked,
                                 (if w.kind == wkTable: w.tableSpec.initialRows else: @[]),
                                 ownerScope, retained)
    if w.kind == wkScene2D: (n.scene2d = w.scene2d; n.hasScene2d = true)
    elif w.kind == wkScene3D: (n.scene3d = w.scene3d; n.hasScene3d = true)
    outNodes.add(n)
    if w.clipChildren: nextClip = ln.autoId
    nodeParent = ln.autoId

  for ch in ln.children:
    emitNodeFromWidget(ch, theme, ownerScope, nextClip, nodeParent, retained, store, bakedScreens, outNodes, layoutRects)

proc reconcileAndLayout*(root: Widget; winW, winH: float32; retained: var RetainedStateStore;
                         outNodes: var seq[InteractiveNode]; inputState: var UiInputState;
                         events: var seq[UiEvent]; measure: TextMeasurer;
                         store = initI18nStore(); theme = defaultDarkTheme();
                         bakedScreens = initTable[string, ScreenIR]();
                         layoutRects: ptr Table[string, Rect] = nil;
                         ownerScope = ""; rootPath = "__w") =
  ## Reconciles widget tree against scope-isolated RetainedStateStore entries into outNodes.
  var keys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.ownerScope == ownerScope: keys.add(k)
  for k in keys:
    var st = retained[k]; st.seenInFrame = false; retained[k] = st

  let laid = layoutWidgetTree(root, tight(winW, winH), measure, store, bakedScreens, rootPath)
  outNodes.setLen(0)
  emitNodeFromWidget(laid, theme, ownerScope, "", "", retained, store, bakedScreens, outNodes, layoutRects)

  var deadKeys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.ownerScope == ownerScope and not v.seenInFrame: deadKeys.add(k)
  for k in deadKeys: retained.del(k)

  if inputState.focusedId.len > 0 and findNodeIndex(outNodes, inputState.focusedId) < 0:
    events.add(UiEvent(kind: evBlur, targetId: inputState.focusedId, rowIndex: NoRow))
    inputState.focusedId = ""
  if inputState.activeId.len > 0 and findNodeIndex(outNodes, inputState.activeId) < 0: inputState.activeId = ""
  if inputState.hoveredId.len > 0 and findNodeIndex(outNodes, inputState.hoveredId) < 0: inputState.hoveredId = ""

proc syncRetainedState*(nodes: openArray[InteractiveNode]; retained: var RetainedStateStore;
                        hoveredId = ""; dt = 0.016'f32) =
  ## Copies caret, text, checkbox, VirtualList scroll, and smooth hoverT back into retained store.
  for n in nodes:
    if n.kind in {nkButton, nkTextInput, nkTextArea, nkViewport, nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider} and
       n.id in retained:
      var st = retained[n.id]
      st.textValue = n.text; st.hasTextInit = n.kind in {nkTextInput, nkTextArea}
      st.caretRuneIdx = n.caretRuneIdx; st.selectionAnchor = n.selectionAnchor
      st.scrollOffsetX = n.scrollOffsetX
      st.scrollY = n.list.scrollY; st.selectedRow = n.list.selectedIndex; st.hoveredRow = n.list.hoveredIndex
      if n.kind in {nkCheckbox, nkRadio}: st.checked = n.form.checked; st.hasCheckedInit = true
      elif n.kind in {nkSelect, nkSlider}:
        st.selectedIndex = n.form.selectedIndex; st.sliderValue = n.form.sliderValue; st.hasFormInit = true
      if n.kind == nkTable:
        st.tableRows = n.tableState.rows
        st.hasTableInit = true
        st.scrollY = n.tableState.scrollY
        st.selectedRow = n.tableState.selectedRow
        st.hoveredRow = n.tableState.hoveredRow
        st.sortCol = n.tableState.sortCol
        st.sortDescending = n.tableState.sortDescending
      if n.kind == nkTextArea:
        st.taUndo = n.taState.undoStack
        st.taRedo = n.taState.redoStack
        st.scrollY = n.taState.scrollY
        st.scrollOffsetX = n.taState.scrollX
      let targetHov = if hoveredId == n.id and not n.disabled: 1.0'f32 else: 0.0'f32
      let step = clamp(dt * 8.0'f32, 0.0'f32, 1.0'f32)
      st.hoverT = st.hoverT + (targetHov - st.hoverT) * step
      retained[n.id] = st
