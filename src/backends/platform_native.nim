## Unified Zero-SDL2 Native OS Platform Facade (Win32, macOS Cocoa, Linux Wayland + X11/GLX).
## Layer 3 (backends): zero libSDL2 linkage or dependency on any OS target!

import contracts/[events, i18n_types, nodes, os_types, terminal_types]
import ./[native_popup, platform_cocoa, platform_win32]
when defined(windows):
  import ./pty_win32
else:
  import ./pty_posix

when defined(linux) or defined(bsd):
  import std/[os, strutils]
  import ./[platform_common, platform_wayland, platform_wayland_win, wayland_clipboard,
    wayland_probe, wayland_text_input]
  import ./[platform_x11, platform_x11_multi, platform_x11_popup, platform_x11_win, wayland_abi, wayland_popup, x11_gl_abi]
elif defined(windows):
  import ./[platform_win32_popup, win32_abi]
elif defined(macosx):
  import ./platform_cocoa_popup

export DropFileEvent, describeCocoaBackend, describeWin32Backend,
       NativePopup, NativePopupSpec, PopupAnchorEdge, getPopupSizes,
       makeCurrentPopup, makeCurrentParent, swapPopupBuffers, isPopupDismissed, closePopup
when defined(linux) or defined(bsd):
  export DetachedX11Window, openDetachedWindow, getDetachedSizes, makeCurrentDetached,
         makeCurrentPrimary, swapDetachedBuffers, pumpDetachedEvents, pumpDetachedInput,
         syncDetachedCursor, closeDetachedWindow

type
  NativePlatform* = ref object
    when defined(linux) or defined(bsd):
      useWayland*: bool
      wl*: WaylandPlatform
      x11*: X11Platform
    elif defined(windows):
      win32*: Win32Platform
    elif defined(macosx):
      cocoa*: CocoaPlatform
    backendSummary*: string
    lastHoverIdx*: int

when defined(linux) or defined(bsd):
  var gNativeUseWayland {.threadvar.}: bool ## mirrors NativePlatform.useWayland for the cdecl GL-proc callback (no platform ref there); set only in initNativePlatform/destroy

proc nativeGlGetProcAddress*(name: cstring): pointer {.cdecl.} =
  when defined(windows):
    wglGetProcAddress(name)
  elif defined(macosx):
    cocoaGlGetProc(name)
  elif defined(linux) or defined(bsd):
    if gNativeUseWayland: waylandGlGetProc(name)
    else: glXGetProcAddressArb(name)
  else:
    discard name; nil

proc initNativePlatform*(title: string; width, height, minW, minH: int32;
                         hidden = false): NativePlatform =
  ## Initializes pure-Nim native OS window + OpenGL 3.3 Core context with zero SDL2.
  when defined(windows):
    let w = initWin32Platform(title, width, height, minW, minH, hidden)
    result = NativePlatform(win32: w, backendSummary: "Zero-SDL2 (Win32/WGL dpi=" & $w.dpiScale & ")")
  elif defined(macosx):
    let c = initCocoaPlatform(title, width, height, minW, minH, hidden)
    result = NativePlatform(cocoa: c, backendSummary: "Zero-SDL2 (Cocoa/AppKit scale=" & $c.dpiScale & ")")
  elif defined(linux) or defined(bsd):
    let wl = probeWaylandSupport()
    let envBackend = getEnv("SHAPESHIFTER_BACKEND").toLowerAscii()
    # Prefer native Wayland whenever the compositor socket is actually
    # connectable (probeWaylandSupport verifies it). DISPLAY is set in
    # virtually every Wayland session (XWayland), so gating on it being
    # empty silently forced blurry XWayland windows on GNOME.
    let wantWl = envBackend == "wayland" or (envBackend != "x11" and wl.available)
    if wantWl and wl.available and wl.hasWaylandEgl and wl.hasEgl:
      let wlPlat = initWaylandPlatform(title, width, height, minW, minH, hidden)
      gNativeUseWayland = true
      return NativePlatform(useWayland: true, wl: wlPlat,
        backendSummary: "Zero-SDL2 (Native Wayland " & wl.compositorSocket & "/EGL scale=" & $wlPlat.dpiScale & ")")
    let x11 = initX11Platform(title, width, height, minW, minH, hidden)
    gNativeUseWayland = false
    let wlTag = if wl.available: "Wayland=" & wl.compositorSocket & " + X11/GLX" else: "X11/GLX"
    result = NativePlatform(useWayland: false, x11: x11,
      backendSummary: "Zero-SDL2 (" & wlTag & ", dpi=" & $x11.dpiScale & ")")

