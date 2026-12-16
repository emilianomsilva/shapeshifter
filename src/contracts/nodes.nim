## Pure UI screen IR and node contracts mirroring spec/ir_schema_v1.json & v2.0.0.
## Layer 1 (contracts): imports geometry and style only.

import ./[animation_types, geometry, layout_ext_types, layout_types, reactive_types, scene_types, style, terminal_types, typography_types, widget_types]

const
  IrSchemaVersion* = "1.0.0"   ## spec/ir_schema_v1.json
  IrSchemaVersionV2* = "2.0.0" ## spec/ir_schema_v2.json
  NoRow* = -1'i32              ## "no row" sentinel for list indices/events

type
  NodeKind* = enum
    nkPanel
    nkButton
    nkTextInput
    nkViewport
    nkTextArea
    nkRichText
    nkTable
    nkCheckbox
    nkRadio
    nkSelect
    nkSlider
    nkSwitch
    nkProgress
    nkIcon
    nkDocument
    nkTerminal

  LayoutDirection* = enum
    ldLtr
    ldRtl

  IconKind* = enum
    ikNone
    ikSettings
    ikSearch
    ikHome
    ikArrowLeft
    ikArrowRight
    ikArrowUp
    ikArrowDown
    ikChevronLeft
    ikChevronRight
    ikChevronDown
    ikChevronUp
    ikCheck
    ikClose
    ikAdd
    ikRemove
    ikDelete
    ikEdit
    ikMenu
    ikStar
    ikStarOutline
    ikPerson
    ikWarning
    ikInfo
    ikError
    ikFavorite
    ikFavoriteOutline
    ikLock
    ikUnlock
    ikVisibility
    ikVisibilityOff
    ikRefresh
    ikDownload
    ikUpload
    ikFolder
    ikFolderOpen
    ikFile
    ikImage
    ikCamera
    ikMic
    ikVolumeOn
    ikVolumeOff
    ikPlay
    ikPause
    ikStop
    ikMoreVertical
    ikMoreHorizontal
    ikSort
    ikFilter
    ikCalendar
    ikClock
    ikMail
    ikPhone

  IconSourceKind* = enum
    iksVector
    iksGlyph
    iksImage

  IconSpec* = object
    ## Resolved icon payload (ADR-013): semantic kind + one concrete source.
    kind*: IconKind
    source*: IconSourceKind
    codepoint*: int32 ## iksGlyph: font codepoint (usually Private Use Area)
    fontRole*: int32 ## iksGlyph: 0=primary family, 1=icon-font face
    paths*: seq[VectorPathOp] ## iksVector: normalized [0..1] paths in viewBox
    viewBoxW*: float32 ## iksVector viewBox width (paths normalized to 1.0)
    viewBoxH*: float32
    imageId*: string ## iksImage: baked/registered asset id
    useCurrentColor*: bool ## paths tint from resolved text color
    mirrorRtl*: bool ## directional icons flip in RTL locales

  ViewportSpec* = object
    ## Only meaningful when kind == nkViewport (zero-valued otherwise).
    rowHeight*: float32
    rowPaddingX*: float32
    rowHoverColor*: Color
    rowSelectedColor*: Color
    scrollbarThumbColor*: Color
    scrollbarTrackColor*: Color
    scrollbarWidth*: float32
    scrollbarRadius*: float32

  VectorOpKind* = enum
    voPolyline ## points = flat x,y pairs (legacy)
    voQuad ## points = [x0,y0, cx,cy, x1,y1] single quadratic Bezier
    voCubic ## points = [x0,y0, c1x,c1y, c2x,c2y, x1,y1] single cubic Bezier
    voArc ## points = [cx,cy, rx,ry, startDeg, endDeg]

  VectorPathOp* = object
    ## Normalized [0..1] polyline/polygon inside node.rect (flattened at build time).
    opKind*: VectorOpKind ## ADR-015 curve ops; flattened to polylines at emission
    points*: seq[float32]
    closed*: bool
    fillColor*: Color
    strokeColor*: Color
    strokeWidth*: float32
    strokeCap*: int32 ## ADR-015: 0 butt, 1 round, 2 square (draw_cmd.StrokeCapKind ordinal)
    strokeJoin*: int32 ## ADR-015: 0 miter, 1 round, 2 bevel

  ImageAsset* = object
    id*: string
    mimeType*: string
    dataBase64*: string
    width*: int32  ## baked natural pixel width (0 = sniff from dataBase64)
    height*: int32 ## baked natural pixel height (0 = sniff from dataBase64)

  VirtualListState* = object
    ## Runtime-only (never serialized). Owned by the core for nkViewport nodes.
    itemCount*: int32
    scrollY*: float32
    scrollX*: float32 ## horizontal scroll (parity Phase 3 lists)
    axisHorizontal*: bool ## true for horizontal list/grid/page viewports
    pageIndex*: int32 ## wkPageView current page (0-based)
    crossCount*: int32 ## wkGridView column count; 0 = single-column list
    crossSpacing*: float32 ## wkGridView cell spacing px
    childAspect*: float32 ## wkGridView cell w/h ratio (0 = uses rowHeight)
    isPageView*: bool ## wkPageView full-width page items + snap
    hasScrollContent*: bool ## wkSingleChildScroll draws scrollbar from itemCount even with rows.len == 0
    physics*: ScrollPhysics ## spClamping / spBouncing / spNeverScroll
    selectedIndex*: int32 ## NoRow when nothing is selected
    hoveredIndex*: int32  ## NoRow when the pointer is not over a row
    draggingScrollbar*: bool
    dragGrabOffsetY*: float32
    scrollbarHovered*: bool
    scrollTargetY*: float32 ## runtime-only smooth-wheel chase target (AUDIT §6.2)
    scrollTargetX*: float32
    hasScrollTarget*: bool
    draggingPage*: bool ## runtime-only swipe/drag paging state (WF-07)
    pageDragStartX*: float32
    pageDragStartScroll*: float32

  DocBlockHint* = object
    kind*: string
    headingLevel*: int32
    ordered*: bool
    taskChecked*: bool
    taskId*: string
    spans*: seq[RichSpan]

  WidgetHintSpec* = object
    hasHint*: bool
    widgetKind*: string
    action*: string
    variant*: string
    gap*: float32
    wrap*: bool
    scrollY*: bool
    flexGrow*: float32
    crossAlign*: string
    mainAlign*: string
    docBlocks*: seq[DocBlockHint]

  InteractiveNode* = object
    # ---- Baked IR data (serialized in *.ssir.json) ----
    id*: string
    kind*: NodeKind
    zOrder*: int32
    parentClipId*: string ## "" when not clipped by an ancestor
    baseRect*: Rect       ## rect at reference viewport R1
    anchor*: AnchorSpec
    styleNormal*: VisualStyle
    styleHover*: VisualStyle
    styleActive*: VisualStyle
    styleFocus*: VisualStyle
    text*: string               ## label (panel/button) or initial value (textInput)
    i18nKey*: string            ## "" when the label is not localized
    placeholder*: string        ## textInput only, "" otherwise
    placeholderI18nKey*: string
    placeholderColor*: Color
    overflowPolicy*: OverflowPolicy
    minFontSize*: float32
    textVAlign*: TextVAlign
    cursor*: CursorKind
    disabled*: bool
    visible*: bool
    viewport*: ViewportSpec
    imageId*: string            ## optional baked image asset ID (IR v2)
    fit*: BoxFit                ## draw-time BoxFit for imageId (default bfFill = legacy stretch)
    svgPaths*: seq[VectorPathOp] ## optional baked SVG paths (IR v2)
    # ---- Phase 8 Motion, Transforms & Overlays (IR v2, optional) ----
    parentId*: string           ## nearest tagged ancestor ID for transform/overlay cascading
    transitions*: seq[TransitionSpec]
    animation*: AnimationSpec
    overlay*: OverlaySpec
    overlayInitialOpen*: bool
    # ---- Phase 9 Rich Typography & Multi-Line Editing (IR v2, optional) ----
    textArea*: TextAreaSpec
    spans*: seq[RichSpan]
    # ---- Phase 10 Runtime Flexbox, Grid & Breakpoints (IR v2, optional) ----
    baseVisible*: bool
    baseLayout*: ContainerLayout
    layout*: ContainerLayout
    baseFlexItem*: FlexItemSpec
    flexItem*: FlexItemSpec
    breakpoints*: seq[BreakpointOverride]
    bpHidNode*: bool
    # ---- Phase 11 Accessibility Metadata (IR v2, optional) ----
    a11yRole*: string           ## ARIA role override ("button", "textbox", "list", etc.)
    a11yLabel*: string          ## aria-label / accessible name override
    a11yHint*: string           ## runtime semantics hint (parity Phase 11)
    a11yValue*: string          ## runtime semantics value text (Phase 11)
    # ---- Phase 12 Reactive State, Class Deltas & Split-Docking (IR v2, optional) ----
    bindKey*: string
    bindAttr*: BindTarget
    activeClasses*: seq[string]
    classDeltas*: seq[StyleDelta]
    dockZone*: DockZone
    dockTitle*: string
    splitRatio*: float32
    baseStyleNormal*: VisualStyle
    # ---- Formatted Tables & HTML Form Controls (IR v2, optional) ----
    table*: TableSpec
    tableState*: TableState
    form*: FormControlSpec
    # ---- Declarative 2D (PixiJS) & 3D (Three.js) Scenes (IR v2, optional) ----
    icon*: IconSpec ## nkIcon payload; also leading icon for nkButton (Phase Icons)
    termSpec*: TerminalLaunchSpec ## nkTerminal launch spec (ADR-019); host state lives in retained store
    scene2d*: Scene2D
    hasScene2d*: bool
    scene3d*: Scene3D
    hasScene3d*: bool
    widgetHint*: WidgetHintSpec
    # ---- Runtime-only state (never serialized) ----
    rect*: Rect                 ## resolved by anchor_solver for the current window
    displayText*: string        ## localized label actually drawn (panel/button)
    wrappedText*: bool          ## runtime-only (Phase 17): word-wrap displayText across rect width when drawn
    displayPlaceholder*: string ## localized placeholder actually drawn (textInput)
    readOnly*: bool             ## runtime-only (ADR-015 follow-up): selectable text accepts selection, never edits
    dragRegion*: bool           ## runtime-only: CSD titlebar drag area (Wayland move)
    caretRuneIdx*: int32        ## caret position in Unicode code points
    selectionAnchor*: int32     ## == caretRuneIdx means "no selection"
    scrollOffsetX*: float32     ## horizontal text scroll of a textInput
    preeditText*: string        ## runtime-only active IME composition preedit
    preeditCursor*: int32       ## caret rune offset within preeditText
    list*: VirtualListState     ## nkViewport only
    taState*: TextAreaState     ## nkTextArea only
    # ---- Phase 1/11 Accessibility & Focus runtime flags (never serialized) ----
    focusGroup*: string         ## enclosing wkFocusScope group id (traversal grouping)
    skipFocus*: bool            ## Widget.skipFocus: excluded from focus traversal
    excludeSemantics*: bool     ## excludeSemantics: layout stays, a11y tree skips subtree
    rangeLowActive*: bool       ## range slider keyboard/adjust active thumb is low

  ScreenIR* = object
    schemaVersion*: string
    screenId*: string
    title*: string
    titleI18nKey*: string
    direction*: LayoutDirection
    baseDirection*: LayoutDirection ## baked direction before runtime locale RTL mirroring
    mirroredRtl*: bool
    backgroundColor*: Color
    fontFamily*: string
    refW1*: float32
    refH1*: float32
    refW2*: float32
    refH2*: float32
    minWindowW*: float32
    minWindowH*: float32
    images*: seq[ImageAsset]
    animations*: seq[KeyframeDef]
    nodes*: seq[InteractiveNode]
