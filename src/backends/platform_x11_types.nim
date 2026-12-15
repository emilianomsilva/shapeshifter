## Shared X11 platform state type (split from platform_x11).
## Layer 3 (backends): imports contracts/* and x11_gl_abi ONLY.

import contracts/[events, os_types, style]
import ./x11_gl_abi

type
  X11Platform* = ref object
    dpy*: XDisplay
    win*: XWindow
    rootWin*: XWindow
    cmap*: XColormap
    glxCtx*: GlxContext
    visualPtr*: pointer
    viDepth*: cint
    atomWmDelete*: XAtom
    xim*, xic*: pointer
    atomClipboard*, atomUtf8*, atomTargets*, atomXSelProp*: XAtom
    atomXdndAware*, atomXdndEnter*, atomXdndPosition*, atomXdndStatus*: XAtom
    atomXdndDrop*, atomXdndFinished*, atomXdndSel*, atomUriList*, atomActionCopy*: XAtom
    curArrow*, curHand*, curIbeam*: XCursor
    curCache*: array[CursorKind, XCursor]
    currentCursor*: CursorKind
    lastHoverIdx*: int
    winW*, winH*: int32
    dpiScale*: float32
    clipOwnedText*, clipReadBuf*: string
    xdndSourceWin*: XWindow
    pendingDrops*: seq[DropFileEvent]
    keyQueue*: seq[TextInputEvent]
    keyHead*: int
    lastMouseX*, lastMouseY*: float32
    lastNs*: int64
    auxWin*: XWindow
    auxW*, auxH*: int32
    auxDirty*, auxClosed*, f12Pressed*: bool
    auxMouseX*, auxMouseY*, auxWheelDeltaY*, auxWheelDeltaX*: float32
    auxMouseDown*, auxMouseJustPressed*, auxMouseJustReleased*: bool
    auxRightMouseDown*, auxMiddleMouseDown*: bool
