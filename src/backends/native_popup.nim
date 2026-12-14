## Unified Native OS Popup Surface Facade (xdg_popup / X11 override_redirect / WS_POPUP / NSPanel).
## Layer 3 (backends): shares the parent GL context for native OS popups.

import contracts/os_types

when defined(linux) or defined(bsd):
  import ./[wayland_popup, platform_x11_popup]
elif defined(windows):
  import ./platform_win32_popup
elif defined(macosx):
  import ./platform_cocoa_popup

export NativePopupSpec, PopupAnchorEdge

type
  NativePopup* = ref object
    when defined(linux) or defined(bsd):
      useWayland*: bool
      wl*: WaylandPopup
      x11*: X11Popup
    elif defined(windows):
      win32*: Win32Popup
    elif defined(macosx):
      cocoa*: CocoaPopup

proc getPopupSizes*(pop: NativePopup): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  if pop == nil: return (1'i32, 1'i32, 1'i32, 1'i32)
  when defined(linux) or defined(bsd):
    if pop.useWayland: getWaylandPopupSizes(pop.wl) else: getX11PopupSizes(pop.x11)
  elif defined(windows):
    getWin32PopupSizes(pop.win32)
  elif defined(macosx):
    getCocoaPopupSizes(pop.cocoa)
  else:
    (1'i32, 1'i32, 1'i32, 1'i32)

proc makeCurrentPopup*(pop: NativePopup): bool =
  if pop == nil: return false
  when defined(linux) or defined(bsd):
    if pop.useWayland: makeCurrentWaylandPopup(pop.wl) else: makeCurrentX11Popup(pop.x11)
  elif defined(windows):
    makeCurrentWin32Popup(pop.win32)
  elif defined(macosx):
    makeCurrentCocoaPopup(pop.cocoa)
  else:
    false

proc makeCurrentParent*(pop: NativePopup): bool =
  if pop == nil: return false
  when defined(linux) or defined(bsd):
    if pop.useWayland: makeCurrentWaylandMain(pop.wl) else: makeCurrentX11Main(pop.x11)
  elif defined(windows):
    makeCurrentWin32Main(pop.win32)
  elif defined(macosx):
    makeCurrentCocoaMain(pop.cocoa)
  else:
    false

proc swapPopupBuffers*(pop: NativePopup) =
  if pop == nil: return
  when defined(linux) or defined(bsd):
    if pop.useWayland: swapWaylandPopupBuffers(pop.wl) else: swapX11PopupBuffers(pop.x11)
  elif defined(windows):
    swapWin32PopupBuffers(pop.win32)
  elif defined(macosx):
    swapCocoaPopupBuffers(pop.cocoa)

proc isPopupDismissed*(pop: NativePopup): bool =
  if pop == nil: return true
  when defined(linux) or defined(bsd):
    if pop.useWayland: pop.wl == nil or pop.wl.dismissed
    else: pop.x11 == nil or pop.x11.dismissed
  elif defined(windows):
    pop.win32 == nil or pop.win32.dismissed
  elif defined(macosx):
    pop.cocoa == nil or pop.cocoa.dismissed
  else:
    true

proc closePopup*(pop: NativePopup) =
  if pop == nil: return
  when defined(linux) or defined(bsd):
    if pop.useWayland: closeWaylandPopup(pop.wl); pop.wl = nil
    else: closeX11Popup(pop.x11); pop.x11 = nil
  elif defined(windows):
    closeWin32Popup(pop.win32); pop.win32 = nil
  elif defined(macosx):
    closeCocoaPopup(pop.cocoa); pop.cocoa = nil
