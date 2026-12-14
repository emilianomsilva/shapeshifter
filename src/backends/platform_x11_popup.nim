## Native X11 Override-Redirect Popup Surface sharing GLX context (Layer 3 backends).

when defined(linux) or defined(bsd):
  import std/math
  import contracts/os_types
  import ./[platform_x11, popup_math, x11_gl_abi]

  type
    X11Popup* = ref object
      parent*: X11Platform
      win*: XWindow
      winW*, winH*: int32
      dismissed*: bool

  proc openX11Popup*(p: X11Platform; spec: NativePopupSpec): X11Popup =
    if p == nil or p.dpy == nil or p.visualPtr == nil:
      return nil
    let s = max(1.0'f32, p.dpiScale)
    let lw = max(16'i32, spec.width)
    let lh = max(16'i32, spec.height)
    let pw = max(16'i32, int32(round(float32(lw) * s)))
    let ph = max(16'i32, int32(round(float32(lh) * s)))
    let (ox, oy) = computePopupOrigin(spec)
    let root = xRootWindow(p.dpy, xDefaultScreen(p.dpy))
    var rootX: cint = cint(round(float32(ox) * s))
    var rootY: cint = cint(round(float32(oy) * s))
    var child: XWindow = 0'u64
    discard xTranslateCoordinates(p.dpy, p.win, root, rootX, rootY, addr rootX, addr rootY, addr child)
    var swa = XSetWindowAttributes(
      colormap: p.cmap, borderPixel: 0'u64, backgroundPixel: 0x090e1a'u64,
      overrideRedirect: 1,
      eventMask: ExposureMask or KeyPressMask or PointerMotionMask or ButtonPressMask or ButtonReleaseMask
    )
    let w = xCreateWindow(p.dpy, root, rootX, rootY, cuint(pw), cuint(ph), 0, p.viDepth, InputOutput,
                          p.visualPtr, CwBorderPixel or CwBackPixel or CwColormap or CwOverrideRedirect or CwEventMask, addr swa)
    if w == 0'u64:
      return nil
    discard xMapWindow(p.dpy, w)
    discard xFlush(p.dpy)
    result = X11Popup(parent: p, win: w, winW: pw, winH: ph, dismissed: false)

  proc getX11PopupSizes*(pop: X11Popup): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
    if pop == nil or pop.parent == nil: return (1'i32, 1'i32, 1'i32, 1'i32)
    let s = max(1.0'f32, pop.parent.dpiScale)
    (max(1'i32, int32(round(float32(pop.winW) / s))),
     max(1'i32, int32(round(float32(pop.winH) / s))),
     pop.winW, pop.winH)

  proc makeCurrentX11Popup*(pop: X11Popup): bool =
    if pop == nil or pop.parent == nil or pop.parent.dpy == nil or pop.win == 0'u64: return false
    glXMakeCurrent(pop.parent.dpy, pop.win, pop.parent.glxCtx) != 0

  proc makeCurrentX11Main*(pop: X11Popup): bool =
    if pop == nil or pop.parent == nil or pop.parent.dpy == nil: return false
    glXMakeCurrent(pop.parent.dpy, pop.parent.win, pop.parent.glxCtx) != 0

  proc swapX11PopupBuffers*(pop: X11Popup) =
    if pop == nil or pop.parent == nil or pop.win == 0'u64: return
    glXSwapBuffers(pop.parent.dpy, pop.win)

  proc closeX11Popup*(pop: X11Popup) =
    if pop == nil or pop.parent == nil or pop.parent.dpy == nil or pop.win == 0'u64: return
    discard glXMakeCurrent(pop.parent.dpy, pop.parent.win, pop.parent.glxCtx)
    discard xDestroyWindow(pop.parent.dpy, pop.win)
    discard xFlush(pop.parent.dpy)
    pop.win = 0'u64
    pop.dismissed = true
