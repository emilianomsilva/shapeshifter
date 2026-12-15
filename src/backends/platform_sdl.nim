## SDL2 HiDPI window, OpenGL 3.3 Core context, event-driven sleep, IME, cursors, clipboard.
## Layer 3 (backends): imports contracts/* and sdl_abi ONLY.

import contracts/[events, i18n_types, nodes, os_types, style]
import ./sdl_abi
import ./gl_loader

export sdl_abi.sdlGlGetProcAddress

type
  SdlPlatform* = ref object
    window*: SdlWindow
    glCtx*: SdlGlContext
    cursorArrow: SdlCursor
    cursorHand: SdlCursor
    cursorIbeam: SdlCursor
    cursorCache: array[CursorKind, SdlCursor]
    currentCursor: CursorKind
    lastHoverIdx: int
    imeActive: bool
    lastImeRect: SdlRect
    lastTicks: uint32
    pendingDrops: seq[DropFileEvent]

proc initPlatformWindow*(title: string; width, height, minW, minH: int32;
                         hidden = false; borderless = false): SdlPlatform =
  ## Initializes SDL2, creates a resizable HiDPI OpenGL 3.3 Core window, and caches cursors.
  ## `borderless` maps to `SDL_WINDOW_BORDERLESS` (no OS decorations; the
  ## app owns its titlebar, drag handling, and min/max/close buttons).
  if sdlInit(SdlInitVideo) != 0:
    raise newException(IOError, "SDL_Init failed: " & $sdlGetError())

  discard sdlGlSetAttribute(SdlGlContextMajorVersion, 3.cint)
  discard sdlGlSetAttribute(SdlGlContextMinorVersion, 3.cint)
  discard sdlGlSetAttribute(SdlGlContextProfileMask, SdlGlContextProfileCore)
  discard sdlGlSetAttribute(SdlGlDoubleBuffer, 1.cint)
  discard sdlGlSetAttribute(SdlGlFramebufferSrgbCapable, 1.cint) ## Phase 3
  when defined(macosx):
    discard sdlGlSetAttribute(SdlGlContextFlags, SdlGlContextForwardCompatibleFlag)

  var flags = SdlWindowOpenGl or SdlWindowResizable or SdlWindowAllowHighDpi
  if hidden:
    flags = flags or SdlWindowHidden
  if borderless:
    flags = flags or SdlWindowBorderless

  let win = sdlCreateWindow(title.cstring, SdlWindowPosCentered, SdlWindowPosCentered,
                            cint(width), cint(height), flags)
  if win == nil:
    let err = $sdlGetError()
    sdlQuit()
    raise newException(IOError, "SDL_CreateWindow failed: " & err)

  let ctx = sdlGlCreateContext(win)
  if ctx == nil:
    let err = $sdlGetError()
    sdlDestroyWindow(win)
    sdlQuit()
    raise newException(IOError, "SDL_GL_CreateContext failed: " & err)

  ## Phase 3: record whether SDL actually produced an sRGB framebuffer.
  var srgbCap: cint = 0
  if sdlGlGetAttribute(SdlGlFramebufferSrgbCapable, addr srgbCap) == 0 and srgbCap == 1:
    defaultFramebufferSrgbCapable = true
  sdlSetWindowMinimumSize(win, cint(minW), cint(minH))
  discard sdlGlSetSwapInterval(1.cint)
  sdlStopTextInput()

  result = SdlPlatform(
    window: win, glCtx: ctx,
    cursorArrow: sdlCreateSystemCursor(SdlSysCursorArrow),
    cursorHand: sdlCreateSystemCursor(SdlSysCursorHand),
    cursorIbeam: sdlCreateSystemCursor(SdlSysCursorIbeam),
    currentCursor: ckDefault, imeActive: false,
    lastImeRect: SdlRect(x: 0.cint, y: 0.cint, w: 0.cint, h: 0.cint),
    lastTicks: sdlGetTicks()
  )

proc setWindowTitle*(p: SdlPlatform; title: string) =
  if p != nil and p.window != nil:
    sdlSetWindowTitle(p.window, title.cstring)

proc setWindowBordered*(p: SdlPlatform; bordered: bool) =
  ## Toggles the OS window decorations at runtime (`SDL_SetWindowBordered`,
  ## SDL2 >= 2.0.5). Borderless apps normally pass `borderless = true` to
  ## `initPlatformWindow` instead; this re-applies the frame without
  ## recreating the window.
  if p != nil and p.window != nil:
    sdlSetWindowBordered(p.window, if bordered: 1.cint else: 0.cint)

