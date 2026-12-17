## Pure input and interaction event contracts for shapeshifter.
## Layer 1 (contracts): imports nodes (for NoRow sentinel) only.

import ./nodes
export nodes.NoRow

const
  CaretBlinkPeriod* = 0.53'f32 ## seconds between caret visibility toggles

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
    evOverlayOpen
    evOverlayClose
    evLinkClick
    evTap
    evDoubleTap
    evLongPress
    evPanStart
    evPanUpdate
    evPanEnd
    evScaleUpdate
    evPointerMove
    evPointerCancel

  UiEvent* = object
    kind*: UiEventKind
    targetId*: string
    rowIndex*: int32 ## evListSelect only; NoRow for every other kind
    payload*: string ## evLinkClick href payload; "" otherwise
    px*: float32 ## pointer position for gesture events; 0 otherwise
    py*: float32
    deltaX*: float32 ## pan/drag delta since last event
    deltaY*: float32
    scaleFactor*: float32 ## pinch scale for evScaleUpdate; 0 otherwise
    pointerId*: int32
    pointerKind*: int32 ## 0=mouse, 1=touch, 2=pen

  KeyAction* = enum
    kaNone
    kaBackspace
    kaDelete
    kaLeft
    kaRight
    kaUp
    kaDown
    kaHome
    kaEnd
    kaEnter
    kaTab
    kaEscape
    kaCopy
    kaCut
    kaPaste
    kaSelectAll
    kaUndo
    kaRedo
    kaInsert      ## Insert / KP_Insert (appended: prior ordinals stay stable)
    kaPageUp      ## Page_Up / KP_Prior
    kaPageDown    ## Page_Down / KP_Next

  TextInputEvent* = object
    textInput*: string    ## committed UTF-8 text typed this frame ("" if none)
    composingText*: string ## active IME preedit string ("" if none)
    composingCursor*: int32 ## rune offset of caret within composingText
    isComposing*: bool    ## true while IME preedit is active
    keyAction*: KeyAction
    shiftDown*: bool
    ctrlDown*: bool       ## Ctrl on Linux/Windows, Cmd on macOS
    altDown*: bool        ## Alt on Linux/Windows, Option on macOS
    superDown*: bool      ## Super/Windows key on Linux/Windows, Cmd on macOS

  UiInputState* = object
    # ---- Per-frame pointer input (written by the platform backend) ----
    mouseX*: float32 ## logical px
    mouseY*: float32
    wheelDeltaY*: float32 ## +1.0 per notch away from the user
    wheelDeltaX*: float32 ## horizontal wheel/trackpad delta (AUDIT Tier 3)
    rightMouseDown*: bool ## right-button pressed this frame (context menus)
    middleMouseDown*: bool ## middle-button pressed this frame
    mouseDown*: bool
    mouseJustPressed*: bool
    mouseJustReleased*: bool
    pointerKind*: int32 ## 0=mouse, 1=touch, 2=pen (parity Phase 4)
    pointerCount*: int32 ## simultaneous pointers (1 after press, 2 during pinch)
    secondX*: float32 ## second pointer position (pinch); valid when pointerCount >= 2
    secondY*: float32
    pointerCancelled*: bool ## set for one frame when the OS cancels the pointer
    prevMouseX*: float32 ## last frame pointer position (move detection)
    prevMouseY*: float32
    # ---- Persistent interaction state (owned by the core) ----
    hoveredId*: string
    activeId*: string
    focusedId*: string
    focusVisible*: bool ## true when focus came from keyboard (Tab): show :focus-visible rings
    caretBlinkTimer*: float32
    caretVisible*: bool
