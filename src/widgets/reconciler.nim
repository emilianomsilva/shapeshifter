## Pure Keyed Reconciler & Dual-Authoring Hybrid Bridges (BakedView + ViewportMount).
## Layer 2.5 (widgets): imports contracts/*, core/*, ./[constraints, flex_layout, theme, widget_types] ONLY.

import std/[math, tables]
import contracts/[animation_types, events, geometry, i18n_types, nodes, style, widget_types]
import core/[flex_solver, i18n, interaction]
import ./[animation, catalog_icons, constraints, document_widget, flex_layout, flex_leaf, navigator, scope, theme, widget_runtime, widget_types]

import ./reconciler_state
export reconciler_state


proc emitNodeFromWidget(ln: LaidOutNode; theme: ThemeData; ownerScope, curClip, curParent: string;
                        retained: var RetainedStateStore; store: I18nStore;
                        bakedScreens: Table[string, ScreenIR]; outNodes: var seq[InteractiveNode];
                        layoutRects: ptr Table[string, Rect];
                        focusGroup = ""; skipFocus = false; semExcluded = false) =
  if not ln.widget.visible: return
  let w = ln.widget
  let curGroup = if w.focusGroup.len > 0: w.focusGroup else: focusGroup
  let curSkip = skipFocus or w.skipFocus
  let curExcl = semExcluded or w.semExcluded
  if layoutRects != nil: layoutRects[][ln.autoId] = ln.rect

  if w.kind == wkBakedView:
    if w.bakedScreenId in bakedScreens:
      var host = InteractiveNode(
        id: ln.autoId, kind: nkPanel, zOrder: int32(outNodes.len),
        parentClipId: curClip, parentId: curParent, baseRect: ln.rect, rect: ln.rect,
        visible: true, baseVisible: true,
        styleNormal: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
      )
      host.focusGroup = curGroup
      host.skipFocus = curSkip
      host.excludeSemantics = curExcl
      outNodes.add(host)
      var bs = themedBakedScreen(bakedScreens[w.bakedScreenId], theme)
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

  if w.kind == wkNavigator:
    var stNav: RetainedWidgetState
    if ln.autoId in retained:
      stNav = retained[ln.autoId]
      stNav.ownerScope = ownerScope; stNav.seenInFrame = true
      if stNav.routeStack.len == 0 and w.initialRoute.len > 0:
        stNav.routeStack = initRouteStack(w.initialRoute)
    else:
      let initRoute = if w.initialRoute.len > 0: w.initialRoute
                      elif ln.children.len > 0: ln.children[0].widget.id
                      else: ""
      stNav = RetainedWidgetState(ownerScope: ownerScope, seenInFrame: true,
                                  routeStack: initRouteStack(initRoute))
    retained[ln.autoId] = stNav
    if ln.children.len > 0:
      var chosen = ln.children[0]
      let topRoute = routeTop(stNav.routeStack)
      if topRoute.len > 0:
        for ch in ln.children:
          if ch.widget.id == topRoute or ch.autoId == topRoute:
            chosen = ch; break
      emitNodeFromWidget(chosen, theme, ownerScope, curClip, curParent,
                         retained, store, bakedScreens, outNodes, layoutRects,
                         curGroup, curSkip, curExcl)
    return

  var nextClip = curClip; var emitPanel = true
  let nKind =
    case w.kind
    of wkButton, wkChip, wkListTile: nkButton
    of wkTextInput, wkSearchBar, wkSelectableText: nkTextInput
    of wkCheckbox: nkCheckbox
    of wkTable: nkTable
    of wkTextArea: nkTextArea
    of wkRichText: nkRichText
    of wkDocument: nkDocument
    of wkRadio: nkRadio
    of wkSelect: nkSelect
    of wkSlider, wkRangeSlider: nkSlider
    of wkSwitch: nkSwitch
    of wkIcon: nkIcon
    of wkIconButton: nkButton
    of wkProgress: nkProgress
    of wkVirtualList, wkCustomViewport, wkScene2D, wkScene3D,
       wkListView, wkGridView, wkPageView, wkCarousel, wkSingleChildScroll: nkViewport
    of wkContainer, wkStack, wkScaffold, wkDivider, wkText, wkRow, wkColumn, wkExpanded,
       wkFlexible, wkPadding, wkAlign, wkSizedBox, wkBakedView, wkWrap,
       wkPositioned, wkConstrainedBox, wkAspectRatio, wkFittedBox,
       wkFractionallySized, wkOverflowBox, wkIntrinsicWidth, wkIntrinsicHeight,
       wkOffstage, wkBaseline, wkGestureDetector, wkAbsorbPointer,
       wkIgnorePointer, wkMouseRegion, wkFocusScope, wkAnimatedBuilder,
       wkAnimatedContainer, wkAnimatedOpacity, wkAnimatedSwitcher, wkNavigator,
       wkDialog, wkBottomSheet, wkPopupMenu, wkTooltip, wkAppBar,
       wkNavigationBar, wkNavigationRail, wkTabBar, wkTabView,
       wkCard, wkExpansionTile, wkAvatar, wkSegmented, wkBadge,
       wkStepper, wkDatePicker, wkTimePicker, wkImage, wkTextField,
       wkSemantics, wkSnapshot: nkPanel
  if nKind == nkPanel and w.kind in {wkExpanded, wkFlexible, wkPadding, wkAlign, wkSizedBox} and
     not w.hasExplicitStyle and w.id.len == 0: emitPanel = false
  if w.kind in {wkGestureDetector, wkAbsorbPointer, wkIgnorePointer, wkMouseRegion,
                wkFocusScope, wkSemantics, wkSnapshot, wkAnimatedBuilder,
                wkAnimatedSwitcher, wkPositioned, wkFractionallySized, wkOverflowBox,
                wkIntrinsicWidth, wkIntrinsicHeight, wkBaseline}: emitPanel = false

  var nodeParent = curParent
  if emitPanel:
    let stN = if w.hasExplicitStyle: w.styleNormal
              else: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
    let hasStateSty = w.hasExplicitStyle and (nKind in {nkButton, nkTextInput, nkCheckbox, nkRadio, nkSelect, nkSlider, nkTextArea, nkSwitch})
    var n = InteractiveNode(
      id: ln.autoId, kind: nKind, zOrder: int32(outNodes.len),
      parentClipId: curClip, parentId: curParent, baseRect: ln.rect, rect: ln.rect,
      styleNormal: stN,
      # Zero-value state slots (constructors that only set styleNormal)
      # fall back to styleNormal so hover/focus never blanks a control.
      styleHover: if hasStateSty and w.styleHover.fontSize > 0.0'f32: w.styleHover else: stN,
      styleActive: if hasStateSty and w.styleActive.fontSize > 0.0'f32: w.styleActive else: stN,
      styleFocus: if hasStateSty and w.styleFocus.fontSize > 0.0'f32: w.styleFocus else: stN,
      text: (if w.kind == wkTextInput: w.text else: ln.resolvedText),
      displayText: ln.resolvedText, i18nKey: w.i18nKey,
      placeholder: ln.resolvedPlaceholder, displayPlaceholder: ln.resolvedPlaceholder,
      placeholderI18nKey: w.placeholderI18nKey,
      placeholderColor: if w.placeholderColor.a > 0'u8: w.placeholderColor else: theme.textMuted,
      overflowPolicy: w.overflowPolicy, minFontSize: w.minFontSize,
      wrappedText: w.wrapText,
      textVAlign: tvCenter, cursor: w.cursor, disabled: w.disabled, visible: true, baseVisible: true
    )
    n.icon = resolvedIconSpec(w, stN.textColor)
    n.fit = w.fit
    if w.kind in {wkButton, wkIconButton} and w.iconPaths.len > 0: n.svgPaths = w.iconPaths
    if w.semLabel.len > 0: n.a11yLabel = w.semLabel
    n.a11yHint = w.semHint
    n.a11yValue = w.semValue
    n.focusGroup = curGroup
    n.skipFocus = curSkip
    n.excludeSemantics = curExcl
    if w.imgId.len > 0: n.imageId = w.imgId
    if w.semRole.len > 0: n.a11yRole = w.semRole
    elif w.kind == wkImage: n.a11yRole = "image"
    if w.kind == wkAnimatedOpacity:
      n.styleNormal.opacity = touchAnimState(retained, ln.autoId, ownerScope,
                                             w.progValue, w.animDuration)
    elif w.kind == wkAnimatedContainer:
      let tgtW = if w.fixedW >= 0.0'f32: w.fixedW else: ln.rect.w
      let tgtH = if w.fixedH >= 0.0'f32: w.fixedH else: ln.rect.h
      let anim = touchAnimStateContainer(retained, ln.autoId, ownerScope,
                                         w.progValue, tgtW, tgtH, stN.bgColor, w.animDuration)
      n.styleNormal.opacity = anim.opacity
      n.styleNormal.bgColor = anim.bg
      if w.fixedW >= 0.0'f32 or w.fixedH >= 0.0'f32:
        n.rect = Rect(x: n.rect.x, y: n.rect.y, w: anim.w, h: anim.h)
    ## wkDialog title now renders as a child text node (navigator column);
    ## wkTooltip label is appended after its child (below), so neither copy
    ## w.text onto the host panel (which painted behind/over the child).
    if w.kind == wkSwitch:
      n.form = FormControlSpec(checked: w.checked, accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind == wkProgress:
      n.form = FormControlSpec(progressValue: clamp(w.progValue, 0.0'f32, 1.0'f32),
                               indeterminate: w.progIndeterminate, circular: w.circular,
                               accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind == wkRangeSlider:
      let rMax = max(w.sliderMin + 0.0001'f32, w.sliderMax)
      n.form = FormControlSpec(sliderMin: w.sliderMin,
                               sliderMax: rMax,
                               sliderStep: max(0.0'f32, w.sliderStep),
                               sliderValue: clamp(w.sliderValue, w.sliderMin, rMax),
                               rangeMin: clamp(w.rangeLo, w.sliderMin, rMax),
                               rangeMax: clamp(w.rangeHi, w.sliderMin, rMax), isRange: true,
                               accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind in {wkListView, wkGridView, wkPageView, wkCarousel, wkSingleChildScroll}:
      let vpRowH = max(16.0'f32, w.listRowHeight)
      n.viewport = ViewportSpec(rowHeight: vpRowH, rowPaddingX: 10.0'f32,
        rowHoverColor: theme.bgElevated, rowSelectedColor: theme.selectionColor,
        scrollbarThumbColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent,
        scrollbarTrackColor: theme.bgApp, scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32)
      var vpCount = max(0'i32, w.listItemCount)
      if w.kind == wkSingleChildScroll:
        ## Scroll range derives from laid-out content height (itemCount is 0
        ## for single-child scroll); without this maxScroll stayed 0 and the
        ## page could never scroll (showcase report).
        let contentH = max(0.0'f32, laidContentBottom(ln) - ln.rect.y)
        vpCount = int32(ceil(contentH / vpRowH))
      let isPage = w.kind in {wkPageView, wkCarousel}
      n.list = VirtualListState(itemCount: vpCount, selectedIndex: NoRow,
                                hoveredIndex: NoRow,
                                axisHorizontal: w.axis == axHorizontal or isPage,
                                crossCount: w.crossCount, crossSpacing: w.crossSpacing,
                                childAspect: w.childAspect, isPageView: isPage,
                                hasScrollContent: w.kind == wkSingleChildScroll,
                                physics: w.scrollPhys)
      if isPage and ln.autoId in retained:
        n.list.pageIndex = retained[ln.autoId].pageIdx
    if w.kind == wkCheckbox:
      n.form = FormControlSpec(checked: w.checked, accentColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent)
    elif w.kind in {wkVirtualList, wkDocument}:
      n.viewport = ViewportSpec(
        rowHeight: max(16.0'f32, w.listRowHeight), rowPaddingX: 10.0'f32,
        rowHoverColor: theme.bgElevated, rowSelectedColor: theme.selectionColor,
        scrollbarThumbColor: if w.accentColor.a > 0'u8: w.accentColor else: theme.accent,
        scrollbarTrackColor: theme.bgApp, scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32
      )
      n.list = VirtualListState(itemCount: max(0'i32, w.listItemCount), selectedIndex: NoRow,
                                hoveredIndex: NoRow, physics: w.scrollPhys)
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
    if w.kind in {wkButton, wkChip, wkTextInput, wkSelectableText, wkSearchBar, wkCheckbox, wkVirtualList, wkCustomViewport, wkScene2D, wkScene3D,
                  wkTable, wkTextArea, wkRadio, wkSelect, wkSlider, wkRangeSlider, wkSwitch,
                   wkListView, wkGridView, wkPageView, wkCarousel, wkSingleChildScroll}:
      reconcileTextAndCheckProps(n, ln.autoId, w.text, w.checked,
                                 (if w.kind == wkTable: w.tableSpec.initialRows else: @[]),
                                 ownerScope, retained, w.onMountHook, w.onUnmountHook)
    if w.kind == wkDocument:
      adoptDocumentProps(retained, ln.autoId, ownerScope, w)
    if w.focusGroup.len > 0: tagFocusGroup(ln.autoId, w.focusGroup, retained, ownerScope)
    if w.kind == wkScene2D: (n.scene2d = w.scene2d; n.hasScene2d = true)
    elif w.kind == wkScene3D: (n.scene3d = w.scene3d; n.hasScene3d = true)
    if w.kind == wkSelectableText:
      n.readOnly = true ## AUDIT §5.2: selectable, not editable
    if w.kind == wkAppBar:
      n.dragRegion = true ## CSD: drag the window by its app bar (Wayland)
    if nKind in {nkButton, nkTextInput, nkCheckbox, nkRadio, nkSelect, nkSlider,
                 nkSwitch, nkViewport, nkTable, nkTextArea, nkProgress}:
      n.transitions = defaultWidgetTransitions()
    ## AUDIT §5.2: overlay surfaces wire the core OverlaySpec system
    ## (backdrop scrim, slide/scale entrance, Esc/outside-click metadata).
    let overlayInit = if ln.autoId in retained and retained[ln.autoId].hasOverlayInit:
                        retained[ln.autoId].overlayOpenR
                      elif w.hasOverlayOpen: w.overlayOpen
                      else: w.kind != wkTooltip
    if w.kind == wkDialog:
      n.overlay = OverlaySpec(kind: okModal, triggerId: w.triggerId,
                              closeOnClickOutside: true, closeOnEsc: true,
                              trapFocus: true, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 110'u8),
                              openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                         scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                         rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                              closedTransform: Transform2D(translateX: 0.0'f32, translateY: 12.0'f32,
                                                           scaleX: 0.96'f32, scaleY: 0.96'f32,
                                                           rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
      n.overlayInitialOpen = overlayInit
    elif w.kind == wkBottomSheet:
      n.overlay = OverlaySpec(kind: okDrawer, triggerId: w.triggerId,
                              closeOnClickOutside: true, closeOnEsc: true,
                              trapFocus: false, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 110'u8),
                              openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                         scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                         rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                              closedTransform: Transform2D(translateX: 0.0'f32, translateY: 240.0'f32,
                                                           scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                           rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
      n.overlayInitialOpen = overlayInit
    elif w.kind == wkPopupMenu:
      n.overlay = OverlaySpec(kind: okPopover, triggerId: w.triggerId,
                              closeOnClickOutside: true, closeOnEsc: true,
                              trapFocus: false, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                              openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                         scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                         rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                              closedTransform: Transform2D(translateX: 0.0'f32, translateY: -4.0'f32,
                                                           scaleX: 0.96'f32, scaleY: 0.96'f32,
                                                           rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
      n.overlayInitialOpen = overlayInit
    outNodes.add(n)
    if w.kind == wkExpansionTile and ln.children.len > 0:
      let hdr = ln.children[0]
      let hRect = Rect(x: ln.rect.x, y: hdr.rect.y, w: max(0.0'f32, ln.rect.w - 28.0'f32),
                       h: hdr.rect.h)
      var hb = InteractiveNode(
        id: ln.autoId & ":header", kind: nkButton, zOrder: int32(outNodes.len),
        parentClipId: nextClip, parentId: ln.autoId, baseRect: hRect, rect: hRect,
        visible: true, baseVisible: true, cursor: ckPointer,
        styleNormal: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32,
                                     0.0'f32, 0.0'f32, 0.0'f32))
      hb.icon = emptyIconSpec()
      hb.excludeSemantics = true
      outNodes.add(hb)
    if w.clipChildren: nextClip = ln.autoId
    nodeParent = ln.autoId

  if not emitPanel:
    ## AUDIT §5.2: no-panel wrappers still register focus groups, and
    ## wkMouseRegion emits an invisible nkIcon hit node carrying its cursor
    ## (nkPanel is skipped by hit-testing, so the cursor was dropped).
    if w.focusGroup.len > 0: tagFocusGroup(ln.autoId, w.focusGroup, retained, ownerScope)
    if w.kind == wkMouseRegion:
      var mn = InteractiveNode(
        id: ln.autoId, kind: nkIcon, zOrder: int32(outNodes.len),
        parentClipId: curClip, parentId: curParent, baseRect: ln.rect, rect: ln.rect,
        visible: true, baseVisible: true, cursor: w.cursor,
        styleNormal: baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32))
      mn.icon = emptyIconSpec()
      mn.focusGroup = curGroup
      mn.skipFocus = curSkip
      mn.excludeSemantics = curExcl
      outNodes.add(mn)
      nodeParent = ln.autoId

  ## AUDIT §5.2: single-child scroll clips to its bounds and offsets the
  ## laid-out child by the retained scrollY (clamped to the content extent).
  var scScrollY = 0.0'f32
  var scScrollX = 0.0'f32
  if w.kind == wkSingleChildScroll:
    nextClip = ln.autoId
    if w.axis == axHorizontal:
      if ln.autoId in retained:
        scScrollX = retained[ln.autoId].scrollX
      let contentR = laidContentRight(ln)
      scScrollX = clamp(scScrollX, 0.0'f32, max(0.0'f32, contentR - (ln.rect.x + ln.rect.w)))
    else:
      if ln.autoId in retained:
        scScrollY = retained[ln.autoId].scrollY
      let contentB = laidContentBottom(ln)
      scScrollY = clamp(scScrollY, 0.0'f32, max(0.0'f32, contentB - (ln.rect.y + ln.rect.h)))
  for ci, ch0 in ln.children:
    var ch = ch0
    let childParent = if w.kind == wkExpansionTile and ci == 0:
                        ln.autoId & ":header"
                      else: nodeParent
    if w.kind == wkSemantics:
      ## Raw wkSemantics wrappers propagate label/hint/value/role to children.
      if w.semLabel.len > 0: ch.widget.semLabel = w.semLabel
      if w.semHint.len > 0: ch.widget.semHint = w.semHint
      if w.semValue.len > 0: ch.widget.semValue = w.semValue
      if w.semRole.len > 0: ch.widget.semRole = w.semRole
    if scScrollY != 0.0'f32:
      shiftSubtreeY(ch, -scScrollY)
    if scScrollX != 0.0'f32:
      shiftSubtreeX(ch, -scScrollX)
    if w.kind == wkAnimatedSwitcher:
      let childKey = if ch.widget.id.len > 0: ch.widget.id else: ch.autoId
      let swVal = switcherOpacity(retained, ln.autoId, ownerScope, childKey, w.animDuration)
      let beforeIdx = outNodes.len
      emitNodeFromWidget(ch, theme, ownerScope, nextClip, childParent, retained, store,
                         bakedScreens, outNodes, layoutRects, curGroup, curSkip, curExcl)
      if outNodes.len > beforeIdx:
        outNodes[beforeIdx].styleNormal.opacity *= swVal
    else:
      if w.kind == wkFittedBox and (ch.widget.kind == wkImage or ch.widget.imgId.len > 0):
        var fitted = ch
        fitted.widget.fit = w.fit
        fitted.rect = ln.rect
        emitNodeFromWidget(fitted, theme, ownerScope, nextClip, childParent, retained, store,
                           bakedScreens, outNodes, layoutRects, curGroup, curSkip, curExcl)
      else:
        emitNodeFromWidget(ch, theme, ownerScope, nextClip, childParent, retained, store,
                           bakedScreens, outNodes, layoutRects, curGroup, curSkip, curExcl)

  emitPostChildChrome(w, ln, theme, ownerScope, nextClip, retained, outNodes)

proc reconcileAndLayout*(root: Widget; winW, winH: float32; retained: var RetainedStateStore;
                         outNodes: var seq[InteractiveNode]; inputState: var UiInputState;
                         events: var seq[UiEvent]; measure: TextMeasurer;
                         store = initI18nStore(); theme = defaultDarkTheme();
                         bakedScreens = initTable[string, ScreenIR]();
                         layoutRects: ptr Table[string, Rect] = nil;
                         ownerScope = ""; rootPath = "__w";
                         scope: InheritedScope = defaultScope();
                         metrics: TextMetricsMeasurer = nil) =
  ## Reconciles widget tree against scope-isolated RetainedStateStore entries into outNodes.
  ## `scope` consumes theme override, textScale (font/line measurement + draw
  ## scale), direction (RTL row mirroring + text alignment) and is recorded on
  ## the prepared widget copy; window size is informational.
  var keys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.ownerScope == ownerScope: keys.add(k)
  for k in keys:
    var st = retained[k]; st.seenInFrame = false; retained[k] = st
  var effTheme = themeOf(scope, theme)
  let ts = max(0.0'f32, scope.textScale)
  if ts != 1.0'f32 and ts > 0.0'f32:
    effTheme.fontSizeBase = max(1.0'f32, effTheme.fontSizeBase * ts)
    effTheme.fontSizeTitle = max(1.0'f32, effTheme.fontSizeTitle * ts)
  let preparedRoot = prepareRetainedWidgets(root, retained, ownerScope, effTheme,
                                            scope.direction, ts)
  ## AUDIT IMP-07: mark every widget-tree id as live before the sweep, so only
  ## ids that left the tree are collected (hidden/offstage/route state kept).
  markTreeRetainedSeen(preparedRoot, rootPath, ownerScope, retained)

  let laid = layoutWidgetTree(preparedRoot, tight(winW, winH), measure, store, bakedScreens, rootPath,
                              metrics = metrics, retained = addr retained,
                              direction = scope.direction)
  outNodes.setLen(0)
  emitNodeFromWidget(laid, effTheme, ownerScope, "", "", retained, store, bakedScreens, outNodes, layoutRects)

  var deadKeys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.ownerScope == ownerScope and not v.seenInFrame: deadKeys.add(k)
  for k in deadKeys:
    fireUnmountFor(retained, k)
    retained.del(k)

  let outIndex = buildNodeIndex(outNodes)
  if inputState.focusedId.len > 0 and findNodeIndex(outIndex, inputState.focusedId) < 0:
    events.add(UiEvent(kind: evBlur, targetId: inputState.focusedId, rowIndex: NoRow))
    inputState.focusedId = ""
  if inputState.activeId.len > 0 and findNodeIndex(outIndex, inputState.activeId) < 0: inputState.activeId = ""
  if inputState.hoveredId.len > 0 and findNodeIndex(outIndex, inputState.hoveredId) < 0: inputState.hoveredId = ""
