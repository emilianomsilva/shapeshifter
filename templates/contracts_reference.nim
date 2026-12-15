## templates/contracts_reference.nim
## ===========================================================================
## Reference pure contracts for shapeshifter IR v1 / DrawCmd v1 / i18n v1.
##
## * Normative source of truth: spec/*.json (this file mirrors the frozen v1
##   baseline; live contracts have since grown to 15 modules in src/contracts/,
##   including v2 animation/layout/scene/os/typography/widget/layout_ext types,
##   ADR-013 monospace + ADR-015 DrawCmd fields, and IconSpec).
## * Phase 0 split this reference into the original contract modules
##   {geometry,style,nodes,events,draw_cmd,i18n_types,target_types}.nim
##   WITHOUT changing any name or type; later phases added the remaining
##   modules (see docs/10_MULTI_LANGUAGE_TARGET_SPEC.md Layer 1).
## * Layer rule: imports nothing except std/tables. No OS, no C FFI.
## * Numerics are fixed-width (float32, int32, uint8) for cross-language parity.
## * Verified: compiles with zero diagnostics under the repository nim.cfg
##   (Nim 2.4.2) and is checked by `nimble gate`.
## ===========================================================================

import std/tables

const
  IrSchemaVersion* = "1.0.0"       ## spec/ir_schema_v1.json
  DrawCmdSchemaVersion* = "1.0.0"  ## spec/draw_cmd_schema_v1.json
  I18nSchemaVersion* = "1.0.0"     ## spec/i18n_catalog_schema_v1.json
  CaretBlinkPeriod* = 0.53'f32     ## seconds between caret visibility toggles
  NoRow* = -1'i32                  ## "no row" sentinel for list indices/events

# ----------------------------------------------------------------- geometry.nim
type
  Rect* = object
    x*: float32
    y*: float32
    w*: float32
    h*: float32

  Color* = object
    r*: uint8
    g*: uint8
    b*: uint8
    a*: uint8

  EdgeInsets* = object
    top*: float32
    right*: float32
    bottom*: float32
    left*: float32

  AnchorSpec* = object
    ax*: float32   ## x shift per logical pixel of window width delta
    ay*: float32   ## y shift per logical pixel of window height delta
    aw*: float32   ## width growth per logical pixel of window width delta
    ah*: float32   ## height growth per logical pixel of window height delta
    minW*: float32 ## lower clamp for resolved width (CSS min-width, else 0)
    minH*: float32 ## lower clamp for resolved height (CSS min-height, else 0)

# -------------------------------------------------------------------- style.nim
type
  TextAlign* = enum
    taLeft
    taCenter
    taRight

  TextVAlign* = enum
    tvTop
    tvCenter

  OverflowPolicy* = enum
    opEllipsis
    opClip
    opShrinkToFit

  CursorKind* = enum
    ckDefault
    ckPointer
    ckText

  VisualStyle* = object
    bgColor*: Color
    borderColor*: Color
    textColor*: Color
    selectionColor*: Color
    borderWidth*: float32 ## uniform border width, logical px
    radius*: float32      ## uniform corner radius, logical px
    fontSize*: float32    ## logical px
    lineHeight*: float32  ## logical px (CSS "normal" is baked as 1.2 * fontSize)
    fontWeight*: int32    ## CSS weight 100..900; MVP renders >= 600 as Bold
    opacity*: float32     ## 0.0 .. 1.0, multiplies every color alpha
    padding*: EdgeInsets
    textAlign*: TextAlign

