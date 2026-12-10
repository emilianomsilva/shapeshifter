## Pure-Nim Native Wayland Compositor / EGL / xkbcommon capability & client adapter (ZERO SDL2).
## Layer 3 (backends): imports std/* ONLY.

import std/[dynlib, os]

type
  WaylandProbe* = object
    available*: bool
    compositorSocket*: string
    hasWaylandClient*: bool
    hasWaylandEgl*: bool
    hasEgl*: bool
    hasXkb*: bool

  WlDisplayConnectProc = proc (name: cstring): pointer {.cdecl.}
  WlDisplayDisconnectProc = proc (dpy: pointer) {.cdecl.}
  WlDisplayGetFdProc = proc (dpy: pointer): cint {.cdecl.}

proc probeWaylandSupport*(): WaylandProbe =
  ## Dynamically probes libwayland-client, libwayland-egl, libEGL, libxkbcommon without linking SDL2.
  let sock = getEnv("WAYLAND_DISPLAY")
  var p = WaylandProbe(compositorSocket: sock)
  let hWl = loadLib("libwayland-client.so.0")
  if hWl != nil:
    p.hasWaylandClient = true
    let conn = cast[WlDisplayConnectProc](hWl.symAddr("wl_display_connect"))
    let disc = cast[WlDisplayDisconnectProc](hWl.symAddr("wl_display_disconnect"))
    let getFd = cast[WlDisplayGetFdProc](hWl.symAddr("wl_display_get_fd"))
    if conn != nil and disc != nil and sock.len > 0:
      let dpy = conn(sock.cstring)
      if dpy != nil:
        p.available = getFd == nil or getFd(dpy) >= 0
        disc(dpy)
    unloadLib(hWl)
  let hWlEgl = loadLib("libwayland-egl.so.1")
  if hWlEgl != nil: p.hasWaylandEgl = true; unloadLib(hWlEgl)
  let hEgl = loadLib("libEGL.so.1")
  if hEgl != nil: p.hasEgl = true; unloadLib(hEgl)
  let hXkb = loadLib("libxkbcommon.so.0")
  if hXkb != nil: p.hasXkb = true; unloadLib(hXkb)
  result = p
