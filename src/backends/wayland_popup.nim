## Wayland xdg_popup + xdg_positioner + shared-EGL Native OS Popup Surface.
## Layer 3 (backends): imports wayland_abi, platform_wayland_win, contracts/os_types, std/math ONLY.

import std/math
import contracts/os_types
import ./[wayland_abi, platform_wayland_win]

const
  XdgPosSetSize = 1'u32
  XdgPosSetAnchorRect = 2'u32
  XdgPosSetAnchor = 3'u32
  XdgPosSetGravity = 4'u32
  XdgPosSetConstraintAdj = 5'u32
  XdgPosSetOffset = 6'u32
  XdgPosDestroy = 0'u32
  XdgPopupDestroy = 0'u32
  XdgPopupGrab = 1'u32
  XdgSurfaceDestroy = 0'u32
  WlSurfaceDestroy = 0'u32

type
  WaylandPopup* = ref object
    parent*: WaylandPlatform
    wlSurf*, xdgSurf*, xdgPopup*, viewportObj*: pointer
    eglWin*, eglSurf*: pointer
    surfL*: XdgSurfaceListener
    popupL*: XdgPopupListener
    winW*, winH*: int32
    configured*, dismissed*: bool

proc xdgAnchorCode*(edge: PopupAnchorEdge): uint32 =
  ## Maps PopupAnchorEdge to xdg_positioner.anchor enum values.
  case edge
  of paTopLeft: 5'u32
  of paBottomLeft: 6'u32
  of paTopRight: 7'u32
  of paBottomRight: 8'u32

proc xdgGravityCode*(edge: PopupAnchorEdge): uint32 =
  ## Maps PopupAnchorEdge to xdg_positioner.gravity enum values.
  case edge
  of paTopLeft: 8'u32      ## bottom_right gravity expands down-right
  of paBottomLeft: 8'u32
  of paTopRight: 6'u32     ## bottom_left gravity expands down-left
  of paBottomRight: 6'u32

