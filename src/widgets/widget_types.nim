## Pure Declarative Widget Descriptions & Retained Ephemeral State Contracts.
## Layer 2.5 (widgets): imports contracts/*, core/document_view (document props
## surface only), ./constraints, std/tables. Layer 2.5 may import core/*.

import std/tables
import contracts/[events, geometry, layout_ext_types, nodes, scene_types, style, terminal_types, typography_types, widget_types]
export layout_ext_types
import core/document_view
export document_view ## DocBlock/DocStyles/DocViewHost surface for wkDocument props
import ./constraints

type
  WidgetKind* = enum
    wkRow
    wkColumn
    wkStack
    wkExpanded
    wkFlexible
    wkPadding
    wkAlign
    wkSizedBox
    wkContainer
    wkScaffold
    wkDivider
    wkText
    wkButton
    wkTextInput
    wkCheckbox
    wkBakedView       ## Embeds a pre-baked ScreenIR (*.ssir.json) inside widgets
    wkCustomViewport  ## Exposes resolved Rect for custom 2D/3D/CAD painters
    wkScene2D         ## First-class PixiJS-style 2D SceneGraph widget
    wkScene3D         ## First-class Three.js-style 3D Scene widget
    wkTable           ## Formatted sortable multi-column table (Phase 16)
    wkTextArea        ## Multi-line text editing with line numbers/undo (Phase 16)
    wkRichText        ## Inline rich spans: bold/italic/code/links (Phase 16)
    wkRadio           ## Radio button, group-exclusive via radioGroup (Phase 16)
    wkSelect          ## Dropdown select with popup options (Phase 16)
    wkSlider          ## Value slider with step quantization (Phase 16)
    wkWrap            ## Flow/wrap container: greedy lines along main axis (Phase 17)
    wkPositioned      ## Stack child with explicit offsets (parity Phase 2)
    wkConstrainedBox  ## min/max size clamp around one child (Phase 2)
    wkAspectRatio     ## size forced to w/h ratio (Phase 2)
    wkFittedBox       ## child scaled into box per BoxFit (Phase 2)
    wkFractionallySized ## fraction of bounded parent size (Phase 2)
    wkOverflowBox     ## child may overflow parent bounds (Phase 2)
    wkIntrinsicWidth  ## tight width from child intrinsic width (Phase 2)
    wkIntrinsicHeight ## tight height from child intrinsic height (Phase 2)
    wkOffstage        ## laid out but not painted/hit when offstage (Phase 2)
    wkBaseline        ## baseline-aligned single child box (Phase 2)
    wkListView        ## scrollable fixed-extent list (parity Phase 3)
    wkGridView        ## scrollable grid (Phase 3)
    wkPageView        ## paging viewport (Phase 1/3)
    wkSingleChildScroll ## scrollable single child (Phase 3)
    wkGestureDetector ## gesture recognizer boundary (parity Phase 4)
    wkAbsorbPointer   ## blocks pointer hits to subtree (Phase 4)
    wkIgnorePointer   ## transparent to pointer hits (Phase 4)
    wkMouseRegion     ## cursor/hover boundary (Phase 4)
    wkFocusScope      ## focus traversal group (Phase 4)
    wkAnimatedBuilder ## builder re-run per animation value (parity Phase 5)
    wkAnimatedContainer ## implicit style animation (Phase 5)
    wkAnimatedSwitcher ## keyed child transition (Phase 5)
    wkNavigator       ## route-stack host (parity Phase 6)
    wkDialog          ## modal dialog surface (Phase 6)
    wkBottomSheet     ## bottom-anchored sheet surface (Phase 6)
    wkPopupMenu       ## anchored popup menu surface (Phase 6)
    wkTooltip         ## hover tooltip surface (Phase 6)
    wkAppBar          ## top application bar (parity Phase 7)
    wkTabBar          ## tab selector row (Phase 7)
    wkTabView         ## selected tab page host (Phase 7)
    wkSwitch          ## on/off switch (Phase 7)
    wkChip            ## compact tag/action chip (Phase 7)
    wkProgress        ## linear/circular progress (Phase 7)
    wkListTile        ## leading/title/trailing row (Phase 7)
    wkCard            ## elevated surface card (Phase 7)
    wkExpansionTile   ## expandable header+body (Phase 7)
    wkAvatar          ## circular image/initials avatar (Phase 7)
    wkBadge           ## count badge overlay box (Phase 7)
    wkStepper         ## stepped flow container (Phase 7)
    wkDatePicker      ## calendar date dialog (Phase 7 P1)
    wkTimePicker      ## time dialog (Phase 7 P1)
    wkSelectableText  ## copyable selectable text (parity Phase 8)
    wkTextField       ## decorated text field (Phase 8)
    wkImage           ## fitted image box (Phase 8)
    wkSemantics       ## semantics boundary (parity Phase 11)
    wkSnapshot        ## loading/data/error snapshot host (parity Phase 9)
    wkIcon            ## resolved icon glyph/vector/image (ADR-013)
    wkDocument        ## Scrollable block-document view (core/document_view)
    wkTerminal        ## Embedded PTY terminal (ADR-011; host PTY ops injected by app)

  TabGroupStyle* = enum
    tgTabs      ## underline tab strip (tabBar)
    tgNavBar    ## bottom navigation bar (navigationBar)
    tgNavRail   ## vertical navigation rail (navigationRail)
    tgSegmented ## joined segment buttons (segmented)

  ButtonVariant* = enum
    bvDefault
    bvPrimary
    bvNav
    bvGhost
    bvDanger

  Widget* = object
    id*: string               ## Stable key (required for interactive widgets; auto-path for containers)
    kind*: WidgetKind
    flex*: int32              ## > 0 when wrapped in Expanded/Flexible
    padding*: EdgeInsets
    gap*: float32
    mainAlign*: MainAxisAlignment
    crossAlign*: CrossAxisAlignment
    alignX*: float32          ## 0.0 (start) .. 0.5 (center) .. 1.0 (end)
    alignY*: float32
    fixedW*: float32          ## < 0 means unconstrained / intrinsic
    fixedH*: float32          ## < 0 means unconstrained / intrinsic
    styleNormal*: VisualStyle
    styleHover*: VisualStyle
    styleActive*: VisualStyle
    styleFocus*: VisualStyle
    hasExplicitStyle*: bool
    cursor*: CursorKind
    text*: string
    i18nKey*: string
    i18nArgs*: Table[string, string]
    placeholder*: string
    placeholderI18nKey*: string
    placeholderColor*: Color
    overflowPolicy*: OverflowPolicy
    minFontSize*: float32
    disabled*: bool
    visible*: bool
    variant*: ButtonVariant
    checked*: bool            ## wkCheckbox
    accentColor*: Color       ## wkCheckbox
    listItemCount*: int32     ## wkListView/wkGridView/wkPageView (and document/table rows)
    listRowHeight*: float32   ## wkListView/wkGridView row/cell height
    bakedScreenId*: string    ## wkBakedView
    scene2d*: Scene2D         ## wkScene2D
    scene3d*: Scene3D         ## wkScene3D
    tableSpec*: TableSpec     ## wkTable (columns + initialRows + theme colors)
    spans*: seq[RichSpan]     ## wkRichText inline segments
    textAreaSpec*: TextAreaSpec ## wkTextArea (line numbers, wrap, gutter)
    docBlocks*: seq[DocBlock] ## wkDocument app-supplied blocks (prop)
    docStyles*: DocStyles     ## wkDocument style policy (prop)
    docBlocksVersion*: int32  ## wkDocument blocks cache key (prop)
    docStyleKey*: int32       ## wkDocument styles cache key (prop)
    termSpec*: TerminalLaunchSpec ## wkTerminal spawn spec (prop, ADR-011)
    radioGroup*: string       ## wkRadio exclusivity group ("" = independent)
    sliderMin*: float32       ## wkSlider
    sliderMax*: float32       ## wkSlider
    sliderStep*: float32      ## wkSlider (0 = continuous)
    sliderValue*: float32     ## wkSlider initial value (prop)
    isRange*: bool            ## wkSlider dual-thumb range mode (rangeSlider)
    options*: seq[string]     ## wkSelect popup options
    selectedIndex*: int32     ## wkSelect initial selection (prop)
    onEvent*: proc (ev: UiEvent) {.closure.} ## ADR-008 Nim sugar: any event for this id
    onPress*: proc () {.closure.} ## ADR-008 Nim sugar: wkButton evClick
    wrapText*: bool           ## wkText: word-wrap within constrained width (Phase 17)
    clipChildren*: bool
    # ---- Parity extensions (Phases 2-11; additive, defaults preserve v1) ----
    minW*: float32            ## wkConstrainedBox minimum width (0 = none)
    minH*: float32            ## wkConstrainedBox minimum height (0 = none)
    maxW*: float32            ## wkConstrainedBox maximum width (0 = none)
    maxH*: float32            ## wkConstrainedBox maximum height (0 = none)
    aspect*: float32          ## wkAspectRatio w/h ratio (0 = unset)
    fit*: BoxFit              ## wkFittedBox / wkImage fit policy
    fracW*: float32           ## wkFractionallySized width factor (-1 = unset)
    fracH*: float32           ## wkFractionallySized height factor (-1 = unset)
    offstage*: bool           ## wkOffstage hidden-but-laid-out flag
    posL*: float32            ## wkPositioned offsets (-1 = unset)
    posR*: float32
    posT*: float32
    posB*: float32
    scrollPhys*: ScrollPhysics ## wkListView/Grid/Page physics policy
    axis*: AxisKind           ## scroll/viewport main axis
    crossCount*: int32        ## wkGridView columns (0 = unspecified)
    crossSpacing*: float32    ## wkGridView cross-axis spacing
    childAspect*: float32     ## wkGridView cell w/h (0 = uses rowHeight)
    semLabel*: string         ## wkSemantics / a11y accessible name override
    semHint*: string          ## wkSemantics hint text
    semValue*: string         ## wkSemantics value text
    semRole*: string          ## explicit a11y role override (e.g. "tab"/"image")
    semExcluded*: bool        ## excludeSemantics: layout stays, a11y tree skips
    imgId*: string            ## wkImage baked asset id
    initialRoute*: string     ## wkNavigator initial route id
    pages*: seq[Widget]       ## wkPageView/wkTabView full page list
    pageIndex*: int32         ## wkPageView initial page prop
    animBuilder*: proc (v: float32): Widget {.closure.} ## wkAnimatedBuilder live builder
    ctrlValue*: float32       ## controller snapshot at construction
    ctrlElapsed*: float32
    ctrlPlaying*: bool
    ctrlCurve*: int32
    hasTabSel*: bool          ## wkTabBar/wkTabView selected index present
    tabSel*: int32            ## selected tab index prop
    tabStyle*: TabGroupStyle  ## wkTabBar visual/layout preset (tabs/navBar/navRail/segmented)
    expandedInit*: bool       ## wkExpansionTile initial expansion
    hasExpandedInit*: bool    ## expandedInit present flag
    progValue*: float32       ## wkProgress value 0..1
    progIndeterminate*: bool  ## wkProgress indeterminate mode
    rangeLo*: float32         ## wkSlider range low thumb value
    rangeHi*: float32         ## wkSlider range high thumb value
    circular*: bool           ## wkProgress circular arc mode
    snapKind*: int32          ## wkSnapshot: 0 loading, 1 data, 2 error
    skipFocus*: bool          ## focus traversal opt-out
    focusGroup*: string       ## wkFocusScope group id
    animDuration*: float32    ## implicit animation duration seconds (0 = instant)
    iconSpec*: IconSpec       ## wkIcon/wkButton icon payload (ADR-013)
    iconSize*: float32        ## wkIcon rendered size px (0 = 24); wkButton icon-only size
    iconOnly*: bool           ## wkButton icon-only square mode (iconButton)
    iconPaths*: seq[VectorPathOp] ## wkButton leading icon, normalized [0..1] paths (empty = no icon)
    onGesture*: proc (ev: UiEvent) {.closure.} ## wkGestureDetector any-gesture sugar
    onTap*: proc () {.closure.} ## wkGestureDetector tap sugar
    onMountHook*: proc () {.closure.} ## retained first-mount hook (Phase 1)
    onUnmountHook*: proc () {.closure.} ## retained sweep/dispose hook (Phase 1)
    overlayOpen*: bool        ## wkDialog/wkBottomSheet/wkPopupMenu/wkTooltip initial open state
    hasOverlayOpen*: bool     ## explicit overlayOpen prop present
    triggerId*: string        ## wkDialog/wkBottomSheet/wkPopupMenu/wkTooltip trigger widget id
    children*: seq[Widget]

  RetainedWidgetState* = object
    ownerScope*: string       ## Empty for standalone root; viewportId when mounted inside HTML
    caretRuneIdx*: int32
    selectionAnchor*: int32
    scrollOffsetX*: float32
    scrollX*: float32
    scrollY*: float32
    selectedRow*: int32
    hoveredRow*: int32
    checked*: bool
    lastWidgetChecked*: bool
    hasCheckedInit*: bool
    selectedIndex*: int32
    sliderValue*: float32
    selectOpen*: bool ## wkSelect popup open state (retained across rebuilds)
    hasFormInit*: bool
    textValue*: string
    lastWidgetText*: string
    hasTextInit*: bool
    hoverT*: float32          ## Smooth 0.0..1.0 transition progress
    tableRows*: seq[seq[string]] ## wkTable rows (retained across rebuilds)
    lastWidgetRows*: seq[seq[string]] ## last wkTable prop rows (change detection)
    hasTableInit*: bool
    sortCol*: int32           ## wkTable current sort column (NoRow-like -1 = none)
    sortDescending*: bool     ## wkTable sort direction
    taUndo*: seq[UndoSnapshot] ## nkTextArea/nkTextInput undo history (retained)
    taRedo*: seq[UndoSnapshot] ## nkTextArea/nkTextInput redo history (retained)
    taRevision*: int32        ## nkTextArea textRevision across rebuilds
    taWrapLines*: seq[VisualLine] ## nkTextArea cached wrapped lines
    taWrapTextRevision*: int32
    taWrapWidth*: float32
    taWrapFontSize*: float32
    taWrapFontWeight*: int32
    taWrapMono*: bool
    taWrapWordWrap*: bool
    taWrapValid*: bool
    # ---- Transient drag / glide state (AUDIT IMP-06) ----
    draggingSlider*: bool       ## nkSlider thumb drag in flight
    draggingListScrollbar*: bool ## nkViewport scrollbar drag in flight
    listGrabOffsetY*: float32   ## nkViewport scrollbar grab offset
    listScrollTargetY*: float32 ## nkViewport smooth-wheel glide target
    listScrollTargetX*: float32
    listHasScrollTarget*: bool
    draggingTableScrollbar*: bool ## nkTable scrollbar drag in flight
    tableGrabOffsetY*: float32  ## nkTable scrollbar grab offset
    docHost*: DocViewHost     ## wkDocument retained host (view+blocks+scroll+hover)
    termHost*: TerminalHost   ## wkTerminal retained parser/grid/PTY host (ADR-011)
    hasDocInit*: bool         ## wkDocument host initialized from props
    # ---- Parity retained extensions (Phases 1-11) ----
    pageIdx*: int32           ## wkPageView current page
    tabIndex*: int32          ## wkTabBar/wkTabView selected index (-1 = none)
    expanded*: bool           ## wkExpansionTile expansion state
    hasPageCtrlInit*: bool    ## pageIdx initialized from widget prop
    hasTabInit*: bool         ## tabIndex initialized from widget prop
    hasExpandedInitR*: bool   ## expanded initialized from widget prop
    switcherChildId*: string  ## wkAnimatedSwitcher current child key (was routeResult)
    overlayOpenR*: bool       ## overlay open state owned by retained reconciler
    hasOverlayInit*: bool     ## overlayOpenR initialized from prop
    # ---- wkAnimatedBuilder retained controller (WF-05) ----
    ctrlValue*: float32
    ctrlElapsed*: float32
    ctrlDuration*: float32
    ctrlPlaying*: bool
    ctrlCurve*: int32
    hasCtrlInit*: bool
    ctrlPropValue*: float32
    ctrlPropElapsed*: float32
    ctrlPropDuration*: float32
    ctrlPropPlaying*: bool
    ctrlPropCurve*: int32
    rangeLo*: float32         ## wkSlider range low thumb (retained across rebuilds)
    rangeHi*: float32         ## wkSlider range high thumb
    animWFrom*, animWTo*: float32   ## wkAnimatedContainer size channels
    animHFrom*, animHTo*: float32
    animBgFrom*, animBgTo*: Color
    progVal*: float32         ## wkProgress retained value 0..1
    routeStack*: seq[string]  ## wkNavigator route id stack (bottom..top)
    routeResult*: string      ## last popped route result payload
    animFrom*: float32        ## implicit-animation start value
    animTo*: float32          ## implicit-animation target value
    animElapsed*: float32     ## implicit-animation elapsed seconds
    animDurationR*: float32   ## implicit-animation retained duration
    animActive*: bool         ## implicit-animation in flight
    focusGroupR*: string      ## retained focus scope group
    rangeLowActive*: bool     ## range slider active thumb is low
    mountHook*: proc () {.closure.} ## fires once on first retained mount
    unmountHook*: proc () {.closure.} ## fires once on sweep/dispose
    seenInFrame*: bool        ## GC mark bit during reconciler pass

  RetainedStateStore* = Table[string, RetainedWidgetState]

func hasExplicitWidth*(w: Widget): bool {.inline.} = w.fixedW >= 0.0'f32
func hasExplicitHeight*(w: Widget): bool {.inline.} = w.fixedH >= 0.0'f32
