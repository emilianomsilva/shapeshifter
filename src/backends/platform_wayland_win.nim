## Wayland xdg_toplevel window controls (maximize, fullscreen, minimize,
## interactive move/resize) for client-side decorations.
## Layer 3 (backends): imports wayland_abi ONLY.
## Split out of platform_wayland so the audit line cap holds; the facade in
## platform_native dispatches here. All requests are no-ops until the
## toplevel exists, and interactive requests reuse the last pointer serial
## (the compositor requires them to follow a user gesture).

import std/[math, tables]
import contracts/nodes
import ./wayland_abi

proc wlFlushTop*(wp: WaylandPlatform) =
  if wp != nil and wp.dpy != nil:
    discard wp.libs.wl.wlFlush(wp.dpy)

proc onWlFrameDone(data, cb: pointer; cbData: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  if cb != nil and wp != nil and wp.libs != nil and wp.libs.wl.wlProxyDestroy != nil:
    wp.libs.wl.wlProxyDestroy(cb)
  if wp != nil:
    if wp.frameCallback == cb: wp.frameCallback = nil
    wp.framePending = false
    wp.lastFrameTimeMs = cbData
    ## Pacing callback only: do NOT set wp.redrawn here. `redrawn` means user
    ## input, and treating every completed frame as input forced a full widget
    ## rebuild on every frame.

proc requestWlFrame*(wp: WaylandPlatform) =
  ## Registers a wl_surface.frame callback for compositor-paced rendering.
  if wp == nil or wp.wlSurf == nil or wp.libs.wl.ifaceCallback == nil or wp.frameCallback != nil:
    return
  wp.frameL = WlCallbackListener(done: onWlFrameDone)
  var args = [wlArgP(nil)]
  wp.frameCallback = wp.wlMarshal(wp.wlSurf, WlSurfaceFrame, wp.libs.wl.ifaceCallback, 1'u32, 0'u32, addr args[0])
  if wp.frameCallback != nil:
    discard wp.libs.wl.wlAddListener(wp.frameCallback, addr wp.frameL, cast[pointer](wp))
    wp.framePending = true

proc initWlFramePacing*(wp: WaylandPlatform) =
  if wp == nil: return
  if wp.libs.wl.ifaceCallback != nil:
    wp.framePacingEnabled = true
    discard wp.libs.egl.eglSwapInterval(wp.eglDpy, 0)
  else:
    discard wp.libs.egl.eglSwapInterval(wp.eglDpy, 1)

proc cancelWlFrame*(wp: WaylandPlatform) =
  if wp == nil or wp.frameCallback == nil: return
  wp.libs.wl.wlProxyDestroy(wp.frameCallback)
  wp.frameCallback = nil
  wp.framePending = false

proc setWindowMaximizedWl*(wp: WaylandPlatform; on: bool) =
  if wp == nil or wp.xdgTop == nil: return
  let op = if on: XdgToplevelSetMaximized else: XdgToplevelUnsetMaximized
  discard wp.wlMarshal(wp.xdgTop, op, nil, wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, nil)
  wlFlushTop(wp)

proc setWindowFullscreenWl*(wp: WaylandPlatform; on: bool) =
  if wp == nil or wp.xdgTop == nil: return
  let op = if on: XdgToplevelSetFullscreen else: XdgToplevelUnsetFullscreen
  discard wp.wlMarshal(wp.xdgTop, op, nil, wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, nil)
  wlFlushTop(wp)

proc minimizeWindowWl*(wp: WaylandPlatform) =
  if wp == nil or wp.xdgTop == nil: return
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelSetMinimized, nil,
    wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, nil)
  wlFlushTop(wp)

proc setWindowAppIdWl*(wp: WaylandPlatform; appId: string) =
  ## Sets the xdg app_id (desktop-entry id) for icon/compositor matching.
  if wp == nil or wp.xdgTop == nil or appId.len == 0: return
  var args = [wlArgS(appId.cstring)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelSetAppId, nil,
    wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr args[0])
  wlFlushTop(wp)

proc startWindowMoveWl*(wp: WaylandPlatform): bool =
  ## Starts a compositor-driven interactive move. Must follow the pointer
  ## press that raised the drag (serial-checked by the compositor).
  if wp == nil or wp.xdgTop == nil or wp.seat == nil: return false
  var args = [wlArgP(wp.seat), wlArgU(wp.lastSerial)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelMove, nil,
    wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr args[0])
  wlFlushTop(wp)
  result = true