proc onPopupSurfCfg(data, surf: pointer; ser: uint32) {.cdecl.} =
  let pop = cast[WaylandPopup](data)
  if pop == nil or pop.parent == nil: return
  var args = [wlArgU(ser)]
  discard pop.parent.wlMarshal(surf, XdgSurfaceAckConfigure, nil,
    pop.parent.libs.wl.wlProxyVersion(surf), 0'u32, addr args[0])
  pop.configured = true

proc onPopupCfg(data, popup: pointer; x, y, w, h: int32) {.cdecl.} =
  discard (popup, x, y)
  let pop = cast[WaylandPopup](data)
  if pop == nil or pop.parent == nil: return
  if w > 0'i32 and h > 0'i32 and (w != pop.winW or h != pop.winH):
    pop.winW = w; pop.winH = h
    if pop.eglWin != nil:
      pop.parent.libs.egl.eglWinResize(
        pop.eglWin, cint(physDim(pop.parent, w)), cint(physDim(pop.parent, h)), 0, 0)

proc onPopupDone(data, popup: pointer) {.cdecl.} =
  discard popup
  let pop = cast[WaylandPopup](data)
  if pop != nil: pop.dismissed = true

proc onPopupRepositioned(data, popup: pointer; token: uint32) {.cdecl.} =
  discard (data, popup, token)

proc closeWaylandPopup*(pop: WaylandPopup) =
  if pop == nil or pop.parent == nil or pop.parent.dpy == nil: return
  let wp = pop.parent
  let L = wp.libs
  if pop.eglSurf != nil and wp.eglDpy != nil:
    discard L.egl.eglMakeCurrent(wp.eglDpy, wp.eglSurf, wp.eglSurf, wp.eglCtx)
    discard L.egl.eglDestroySurf(wp.eglDpy, pop.eglSurf)
    pop.eglSurf = nil
  if pop.eglWin != nil:
    L.egl.eglWinDestroy(pop.eglWin); pop.eglWin = nil
  if pop.viewportObj != nil:
    L.wl.wlProxyDestroy(pop.viewportObj); pop.viewportObj = nil
  if pop.xdgPopup != nil:
    discard wp.wlMarshal(pop.xdgPopup, XdgPopupDestroy, nil, L.wl.wlProxyVersion(pop.xdgPopup), 0'u32, nil)
    L.wl.wlProxyDestroy(pop.xdgPopup); pop.xdgPopup = nil
  if pop.xdgSurf != nil:
    discard wp.wlMarshal(pop.xdgSurf, XdgSurfaceDestroy, nil, L.wl.wlProxyVersion(pop.xdgSurf), 0'u32, nil)
    L.wl.wlProxyDestroy(pop.xdgSurf); pop.xdgSurf = nil
  if pop.wlSurf != nil:
    discard wp.wlMarshal(pop.wlSurf, WlSurfaceDestroy, nil, L.wl.wlProxyVersion(pop.wlSurf), 0'u32, nil)
    L.wl.wlProxyDestroy(pop.wlSurf); pop.wlSurf = nil
  discard L.wl.wlFlush(wp.dpy)
  pop.dismissed = true

proc openWaylandPopup*(wp: WaylandPlatform; spec: NativePopupSpec): WaylandPopup =
  ## Opens a native Wayland xdg_popup positioned relative to the parent xdg_surface.
  if wp == nil or wp.dpy == nil or wp.wmBase == nil or wp.xdgSurf == nil or wp.eglCfg == nil:
    return nil
  let L = wp.libs
  let pw = max(16'i32, spec.width)
  let ph = max(16'i32, spec.height)
  var surfArgs = [wlArgP(nil)]
  let wlSurf = wp.wlMarshal(wp.compositor, WlCompositorCreateSurface,
    L.wl.ifaceSurface, L.wl.wlProxyVersion(wp.compositor), 0'u32, addr surfArgs[0])
  if wlSurf == nil: return nil
  var posArgs = [wlArgP(nil)]
  let pos = wp.wlMarshal(wp.wmBase, XdgWmBaseCreatePositioner,
    L.xdg.ifaceXdgPos, L.wl.wlProxyVersion(wp.wmBase), 0'u32, addr posArgs[0])
  if pos == nil:
    L.wl.wlProxyDestroy(wlSurf); return nil
  let posVer = L.wl.wlProxyVersion(pos)
  var szArgs = [wlArgI(pw), wlArgI(ph)]
  discard wp.wlMarshal(pos, XdgPosSetSize, nil, posVer, 0'u32, addr szArgs[0])
  var arArgs = [wlArgI(int32(spec.anchorRect.x)), wlArgI(int32(spec.anchorRect.y)),
                wlArgI(max(1'i32, int32(spec.anchorRect.w))), max(1'i32, int32(spec.anchorRect.h)).wlArgI]
  discard wp.wlMarshal(pos, XdgPosSetAnchorRect, nil, posVer, 0'u32, addr arArgs[0])
  var ancArgs = [wlArgU(xdgAnchorCode(spec.anchor))]
  discard wp.wlMarshal(pos, XdgPosSetAnchor, nil, posVer, 0'u32, addr ancArgs[0])
  var gravArgs = [wlArgU(xdgGravityCode(spec.anchor))]
  discard wp.wlMarshal(pos, XdgPosSetGravity, nil, posVer, 0'u32, addr gravArgs[0])
  var adjArgs = [wlArgU(15'u32)] ## slide_x | slide_y | flip_x | flip_y
  discard wp.wlMarshal(pos, XdgPosSetConstraintAdj, nil, posVer, 0'u32, addr adjArgs[0])
  var offArgs = [wlArgI(spec.offsetX), wlArgI(spec.offsetY)]
  discard wp.wlMarshal(pos, XdgPosSetOffset, nil, posVer, 0'u32, addr offArgs[0])

  var xArgs = [wlArgP(nil), wlArgP(wlSurf)]
  let xdgSurf = wp.wlMarshal(wp.wmBase, XdgWmBaseGetXdgSurface,
    L.xdg.ifaceXdgSurface, L.wl.wlProxyVersion(wp.wmBase), 0'u32, addr xArgs[0])
  if xdgSurf == nil:
    discard wp.wlMarshal(pos, XdgPosDestroy, nil, posVer, 0'u32, nil)
    L.wl.wlProxyDestroy(pos); L.wl.wlProxyDestroy(wlSurf); return nil

  var popArgs = [wlArgP(nil), wlArgP(wp.xdgSurf), wlArgP(pos)]
  let xdgPopup = wp.wlMarshal(xdgSurf, XdgSurfaceGetPopup,
    L.xdg.ifaceXdgPopup, L.wl.wlProxyVersion(xdgSurf), 0'u32, addr popArgs[0])
  discard wp.wlMarshal(pos, XdgPosDestroy, nil, posVer, 0'u32, nil)
  L.wl.wlProxyDestroy(pos)
  if xdgPopup == nil:
    L.wl.wlProxyDestroy(xdgSurf); L.wl.wlProxyDestroy(wlSurf); return nil

  let pop = WaylandPopup(parent: wp, wlSurf: wlSurf, xdgSurf: xdgSurf, xdgPopup: xdgPopup, winW: pw, winH: ph)
  pop.surfL = XdgSurfaceListener(configure: onPopupSurfCfg)
  pop.popupL = XdgPopupListener(configure: onPopupCfg, popupDone: onPopupDone, repositioned: onPopupRepositioned)
  discard L.wl.wlAddListener(xdgSurf, addr pop.surfL, cast[pointer](pop))
  discard L.wl.wlAddListener(xdgPopup, addr pop.popupL, cast[pointer](pop))
  if spec.grab and wp.seat != nil and wp.lastSerial != 0'u32:
    var gArgs = [wlArgP(wp.seat), wlArgU(wp.lastSerial)]
    discard wp.wlMarshal(xdgPopup, XdgPopupGrab, nil, L.wl.wlProxyVersion(xdgPopup), 0'u32, addr gArgs[0])
  if wp.viewporter != nil:
    var vpArgs = [wlArgP(nil), wlArgP(wlSurf)]
    pop.viewportObj = wp.wlMarshal(wp.viewporter, WpViewporterGetViewport,
      L.frac.ifaceViewport, L.wl.wlProxyVersion(wp.viewporter), 0'u32, addr vpArgs[0])
    if pop.viewportObj != nil:
      var dArgs = [wlArgI(pw), wlArgI(ph)]
      discard wp.wlMarshal(pop.viewportObj, WpViewportSetDestination, nil,
        L.wl.wlProxyVersion(pop.viewportObj), 0'u32, addr dArgs[0])
  elif L.wl.wlProxyVersion(wlSurf) >= 3'u32:
    var scArgs = [wlArgI(max(1'i32, int32(round(wp.dpiScale))))]
    discard wp.wlMarshal(wlSurf, WlSurfaceSetBufferScale, nil, 3'u32, 0'u32, addr scArgs[0])
  discard wp.wlMarshal(wlSurf, WlSurfaceCommit, nil, L.wl.wlProxyVersion(wlSurf), 0'u32, nil)
  discard L.wl.wlRoundtrip(wp.dpy)
  pop.eglWin = L.egl.eglWinCreate(wlSurf, cint(physDim(wp, pw)), cint(physDim(wp, ph)))
  pop.eglSurf = L.egl.eglCreateWinSurf(wp.eglDpy, wp.eglCfg, pop.eglWin, nil)
  if pop.eglWin == nil or pop.eglSurf == nil:
    closeWaylandPopup(pop); return nil
  result = pop

proc getWaylandPopupSizes*(pop: WaylandPopup): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  if pop == nil or pop.parent == nil: return (1'i32, 1'i32, 1'i32, 1'i32)
  (pop.winW, pop.winH, physDim(pop.parent, pop.winW), physDim(pop.parent, pop.winH))

proc makeCurrentWaylandPopup*(pop: WaylandPopup): bool =
  if pop == nil or pop.parent == nil or pop.eglSurf == nil: return false
  pop.parent.libs.egl.eglMakeCurrent(pop.parent.eglDpy, pop.eglSurf, pop.eglSurf, pop.parent.eglCtx) != 0

proc makeCurrentWaylandMain*(pop: WaylandPopup): bool =
  if pop == nil or pop.parent == nil or pop.parent.eglSurf == nil: return false
  let wp = pop.parent
  wp.libs.egl.eglMakeCurrent(wp.eglDpy, wp.eglSurf, wp.eglSurf, wp.eglCtx) != 0

proc swapWaylandPopupBuffers*(pop: WaylandPopup) =
  if pop == nil or pop.parent == nil or pop.eglSurf == nil: return
  discard pop.parent.libs.egl.eglSwapBuffers(pop.parent.eglDpy, pop.eglSurf)
