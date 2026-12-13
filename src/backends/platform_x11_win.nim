## X11 window controls via _NET_WM_STATE client messages (EWMH) plus direct
## XMoveResizeWindow for absolute placement.
## Layer 3 (backends): imports platform_x11 and x11_gl_abi ONLY.
## Split out of platform_x11 so the audit line cap holds; interactive
## move/resize grabs are compositor-driven on Wayland and pointer-tracked
## on X11, so X11 exposes absolute placement instead (see platform_native).

import ./[platform_x11, x11_gl_abi]

proc sendNetWmState(p: X11Platform; action: int64; a1, a2: XAtom) =
  if p == nil or p.dpy == nil: return
  var ev: XEventRaw
  ev.client = XClientMessageEv(
    evType: ClientMessageEv, display: p.dpy, window: p.win,
    messageType: xInternAtom(p.dpy, "_NET_WM_STATE".cstring, 0),
    format: 32,
    dataL: [action, int64(a1), int64(a2), 1'i64, 0'i64])
  # SubstructureRedirectMask (1L<<20) on the root window, per EWMH.
  discard xSendEvent(p.dpy, p.rootWin, 0, 1_048_576'i64, addr ev)
  discard xFlush(p.dpy)

proc setWindowMaximizedX11*(p: X11Platform; on: bool) =
  let act = if on: 1'i64 else: 0'i64
  sendNetWmState(p, act,
    xInternAtom(p.dpy, "_NET_WM_STATE_MAXIMIZED_VERT".cstring, 0),
    xInternAtom(p.dpy, "_NET_WM_STATE_MAXIMIZED_HORZ".cstring, 0))

proc setWindowFullscreenX11*(p: X11Platform; on: bool) =
  let act = if on: 1'i64 else: 0'i64
  sendNetWmState(p, act,
    xInternAtom(p.dpy, "_NET_WM_STATE_FULLSCREEN".cstring, 0), 0)

proc minimizeWindowX11*(p: X11Platform) =
  sendNetWmState(p, 1'i64,
    xInternAtom(p.dpy, "_NET_WM_STATE_HIDDEN".cstring, 0), 0)

proc moveResizeWindowX11*(p: X11Platform; x, y, w, h: int32): bool =
  ## Absolute placement request; the WM may adjust or refuse it. Coordinate
  ## space is the root window (frame extents are the WM's business).
  if p == nil or p.dpy == nil or w <= 0 or h <= 0: return false
  discard xMoveResizeWindow(p.dpy, p.win, cint(x), cint(y), cuint(w), cuint(h))
  discard xFlush(p.dpy)
  result = true
