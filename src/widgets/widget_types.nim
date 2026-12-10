## Pure Declarative Widget Descriptions & Retained Ephemeral State Contracts.
## Layer 2.5 (widgets): imports contracts/*, ./constraints, std/tables ONLY.

import std/tables
import contracts/[geometry, scene_types, style]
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
    wkVirtualList
    wkBakedView       ## Embeds a pre-baked ScreenIR (*.ssir.json) inside widgets
    wkCustomViewport  ## Exposes resolved Rect for custom 2D/3D/CAD painters
    wkScene2D         ## First-class PixiJS-style 2D SceneGraph widget
    wkScene3D         ## First-class Three.js-style 3D Scene widget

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
    listItemCount*: int32     ## wkVirtualList
    listRowHeight*: float32   ## wkVirtualList
    bakedScreenId*: string    ## wkBakedView
    scene2d*: Scene2D         ## wkScene2D
    scene3d*: Scene3D         ## wkScene3D
    clipChildren*: bool
    children*: seq[Widget]

  RetainedWidgetState* = object
    ownerScope*: string       ## Empty for standalone root; viewportId when mounted inside HTML
    caretRuneIdx*: int32
    selectionAnchor*: int32
    scrollOffsetX*: float32
    scrollY*: float32
    selectedRow*: int32
    hoveredRow*: int32
    checked*: bool
    lastWidgetChecked*: bool
    hasCheckedInit*: bool
    selectedIndex*: int32
    sliderValue*: float32
    hasFormInit*: bool
    textValue*: string
    lastWidgetText*: string
    hasTextInit*: bool
    hoverT*: float32          ## Smooth 0.0..1.0 transition progress
    seenInFrame*: bool        ## GC mark bit during reconciler pass

  RetainedStateStore* = Table[string, RetainedWidgetState]

func hasExplicitWidth*(w: Widget): bool {.inline.} = w.fixedW >= 0.0'f32
func hasExplicitHeight*(w: Widget): bool {.inline.} = w.fixedH >= 0.0'f32
