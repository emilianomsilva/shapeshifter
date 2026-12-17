## Wayland runtime library loader (extracted from wayland_abi.nim, Phase 19.1).
## Layer 3 (backends): imports wayland_abi types + wayland_descriptors + std/dynlib ONLY.

import std/dynlib
import ./[wayland_abi, wayland_descriptors, wayland_text_input]

proc loadSym[T](hw: LibHandle; name: string; dst: var T): bool =
  ## Nil-checked dynamic symbol load (audit hardening): a missing required
  ## symbol fails the whole load instead of a later nil-proc call/segfault.
  let raw = hw.symAddr(name)
  if raw == nil: return false
  dst = cast[T](raw)
  result = true

proc unloadWaylandLibs*(libs: WaylandLibs) =
  ## Closes this platform's per-instance dlopen handles (dlopen refcounting
  ## keeps shared libraries alive for other platforms).
  if libs == nil: return
  if libs.wl != nil and libs.wl.hWl != nil:
    unloadLib(libs.wl.hWl); libs.wl.hWl = nil
  if libs.egl != nil:
    if libs.egl.hWlEgl != nil: unloadLib(libs.egl.hWlEgl); libs.egl.hWlEgl = nil
    if libs.egl.hEgl != nil: unloadLib(libs.egl.hEgl); libs.egl.hEgl = nil
  if libs.xkb != nil and libs.xkb.hXkb != nil:
    unloadLib(libs.xkb.hXkb); libs.xkb.hXkb = nil

