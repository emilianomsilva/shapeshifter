## Native Win32 WS_POPUP Surface sharing WGL context (Layer 3 backends).

when defined(windows):
  import std/math
  import contracts/os_types
  import ./[platform_win32, popup_math, win32_abi]

  type
    Win32Popup* = ref object
      parent*: Win32Platform
      hwnd*: HWND
      hdc*: HDC
      winW*, winH*: int32
      dismissed*: bool

  var popupClassRegistered = false

  proc popupWndProc(hwnd: HWND; msg: uint32; wp: uint64; lp: int64): int64 {.stdcall.} =
    let pop = cast[Win32Popup](winGetWindowLongPtr(hwnd, -21)) # GWLP_USERDATA
    if pop == nil:
      return winDefWindowProcW(hwnd, msg, wp, lp)
    case msg
    of WmClose:
      pop.dismissed = true
      return 0
    of WmSize:
      pop.winW = max(1'i32, int32(lp and 0xFFFF'i64))
      pop.winH = max(1'i32, int32((lp shr 16) and 0xFFFF'i64))
      return 0
    else:
      return winDefWindowProcW(hwnd, msg, wp, lp)

  proc openWin32Popup*(p: Win32Platform; spec: NativePopupSpec): Win32Popup =
    if p == nil or p.hwnd == nil or p.hglrc == nil: return nil
    let s = max(1.0'f32, p.dpiScale)
    let lw = max(16'i32, spec.width)
    let lh = max(16'i32, spec.height)
    let pw = max(16'i32, int32(round(float32(lw) * s)))
    let ph = max(16'i32, int32(round(float32(lh) * s)))
    let (ox, oy) = computePopupOrigin(spec)
    var pt = WINPOINT(x: int32(round(float32(ox) * s)), y: int32(round(float32(oy) * s)))
    discard winClientToScreen(p.hwnd, addr pt)
    let hInst = winGetModuleHandleW(nil)
    var clsName = utf8ToUtf16Le("ShapeshifterWin32PopupClass")
    if not popupClassRegistered:
      var wc = WNDCLASSEXW(
        cbSize: uint32(sizeof(WNDCLASSEXW)), style: 0x0023'u32, lpfnWndProc: popupWndProc,
        hInstance: hInst, hCursor: winLoadCursorW(nil, cast[pointer](32512)),
        lpszClassName: addr clsName[0]
      )
      if winRegisterClassExW(addr wc) == 0'u16: return nil
      popupClassRegistered = true
    var titleW = utf8ToUtf16Le("")
    let exStyle = WsExToolWindow or WsExTopMost or (if spec.grab: 0'u32 else: WsExNoActivate)
    let hw = winCreateWindowExW(exStyle, addr clsName[0], addr titleW[0], WsPopup,
      cint(pt.x), cint(pt.y), cint(pw), cint(ph), p.hwnd, nil, hInst, nil)
    if hw == nil: return nil
    let pop = Win32Popup(parent: p, hwnd: hw, winW: pw, winH: ph, dismissed: false)
    discard winSetWindowLongPtr(hw, -21, cast[int64](pop))
    let dc = winGetDc(hw)
    if dc == nil:
      discard winDestroyWindow(hw); return nil
    var pfd = PIXELFORMATDESCRIPTOR(
      nSize: uint16(sizeof(PIXELFORMATDESCRIPTOR)), nVersion: 1'u16,
      dwFlags: PfdDrawToWindow or PfdSupportOpengl or PfdDoublebuffer,
      iPixelType: PfdTypeRgba, cColorBits: 32'u8, cDepthBits: 16'u8, cStencilBits: 8'u8
    )
    let pf = winChoosePixelFormat(dc, addr pfd)
    if pf == 0 or winSetPixelFormat(dc, pf, addr pfd) == 0:
      discard winReleaseDc(hw, dc)
      discard winDestroyWindow(hw)
      return nil
    pop.hdc = dc
    discard winShowWindow(hw, 4) # SW_SHOWNOACTIVATE
    result = pop

  proc getWin32PopupSizes*(pop: Win32Popup): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
    if pop == nil or pop.parent == nil: return (1'i32, 1'i32, 1'i32, 1'i32)
    let s = max(1.0'f32, pop.parent.dpiScale)
    (max(1'i32, int32(round(float32(pop.winW) / s))),
     max(1'i32, int32(round(float32(pop.winH) / s))),
     pop.winW, pop.winH)

  proc makeCurrentWin32Popup*(pop: Win32Popup): bool =
    if pop == nil or pop.parent == nil or pop.hdc == nil: return false
    wglMakeCurrent(pop.hdc, pop.parent.hglrc) != 0

  proc makeCurrentWin32Main*(pop: Win32Popup): bool =
    if pop == nil or pop.parent == nil or pop.parent.hdc == nil: return false
    wglMakeCurrent(pop.parent.hdc, pop.parent.hglrc) != 0

  proc swapWin32PopupBuffers*(pop: Win32Popup) =
    if pop == nil or pop.hdc == nil: return
    discard winSwapBuffers(pop.hdc)

  proc closeWin32Popup*(pop: Win32Popup) =
    if pop == nil or pop.parent == nil or pop.hwnd == nil: return
    discard wglMakeCurrent(pop.parent.hdc, pop.parent.hglrc)
    if pop.hdc != nil: discard winReleaseDc(pop.hwnd, pop.hdc); pop.hdc = nil
    discard winDestroyWindow(pop.hwnd); pop.hwnd = nil
    pop.dismissed = true
