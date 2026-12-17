## Pure-Nim Native Linux Wayland + xdg-shell + EGL 3.3 Core Platform (ZERO SDL2).
## Dynamically loads libwayland-client.so.0, libwayland-egl.so.1, libEGL.so.1, libxkbcommon.so.0.
## Layer 3 (backends): imports contracts/*, wayland_abi, and std/* ONLY.

import std/[math, os, posix, strutils, times]
import contracts/events
import ./[gl_loader, platform_wayland_win, wayland_abi, wayland_clipboard,
  wayland_input, wayland_keyrepeat, wayland_load, wayland_text_input]



proc onOutputScale(data, o: pointer; factor: int32) {.cdecl.} =
  discard o
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.outputScaleF = float32(factor)
  if not wp.envScaleSet and wp.fracScale120 == 0'u32 and factor > 0'i32:
    wp.dpiScale = float32(factor)
    applyWlScale(wp)

proc onFracPreferred(data, obj: pointer; scale: uint32) {.cdecl.} =
  discard obj
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.fracScale120 = scale
  if wp.envDebugScale:
    echo "[sscale] preferred_scale=", scale, " (120ths)"
  if not wp.envScaleSet and scale > 0'u32:
    wp.dpiScale = float32(scale) / 120.0'f32
    applyWlScale(wp)

proc onOutputNoop(data, o: pointer) {.cdecl.} = discard data; discard o

