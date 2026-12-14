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

  proc toWideStr(s: string): seq[uint16] =
    result = newSeqOfCap[uint16](s.len + 1)
    for ch in s: result.add(uint16(ord(ch)))
    result.add(0'u16)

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
    var clsName = toWideStr("ShapeshifterWin32")
    var titleW = toWideStr("")
    let exStyle = WsExToolWindow or WsExTopMost or (if spec.grab: 0'u32 else: WsExNoActivate)
    let hInst = winGetModuleHandleW(nil)
    let hw = winCreateWindowExW(exStyle, addr clsName[0], addr titleW[0], WsPopup,
      cint(pt.x), cint(pt.y), cint(pw), cint(ph), p.hwnd, nil, hInst, nil)
    if hw == nil: return nil
    let dc = winGetDC(hw)
    if dc == nil:
      discard winDestroyWindow(hw); return nil
    var pfd = PIXELFORMATDESCRIPTOR(
      nSize: uint16(sizeof(PIXELFORMATDESCRIPTOR)), nVersion: 1'u16,
      dwFlags: PfdDrawToWindow or PfdSupportOpengl or PfdDoublebuffer,
      iPixelType: PfdTypeRgba, cColorBits: 32'u8, cDepthBits: 16'u8, cStencilBits: 8'u8
    )
    let pf = winChoosePixelFormat(dc, addr pfd)
    if pf == 0 or winSetPixelFormat(dc, pf, addr pfd) == 0:
      discard winReleaseDC(hw, dc)
      discard winDestroyWindow(hw)
      return nil
    discard winShowWindow(hw, 4) # SW_SHOWNOACTIVATE
    result = Win32Popup(parent: p, hwnd: hw, hdc: dc, winW: pw, winH: ph, dismissed: false)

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
    if pop.hdc != nil: discard winReleaseDC(pop.hwnd, pop.hdc); pop.hdc = nil
    discard winDestroyWindow(pop.hwnd); pop.hwnd = nil
    pop.dismissed = true