proc setWindowTitle*(p: NativePlatform; title: string) =
  if p == nil: return
  when defined(windows): setWindowTitle(p.win32, title)
  elif defined(macosx): setWindowTitle(p.cocoa, title)
  elif defined(linux) or defined(bsd):
    if p.useWayland: setWindowTitle(p.wl, title) else: setWindowTitle(p.x11, title)

const
  winEdgeTop* = 1'u32
  winEdgeBottom* = 2'u32
  winEdgeLeft* = 4'u32
  winEdgeRight* = 8'u32

proc capabilities*(p: NativePlatform): PlatformCapabilities =
  ## Reports which window/IME/multi-window features the active backend supports.
  if p == nil:
    return PlatformCapabilities()
  when defined(windows):
    result = PlatformCapabilities(
      canMaximize: true, canMinimize: true, canMoveResize: true,
      canInteractiveMoveResize: true, canImeSync: false,
      canDropFiles: true, canNativePopup: true)
  elif defined(macosx):
    result = PlatformCapabilities(
      canMaximize: true, canFullscreen: true, canMinimize: true,
      canImeSync: false, canDropFiles: false, canNativePopup: true)
  elif defined(linux) or defined(bsd):
    if p.useWayland:
      result = PlatformCapabilities(
        canMaximize: true, canFullscreen: true, canMinimize: true,
        canSetAppId: true, canInteractiveMoveResize: true, canShowWindowMenu: true,
        canMoveResize: false, canImeSync: p.wl != nil and p.wl.textInputObj != nil,
        canMultiWindow: false, canDropFiles: true, canNativePopup: true
      )
    else:
      result = PlatformCapabilities(
        canMaximize: true, canFullscreen: true, canMinimize: true,
        canSetAppId: false, canInteractiveMoveResize: false, canShowWindowMenu: false,
        canMoveResize: true, canImeSync: false, canMultiWindow: true, canDropFiles: true, canNativePopup: true
      )
  else:
    result = PlatformCapabilities()

proc setWindowMaximized*(p: NativePlatform; on: bool) =
  ## Requests maximize/unmaximize (Win32 ShowWindow / Cocoa zoom: /
  ## xdg_toplevel or _NET_WM_STATE).
  if p == nil: return
  when defined(windows): setWindowMaximizedWin32(p.win32, on)
  elif defined(macosx): setWindowMaximized(p.cocoa, on)
  elif defined(linux) or defined(bsd):
    if p.useWayland: setWindowMaximizedWl(p.wl, on)
    else: setWindowMaximizedX11(p.x11, on)
  else: discard on

proc setWindowFullscreen*(p: NativePlatform; on: bool) =
  if p == nil: return
  when defined(macosx): setWindowFullscreen(p.cocoa, on)
  elif defined(linux) or defined(bsd):
    if p.useWayland: setWindowFullscreenWl(p.wl, on)
    else: setWindowFullscreenX11(p.x11, on)
  else: discard on

proc minimizeWindow*(p: NativePlatform) =
  if p == nil: return
  when defined(windows): minimizeWindowWin32(p.win32)
  elif defined(macosx): minimizeWindow(p.cocoa)
  elif defined(linux) or defined(bsd):
    if p.useWayland: minimizeWindowWl(p.wl)
    else: minimizeWindowX11(p.x11)