# -------------------------------------------------------------------- nodes.nim
type
  NodeKind* = enum
    nkPanel
    nkButton
    nkTextInput
    nkViewport

  LayoutDirection* = enum
    ldLtr
    ldRtl

  ViewportSpec* = object
    ## Only meaningful when kind == nkViewport (zero-valued otherwise).
    rowHeight*: float32
    rowPaddingX*: float32
    rowHoverColor*: Color
    rowSelectedColor*: Color
    scrollbarThumbColor*: Color

  VirtualListState* = object
    ## Runtime-only (never serialized). Owned by the core for nkViewport nodes.
    itemCount*: int32
    scrollY*: float32
    selectedIndex*: int32 ## NoRow when nothing is selected
    hoveredIndex*: int32  ## NoRow when the pointer is not over a row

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
    # ---- Runtime-only state (never serialized) ----
    rect*: Rect                 ## resolved by anchor_solver for the current window
    displayText*: string        ## localized label actually drawn (panel/button)
    displayPlaceholder*: string ## localized placeholder actually drawn (textInput)
    caretRuneIdx*: int32        ## caret position in Unicode code points
    selectionAnchor*: int32     ## == caretRuneIdx means "no selection"
    scrollOffsetX*: float32     ## horizontal text scroll of a textInput
    list*: VirtualListState     ## nkViewport only

  ScreenIR* = object
    schemaVersion*: string
    screenId*: string
    title*: string
    titleI18nKey*: string
    direction*: LayoutDirection
    backgroundColor*: Color
    fontFamily*: string
    refW1*: float32
    refH1*: float32
    refW2*: float32
    refH2*: float32
    minWindowW*: float32
    minWindowH*: float32
    nodes*: seq[InteractiveNode]

# ------------------------------------------------------------------- events.nim
type
  UiEventKind* = enum
    evClick
    evMouseEnter
    evMouseLeave
    evFocus
    evBlur
    evChange
    evSubmit
    evListSelect

  UiEvent* = object
    kind*: UiEventKind
    targetId*: string
    rowIndex*: int32 ## evListSelect only; NoRow for every other kind

  KeyAction* = enum
    kaNone
    kaBackspace
    kaDelete
    kaLeft
    kaRight
    kaHome
    kaEnd
    kaEnter
    kaTab
    kaCopy
    kaCut
    kaPaste
    kaSelectAll

  TextInputEvent* = object
    textInput*: string    ## committed UTF-8 text typed this frame ("" if none)
    keyAction*: KeyAction
    shiftDown*: bool
    ctrlDown*: bool       ## Ctrl on Linux/Windows, Cmd on macOS

  UiInputState* = object
    # ---- Per-frame pointer input (written by the platform backend) ----
    mouseX*: float32 ## logical px
    mouseY*: float32
    wheelDeltaY*: float32 ## +1.0 per notch away from the user
    mouseDown*: bool
    mouseJustPressed*: bool
    mouseJustReleased*: bool
    # ---- Persistent interaction state (owned by the core) ----
    hoveredId*: string
    activeId*: string
    focusedId*: string
    caretBlinkTimer*: float32
    caretVisible*: bool

# ----------------------------------------------------------------- draw_cmd.nim
type
  DrawCmdKind* = enum
    cmdRect
    cmdText
    cmdClipPush
    cmdClipPop

  DrawCmd* = object
    case kind*: DrawCmdKind
    of cmdRect:
      rect*: Rect
      fillColor*: Color
      borderColor*: Color
      borderWidth*: float32
      radius*: float32
    of cmdText:
      x*: float32          ## left edge of the line box, logical px
      y*: float32          ## top edge of the line box, logical px
      lineHeight*: float32 ## glyphs are vertically centered in the line box
      text*: string
      fontSize*: float32
      fontWeight*: int32
      color*: Color
    of cmdClipPush:
      clipRect*: Rect
    of cmdClipPop:
      discard

# --------------------------------------------------------------- i18n_types.nim
type
  MessageKind* = enum
    mkText
    mkPlural

  Message* = object
    case kind*: MessageKind
    of mkText:
      text*: string
    of mkPlural:
      zero*: string
      one*: string
      other*: string
      hasZero*: bool
      hasOne*: bool

  LocaleCatalog* = object
    schemaVersion*: string
    locale*: string ## BCP 47 tag, e.g. "en-US"
    displayName*: string
    direction*: LayoutDirection
    messages*: Table[string, Message]

  TextMeasurer* = proc (text: string; fontSize: float32;
                        fontWeight: int32): float32 {.closure, gcsafe, raises: [].}
    ## Returns the advance width in logical px of a single line of UTF-8 text.

  ClipboardOps* = object
    getText*: proc (): string {.closure, gcsafe, raises: [].}
    setText*: proc (text: string) {.closure, gcsafe, raises: [].}

# ------------------------------------------------------------- target_types.nim
type
  TargetLang* = enum
    tlNim
    tlRust
    tlPy
    tlGo
    tlOdin
    tlZig
    tlC
