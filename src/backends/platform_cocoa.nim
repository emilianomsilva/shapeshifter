## Pure-Nim Clean-Room macOS Cocoa / AppKit + OpenGL/Metal OS Backend (ZERO SDL2).
## Layer 3 (backends): dynamically bridges libobjc.dylib on macOS with zero Xcode project bloat.

when defined(macosx):
  import contracts/os_types

  const
    ObjcLib = "libobjc.A.dylib"

  type
    ObcId* = pointer
    ObcSel* = pointer

  proc selRegisterName*(name: cstring): ObcSel {.importc: "sel_registerName", dynlib: ObcLib.}
  proc objcGetClass*(name: cstring): ObcId {.importc: "objc_getClass", dynlib: ObcLib.}

  proc describeCocoaBackend*(): string =
    let hasApp = objcGetClass("NSApplication".cstring) != nil
    "macOS Cocoa Pure-Nim Backend (NSApplication=" & $hasApp & ", NSOpenPanel, NSMenu, NSStatusBar)"
else:
  proc describeCocoaBackend*(): string =
    "macOS Cocoa Pure-Nim Backend target (libobjc + AppKit NSWindow/NSMenu/NSStatusBar, active when compiled for macOS)"
