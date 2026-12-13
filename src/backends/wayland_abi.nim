## Pure-Nim Wayland Client + xdg-shell + wl_egl + EGL 3.3 Core Dynamic ABI (ZERO SDL2, ZERO -dev headers).
## Dynamically loads libwayland-client.so.0, libwayland-egl.so.1, libEGL.so.1, libxkbcommon.so.0 at runtime.
## Layer 3 (backends): imports std/dynlib ONLY.

import std/dynlib
import contracts/events

const
  WlRegistryBind* = 0'u32
  WlCompositorCreateSurface* = 0'u32
  WlSeatGetPointer* = 0'u32
  WlSeatGetKeyboard* = 1'u32
  WlSurfaceCommit* = 6'u32
  WlSurfaceSetBufferScale* = 8'u32
  XdgWmBaseGetXdgSurface* = 2'u32
  XdgWmBasePong* = 3'u32
  XdgSurfaceGetToplevel* = 1'u32
  XdgSurfaceAckConfigure* = 4'u32
  XdgToplevelSetTitle* = 2'u32
  XdgToplevelSetAppId* = 3'u32
  XdgToplevelShowWindowMenu* = 4'u32
  XdgToplevelMove* = 5'u32
  XdgToplevelResize* = 6'u32
  XdgToplevelSetMinSize* = 8'u32
  XdgToplevelSetMaximized* = 9'u32
  XdgToplevelUnsetMaximized* = 10'u32
  XdgToplevelSetFullscreen* = 11'u32
  XdgToplevelUnsetFullscreen* = 12'u32
  XdgToplevelSetMinimized* = 13'u32
  WlSeatCapPointer* = 1'u32
  WlSeatCapKeyboard* = 2'u32
  WlDataDeviceManagerCreateDataSource* = 0'u32
  WlDataDeviceManagerGetDataDevice* = 1'u32
  WlDataDeviceStartDrag* = 0'u32
  WlDataDeviceSetSelection* = 1'u32
  WlDataSourceOffer* = 0'u32
  WlDataOfferReceive* = 1'u32
  WpCursorShapeManagerGetPointer* = 1'u32
  WpCursorShapeDeviceSetShape* = 1'u32
  WpCursorShapeDefault* = 1'u32
  WpCursorShapeText* = 9'u32
  WpCursorShapePointer* = 4'u32
  WpCursorShapeWait* = 6'u32 ## wp_cursor_shape_v1 (system cursor-shape-v1-enum.h)
  WpCursorShapeCrosshair* = 8'u32
  WpCursorShapeMove* = 13'u32
  WpCursorShapeNotAllowed* = 15'u32
  WpCursorShapeGrab* = 16'u32
  WpCursorShapeGrabbing* = 17'u32
  WpCursorShapeEwResize* = 26'u32
  WpCursorShapeNsResize* = 27'u32
  WpFractionalScaleManagerGetScale* = 1'u32 ## wp_fractional_scale_manager_v1.get_fractional_scale
  WpViewporterGetViewport* = 1'u32 ## wp_viewporter.get_viewport
  WpViewportSetDestination* = 2'u32 ## wp_viewport.set_destination
  ZxdgDecorationManagerGetDecoration* = 1'u32 ## zxdg_decoration_manager_v1.get_toplevel_decoration
  ZxdgDecorationSetMode* = 1'u32 ## zxdg_toplevel_decoration_v1.set_mode (1=client, 2=server)
  WpCursorShapeNeswResize* = 28'u32
  WpCursorShapeNwseResize* = 29'u32
  EglOpenglApi* = 0x30A2'u32
  EglOpenglBit* = 0x0008'i32
  EglRedSize* = 0x3024'i32
  EglGreenSize* = 0x3023'i32
  EglBlueSize* = 0x3022'i32
  EglAlphaSize* = 0x3021'i32
  EglDepthSize* = 0x3025'i32
  EglRenderableType* = 0x3040'i32
  EglSurfaceType* = 0x3033'i32
  EglWindowBit* = 0x0004'i32
  EglSamples* = 0x3031'i32 ## EGL_SAMPLES (MSAA sample count; system egl.h)
  EglContextMajorVersion* = 0x3098'i32
  EglContextMinorVersion* = 0x30FB'i32
  EglContextOpenGlProfileMask* = 0x30FD'i32
  EglContextCoreProfileBit* = 0x00000001'i32
  EglNone* = 0x3038'i32
  EglGlColorSpace* = 0x309D'i32 ## EGL_GL_COLORSPACE (Phase 3 sRGB default FB)
  EglGlColorSpaceSrgb* = 0x3089'i32 ## EGL_GL_COLORSPACE_SRGB

