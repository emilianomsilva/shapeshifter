## Pure OS shell integration & Accessibility Tree contracts (IR v2.0.0 Phase 11).
## Layer 1 (contracts): zero OS/C FFI imports; fixed-width numerics.

import ./geometry

type
  A11yRole* = enum
    arWindow
    arGroup
    arButton
    arTextBox
    arList
    arListItem
    arDialog
    arLink
    arHeading
    arSlider
    arSwitch
    arProgress
    arTab
    arImage

  A11yNode* = object
    id*: string
    parentId*: string
    role*: A11yRole
    name*: string
    value*: string
    rect*: Rect
    focusable*: bool
    focused*: bool
    disabled*: bool
    expanded*: bool
    hidden*: bool
    children*: seq[string]
    hint*: string  ## semantics hint (Phase 11)

  A11yTree* = object
    rootTitle*: string
    focusedId*: string
    nodes*: seq[A11yNode]
    announcement*: string

  OsAppearance* = object
    ## Live OS appearance snapshot (ADR-017): queried by backends/os_services.
    darkMode*: bool
    accentColor*: Color
    hasAccent*: bool ## false when the OS exposes no accent (Linux portals vary)
    fontScale*: float32 ## text scaling factor (1.0 = default)
    fontFamily*: string ## system UI font family when known ("" otherwise)
    reducedMotion*: bool
    highContrast*: bool

  PlatformCapabilities* = object
    ## Explicit per-backend capability flags (IMP-28: no silent no-ops).
    canMaximize*: bool
    canFullscreen*: bool
    canMinimize*: bool
    canSetAppId*: bool
    canInteractiveMoveResize*: bool
    canShowWindowMenu*: bool
    canMoveResize*: bool
    canImeSync*: bool
    canMultiWindow*: bool
    canDropFiles*: bool
    canNativePopup*: bool

  FileDialogKind* = enum
    fdOpenFile
    fdOpenMultiple
    fdSaveFile
    fdSelectFolder

  FileFilterSpec* = object
    label*: string
    patterns*: seq[string]

  FileDialogSpec* = object
    kind*: FileDialogKind
    title*: string
    defaultDir*: string
    defaultName*: string
    filters*: seq[FileFilterSpec]

  FileDialogResult* = object
    accepted*: bool
    paths*: seq[string]
    error*: string

  MenuItemKind* = enum
    mkAction
    mkSeparator
    mkCheckbox
    mkSubmenu

  MenuItemSpec* = object
    id*: string
    label*: string
    shortcut*: string
    kind*: MenuItemKind
    checked*: bool
    enabled*: bool
    children*: seq[MenuItemSpec]

  MenuSpec* = object
    id*: string
    title*: string
    items*: seq[MenuItemSpec]

  TraySpec* = object
    id*: string
    tooltip*: string
    visible*: bool
    menu*: MenuSpec

  DropFileEvent* = object
    paths*: seq[string]
    mouseX*: float32
    mouseY*: float32

  PopupAnchorEdge* = enum
    paTopLeft
    paBottomLeft
    paTopRight
    paBottomRight

  NativePopupSpec* = object
    ## Placement and behavior for a native OS popup surface (xdg_popup / WS_POPUP / NSPanel).
    anchorRect*: Rect
    width*: int32
    height*: int32
    anchor*: PopupAnchorEdge
    offsetX*: int32
    offsetY*: int32
    grab*: bool