proc showWindow*(p: SdlPlatform) =
  ## Makes a hidden window visible (`SDL_ShowWindow`).
  if p != nil and p.window != nil:
    sdlShowWindow(p.window)

proc minimizeWindow*(p: SdlPlatform) =
  ## Minimizes the window to the taskbar/dock (`SDL_MinimizeWindow`,
  ## SDL2 >= 2.0.5).
  if p != nil and p.window != nil:
    discard sdlMinimizeWindow(p.window)

proc toggleMaximizeWindow*(p: SdlPlatform) =
  ## Maximizes the window, or restores it when already maximized
  ## (`SDL_MaximizeWindow` / `SDL_RestoreWindow`, SDL2 >= 2.0.5). The
  ## decision reads `SDL_GetWindowFlags`, so maximize changes made by
  ## the window manager itself are honored.
  if p == nil or p.window == nil:
    return
  if (sdlGetWindowFlags(p.window) and SdlWindowMaximized) != 0'u32:
    discard sdlRestoreWindow(p.window)
  else:
    discard sdlMaximizeWindow(p.window)

proc isMaximized*(p: SdlPlatform): bool =
  ## Whether the window is currently maximized, per `SDL_GetWindowFlags`.
  p != nil and p.window != nil and
    (sdlGetWindowFlags(p.window) and SdlWindowMaximized) != 0'u32

proc moveWindowTo*(p: SdlPlatform; x, y: int32) =
  ## Moves the window to an absolute logical position
  ## (`SDL_SetWindowPosition`). Borderless titlebar drags drive this
  ## from the app side (SDL2 has no portable draggable-area API on
  ## every platform); the window manager clamps as it sees fit.
  if p != nil and p.window != nil:
    sdlSetWindowPosition(p.window, cint(x), cint(y))

proc getWindowPosition*(p: SdlPlatform): tuple[x, y: int32] =
  ## Current absolute logical window position (`SDL_GetWindowPosition`);
  ## `(0, 0)` for a nil platform/window.
  var gx, gy: cint
  if p != nil and p.window != nil:
    sdlGetWindowPosition(p.window, addr gx, addr gy)
  result = (x: int32(gx), y: int32(gy))