type
  WlInterfacePtr* = ptr WlInterfaceObj
  WlMessageObj* {.bycopy.} = object
    name*: cstring
    signature*: cstring
    types*: ptr WlInterfacePtr

  WlInterfaceObj* {.bycopy.} = object
    name*: cstring
    version*: cint
    methodCount*: cint
    methods*: ptr WlMessageObj
    eventCount*: cint
    events*: ptr WlMessageObj

  WlArgument* {.bycopy.} = object
    raw*: uint64

  WlArrayObj* {.bycopy.} = object
    size*: csize_t
    alloc*: csize_t
    data*: pointer

  WlRegistryListener* {.bycopy.} = object
    global*: proc (data, reg: pointer; name: uint32; iface: cstring; ver: uint32) {.cdecl.}
    globalRemove*: proc (data, reg: pointer; name: uint32) {.cdecl.}

  XdgWmBaseListener* {.bycopy.} = object
    ping*: proc (data, base: pointer; serial: uint32) {.cdecl.}

  XdgSurfaceListener* {.bycopy.} = object
    configure*: proc (data, surf: pointer; serial: uint32) {.cdecl.}

  XdgToplevelListener* {.bycopy.} = object
    configure*: proc (data, top: pointer; w, h: int32; states: ptr WlArrayObj) {.cdecl.}
    close*: proc (data, top: pointer) {.cdecl.}

  WlSeatListener* {.bycopy.} = object
    capabilities*: proc (data, seat: pointer; caps: uint32) {.cdecl.}
    name*: proc (data, seat: pointer; n: cstring) {.cdecl.}

  WlPointerListener* {.bycopy.} = object
    enter*, leave*, motion*, button*, axis*, frame*, axisSource*, axisStop*, axisDiscrete*: pointer

  WlKeyboardListener* {.bycopy.} = object
    keymap*: proc (data, k: pointer; format: uint32; fd: cint; sz: uint32) {.cdecl.}
    enter*: proc (data, k: pointer; serial: uint32; surf: pointer; keys: ptr WlArrayObj) {.cdecl.}
    leave*: proc (data, k: pointer; serial: uint32; surf: pointer) {.cdecl.}
    key*: proc (data, k: pointer; serial, time, key, state: uint32) {.cdecl.}
    modifiers*: proc (data, k: pointer; serial, dep, lat, lock, grp: uint32) {.cdecl.}
    repeatInfo*: proc (data, k: pointer; rate, delay: int32) {.cdecl.}

  WlOutputListener* {.bycopy.} = object
    geometry*, mode*, done*, scale*, name*, description*: pointer

  WpFractionalScaleListener* {.bycopy.} = object
    preferredScale*: proc (data, obj: pointer; scale: uint32) {.cdecl.}

  WlDataDeviceListener* {.bycopy.} = object
    dataOffer*: proc (data, dev, offer: pointer) {.cdecl.}
    enter*: proc (data, dev: pointer; ser: uint32; surf: pointer; x, y: int32; offer: pointer) {.cdecl.}
    leave*: proc (data, dev: pointer) {.cdecl.}
    motion*: proc (data, dev: pointer; tm: uint32; x, y: int32) {.cdecl.}
    drop*: proc (data, dev: pointer) {.cdecl.}
    selection*: proc (data, dev, offer: pointer) {.cdecl.}

  WlDataOfferListener* {.bycopy.} = object
    offer*: proc (data, offer: pointer; mime: cstring) {.cdecl.}
    sourceActions*: proc (data, offer: pointer; actions: uint32) {.cdecl.}
    action*: proc (data, offer: pointer; action: uint32) {.cdecl.}

  WlDataSourceListener* {.bycopy.} = object
    target*: proc (data, source: pointer; mime: cstring) {.cdecl.}
    send*: proc (data, source: pointer; mime: cstring; fd: cint) {.cdecl.}
    cancelled*: proc (data, source: pointer) {.cdecl.}
    dndDropPerformed*: proc (data, source: pointer) {.cdecl.}
    dndFinished*: proc (data, source: pointer) {.cdecl.}
    action*: proc (data, source: pointer; action: uint32) {.cdecl.}

  WlDisplayConnectProc* = proc (name: cstring): pointer {.cdecl, gcsafe, raises: [].}
  WlDisplayDisconnectProc* = proc (dpy: pointer) {.cdecl, gcsafe, raises: [].}
  WlDisplayGetFdProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlDisplayFlushProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlDisplayRoundtripProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlDisplayDispatchPendingProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlDisplayPrepareReadProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlDisplayCancelReadProc* = proc (dpy: pointer) {.cdecl, gcsafe, raises: [].}
  WlDisplayReadEventsProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlProxyDestroyProc* = proc (proxy: pointer) {.cdecl, gcsafe, raises: [].}
  WlProxyAddListenerProc* = proc (proxy, listener, data: pointer): cint {.cdecl, gcsafe, raises: [].}
  WlProxyMarshalArrayFlagsProc* = proc (proxy: pointer; opcode: uint32;
                                        iface: WlInterfacePtr; version, flags: uint32;
                                        args: ptr WlArgument): pointer {.cdecl, gcsafe, raises: [].}
  WlProxyGetVersionProc* = proc (proxy: pointer): uint32 {.cdecl, gcsafe, raises: [].}
  WlEglWinCreateProc* = proc (surface: pointer; w, h: cint): pointer {.cdecl, gcsafe, raises: [].}
  WlEglWinDestroyProc* = proc (eglWin: pointer) {.cdecl, gcsafe, raises: [].}
  WlEglWinResizeProc* = proc (eglWin: pointer; w, h, dx, dy: cint) {.cdecl, gcsafe, raises: [].}

  EglGetDisplayProc* = proc (nativeDpy: pointer): pointer {.cdecl, gcsafe, raises: [].}
  EglInitProc* = proc (dpy: pointer; maj, min: ptr cint): cint {.cdecl, gcsafe, raises: [].}
  EglBindApiProc* = proc (api: uint32): cint {.cdecl, gcsafe, raises: [].}
  EglChooseCfgProc* = proc (dpy: pointer; attrs: ptr cint; cfgs: ptr pointer; maxCfg: cint; numCfg: ptr cint): cint {.cdecl, gcsafe, raises: [].}
  EglCreateCtxProc* = proc (dpy, cfg, share: pointer; attrs: ptr cint): pointer {.cdecl, gcsafe, raises: [].}
  EglCreateWinSurfProc* = proc (dpy, cfg, win: pointer; attrs: ptr cint): pointer {.cdecl, gcsafe, raises: [].}
  EglMakeCurrentProc* = proc (dpy, draw, read, ctx: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglSwapBuffersProc* = proc (dpy, surf: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglSwapIntervalProc* = proc (dpy: pointer; interval: cint): cint {.cdecl, gcsafe, raises: [].}
  EglDestroySurfProc* = proc (dpy, surf: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglDestroyCtxProc* = proc (dpy, ctx: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglTerminateProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglGetProcProc* = proc (name: cstring): pointer {.cdecl, gcsafe, raises: [].}

  XkbCtxNewProc* = proc (flags: cint): pointer {.cdecl, gcsafe, raises: [].}
  XkbCtxUnrefProc* = proc (ctx: pointer) {.cdecl, gcsafe, raises: [].}
  XkbKeymapFromStrProc* = proc (ctx: pointer; s: cstring; format, flags: cint): pointer {.cdecl, gcsafe, raises: [].}
  XkbKeymapUnrefProc* = proc (km: pointer) {.cdecl, gcsafe, raises: [].}
  XkbStateNewProc* = proc (km: pointer): pointer {.cdecl, gcsafe, raises: [].}
  XkbStateUnrefProc* = proc (st: pointer) {.cdecl, gcsafe, raises: [].}
  XkbStateUpdateMaskProc* = proc (st: pointer; dM, latM, locM, dG, latG, locG: uint32): cint {.cdecl, gcsafe, raises: [].}
  XkbStateKeySymProc* = proc (st: pointer; key: uint32): uint32 {.cdecl, gcsafe, raises: [].}
  XkbStateKeyUtf8Proc* = proc (st: pointer; key: uint32; buf: cstring; sz: csize_t): cint {.cdecl, gcsafe, raises: [].}

  WlCoreLibs* = ref object
    hWl*: LibHandle
    ifaceRegistry*, ifaceCompositor*, ifaceSurface*, ifaceSeat*, ifacePointer*, ifaceKeyboard*: WlInterfacePtr
    ifaceOutput*: WlInterfacePtr
    ifaceDataDeviceManager*, ifaceDataDevice*, ifaceDataOffer*, ifaceDataSource*: WlInterfacePtr
    wlConnect*: WlDisplayConnectProc
    wlDisconnect*: WlDisplayDisconnectProc
    wlGetFd*: WlDisplayGetFdProc
    wlFlush*: WlDisplayFlushProc
    wlRoundtrip*: WlDisplayRoundtripProc
    wlDispatchPending*: WlDisplayDispatchPendingProc
    wlPrepareRead*: WlDisplayPrepareReadProc
    wlCancelRead*: WlDisplayCancelReadProc
    wlReadEvents*: WlDisplayReadEventsProc
    wlProxyDestroy*: WlProxyDestroyProc
    wlAddListener*: WlProxyAddListenerProc
    wlMarshalArray*: WlProxyMarshalArrayFlagsProc
    wlProxyVersion*: WlProxyGetVersionProc

  XdgLibs* = ref object
    ifaceXdgBase*, ifaceXdgPos*, ifaceXdgSurface*, ifaceXdgToplevel*: WlInterfacePtr
    xdgNullTypes*: array[6, WlInterfacePtr]
    xdgBaseGetTypes*: array[2, WlInterfacePtr]
    xdgSurfTopTypes*: array[1, WlInterfacePtr]
    xdgWmReq*, xdgWmEv*, xdgSurfReq*, xdgSurfEv*, xdgTopReq*, xdgTopEv*: seq[WlMessageObj]
    xdgWmIfaceObj*, xdgPosIfaceObj*, xdgSurfIfaceObj*, xdgTopIfaceObj*: WlInterfaceObj

  CursorLibs* = ref object
    ifaceCursorManagerObj*, ifaceCursorDeviceObj*, ifaceCursorTabletObj*: WlInterfaceObj
    ifaceCursorManager*, ifaceCursorDevice*, ifaceCursorTablet*: WlInterfacePtr
    cursorGetTypes*: array[2, WlInterfacePtr]
    cursorTabletTypes*: array[2, WlInterfacePtr]
    cursorMgrReq*, cursorDevReq*: seq[WlMessageObj]

  FractionalLibs* = ref object
    ## Hand-built descriptors: wp_fractional_scale_manager_v1,
    ## wp_fractional_scale_v1, wp_viewporter, wp_viewport,
    ## zxdg_decoration_manager_v1, zxdg_toplevel_decoration_v1.
    ifaceFracManagerObj*, ifaceFracScaleObj*: WlInterfaceObj
    ifaceViewporterObj*, ifaceViewportObj*: WlInterfaceObj
    ifaceDecorationMgrObj*, ifaceDecorObj*: WlInterfaceObj
    ifaceFracManager*, ifaceFracScale*: WlInterfacePtr
    ifaceViewporter*, ifaceViewport*: WlInterfacePtr
    ifaceDecorationMgr*, ifaceDecor*: WlInterfacePtr
    fracGetTypes*, vpGetTypes*, decorGetTypes*: array[2, WlInterfacePtr]
    fracMgrReq*, fracScaleReq*, fracScaleEv*: seq[WlMessageObj]
    viewporterReq*, viewportReq*, viewportEv*: seq[WlMessageObj]
    decorMgrReq*, decorReq*, decorEv*: seq[WlMessageObj]

  EglLibs* = ref object
    hWlEgl*, hEgl*: LibHandle
    eglWinCreate*: WlEglWinCreateProc
    eglWinDestroy*: WlEglWinDestroyProc
    eglWinResize*: WlEglWinResizeProc
    eglGetDisplay*: EglGetDisplayProc
    eglInit*: EglInitProc
    eglBindApi*: EglBindApiProc
    eglChooseCfg*: EglChooseCfgProc
    eglCreateCtx*: EglCreateCtxProc
    eglCreateWinSurf*: EglCreateWinSurfProc
    eglMakeCurrent*: EglMakeCurrentProc
    eglSwapBuffers*: EglSwapBuffersProc
    eglSwapInterval*: EglSwapIntervalProc
    eglDestroySurf*: EglDestroySurfProc
    eglDestroyCtx*: EglDestroyCtxProc
    eglTerminate*: EglTerminateProc
    eglGetProc*: EglGetProcProc

  XkbLibs* = ref object
    hXkb*: LibHandle
    xkbCtxNew*: XkbCtxNewProc
    xkbCtxUnref*: XkbCtxUnrefProc
    xkbKeymapStr*: XkbKeymapFromStrProc
    xkbKeymapUnref*: XkbKeymapUnrefProc
    xkbStateNew*: XkbStateNewProc
    xkbStateUnref*: XkbStateUnrefProc
    xkbUpdateMask*: XkbStateUpdateMaskProc
    xkbKeySym*: XkbStateKeySymProc
    xkbKeyUtf8*: XkbStateKeyUtf8Proc

  WaylandLibs* = ref object
    wl*: WlCoreLibs
    xdg*: XdgLibs
    cursor*: CursorLibs
    frac*: FractionalLibs
    egl*: EglLibs
    xkb*: XkbLibs

type
  WaylandPlatform* = ref object
    libs*: WaylandLibs
    dpy*, reg*, compositor*, wmBase*, seat*, pointerObj*, kbdObj*: pointer
    wlSurf*, xdgSurf*, xdgTop*, eglWin*: pointer
    eglDpy*, eglSurf*, eglCtx*: pointer
    xkbCtx*, xkbKeymap*, xkbState*: pointer
    regL*: WlRegistryListener
    wmL*: XdgWmBaseListener
    surfL*: XdgSurfaceListener
    topL*: XdgToplevelListener
    seatL*: WlSeatListener
    ptrL*: WlPointerListener
    kbdL*: WlKeyboardListener
    winW*, winH*: int32
    dpiScale*: float32
    configured*, closed*, f12Pressed*: bool
    lastX*, lastY*, pendWheelY*, pendWheelX*: float32
    mouseDown*, pendPress*, pendRelease*, redrawn*, ctrlHeld*, shiftHeld*: bool
    pendRightPress*, pendMiddlePress*: bool
    keyQueue*: seq[TextInputEvent]
    clipText*: string
    dataManager*, dataDevice*, clipSource*, selectionOffer*, pendingOffer*: pointer
    cursorManager*, cursorDevice*: pointer
    fracManager*, fracScaleObj*, viewporter*, viewportObj*: pointer
    decorationMgr*, decorationObj*, outputObj*: pointer
    fracScale120*: uint32
    outputScaleF*: float32
    envScaleSet*, moveStarted*, resizing*, envDebugScale*: bool
    chosenSamples*: int32
    outL*: WlOutputListener
    fracL*: WpFractionalScaleListener
    offeredMimes*: seq[string]
    lastSerial*, lastCursorShape*, enterSerial*: uint32
    dataDevL*: WlDataDeviceListener
    dataOfferL*: WlDataOfferListener
    dataSrcL*: WlDataSourceListener
    lastNs*: int64


proc wlMarshal*(p: WaylandPlatform; proxy: pointer; op: uint32; iface: WlInterfacePtr; ver, flags: uint32; args: ptr WlArgument): pointer {.gcsafe, raises: [].} =
  p.libs.wl.wlMarshalArray(proxy, op, iface, ver, flags, args)


var gWaylandEglGetProc* {.threadvar.}: EglGetProcProc

proc wlArgU*(v: uint32): WlArgument {.inline.} = WlArgument(raw: uint64(v))
proc wlArgI*(v: int32): WlArgument {.inline.} = WlArgument(raw: cast[uint64](int64(v)))
proc wlArgP*(v: pointer): WlArgument {.inline.} = WlArgument(raw: cast[uint64](v))
proc wlArgS*(v: cstring): WlArgument {.inline.} = WlArgument(raw: cast[uint64](v))

proc initXdgProtocolDescriptors*(libs: WaylandLibs) =
  libs.xdg.ifaceXdgPos = addr libs.xdg.xdgPosIfaceObj
  libs.xdg.ifaceXdgSurface = addr libs.xdg.xdgSurfIfaceObj
  libs.xdg.ifaceXdgToplevel = addr libs.xdg.xdgTopIfaceObj
  libs.xdg.ifaceXdgBase = addr libs.xdg.xdgWmIfaceObj
  libs.xdg.xdgBaseGetTypes = [libs.xdg.ifaceXdgSurface, libs.wl.ifaceSurface]
  libs.xdg.xdgSurfTopTypes = [libs.xdg.ifaceXdgToplevel]
  let n0 = addr libs.xdg.xdgNullTypes[0]
  libs.xdg.xdgWmReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "create_positioner", signature: "n", types: addr libs.xdg.ifaceXdgPos),
    WlMessageObj(name: "get_xdg_surface", signature: "no", types: addr libs.xdg.xdgBaseGetTypes[0]),
    WlMessageObj(name: "pong", signature: "u", types: n0)
  ]
  libs.xdg.xdgWmEv = @[WlMessageObj(name: "ping", signature: "u", types: n0)]
  libs.xdg.xdgPosIfaceObj = WlInterfaceObj(name: "xdg_positioner", version: 1, methodCount: 0, methods: nil, eventCount: 0, events: nil)
  libs.xdg.xdgWmIfaceObj = WlInterfaceObj(name: "xdg_wm_base", version: 3,
    methodCount: cint(libs.xdg.xdgWmReq.len), methods: addr libs.xdg.xdgWmReq[0],
    eventCount: cint(libs.xdg.xdgWmEv.len), events: addr libs.xdg.xdgWmEv[0])
  libs.xdg.xdgSurfReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_toplevel", signature: "n", types: addr libs.xdg.xdgSurfTopTypes[0]),
    WlMessageObj(name: "get_popup", signature: "n?oo", types: n0),
    WlMessageObj(name: "set_window_geometry", signature: "iiii", types: n0),
    WlMessageObj(name: "ack_configure", signature: "u", types: n0)
  ]
  libs.xdg.xdgSurfEv = @[WlMessageObj(name: "configure", signature: "u", types: n0)]
  libs.xdg.xdgSurfIfaceObj = WlInterfaceObj(name: "xdg_surface", version: 3,
    methodCount: cint(libs.xdg.xdgSurfReq.len), methods: addr libs.xdg.xdgSurfReq[0],
    eventCount: cint(libs.xdg.xdgSurfEv.len), events: addr libs.xdg.xdgSurfEv[0])
  libs.xdg.xdgTopReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_parent", signature: "?o", types: n0),
    WlMessageObj(name: "set_title", signature: "s", types: n0),
    WlMessageObj(name: "set_app_id", signature: "s", types: n0),
    WlMessageObj(name: "show_window_menu", signature: "ouii", types: n0),
    WlMessageObj(name: "move", signature: "ou", types: n0),
    WlMessageObj(name: "resize", signature: "ouu", types: n0),
    WlMessageObj(name: "set_max_size", signature: "ii", types: n0),
    WlMessageObj(name: "set_min_size", signature: "ii", types: n0),
    WlMessageObj(name: "set_maximized", signature: "", types: n0),
    WlMessageObj(name: "unset_maximized", signature: "", types: n0),
    WlMessageObj(name: "set_fullscreen", signature: "", types: n0),
    WlMessageObj(name: "unset_fullscreen", signature: "", types: n0),
    WlMessageObj(name: "set_minimized", signature: "", types: n0)
  ]
  libs.xdg.xdgTopEv = @[
    WlMessageObj(name: "configure", signature: "iia", types: n0),
    WlMessageObj(name: "close", signature: "", types: n0)
  ]
  libs.xdg.xdgTopIfaceObj = WlInterfaceObj(name: "xdg_toplevel", version: 3,
    methodCount: cint(libs.xdg.xdgTopReq.len), methods: addr libs.xdg.xdgTopReq[0],
    eventCount: cint(libs.xdg.xdgTopEv.len), events: addr libs.xdg.xdgTopEv[0])


proc waylandGlGetProc*(name: cstring): pointer {.cdecl.} =
  if gWaylandEglGetProc != nil: gWaylandEglGetProc(name) else: nil