proc onWmPing(data, base: pointer; ser: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  var args = [wlArgU(ser)]
  discard wp.wlMarshal(base, XdgWmBasePong, nil, wp.libs.wl.wlProxyVersion(base), 0'u32, addr args[0])

proc onXdgSurfCfg(data, surf: pointer; ser: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  var args = [wlArgU(ser)]
  discard wp.wlMarshal(surf, XdgSurfaceAckConfigure, nil, wp.libs.wl.wlProxyVersion(surf), 0'u32, addr args[0])
  wp.configured = true; wp.redrawn = true

proc onToplevelCfg(data, top: pointer; w, h: int32; states: ptr WlArrayObj) {.cdecl.} =
  discard top; discard states
  let wp = cast[WaylandPlatform](data)
  if w > 0'i32 and h > 0'i32 and (w != wp.winW or h != wp.winH):
    wp.winW = w; wp.winH = h
    if wp.eglWin != nil:
      wp.libs.egl.eglWinResize(wp.eglWin, cint(physDim(wp, w)), cint(physDim(wp, h)), 0, 0)
    if wp.viewportObj != nil:
      setViewportDest(wp)
    wp.redrawn = true

proc onToplevelClose(data, top: pointer) {.cdecl.} =
  discard top
  cast[WaylandPlatform](data).closed = true

proc onRegGlobal(data, reg: pointer; name: uint32; iface: cstring; ver: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data); let s = $iface
  if s == "wl_compositor":
    let v = min(ver, 4'u32); var args = [wlArgU(name), wlArgS(wp.libs.wl.ifaceCompositor.name), wlArgU(v), wlArgP(nil)]
    wp.compositor = wp.wlMarshal(reg, WlRegistryBind, wp.libs.wl.ifaceCompositor, v, 0'u32, addr args[0])
  elif s == "xdg_wm_base":
    let v = min(ver, 3'u32); var args = [wlArgU(name), wlArgS(wp.libs.xdg.ifaceXdgBase.name), wlArgU(v), wlArgP(nil)]
    wp.wmBase = wp.wlMarshal(reg, WlRegistryBind, wp.libs.xdg.ifaceXdgBase, v, 0'u32, addr args[0])
    if wp.wmBase != nil: discard wp.libs.wl.wlAddListener(wp.wmBase, addr wp.wmL, cast[pointer](wp))
  elif s == "wl_seat":
    let v = min(ver, 8'u32); var args = [wlArgU(name), wlArgS(wp.libs.wl.ifaceSeat.name), wlArgU(v), wlArgP(nil)]
    wp.seat = wp.wlMarshal(reg, WlRegistryBind, wp.libs.wl.ifaceSeat, v, 0'u32, addr args[0])
    if wp.seat != nil: discard wp.libs.wl.wlAddListener(wp.seat, addr wp.seatL, cast[pointer](wp))
  elif s == "wl_data_device_manager":
    wlBindDataManager(wp, name, ver)
  elif s == "wp_cursor_shape_manager_v1":
    wlBindCursorManager(wp, name, ver)
  elif s == "zwp_text_input_manager_v3":
    wlBindTextInputManager(wp, name, ver)
  elif s == "wl_output" and wp.outputObj == nil and wp.libs.wl.ifaceOutput != nil:
    let v = min(ver, 4'u32); var args = [wlArgU(name), wlArgS(wp.libs.wl.ifaceOutput.name), wlArgU(v), wlArgP(nil)]
    wp.outputObj = wp.wlMarshal(reg, WlRegistryBind, wp.libs.wl.ifaceOutput, v, 0'u32, addr args[0])
    if wp.outputObj != nil: discard wp.libs.wl.wlAddListener(wp.outputObj, addr wp.outL, cast[pointer](wp))
  elif s == "wp_fractional_scale_manager_v1" and wp.fracManager == nil:
    let v = min(ver, 1'u32)
    var args = [wlArgU(name), wlArgS(wp.libs.frac.ifaceFracManagerObj.name), wlArgU(v), wlArgP(nil)]
    wp.fracManager = wp.wlMarshal(reg, WlRegistryBind, wp.libs.frac.ifaceFracManager, v, 0'u32, addr args[0])
  elif s == "wp_viewporter" and wp.viewporter == nil:
    let v = min(ver, 1'u32)
    var args = [wlArgU(name), wlArgS(wp.libs.frac.ifaceViewporterObj.name), wlArgU(v), wlArgP(nil)]
    wp.viewporter = wp.wlMarshal(reg, WlRegistryBind, wp.libs.frac.ifaceViewporter, v, 0'u32, addr args[0])
  elif s == "zxdg_decoration_manager_v1" and wp.decorationMgr == nil:
    let v = min(ver, 1'u32)
    var args = [wlArgU(name), wlArgS(wp.libs.frac.ifaceDecorationMgrObj.name), wlArgU(v), wlArgP(nil)]
    wp.decorationMgr = wp.wlMarshal(reg, WlRegistryBind, wp.libs.frac.ifaceDecorationMgr, v, 0'u32, addr args[0])

proc onRegRemove(data, reg: pointer; name: uint32) {.cdecl.} = (discard data; discard reg; discard name)

proc destroy*(wp: WaylandPlatform)

proc initWaylandPlatform*(title: string; width, height, minW, minH: int32; hidden = false): WaylandPlatform =
  let libs = loadWaylandLibs()
  if libs == nil: raise newException(IOError, "Wayland/EGL runtime libraries unavailable.")
  let dpy = libs.wl.wlConnect(nil)
  if dpy == nil:
    unloadWaylandLibs(libs)
    raise newException(IOError, "wl_display_connect failed.")
  var scale = 1.0'f32
  var envScaleSet = false
  for ek in ["SHAPESHIFTER_SCALE", "GDK_SCALE", "QT_SCALE_FACTOR"]:
    let ev = getEnv(ek).strip()
    if ev.len > 0:
      try:
        scale = clamp(float32(parseFloat(ev)), 1.0'f32, 4.0'f32)
        envScaleSet = true
        break
      except ValueError: discard
  let wp = WaylandPlatform(libs: libs, dpy: dpy, winW: max(1'i32, width), winH: max(1'i32, height), dpiScale: scale,
    lastNs: int64(epochTime() * 1e9), regL: WlRegistryListener(global: onRegGlobal, globalRemove: onRegRemove),
    wmL: XdgWmBaseListener(ping: onWmPing), surfL: XdgSurfaceListener(configure: onXdgSurfCfg),
    topL: XdgToplevelListener(configure: onToplevelCfg, close: onToplevelClose),
    seatL: WlSeatListener(capabilities: onSeatCaps, name: onSeatName),
    ptrL: WlPointerListener(enter: cast[pointer](onPtrEnter), leave: cast[pointer](onPtrLeave),
      motion: cast[pointer](onPtrMotion), button: cast[pointer](onPtrButton), axis: cast[pointer](onPtrAxis),
      frame: cast[pointer](onPtrFrame), axisSource: cast[pointer](onPtrAxisSrc),
      axisStop: cast[pointer](onPtrAxisStop), axisDiscrete: cast[pointer](onPtrAxisDisc),
      axisValue120: cast[pointer](onPtrAxisValue120), axisRelativeDirection: cast[pointer](onPtrAxisStop)),
    touchL: WlTouchListener(down: cast[pointer](onTouchDown), up: cast[pointer](onTouchUp),
      motion: cast[pointer](onTouchMotion), frame: cast[pointer](onTouchFrame),
      cancel: cast[pointer](onTouchCancel), shape: cast[pointer](onTouchShape),
      orientation: cast[pointer](onTouchOrientation)),
    kbdL: WlKeyboardListener(keymap: onKbdKeymap, enter: onKbdEnter, leave: onKbdLeave, key: onKbdKey,
      modifiers: onKbdMods, repeatInfo: onKbdRepeat),
    envScaleSet: envScaleSet, outputScaleF: 1.0'f32,
    envDebugScale: getEnv("SHAPESHIFTER_DEBUG_SCALE").len > 0,
    outL: WlOutputListener(geometry: cast[pointer](onOutputNoop), mode: cast[pointer](onOutputNoop),
      done: cast[pointer](onOutputNoop), scale: cast[pointer](onOutputScale),
      name: cast[pointer](onOutputNoop), description: cast[pointer](onOutputNoop)),
    fracL: WpFractionalScaleListener(preferredScale: onFracPreferred))
  var regArgs = [wlArgP(nil)]
  wp.reg = wp.wlMarshal(dpy, 1'u32, libs.wl.ifaceRegistry, 1'u32, 0'u32, addr regArgs[0])
  discard libs.wl.wlAddListener(wp.reg, addr wp.regL, cast[pointer](wp))
  discard libs.wl.wlRoundtrip(dpy)
  if wp.compositor == nil or wp.wmBase == nil:
    wp.destroy()
    raise newException(IOError, "Wayland compositor missing wl_compositor or xdg_wm_base.")
  var surfArgs = [wlArgP(nil)]
  wp.wlSurf = wp.wlMarshal(wp.compositor, WlCompositorCreateSurface, libs.wl.ifaceSurface, libs.wl.wlProxyVersion(wp.compositor), 0'u32, addr surfArgs[0])
  if wp.wlSurf == nil:
    wp.destroy(); raise newException(IOError, "wl_compositor create_surface failed.")
  ## Fractional scaling (AUDIT Tier 3): ask the compositor for its preferred
  ## scale (120ths) and set up the viewporter so buffers render at physical
  ## resolution instead of being upscaled blurry by the compositor.
  if wp.fracManager != nil:
    var fa = [wlArgP(nil), wlArgP(wp.wlSurf)]
    wp.fracScaleObj = wp.wlMarshal(wp.fracManager, WpFractionalScaleManagerGetScale,
                                   libs.frac.ifaceFracScale,
                                   libs.wl.wlProxyVersion(wp.fracManager), 0'u32, addr fa[0])
    if wp.fracScaleObj != nil:
      discard libs.wl.wlAddListener(wp.fracScaleObj, addr wp.fracL, cast[pointer](wp))
  if wp.viewporter != nil:
    var va = [wlArgP(nil), wlArgP(wp.wlSurf)]
    wp.viewportObj = wp.wlMarshal(wp.viewporter, WpViewporterGetViewport,
                                  libs.frac.ifaceViewport,
                                  libs.wl.wlProxyVersion(wp.viewporter), 0'u32, addr va[0])
    if wp.viewportObj != nil:
      setViewportDest(wp)
  if wp.viewportObj == nil:
    let intS = max(1'i32, int32(round(scale)))
    if intS > 1'i32 and libs.wl.wlProxyVersion(wp.wlSurf) >= 3'u32:
      var scArgs = [wlArgI(intS)]
      discard wp.wlMarshal(wp.wlSurf, WlSurfaceSetBufferScale, nil, 3'u32, 0'u32, addr scArgs[0])
  var xArgs = [wlArgP(nil), wlArgP(wp.wlSurf)]
  wp.xdgSurf = wp.wlMarshal(wp.wmBase, XdgWmBaseGetXdgSurface, libs.xdg.ifaceXdgSurface, libs.wl.wlProxyVersion(wp.wmBase), 0'u32, addr xArgs[0])
  if wp.xdgSurf == nil:
    wp.destroy(); raise newException(IOError, "xdg_wm_base get_xdg_surface failed.")
  discard libs.wl.wlAddListener(wp.xdgSurf, addr wp.surfL, cast[pointer](wp))
  var topArgs = [wlArgP(nil)]
  wp.xdgTop = wp.wlMarshal(wp.xdgSurf, XdgSurfaceGetToplevel, libs.xdg.ifaceXdgToplevel, libs.wl.wlProxyVersion(wp.xdgSurf), 0'u32, addr topArgs[0])
  if wp.xdgTop == nil:
    wp.destroy(); raise newException(IOError, "xdg_surface get_toplevel failed.")
  discard libs.wl.wlAddListener(wp.xdgTop, addr wp.topL, cast[pointer](wp))
  var tArg = [wlArgS(title.cstring)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelSetTitle, nil, libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr tArg[0])
  var mArgs = [wlArgI(minW), wlArgI(minH)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelSetMinSize, nil, libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr mArgs[0])
  ## Prefer client-side decorations where the compositor offers the choice
  ## (our app draws its own app bar; move/resize go through xdg_toplevel).
  if wp.decorationMgr != nil:
    var da = [wlArgP(nil), wlArgP(wp.xdgTop)]
    wp.decorationObj = wp.wlMarshal(wp.decorationMgr, ZxdgDecorationManagerGetDecoration,
                                    libs.frac.ifaceDecor,
                                    libs.wl.wlProxyVersion(wp.decorationMgr), 0'u32, addr da[0])
    if wp.decorationObj != nil:
      var ma = [wlArgU(1'u32)] ## ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT
      discard wp.wlMarshal(wp.decorationObj, ZxdgDecorationSetMode, nil,
                           libs.wl.wlProxyVersion(wp.decorationObj), 0'u32, addr ma[0])
  discard wp.wlMarshal(wp.wlSurf, WlSurfaceCommit, nil, libs.wl.wlProxyVersion(wp.wlSurf), 0'u32, nil)
  discard libs.wl.wlRoundtrip(dpy)
  wp.eglWin = libs.egl.eglWinCreate(wp.wlSurf, cint(physDim(wp, wp.winW)), cint(physDim(wp, wp.winH)))
  wp.eglDpy = libs.egl.eglGetDisplay(dpy)
  var maj, minV: cint = 0
  if wp.eglWin == nil or wp.eglDpy == nil or libs.egl.eglInit(wp.eglDpy, addr maj, addr minV) == 0:
    wp.destroy(); raise newException(IOError, "Wayland EGL initialization failed.")
  discard libs.egl.eglBindApi(EglOpenglApi)
  ## MSAA first (crisp vector/text edges on the default framebuffer),
  ## falling back to a plain config when the driver offers no multisample.
  var cfg: pointer = nil; var nCfg: cint = 0
  ## Phase 3: first pass requests an sRGB default framebuffer (linear-light
  ## blending); the second pass is the legacy config when unavailable.
  for srgbPass in 0 .. 1:
    if cfg != nil: break
    for samples in [4'i32, 2'i32, 0'i32]:
      var cfgAttrs: seq[int32] = @[EglSurfaceType, EglWindowBit, EglRenderableType, EglOpenglBit,
        EglRedSize, 8, EglGreenSize, 8, EglBlueSize, 8, EglAlphaSize, 8, EglDepthSize, 16]
      if srgbPass == 0:
        cfgAttrs.add(EglGlColorSpace); cfgAttrs.add(EglGlColorSpaceSrgb)
      if samples > 0'i32:
        cfgAttrs.add(EglSamples); cfgAttrs.add(samples)
      cfgAttrs.add(EglNone)
      if libs.egl.eglChooseCfg(wp.eglDpy, addr cfgAttrs[0], addr cfg, 1, addr nCfg) != 0 and nCfg > 0:
        wp.chosenSamples = samples
        defaultFramebufferSrgbCapable = srgbPass == 0
        break
      cfg = nil
  if cfg == nil:
    wp.destroy(); raise newException(IOError, "eglChooseConfig failed on Wayland.")
  var ctxAttrs = [EglContextMajorVersion, 3, EglContextMinorVersion, 3, EglContextOpenGlProfileMask, EglContextCoreProfileBit, EglNone]
  wp.eglCfg = cfg
  wp.eglCtx = libs.egl.eglCreateCtx(wp.eglDpy, cfg, nil, addr ctxAttrs[0])
  wp.eglSurf = libs.egl.eglCreateWinSurf(wp.eglDpy, cfg, wp.eglWin, nil)
  if wp.eglCtx == nil or wp.eglSurf == nil or libs.egl.eglMakeCurrent(wp.eglDpy, wp.eglSurf, wp.eglSurf, wp.eglCtx) == 0:
    wp.destroy(); raise newException(IOError, "Wayland EGL 3.3 Core context creation failed.")
  initWlFramePacing(wp)
  if wp.envDebugScale:
    echo "[sscale] dpi=", wp.dpiScale, " frac120=", wp.fracScale120,
         " output=", wp.outputScaleF, " samples=", wp.chosenSamples,
         " viewport=", wp.viewportObj != nil, " envScale=", wp.envScaleSet,
         " srgbFB=", defaultFramebufferSrgbCapable
  if not hidden: discard libs.wl.wlFlush(dpy)
  result = wp

proc getSizes*(wp: WaylandPlatform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  (wp.winW, wp.winH, physDim(wp, wp.winW), physDim(wp, wp.winH))

proc swapBuffers*(wp: WaylandPlatform) =
  requestWlFrame(wp)
  discard wp.libs.egl.eglSwapBuffers(wp.eglDpy, wp.eglSurf)
proc setSwapInterval*(wp: WaylandPlatform; interval: int32) = discard wp.libs.egl.eglSwapInterval(wp.eglDpy, cint(interval))
proc setWindowTitle*(wp: WaylandPlatform; title: string) =
  var tArg = [wlArgS(title.cstring)]
  discard wp.wlMarshal(wp.xdgTop, XdgToplevelSetTitle, nil, wp.libs.wl.wlProxyVersion(wp.xdgTop), 0'u32, addr tArg[0])
  discard wp.libs.wl.wlFlush(wp.dpy)

proc popF12Pressed*(wp: WaylandPlatform): bool = (result = wp.f12Pressed; wp.f12Pressed = false)

proc pollEvents*(wp: WaylandPlatform; timeoutMs: int32; input: var UiInputState;
                 keyEv: var TextInputEvent; dt: var float32; hadInput: var bool): bool =
  input.mouseJustPressed = false; input.mouseJustReleased = false; input.wheelDeltaY = 0.0'f32
  input.wheelDeltaX = 0.0'f32; input.rightMouseDown = false; input.middleMouseDown = false
  keyEv = TextInputEvent(); wp.redrawn = false
  pumpWlClipboard(wp)
  discard wp.libs.wl.wlFlush(wp.dpy)
  let waitStartNs = int64(epochTime() * 1e9)
  var waitMs = timeoutMs
  let repWait = repeatTimeoutMs(wp.keyRepeat, waitStartNs)
  if repWait >= 0'i32 and (waitMs < 0'i32 or repWait < waitMs): waitMs = repWait
  if wlClipboardHasPendingWork(wp) and (waitMs < 0'i32 or waitMs > 20'i32): waitMs = 20'i32
  if wp.keyHead >= wp.keyQueue.len and wp.libs.wl.wlPrepareRead(wp.dpy) == 0:
    var pfd = TPollfd(fd: wp.libs.wl.wlGetFd(wp.dpy), events: POLLIN)
    if poll(addr pfd, 1, cint(max(0'i32, waitMs))) > 0: discard wp.libs.wl.wlReadEvents(wp.dpy)
    else: wp.libs.wl.wlCancelRead(wp.dpy)
  discard wp.libs.wl.wlDispatchPending(wp.dpy)
  pumpWlClipboard(wp)
  let nowNs = int64(epochTime() * 1e9)
  if repeatDue(wp.keyRepeat, nowNs) and wp.keyHead >= wp.keyQueue.len:
    wp.keyQueue.add(wp.repeatEvent)
    advanceRepeat(wp.keyRepeat, nowNs)
    wp.redrawn = true
  input.mouseX = wp.lastX; input.mouseY = wp.lastY; input.mouseDown = wp.mouseDown
  input.mouseJustPressed = wp.pendPress; input.mouseJustReleased = wp.pendRelease
  let touchState = touchPointerState(wp.touchActive)
  if touchState.count > 0'i32:
    ## Touchscreen: primary finger drives the pointer, the second finger feeds
    ## pinch state (pointerKind 1 = touch, same contract as mouse events).
    input.pointerKind = 1'i32
    input.pointerCount = touchState.count
    input.mouseX = wp.touchX[touchState.primary]
    input.mouseY = wp.touchY[touchState.primary]
    input.mouseDown = true
    if touchState.second >= 0:
      input.secondX = wp.touchX[touchState.second]
      input.secondY = wp.touchY[touchState.second]
  elif input.pointerKind == 1'i32:
    input.pointerKind = 0'i32
    input.pointerCount = 0'i32
  if wp.touchPressPending: input.mouseJustPressed = true
  if wp.touchReleasePending: input.mouseJustReleased = true
  if wp.touchCancelPending: input.pointerCancelled = true
  wp.touchPressPending = false; wp.touchReleasePending = false; wp.touchCancelPending = false
  input.wheelDeltaY = wp.pendWheelY
  input.wheelDeltaX = wp.pendWheelX
  input.rightMouseDown = wp.pendRightPress
  input.middleMouseDown = wp.pendMiddlePress
  wp.pendPress = false; wp.pendRelease = false; wp.pendWheelY = 0.0'f32
  wp.pendWheelX = 0.0'f32; wp.pendRightPress = false; wp.pendMiddlePress = false
  if wp.keyHead < wp.keyQueue.len:
    keyEv = wp.keyQueue[wp.keyHead]; inc wp.keyHead; wp.redrawn = true
    if wp.keyHead >= wp.keyQueue.len:
      wp.keyQueue.setLen(0); wp.keyHead = 0
    elif wp.keyHead >= 64:
      wp.keyQueue = wp.keyQueue[wp.keyHead .. ^1]; wp.keyHead = 0
  hadInput = wp.redrawn or input.mouseJustPressed or input.mouseJustReleased or abs(input.wheelDeltaY) > 0.001'f32
  dt = clamp(float32(nowNs - wp.lastNs) / 1.0e9'f32, 0.0'f32, 0.1'f32)
  wp.lastNs = nowNs; result = not wp.closed

proc destroy*(wp: WaylandPlatform) =
  if wp == nil: return
  gWaylandEglGetProc = nil
  let L = wp.libs
  if wp.dpy != nil and L != nil and L.wl != nil:
    cancelWlFrame(wp)
    shutdownWlClipboard(wp)
    if wp.eglDpy != nil and L.egl != nil:
      discard L.egl.eglMakeCurrent(wp.eglDpy, nil, nil, nil)
      if wp.eglSurf != nil: discard L.egl.eglDestroySurf(wp.eglDpy, wp.eglSurf)
      if wp.eglCtx != nil: discard L.egl.eglDestroyCtx(wp.eglDpy, wp.eglCtx)
    ## Tear down the wl_egl_window before terminating the EGL display.
    if wp.eglWin != nil and L.egl != nil and L.egl.eglWinDestroy != nil:
      L.egl.eglWinDestroy(wp.eglWin)
      wp.eglWin = nil
    if wp.eglDpy != nil and L.egl != nil and L.egl.eglTerminate != nil:
      discard L.egl.eglTerminate(wp.eglDpy)
      wp.eglDpy = nil
    if L.wl.wlProxyDestroy != nil:
      for p in [wp.dndOffer, wp.textInputObj, wp.textInputMgr, wp.clipSource, wp.selectionOffer, wp.dataDevice, wp.dataManager, wp.cursorDevice, wp.cursorManager, wp.decorationObj, wp.viewportObj, wp.fracScaleObj, wp.fracManager, wp.viewporter, wp.decorationMgr, wp.outputObj, wp.xdgTop, wp.xdgSurf, wp.wlSurf, wp.pointerObj, wp.kbdObj, wp.touchObj, wp.seat, wp.wmBase, wp.compositor, wp.reg]:
        if p != nil: L.wl.wlProxyDestroy(p)
    if L.wl.wlDisconnect != nil:
      L.wl.wlDisconnect(wp.dpy)
    wp.dpy = nil
  if L != nil and L.xkb != nil:
    if wp.xkbState != nil: L.xkb.xkbStateUnref(wp.xkbState)
    if wp.xkbKeymap != nil: L.xkb.xkbKeymapUnref(wp.xkbKeymap)
    if wp.xkbCtx != nil: L.xkb.xkbCtxUnref(wp.xkbCtx)
    wp.xkbState = nil; wp.xkbKeymap = nil; wp.xkbCtx = nil
  unloadWaylandLibs(L)
