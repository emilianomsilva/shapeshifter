## Win32 WGL 3.3 Core context setup and DPI awareness helpers (Windows only).
## Layer 3 (backends): imports win32_abi and std/dynlib ONLY.

when defined(windows):
  import std/dynlib
  import ./win32_abi

  proc detectWinDpi*(h: HWND): float32 =
    let u32 = loadLib(User32Lib)
    if u32 != nil:
      let getDpi = cast[proc (hwnd: HWND): uint32 {.stdcall.}](u32.symAddr("GetDpiForWindow"))
      if getDpi != nil and h != nil:
        let dpi = getDpi(h)
        unloadLib(u32)
        if dpi >= 96'u32: return clamp(float32(dpi) / 96.0'f32, 1.0'f32, 4.0'f32)
      unloadLib(u32)
    1.0'f32

  proc enablePerMonitorDpi*() =
    let u32 = loadLib(User32Lib)
    if u32 != nil:
      let setCtx = cast[proc (v: int): cint {.stdcall.}](u32.symAddr("SetProcessDpiAwarenessContext"))
      if setCtx != nil: discard setCtx(-4) # PER_MONITOR_AWARE_V2
      unloadLib(u32)

  proc setupWglCoreContext*(hdc: HDC): HGLRC =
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