proc startWindowResizeWl*(wp: WaylandPlatform; edges: uint32): bool =
  ## Starts a compositor-driven interactive resize along `edges`
  ## (xdg_resize_edge bits: top=1, bottom=2, left=4, right=8).
  if wp == nil or wp.xdgTop == nil or wp.seat == nil or edges == 0'u32: return false
  var args = [wlArgP(wp.seat), wlArgU(wp.lastSerial), wlArgU(edges)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelResize, nil,
    wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr args[0])
  wlFlushTop(wp)
  result = true

proc showWindowMenuWl*(wp: WaylandPlatform; x, y: int32) =
  ## Asks the compositor for its window menu (CSD titlebar right-click).
  if wp == nil or wp.xdgTop == nil or wp.seat == nil: return
  var args = [wlArgP(wp.seat), wlArgU(wp.lastSerial), wlArgI(x), wlArgI(y)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelShowWindowMenu, nil,
    wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr args[0])
  wlFlushTop(wp)

proc physDim*(wp: WaylandPlatform; logical: int32): int32 {.inline.} =
  ## Physical px for a logical size at the current (possibly fractional) scale.
  max(1'i32, int32(round(float32(logical) * wp.dpiScale)))

proc setViewportDest*(wp: WaylandPlatform) =
  if wp.viewportObj == nil: return
  var args = [wlArgI(wp.winW), wlArgI(wp.winH)]
  discard wp.wlMarshal(wp.viewportObj, WpViewportSetDestination, nil,
                       wp.libs.wl.wlProxyVersion(wp.viewportObj), 0'u32, addr args[0])

proc applyWlScale*(wp: WaylandPlatform) =
  ## Re-apply buffer sizing after a scale change (AUDIT Tier 3): EGL window
  ## at physical px; viewport destination = logical size when available,
  ## else integer buffer_scale fallback.
  if wp.eglWin != nil:
    wp.libs.egl.eglWinResize(wp.eglWin, cint(physDim(wp, wp.winW)), cint(physDim(wp, wp.winH)), 0, 0)
  if wp.viewportObj != nil:
    setViewportDest(wp)
  elif wp.wlSurf != nil and wp.libs.wl.wlProxyVersion(wp.wlSurf) >= 3'u32:
    var scArgs = [wlArgI(max(1'i32, int32(round(wp.dpiScale))))]
    discard wp.wlMarshal(wp.wlSurf, WlSurfaceSetBufferScale, nil, 3'u32, 0'u32, addr scArgs[0])
  if wp.wlSurf != nil:
    discard wp.wlMarshal(wp.wlSurf, WlSurfaceCommit, nil,
                         wp.libs.wl.wlProxyVersion(wp.wlSurf), 0'u32, nil)
  wp.redrawn = true


proc syncWaylandWindowControls*(wp: WaylandPlatform; hoveredId: string;
                                nodes: openArray[InteractiveNode]) =
  ## AUDIT Tier 3: pressing on a dragRegion (app bar) starts a compositor
  ## move with the press serial. Interactive descendants keep their clicks.
  if wp == nil or wp.xdgTop == nil or not wp.mouseDown or wp.moveStarted or wp.resizing:
    return
  var dragIdx = -1
  for i in 0 .. nodes.high:
    let n = nodes[i]
    if not n.dragRegion: continue
    if wp.lastX < n.rect.x or wp.lastX > n.rect.x + n.rect.w or
       wp.lastY < n.rect.y or wp.lastY > n.rect.y + n.rect.h:
      continue
    dragIdx = i
    break
  if dragIdx < 0: return
  let n = nodes[dragIdx]
  if hoveredId.len > 0:
    ## Precompute id->index once, then walk the hovered node's ancestor chain.
    var byId = initTable[string, int]()
    for i in 0 .. nodes.high: byId[nodes[i].id] = i
    let hitIdx = byId.getOrDefault(hoveredId, -1)
    if hitIdx >= 0 and nodes[hitIdx].kind != nkPanel:
      var anc = nodes[hitIdx].parentId
      var steps = 0
      while anc.len > 0 and steps <= nodes.len:
        if anc == n.id: return
        let parentIdx = byId.getOrDefault(anc, -1)
        if parentIdx < 0: break
        anc = nodes[parentIdx].parentId
        inc steps
  if startWindowMoveWl(wp):
    wp.moveStarted = true
