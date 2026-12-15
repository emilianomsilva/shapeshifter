## Pure-Nim Clean-Room Win32 Native OS Window + WGL OpenGL 3.3 Core + UTF-16 Clipboard/DragDrop (ZERO SDL2).
## Layer 3 (backends): imports contracts/*, win32_abi, and std/* ONLY.

when defined(windows):
  import std/[dynlib, math, times]
  import contracts/[events, i18n_types, nodes, os_types, style]
  import ./win32_abi

  type
    Win32Platform* = ref object
      hwnd*: HWND
      hdc*: HDC
      hglrc*: HGLRC
      winW*, winH*, minW*, minH*: int32
      dpiScale*: float32
      closed*, f12Pressed*, redrawn*: bool
      highSurrogate: uint16
      keyQueue*: seq[TextInputEvent]
      keyHead: int
      pendingDrops*: seq[DropFileEvent]
      pendPress*, pendRelease*, mouseDown*: bool
      lastMouseX*, lastMouseY*, pendWheel*, pendWheelX*: float32
      pendRightPress*, pendMiddlePress*: bool
      curArrow, curHand, curIbeam: HCURSOR
      curKind: CursorKind
      lastHoverIdx: int
      lastNs: int64

    DetachedWin32Window* = ref object
      parent*: Win32Platform
      hwnd*: HWND
      hdc*: HDC
      winW*, winH*: int32
      closedByUser*: bool

  proc detectWinDpi(h: HWND): float32 =
    let u32 = loadLib(User32Lib)
    if u32 != nil:
      let getDpi = cast[proc (hwnd: HWND): uint32 {.stdcall.}](u32.symAddr("GetDpiForWindow"))
      if getDpi != nil and h != nil:
        let dpi = getDpi(h)
        unloadLib(u32)
        if dpi >= 96'u32: return clamp(float32(dpi) / 96.0'f32, 1.0'f32, 4.0'f32)
      unloadLib(u32)
    1.0'f32

  proc enablePerMonitorDpi() =
    let u32 = loadLib(User32Lib)
    if u32 != nil:
      let setCtx = cast[proc (v: int): cint {.stdcall.}](u32.symAddr("SetProcessDpiAwarenessContext"))
      if setCtx != nil: discard setCtx(-4) # PER_MONITOR_AWARE_V2
      unloadLib(u32)

  proc winCursorFor(p: Win32Platform; kind: CursorKind): HCURSOR =
    ## ADR-015 full cursor set; IDC_* shapes are shared system cursors.
    case kind
    of ckDefault: p.curArrow
    of ckPointer: p.curHand
    of ckText: p.curIbeam
    of ckResizeEW: winLoadCursorW(nil, cast[pointer](32644)) ## IDC_SIZEWE
    of ckResizeNS: winLoadCursorW(nil, cast[pointer](32645)) ## IDC_SIZENS
    of ckResizeNWSE: winLoadCursorW(nil, cast[pointer](32642)) ## IDC_SIZENWSE
    of ckResizeNESW: winLoadCursorW(nil, cast[pointer](32643)) ## IDC_SIZENESW
    of ckGrab, ckGrabbing, ckMove: winLoadCursorW(nil, cast[pointer](32646)) ## IDC_SIZEALL
    of ckNotAllowed: winLoadCursorW(nil, cast[pointer](32648)) ## IDC_NO
    of ckWait: winLoadCursorW(nil, cast[pointer](32514)) ## IDC_WAIT
    of ckCrosshair: winLoadCursorW(nil, cast[pointer](32515)) ## IDC_CROSS

  proc win32WndProc(hwnd: HWND; msg: uint32; wp: uint64; lp: int64): int64 {.stdcall.} =
    let wpRef = cast[Win32Platform](winGetWindowLongPtr(hwnd, -21)) # GWLP_USERDATA
    if wpRef == nil:
      return winDefWindowProcW(hwnd, msg, wp, lp)
    let invS = 1.0'f32 / max(1.0'f32, wpRef.dpiScale)
    case msg
    of WmClose:
      wpRef.closed = true; return 0
    of WmSize:
      if (wp and 0xFFFF'u64) == 1'u64: return 0 ## SIZE_MINIMIZED: keep last size
      wpRef.winW = max(1'i32, int32(lp and 0xFFFF'i64))
      wpRef.winH = max(1'i32, int32((lp shr 16) and 0xFFFF'i64))
      wpRef.redrawn = true; return 0
    of WmGetMinMaxInfo:
      let mmi = cast[ptr MINMAXINFO](lp)
      mmi.ptMinTrackSize.x = int32(round(float32(wpRef.minW) * wpRef.dpiScale))
      mmi.ptMinTrackSize.y = int32(round(float32(wpRef.minH) * wpRef.dpiScale))
      return 0
    of WmDpiChanged:
      let newDpi = uint32(wp and 0xFFFF'u64)
      if newDpi >= 96'u32: wpRef.dpiScale = clamp(float32(newDpi) / 96.0'f32, 1.0'f32, 4.0'f32)
      let sug = cast[ptr WINRECT](lp)
      if sug != nil:
        discard winSetWindowPos(hwnd, nil, sug.left, sug.top, sug.right - sug.left, sug.bottom - sug.top, 0x0014'u32)
      wpRef.redrawn = true; return 0
    of WmMouseMove:
      wpRef.lastMouseX = float32(winSignedWord(uint64(lp))) * invS
      wpRef.lastMouseY = float32(winSignedWord(uint64(lp) shr 16)) * invS
      wpRef.redrawn = true; return 0
    of WmLButtonDown:
      discard winSetCapture(hwnd)
      wpRef.mouseDown = true; wpRef.pendPress = true; wpRef.redrawn = true; return 0
    of WmLButtonUp:
      discard winReleaseCapture()
      wpRef.mouseDown = false; wpRef.pendRelease = true; wpRef.redrawn = true; return 0
    of WmRButtonDown:
      wpRef.pendRightPress = true; wpRef.redrawn = true; return 0
    of WmRButtonUp, WmMButtonUp: return 0
    of WmMButtonDown:
      wpRef.pendMiddlePress = true; wpRef.redrawn = true; return 0
    of WmMouseHWheel:
      wpRef.pendWheelX += float32(winSignedWord(wp shr 16)) / 120.0'f32
      wpRef.redrawn = true; return 0
    of WmSetCursor:
      if (lp and 0xFFFF'i64) == 1'i64:
        discard winSetCursor(winCursorFor(wpRef, wpRef.curKind))
        return 1
      return winDefWindowProcW(hwnd, msg, wp, lp)
    of WmMouseWheel:
      wpRef.pendWheel += float32(winSignedWord(wp shr 16)) / 120.0'f32
      wpRef.redrawn = true; return 0
    of WmKeyDown:
      let vk = uint32(wp and 0xFFFF'u64)
      if vk == 0x7B'u32: wpRef.f12Pressed = true; wpRef.redrawn = true; return 0 # VK_F12
      let ctrl = (winGetKeyState(0x11) and 0x8000'i16) != 0'i16
      let shift = (winGetKeyState(0x10) and 0x8000'i16) != 0'i16
      let act = mapWinVkToKeyAction(vk, ctrl, shift)
      if act != kaNone:
        wpRef.keyQueue.add(TextInputEvent(keyAction: act, shiftDown: shift, ctrlDown: ctrl))
        wpRef.redrawn = true
      return 0
    of WmChar:
      let ch = uint16(wp and 0xFFFF'u64)
      var text = ""
      if feedWin32CharUnit(wpRef.highSurrogate, ch, text):
        wpRef.keyQueue.add(TextInputEvent(textInput: text)); wpRef.redrawn = true
      return 0
    of WmKillFocus:
      wpRef.highSurrogate = 0'u16
      return winDefWindowProcW(hwnd, msg, wp, lp)
    of WmDropFiles:
      let hDrop = cast[pointer](wp)
      let cnt = min(winDragQueryFileW(hDrop, 0xFFFFFFFF'u32, nil, 0), 4096'u32)
      var paths: seq[string] = @[]
      for i in 0'u32 ..< cnt:
        let ln = winDragQueryFileW(hDrop, i, nil, 0)
        if ln > 0'u32:
          var buf = newSeq[uint16](int(ln) + 1)
          discard winDragQueryFileW(hDrop, i, addr buf[0], ln + 1)
          paths.add(utf16LeToUtf8(buf))
      winDragFinish(hDrop)
      if paths.len > 0: wpRef.pendingDrops.add(DropFileEvent(paths: paths, mouseX: wpRef.lastMouseX, mouseY: wpRef.lastMouseY))
      wpRef.redrawn = true; return 0
    else:
      return winDefWindowProcW(hwnd, msg, wp, lp)

  proc setupWglCoreContext(hdc: HDC): HGLRC =
    var pfd = PIXELFORMATDESCRIPTOR(
      nSize: uint16(sizeof(PIXELFORMATDESCRIPTOR)), nVersion: 1'u16,
      dwFlags: PfdDrawToWindow or PfdSupportOpengl or PfdDoublebuffer,
      cColorBits: 32'u8, cAlphaBits: 8'u8, cDepthBits: 16'u8
    )
    let fmt = winChoosePixelFormat(hdc, addr pfd)
    if fmt == 0 or winSetPixelFormat(hdc, fmt, addr pfd) == 0:
      raise newException(IOError, "Win32 SetPixelFormat failed.")
    let tmpCtx = wglCreateContext(hdc)
    if tmpCtx == nil or wglMakeCurrent(hdc, tmpCtx) == 0:
      if tmpCtx != nil: discard wglDeleteContext(tmpCtx)
      raise newException(IOError, "Win32 initial wglCreateContext failed.")
    let createArb = cast[WglCreateContextAttribsArbProc](wglGetProcAddress("wglCreateContextAttribsARB".cstring))
    if createArb == nil:
      discard wglDeleteContext(tmpCtx)
      raise newException(IOError, "wglCreateContextAttribsARB unavailable.")
    var attrs = [WglContextMajorArb, 3, WglContextMinorArb, 3, WglContextProfileMaskArb, WglContextCoreProfileBitArb, 0.cint]
    let coreCtx = createArb(hdc, nil, addr attrs[0])
    if coreCtx == nil or wglMakeCurrent(hdc, coreCtx) == 0:
      if coreCtx != nil: discard wglDeleteContext(coreCtx)
      discard wglDeleteContext(tmpCtx)
      raise newException(IOError, "Failed to create OpenGL 3.3 Core WGL context.")
    discard wglDeleteContext(tmpCtx)
    let swapExt = cast[WglSwapIntervalExtProc](wglGetProcAddress("wglSwapIntervalEXT".cstring))
    if swapExt != nil: discard swapExt(1.cint)
    result = coreCtx

  proc win32AppsUseLightTheme(): bool =
    ## HKCU\...\Themes\Personalize AppsUseLightTheme (AUDIT Tier 3 OS sync).
    var sub = utf8ToUtf16Le("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize")
    var valName = utf8ToUtf16Le("AppsUseLightTheme")
    var hkey: pointer = nil
    let hkcu = cast[pointer](cast[int64](cast[int32](0x80000001'i32)))
    if winRegOpenKeyExW(hkcu, addr sub[0], 0'u32, 0x20019'u32, addr hkey) != 0 or hkey == nil:
      return true
    var typ: uint32 = 0'u32
    var data: uint32 = 1'u32
    var dataSize: uint32 = 4'u32
    let res = winRegQueryValueExW(hkey, addr valName[0], nil, addr typ,
                                  cast[ptr uint8](addr data), addr dataSize)
    discard winRegCloseKey(hkey)
    if res == 0 and typ == 4'u32:
      return data != 0'u32
    true

  proc applyWin32DarkTitleBar(hwnd: HWND) =
    ## DWM immersive dark mode + rounded corners (AUDIT Tier 3; failures on
    ## pre-Win11 are ignored by design).
    let dark: int32 = if win32AppsUseLightTheme(): 0'i32 else: 1'i32
    discard winDwmSetWindowAttribute(hwnd, 20'u32, cast[pointer](addr dark), 4'u32)
    let corner: int32 = 2'i32 ## DWMWCP_ROUND
    discard winDwmSetWindowAttribute(hwnd, 33'u32, cast[pointer](addr corner), 4'u32)

  proc syncWin32TitleBarDark*(p: Win32Platform) =
    ## Re-apply the OS dark-mode titlebar (call after an app theme toggle).
    if p != nil and p.hwnd != nil:
      applyWin32DarkTitleBar(p.hwnd)

  proc initWin32Platform*(title: string; width, height, minW, minH: int32; hidden = false): Win32Platform =
    enablePerMonitorDpi()
    let inst = winGetModuleHandleW(nil)
    var clsName = utf8ToUtf16Le("ShapeshifterWin32Class")
    var wndTitle = utf8ToUtf16Le(title)
    var wc = WNDCLASSEXW(
      cbSize: uint32(sizeof(WNDCLASSEXW)), style: 0x0023'u32, lpfnWndProc: win32WndProc,
      hInstance: inst, hCursor: winLoadCursorW(nil, cast[pointer](32512)), lpszClassName: addr clsName[0]
    )
    discard winRegisterClassExW(addr wc)
    let p = Win32Platform(winW: width, winH: height, minW: minW, minH: minH, dpiScale: 1.0'f32,
                          lastNs: int64(epochTime() * 1e9))
    var rc = WINRECT(left: 0, top: 0, right: width, bottom: height)
    discard winAdjustWindowRect(addr rc, WsOverlappedWindow, 0)
    let hwnd = winCreateWindowExW(0'u32, addr clsName[0], addr wndTitle[0], WsOverlappedWindow,
      100, 100, rc.right - rc.left, rc.bottom - rc.top, nil, nil, inst, nil)
    if hwnd == nil: raise newException(IOError, "Win32 CreateWindowExW failed.")
    p.hwnd = hwnd
    p.dpiScale = detectWinDpi(hwnd)
    if p.dpiScale > 1.01'f32:
      var sRc = WINRECT(left: 0, top: 0, right: int32(round(float32(width) * p.dpiScale)),
                        bottom: int32(round(float32(height) * p.dpiScale)))
      discard winAdjustWindowRect(addr sRc, WsOverlappedWindow, 0)
      discard winSetWindowPos(hwnd, nil, 0, 0, sRc.right - sRc.left, sRc.bottom - sRc.top, 0x0016'u32)
    discard winSetWindowLongPtr(hwnd, -21, cast[int64](p))
    applyWin32DarkTitleBar(hwnd)
    winDragAcceptFiles(hwnd, 1)
    p.hdc = winGetDc(hwnd)
    try:
      p.hglrc = setupWglCoreContext(p.hdc)
    except CatchableError:
      discard winReleaseDc(hwnd, p.hdc)
      discard winDestroyWindow(hwnd)
      raise
    p.curArrow = winLoadCursorW(nil, cast[pointer](32512))
    p.curHand = winLoadCursorW(nil, cast[pointer](32649))
    p.curIbeam = winLoadCursorW(nil, cast[pointer](32513))
    if not hidden: discard winShowWindow(hwnd, 5)
    result = p

  proc getSizes*(p: Win32Platform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
    var r: WINRECT
    discard winGetClientRect(p.hwnd, addr r)
    let pw = max(1'i32, r.right - r.left); let ph = max(1'i32, r.bottom - r.top)
    let s = max(1.0'f32, p.dpiScale)
    (max(1'i32, int32(round(float32(pw) / s))), max(1'i32, int32(round(float32(ph) / s))), pw, ph)

  proc swapBuffers*(p: Win32Platform) = discard winSwapBuffers(p.hdc)
  proc setWindowTitle*(p: Win32Platform; title: string) =
    var t = utf8ToUtf16Le(title); discard winSetWindowTextW(p.hwnd, addr t[0])

  proc setWindowMaximizedWin32*(p: Win32Platform; on: bool) =
    if p == nil or p.hwnd == nil: return
    discard winShowWindow(p.hwnd, if on: SwMaximize else: SwRestore)

  proc minimizeWindowWin32*(p: Win32Platform) =
    if p == nil or p.hwnd == nil: return
    discard winShowWindow(p.hwnd, SwMinimize)

  proc moveResizeWindowWin32*(p: Win32Platform; x, y, w, h: int32): bool =
    if p == nil or p.hwnd == nil or w <= 0'i32 or h <= 0'i32: return false
    discard winSetWindowPos(p.hwnd, nil, cint(x), cint(y), cint(w), cint(h),
                            SwpNoZOrder or SwpNoActivate)
    true

  proc startWindowMoveWin32*(p: Win32Platform): bool =
    if p == nil or p.hwnd == nil: return false
    discard winReleaseCapture()
    discard winSendMessageW(p.hwnd, WmNcLButtonDown, uint64(HtCaption), 0'i64)
    true

  proc startWindowResizeWin32*(p: Win32Platform; edges: uint32): bool =
    if p == nil or p.hwnd == nil or edges == 0'u32: return false
    let top = (edges and 1'u32) != 0'u32
    let bottom = (edges and 2'u32) != 0'u32
    let left = (edges and 4'u32) != 0'u32
    let right = (edges and 8'u32) != 0'u32
    var ht = 0'i32
    if top and left: ht = HtTopLeft
    elif top and right: ht = HtTopRight
    elif bottom and left: ht = HtBottomLeft
    elif bottom and right: ht = HtBottomRight
    elif left: ht = HtLeft
    elif right: ht = HtRight
    elif top: ht = HtTop
    elif bottom: ht = HtBottom
    if ht == 0'i32: return false
    discard winReleaseCapture()
    discard winSendMessageW(p.hwnd, WmNcLButtonDown, uint64(ht), 0'i64)
    true

  proc makeWin32ClipboardOps*(p: Win32Platform): ClipboardOps =
    # Closure captures the platform (no threadvar): a second platform must
    # not rebind the first platform's clipboard ops (auditor M6).
    ClipboardOps(
      getText: proc (): string {.gcsafe, raises: [].} =
        {.cast(gcsafe).}:
          if winOpenClipboard(p.hwnd) == 0: return ""
          let h = winGetClipboardData(CfUnicodeText)
          if h != nil:
            let pMem = winGlobalLock(h)
            if pMem != nil:
              let uPtr = cast[ptr UncheckedArray[uint16]](pMem)
              let maxUnits = min(int(winGlobalSize(h) div 2), 1048576)
              var units: seq[uint16] = @[]
              var idx = 0
              while idx < maxUnits and uPtr[idx] != 0'u16: units.add(uPtr[idx]); inc idx
              result = utf16LeToUtf8(units)
              discard winGlobalUnlock(h)
          discard winCloseClipboard(),
      setText: proc (t: string) {.gcsafe, raises: [].} =
        {.cast(gcsafe).}:
          if winOpenClipboard(p.hwnd) == 0: return
          discard winEmptyClipboard()
          let units = utf8ToUtf16Le(t)
          let hMem = winGlobalAlloc(GmemMoveable, csize_t(units.len * 2))
          if hMem != nil:
            let dst = winGlobalLock(hMem)
            if dst != nil:
              copyMem(dst, unsafeAddr units[0], units.len * 2); discard winGlobalUnlock(hMem)
              discard winSetClipboardData(CfUnicodeText, hMem)
            else:
              # Never publish uninitialized heap contents on lock failure.
              discard winGlobalFree(hMem)
          discard winCloseClipboard()
    )

  proc pollEvents*(p: Win32Platform; timeoutMs: int32; input: var UiInputState;
                   keyEv: var TextInputEvent; dt: var float32; hadInput: var bool): bool =
    input.mouseJustPressed = false; input.mouseJustReleased = false; input.wheelDeltaY = 0.0'f32
    input.wheelDeltaX = 0.0'f32; input.rightMouseDown = false; input.middleMouseDown = false
    keyEv = TextInputEvent(); p.redrawn = false
    var msg: MSG
    if p.keyHead >= p.keyQueue.len and winPeekMessageW(addr msg, nil, 0, 0, 0) == 0:
      discard winMsgWait(0, nil, 0, uint32(max(0'i32, timeoutMs)), 0x04FF'u32)
    while winPeekMessageW(addr msg, nil, 0, 0, 1) != 0:
      if msg.message == WmQuit: p.closed = true
      discard winTranslateMsg(addr msg); discard winDispatchMsgW(addr msg)
    input.mouseX = p.lastMouseX; input.mouseY = p.lastMouseY; input.mouseDown = p.mouseDown
    input.mouseJustPressed = p.pendPress; input.mouseJustReleased = p.pendRelease
    input.wheelDeltaY = p.pendWheel; p.pendPress = false; p.pendRelease = false; p.pendWheel = 0.0'f32
    input.wheelDeltaX = p.pendWheelX; p.pendWheelX = 0.0'f32
    input.rightMouseDown = p.pendRightPress; p.pendRightPress = false
    input.middleMouseDown = p.pendMiddlePress; p.pendMiddlePress = false
    if p.keyHead < p.keyQueue.len:
      keyEv = p.keyQueue[p.keyHead]; inc p.keyHead; p.redrawn = true
      if p.keyHead >= p.keyQueue.len:
        p.keyQueue.setLen(0); p.keyHead = 0
      elif p.keyHead >= 64:
        p.keyQueue = p.keyQueue[p.keyHead .. ^1]; p.keyHead = 0
    hadInput = p.redrawn or input.mouseJustPressed or input.mouseJustReleased
    let nowNs = int64(epochTime() * 1e9)
    dt = clamp(float32(nowNs - p.lastNs) / 1.0e9'f32, 0.0'f32, 0.1'f32); p.lastNs = nowNs
    result = not p.closed

  proc syncCursor*(p: Win32Platform; hoveredId: string; nodes: openArray[InteractiveNode]) =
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
    if want != p.curKind:
      p.curKind = want
      discard winSetCursor(winCursorFor(p, want))

  proc popF12Pressed*(p: Win32Platform): bool = (result = p.f12Pressed; p.f12Pressed = false)
  proc popDroppedFiles*(p: Win32Platform): seq[DropFileEvent] = (result = p.pendingDrops; p.pendingDrops.setLen(0))
  proc destroy*(p: Win32Platform) =
    if p == nil or p.hwnd == nil: return
    discard wglMakeCurrent(nil, nil)
    if p.hglrc != nil: discard wglDeleteContext(p.hglrc)
    if p.hdc != nil: discard winReleaseDc(p.hwnd, p.hdc)
    discard winDestroyWindow(p.hwnd); p.hwnd = nil

  proc describeWin32Backend*(): string =
    "Win32 Pure-Nim Backend (user32 + gdi32 + opengl32 + shell32 DragAcceptFiles, 0 external DLLs)"
else:
  proc describeWin32Backend*(): string =
    "Win32 Pure-Nim Backend target (user32 + gdi32 + opengl32 + shell32 DragAcceptFiles, active when compiled for Windows)"
