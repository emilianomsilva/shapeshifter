## Unified Zero-SDL2 Native OS Platform Facade (Phase 11).
## Routes Linux/BSD to pure-Nim X11/GLX + Wayland probe, Windows to Win32, macOS to Cocoa.
## Layer 3 (backends): zero libSDL2 linkage or dependency!

import contracts/[events, i18n_types, nodes, os_types]
import ./[platform_cocoa, platform_wayland, platform_win32]

when defined(linux) or defined(bsd):
  import ./[platform_x11, platform_x11_multi, x11_gl_abi]

export DropFileEvent, describeCocoaBackend, describeWin32Backend, probeWaylandSupport
when defined(linux) or defined(bsd):
  export DetachedX11Window, openDetachedWindow, getDetachedSizes, makeCurrentDetached,
         makeCurrentPrimary, swapDetachedBuffers, pumpDetachedEvents, pumpDetachedInput,
         syncDetachedCursor, closeDetachedWindow

type
  NativePlatform* = ref object
    when defined(linux) or defined(bsd):
      x11*: X11Platform
    backendSummary*: string

proc nativeGlGetProcAddress*(name: cstring): pointer {.cdecl.} =
  when defined(linux) or defined(bsd):
    glXGetProcAddressArb(name)
  else:
    discard name
    nil

proc initNativePlatform*(title: string; width, height, minW, minH: int32;
                         hidden = false): NativePlatform =
  ## Initializes pure-Nim native OS window + OpenGL 3.3 Core context with zero SDL2.
  when defined(linux) or defined(bsd):
    let wl = probeWaylandSupport()
    let x11 = initX11Platform(title, width, height, minW, minH, hidden)
    let wlTag = if wl.available: "Wayland=" & wl.compositorSocket & " + X11/GLX" else: "X11/GLX"
    result = NativePlatform(
      x11: x11,
      backendSummary: "Zero-SDL2 (" & wlTag & ", dpi=" & $x11.dpiScale & ")"
    )
  else:
    raise newException(IOError, "Native window backend on non-POSIX targets requires Win32/Cocoa WGL/NSGL setup.")

proc setWindowTitle*(p: NativePlatform; title: string) =
  when defined(linux) or defined(bsd):
    if p != nil: setWindowTitle(p.x11, title)
  else:
    discard p; discard title

proc getSizes*(p: NativePlatform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  when defined(linux) or defined(bsd):
    getSizes(p.x11)
  else:
    discard p
    (1000'i32, 700'i32, 1000'i32, 700'i32)

proc swapBuffers*(p: NativePlatform) =
  when defined(linux) or defined(bsd):
    swapBuffers(p.x11)
  else:
    discard p

proc makeClipboardOps*(p: NativePlatform): ClipboardOps =
  when defined(linux) or defined(bsd):
    makeX11ClipboardOps(p.x11)
  else:
    discard p
    ClipboardOps(getText: proc (): string = "", setText: proc (t: string) = discard t)

proc pollEvents*(p: NativePlatform; timeoutMs: int32;
                 input: var UiInputState; keyEv: var TextInputEvent;
                 dt: var float32; hadInput: var bool): bool =
  when defined(linux) or defined(bsd):
    pollEvents(p.x11, timeoutMs, input, keyEv, dt, hadInput)
  else:
    discard p; discard timeoutMs; discard input; discard keyEv; discard dt; discard hadInput
    false

proc popDroppedFiles*(p: NativePlatform): seq[DropFileEvent] =
  when defined(linux) or defined(bsd):
    popDroppedFiles(p.x11)
  else:
    discard p; @[]

proc popF12Pressed*(p: NativePlatform): bool =
  when defined(linux) or defined(bsd):
    popF12Pressed(p.x11)
  else:
    discard p; false

proc syncCursor*(p: NativePlatform; hoveredId: string; nodes: openArray[InteractiveNode]) =
  when defined(linux) or defined(bsd):
    syncCursor(p.x11, hoveredId, nodes)
  else:
    discard p; discard hoveredId; discard nodes

proc syncIme*(p: NativePlatform; focusedId: string; nodes: openArray[InteractiveNode]) =
  when defined(linux) or defined(bsd):
    syncIme(p.x11, focusedId, nodes)
  else:
    discard p; discard focusedId; discard nodes

proc destroy*(p: NativePlatform) =
  when defined(linux) or defined(bsd):
    if p != nil and p.x11 != nil:
      destroy(p.x11)
      p.x11 = nil
  else:
    discard p