proc loadWaylandLibs*(): WaylandLibs =
  let hw = loadLib("libwayland-client.so.0")
  let hwe = loadLib("libwayland-egl.so.1")
  let he = loadLib("libEGL.so.1")
  if hw == nil or hwe == nil or he == nil:
    if hw != nil: unloadLib(hw)
    if hwe != nil: unloadLib(hwe)
    if he != nil: unloadLib(he)
    return nil
  let libs = WaylandLibs(wl: WlCoreLibs(hWl: hw), xdg: XdgLibs(), cursor: CursorLibs(), frac: FractionalLibs(), egl: EglLibs(hWlEgl: hwe, hEgl: he), xkb: XkbLibs(hXkb: loadLib("libxkbcommon.so.0")))
  var ok = true
  ok = loadSym(hw, "wl_registry_interface", libs.wl.ifaceRegistry) and ok
  ok = loadSym(hw, "wl_compositor_interface", libs.wl.ifaceCompositor) and ok
  ok = loadSym(hw, "wl_surface_interface", libs.wl.ifaceSurface) and ok
  ok = loadSym(hw, "wl_seat_interface", libs.wl.ifaceSeat) and ok
  ok = loadSym(hw, "wl_pointer_interface", libs.wl.ifacePointer) and ok
  ok = loadSym(hw, "wl_keyboard_interface", libs.wl.ifaceKeyboard) and ok
  ok = loadSym(hw, "wl_touch_interface", libs.wl.ifaceTouch) and ok
  discard loadSym(hw, "wl_output_interface", libs.wl.ifaceOutput) ## optional: fractional path does not need it
  discard loadSym(hw, "wl_callback_interface", libs.wl.ifaceCallback) ## optional: wl_surface.frame pacing
  ok = loadSym(hw, "wl_data_device_manager_interface", libs.wl.ifaceDataDeviceManager) and ok
  ok = loadSym(hw, "wl_data_device_interface", libs.wl.ifaceDataDevice) and ok
  ok = loadSym(hw, "wl_data_offer_interface", libs.wl.ifaceDataOffer) and ok
  ok = loadSym(hw, "wl_data_source_interface", libs.wl.ifaceDataSource) and ok
  ok = loadSym(hw, "wl_display_connect", libs.wl.wlConnect) and ok
  ok = loadSym(hw, "wl_display_disconnect", libs.wl.wlDisconnect) and ok
  ok = loadSym(hw, "wl_display_get_fd", libs.wl.wlGetFd) and ok
  ok = loadSym(hw, "wl_display_flush", libs.wl.wlFlush) and ok
  ok = loadSym(hw, "wl_display_roundtrip", libs.wl.wlRoundtrip) and ok
  ok = loadSym(hw, "wl_display_dispatch_pending", libs.wl.wlDispatchPending) and ok
  ok = loadSym(hw, "wl_display_prepare_read", libs.wl.wlPrepareRead) and ok
  ok = loadSym(hw, "wl_display_cancel_read", libs.wl.wlCancelRead) and ok
  ok = loadSym(hw, "wl_display_read_events", libs.wl.wlReadEvents) and ok
  ok = loadSym(hw, "wl_proxy_destroy", libs.wl.wlProxyDestroy) and ok
  ok = loadSym(hw, "wl_proxy_add_listener", libs.wl.wlAddListener) and ok
  ok = loadSym(hw, "wl_proxy_marshal_array_flags", libs.wl.wlMarshalArray) and ok
  ok = loadSym(hw, "wl_proxy_get_version", libs.wl.wlProxyVersion) and ok
  ok = loadSym(hwe, "wl_egl_window_create", libs.egl.eglWinCreate) and ok
  ok = loadSym(hwe, "wl_egl_window_destroy", libs.egl.eglWinDestroy) and ok
  ok = loadSym(hwe, "wl_egl_window_resize", libs.egl.eglWinResize) and ok
  ok = loadSym(he, "eglGetDisplay", libs.egl.eglGetDisplay) and ok
  ok = loadSym(he, "eglInitialize", libs.egl.eglInit) and ok
  ok = loadSym(he, "eglBindAPI", libs.egl.eglBindApi) and ok
  ok = loadSym(he, "eglChooseConfig", libs.egl.eglChooseCfg) and ok
  ok = loadSym(he, "eglCreateContext", libs.egl.eglCreateCtx) and ok
  ok = loadSym(he, "eglCreateWindowSurface", libs.egl.eglCreateWinSurf) and ok
  ok = loadSym(he, "eglMakeCurrent", libs.egl.eglMakeCurrent) and ok
  ok = loadSym(he, "eglSwapBuffers", libs.egl.eglSwapBuffers) and ok
  ok = loadSym(he, "eglSwapInterval", libs.egl.eglSwapInterval) and ok
  ok = loadSym(he, "eglDestroySurface", libs.egl.eglDestroySurf) and ok
  ok = loadSym(he, "eglDestroyContext", libs.egl.eglDestroyCtx) and ok
  ok = loadSym(he, "eglTerminate", libs.egl.eglTerminate) and ok
  ok = loadSym(he, "eglGetProcAddress", libs.egl.eglGetProc) and ok
  if libs.xkb.hXkb != nil:
    ok = loadSym(libs.xkb.hXkb, "xkb_context_new", libs.xkb.xkbCtxNew) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_context_unref", libs.xkb.xkbCtxUnref) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_keymap_new_from_string", libs.xkb.xkbKeymapStr) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_keymap_unref", libs.xkb.xkbKeymapUnref) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_state_new", libs.xkb.xkbStateNew) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_state_unref", libs.xkb.xkbStateUnref) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_state_update_mask", libs.xkb.xkbUpdateMask) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_state_key_get_one_sym", libs.xkb.xkbKeySym) and ok
    ok = loadSym(libs.xkb.hXkb, "xkb_state_key_get_utf8", libs.xkb.xkbKeyUtf8) and ok
  else:
    stderr.writeLine("shapeshifter: libxkbcommon.so.0 not found; Wayland keyboard input disabled")
  if not ok:
    unloadWaylandLibs(libs)
    return nil
  gWaylandEglGetProc = libs.egl.eglGetProc
  initXdgProtocolDescriptors(libs)
  initWlDataProtocolDescriptors(libs)
  initWlFracProtocolDescriptors(libs)
  initWlTextInputDescriptors(libs)
  result = libs