proc setWindowAppId*(p: NativePlatform; appId: string) =
  ## Wayland: sets the xdg app_id (desktop-entry id). Other backends: no-op.
  if p == nil: return
  when defined(linux) or defined(bsd):
    if p.useWayland: setWindowAppIdWl(p.wl, appId)
  else: discard appId

proc startWindowMove*(p: NativePlatform): bool =
  ## Wayland/Win32: starts an OS interactive move (needs a preceding pointer
  ## press). X11/Cocoa: pointer-tracked moves are the app's job; false.
  if p == nil: return false
  when defined(windows): result = startWindowMoveWin32(p.win32)
  elif defined(linux) or defined(bsd):
    if p.useWayland: result = startWindowMoveWl(p.wl)
  else: result = false

proc startWindowResize*(p: NativePlatform; edges: uint32): bool =
  ## Wayland/Win32: starts an OS interactive resize along `edges` (winEdge*
  ## bits). X11/Cocoa: false (see startWindowMove).
  if p == nil: return false
  when defined(windows): result = startWindowResizeWin32(p.win32, edges)
  elif defined(linux) or defined(bsd):
    if p.useWayland: result = startWindowResizeWl(p.wl, edges)
  else: discard edges

proc showWindowMenu*(p: NativePlatform; x, y: int32): bool =
  ## Wayland: asks the compositor for its window menu at surface coords.
  if p == nil: return false
  when defined(linux) or defined(bsd):
    if p.useWayland:
      showWindowMenuWl(p.wl, x, y); result = true
  else: discard (x, y)

proc moveResizeWindow*(p: NativePlatform; x, y, w, h: int32): bool =
  ## Win32/X11: absolute placement (the WM may adjust). Wayland/Cocoa: false —
  ## the compositor owns placement.
  if p == nil: return false
  when defined(windows): result = moveResizeWindowWin32(p.win32, x, y, w, h)
  elif defined(linux) or defined(bsd):
    if not p.useWayland: result = moveResizeWindowX11(p.x11, x, y, w, h)
  else: discard (x, y, w, h)