proc getSizes*(p: SdlPlatform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  var lw, lh, dw, dh: cint
  sdlGetWindowSize(p.window, addr lw, addr lh)
  sdlGlGetDrawableSize(p.window, addr dw, addr dh)
  result = (logicalW: int32(lw), logicalH: int32(lh),
            drawableW: int32(dw), drawableH: int32(dh))

proc swapBuffers*(p: SdlPlatform) =
  sdlGlSwapWindow(p.window)

proc makeClipboardOps*(): ClipboardOps =
  result = ClipboardOps(
    getText: proc (): string {.gcsafe, raises: [].} =
      let raw = sdlGetClipboardText()
      if raw != nil:
        result = $raw
        sdlFree(cast[pointer](raw))
      else:
        result = "",
    setText: proc (text: string) {.gcsafe, raises: [].} =
      discard sdlSetClipboardText(text.cstring)
  )

proc mapKeyDown(ev: SdlKeyboardEv; keyEv: var TextInputEvent) =
  let mods = sdlGetModState()
  keyEv.shiftDown = (mods and KmodShift) != 0'u16
  keyEv.ctrlDown = (mods and KmodPrimaryCtrl) != 0'u16
  if keyEv.ctrlDown:
    case ev.sym
    of SdlkC:
      keyEv.keyAction = kaCopy
      return
    of SdlkX:
      keyEv.keyAction = kaCut
      return
    of SdlkV:
      keyEv.keyAction = kaPaste
      return
    of SdlkA:
      keyEv.keyAction = kaSelectAll
      return
    of SdlkZ:
      keyEv.keyAction = if keyEv.shiftDown: kaRedo else: kaUndo
      return
    of SdlkY:
      keyEv.keyAction = kaRedo
      return
    else:
      discard
  case ev.sym
  of SdlkBackspace, SdlkKpBackspace: keyEv.keyAction = kaBackspace
  of SdlkDelete: keyEv.keyAction = kaDelete
  of SdlkLeft, SdlkKp4: keyEv.keyAction = kaLeft
  of SdlkRight, SdlkKp6: keyEv.keyAction = kaRight
  of SdlkUp, SdlkKp8: keyEv.keyAction = kaUp
  of SdlkDown, SdlkKp2: keyEv.keyAction = kaDown
  of SdlkHome: keyEv.keyAction = kaHome
  of SdlkEnd: keyEv.keyAction = kaEnd
  of SdlkReturn, SdlkKpEnter: keyEv.keyAction = kaEnter
  of SdlkTab: keyEv.keyAction = kaTab
  of SdlkEscape: keyEv.keyAction = kaEscape
  else: discard

proc sdlDropPaths*(raw: cstring): seq[string] =
  ## SDL_DROPFILE carries one UTF-8 path (free with SDL_free after use).
  if raw == nil: return @[]
  let path = $raw
  if path.len > 0: result = @[path]

proc popDroppedFiles*(p: SdlPlatform): seq[DropFileEvent] =
  if p == nil: return @[]
  result = p.pendingDrops
  p.pendingDrops.setLen(0)

proc handleSdlEvent(p: SdlPlatform; ev: SdlEventRaw; input: var UiInputState;
                    keyEv: var TextInputEvent; quitRequested, exposedOrResized: var bool;
                    sawEvent: var bool) =
  sawEvent = true
  case ev.evType
  of SdlQuit:
    quitRequested = true
  of SdlWindowEvent:
    if ev.window.event in [SdlWindowEvExposed, SdlWindowEvResized, SdlWindowEvSizeChanged]:
      exposedOrResized = true
  of SdlMouseMotion:
    input.mouseX = float32(ev.motion.x)
    input.mouseY = float32(ev.motion.y)
  of SdlMouseButtonDown:
    input.mouseX = float32(ev.button.x)
    input.mouseY = float32(ev.button.y)
    if ev.button.button == SdlButtonLeft:
      input.mouseDown = true
      input.mouseJustPressed = true
    elif ev.button.button == SdlButtonRight:
      input.rightMouseDown = true
    elif ev.button.button == SdlButtonMiddle:
      input.middleMouseDown = true
  of SdlMouseButtonUp:
    input.mouseX = float32(ev.button.x)
    input.mouseY = float32(ev.button.y)
    if ev.button.button == SdlButtonLeft:
      input.mouseDown = false
      input.mouseJustReleased = true
  of SdlMouseWheel:
    var dy = if ev.wheel.preciseY != 0.0'f32: ev.wheel.preciseY else: float32(ev.wheel.y)
    if ev.wheel.direction == 1'u32:
      dy = -dy
    input.wheelDeltaY += dy
    var dx = if ev.wheel.preciseX != 0.0'f32: ev.wheel.preciseX else: float32(ev.wheel.x)
    if ev.wheel.direction == 1'u32:
      dx = -dx
    input.wheelDeltaX += dx
  of SdlTextInput:
    var s = ""
    for ch in ev.text.text:
      if ch == '\0': break
      s.add(ch)
    keyEv.textInput.add(s)
  of SdlKeyDown:
    mapKeyDown(ev.key, keyEv)
  of SdlDropFile:
    let paths = sdlDropPaths(ev.drop.file)
    if paths.len > 0:
      p.pendingDrops.add(DropFileEvent(paths: paths, mouseX: input.mouseX, mouseY: input.mouseY))
    if ev.drop.file != nil:
      sdlFree(cast[pointer](ev.drop.file))
  else:
    discard

proc pollEvents*(p: SdlPlatform; timeoutMs: int32;
                 input: var UiInputState; keyEv: var TextInputEvent;
                 dt: var float32; hadInput: var bool): bool =
  ## Waits up to timeoutMs for OS events, drains queued events, returns false on quit.
  input.mouseJustPressed = false
  input.mouseJustReleased = false
  input.wheelDeltaY = 0.0'f32
  input.wheelDeltaX = 0.0'f32
  input.rightMouseDown = false
  input.middleMouseDown = false
  keyEv.textInput = ""
  keyEv.keyAction = kaNone
  keyEv.shiftDown = false
  keyEv.ctrlDown = false

  var ev = default(SdlEventRaw)
  var quitRequested = false
  var exposedOrResized = false
  var sawEvent = false
  let first = sdlWaitEventTimeout(addr ev, cint(timeoutMs))
  if first != 0:
    handleSdlEvent(p, ev, input, keyEv, quitRequested, exposedOrResized, sawEvent)
  ## Always drain the queue: SDL_WaitEventTimeout may return 0 while events
  ## are already queued, which used to leave hadInput=false for them.
  while sdlPollEvent(addr ev) != 0:
    handleSdlEvent(p, ev, input, keyEv, quitRequested, exposedOrResized, sawEvent)
  hadInput = sawEvent or exposedOrResized

  let nowTicks = sdlGetTicks()
  let elapsedMs = nowTicks - p.lastTicks
  p.lastTicks = nowTicks
  dt = clamp(float32(elapsedMs) / 1000.0'f32, 0.0'f32, 0.1'f32)
  result = not quitRequested

proc syncCursor*(p: SdlPlatform; hoveredId: string; nodes: openArray[InteractiveNode]) =
  var want = ckDefault
  if hoveredId.len > 0:
    if p.lastHoverIdx >= 0 and p.lastHoverIdx <= nodes.high and
       nodes[p.lastHoverIdx].id == hoveredId:
      want = nodes[p.lastHoverIdx].cursor
    else:
      p.lastHoverIdx = -1
      for i in 0 .. nodes.high:
        if nodes[i].id == hoveredId:
          p.lastHoverIdx = i; want = nodes[i].cursor; break
  if want != p.currentCursor:
    p.currentCursor = want
    if p.cursorCache[want] == nil:
      p.cursorCache[want] =
        case want
        of ckDefault: p.cursorArrow
        of ckPointer: p.cursorHand
        of ckText: p.cursorIbeam
        of ckResizeEW: sdlCreateSystemCursor(SdlSysCursorSizeWE)
        of ckResizeNS: sdlCreateSystemCursor(SdlSysCursorSizeNS)
        of ckResizeNWSE: sdlCreateSystemCursor(SdlSysCursorSizeNWSE)
        of ckResizeNESW: sdlCreateSystemCursor(SdlSysCursorSizeNESW)
        of ckGrab, ckGrabbing, ckMove: sdlCreateSystemCursor(SdlSysCursorSizeAll)
        of ckNotAllowed: sdlCreateSystemCursor(SdlSysCursorNo)
        of ckWait: sdlCreateSystemCursor(SdlSysCursorWait)
        of ckCrosshair: sdlCreateSystemCursor(SdlSysCursorCrosshair)
    if p.cursorCache[want] != nil:
      sdlSetCursor(p.cursorCache[want])

proc syncIme*(p: SdlPlatform; focusedId: string; nodes: openArray[InteractiveNode]) =
  var targetIdx = -1
  if focusedId.len > 0:
    for i in 0 .. nodes.high:
      if nodes[i].id == focusedId and nodes[i].kind in {nkTextInput, nkTextArea} and
         not nodes[i].disabled and nodes[i].visible:
        targetIdx = i
        break
  if targetIdx >= 0:
    let r = nodes[targetIdx].rect
    var sr = SdlRect(x: cint(r.x), y: cint(r.y), w: cint(r.w), h: cint(r.h))
    if not p.imeActive:
      sdlStartTextInput()
      p.imeActive = true
      sdlSetTextInputRect(addr sr)
      p.lastImeRect = sr
    elif sr != p.lastImeRect:
      sdlSetTextInputRect(addr sr)
      p.lastImeRect = sr
  elif p.imeActive:
    sdlStopTextInput()
    p.imeActive = false

proc destroy*(p: SdlPlatform) =
  if p == nil:
    return
  if p.window == nil and p.glCtx == nil and p.cursorArrow == nil and
     p.cursorHand == nil and p.cursorIbeam == nil:
    return ## already destroyed (idempotent)
  if p.imeActive:
    sdlStopTextInput()
  for k in CursorKind:
    let c = p.cursorCache[k]
    if c != nil and c != p.cursorArrow and c != p.cursorHand and c != p.cursorIbeam:
      sdlFreeCursor(c)
    p.cursorCache[k] = nil
  if p.cursorArrow != nil: sdlFreeCursor(p.cursorArrow); p.cursorArrow = nil
  if p.cursorHand != nil: sdlFreeCursor(p.cursorHand); p.cursorHand = nil
  if p.cursorIbeam != nil: sdlFreeCursor(p.cursorIbeam); p.cursorIbeam = nil
  if p.glCtx != nil: sdlGlDeleteContext(p.glCtx); p.glCtx = nil
  if p.window != nil: sdlDestroyWindow(p.window); p.window = nil
  sdlQuit()

when isMainModule:
  ## Headless self-check (`nim c -r src/backends/platform_sdl.nim`):
  ## the window-flag constants carry their `SDL_video.h` values and
  ## every nil-platform call above is a no-op (real borderless /
  ## minimize / maximize behavior needs a display + window manager
  ## and is exercised by the desktop apps' titlebars, not here).
  doAssert SdlWindowBorderless == 0x00000010'u32
  doAssert SdlWindowMinimized == 0x00000040'u32
  doAssert SdlWindowMaximized == 0x00000080'u32
  var p: SdlPlatform
  setWindowBordered(p, true)
  setWindowBordered(p, false)
  showWindow(p)
  minimizeWindow(p)
  toggleMaximizeWindow(p)
  doAssert not isMaximized(p)
  moveWindowTo(p, 10, 20)
  doAssert getWindowPosition(p) == (x: 0'i32, y: 0'i32)
  echo "platform_sdl self-check passed"