proc getSizes*(p: NativePlatform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  when defined(windows): getSizes(p.win32)
  elif defined(macosx): getSizes(p.cocoa)
  elif defined(linux) or defined(bsd):
    if p.useWayland: getSizes(p.wl) else: getSizes(p.x11)
  else: (1000'i32, 700'i32, 1000'i32, 700'i32)

proc swapBuffers*(p: NativePlatform) =
  if p == nil: return
  when defined(windows): swapBuffers(p.win32)
  elif defined(macosx): swapBuffers(p.cocoa)
  elif defined(linux) or defined(bsd):
    if p.useWayland: swapBuffers(p.wl) else: swapBuffers(p.x11)

proc makeClipboardOps*(p: NativePlatform): ClipboardOps =
  when defined(windows): makeWin32ClipboardOps(p.win32)
  elif defined(macosx): makeCocoaClipboardOps(p.cocoa)
  elif defined(linux) or defined(bsd):
    if p.useWayland: makeWaylandClipboardOps(p.wl) else: makeX11ClipboardOps(p.x11)
  else: ClipboardOps(getText: proc (): string = "", setText: proc (t: string) = discard t)

proc makeTerminalOps*(): TerminalPtyOps =
  ## Embedded-terminal PTY service (ADR-019): POSIX forkpty on Linux/macOS/BSD,
  ## Windows ConPTY on Windows (dynamic kernel32 lookup), unavailable elsewhere.
  when defined(windows): makeWin32PtyOps()
  else: makePtyOps()

proc pollEvents*(p: NativePlatform; timeoutMs: int32; input: var UiInputState;
                 keyEv: var TextInputEvent; dt: var float32; hadInput: var bool): bool =
  when defined(windows): pollEvents(p.win32, timeoutMs, input, keyEv, dt, hadInput)
  elif defined(macosx): pollEvents(p.cocoa, timeoutMs, input, keyEv, dt, hadInput)
  elif defined(linux) or defined(bsd):
    if p.useWayland: pollEvents(p.wl, timeoutMs, input, keyEv, dt, hadInput)
    else: pollEvents(p.x11, timeoutMs, input, keyEv, dt, hadInput)
  else: false

proc popDroppedFiles*(p: NativePlatform): seq[DropFileEvent] =
  when defined(windows): popDroppedFiles(p.win32)
  elif defined(linux) or defined(bsd):
    if p.useWayland: popDroppedFiles(p.wl) else: popDroppedFiles(p.x11)
  else: @[]

proc popF12Pressed*(p: NativePlatform): bool =
  when defined(windows): popF12Pressed(p.win32)
  elif defined(macosx): popF12Pressed(p.cocoa)
  elif defined(linux) or defined(bsd):
    if p.useWayland: popF12Pressed(p.wl) else: popF12Pressed(p.x11)
  else: false

proc setSwapInterval*(p: NativePlatform; interval: int32) =
  if p == nil: return
  when defined(linux) or defined(bsd):
    if p.useWayland: setSwapInterval(p.wl, interval) else: setSwapInterval(p.x11, interval)
  else: discard interval

proc syncCursor*(p: NativePlatform; hoveredId: string; nodes: openArray[InteractiveNode]) =
  if p == nil: return
  when defined(windows): syncCursor(p.win32, hoveredId, nodes)
  elif defined(macosx): syncCursor(p.cocoa, hoveredId, nodes)
  elif defined(linux) or defined(bsd):
    if not p.useWayland: syncCursor(p.x11, hoveredId, nodes)
    elif p.wl != nil:
      let wantKind = hoveredCursor(hoveredId, nodes, p.lastHoverIdx)
      syncWaylandCursor(p.wl, wantKind)
      syncWaylandWindowControls(p.wl, hoveredId, nodes)

proc syncIme*(p: NativePlatform; focusedId: string; nodes: openArray[InteractiveNode]) =
  when defined(linux) or defined(bsd):
    if p != nil:
      if p.useWayland: syncWaylandIme(p.wl, focusedId, nodes)
      else: syncIme(p.x11, focusedId, nodes)
  else:
    discard p; discard focusedId; discard nodes

proc openPopup*(p: NativePlatform; spec: NativePopupSpec): NativePopup =
  ## Opens a native OS popup surface (xdg_popup / X11 override_redirect / WS_POPUP / NSPanel).
  if p == nil: return nil
  when defined(linux) or defined(bsd):
    if p.useWayland:
      let wlPop = openWaylandPopup(p.wl, spec)
      if wlPop == nil: return nil
      result = NativePopup(useWayland: true, wl: wlPop)
    else:
      let xPop = openX11Popup(p.x11, spec)
      if xPop == nil: return nil
      result = NativePopup(useWayland: false, x11: xPop)
  elif defined(windows):
    let wPop = openWin32Popup(p.win32, spec)
    if wPop == nil: return nil
    result = NativePopup(win32: wPop)
  elif defined(macosx):
    let cPop = openCocoaPopup(p.cocoa, spec)
    if cPop == nil: return nil
    result = NativePopup(cocoa: cPop)

proc destroy*(p: NativePlatform) =
  if p == nil: return
  when defined(windows):
    if p.win32 != nil: destroy(p.win32); p.win32 = nil
  elif defined(macosx):
    if p.cocoa != nil: destroy(p.cocoa); p.cocoa = nil
  elif defined(linux) or defined(bsd):
    if p.useWayland and p.wl != nil: destroy(p.wl); p.wl = nil
    elif not p.useWayland and p.x11 != nil: destroy(p.x11); p.x11 = nil
    if p.useWayland: gNativeUseWayland = false
