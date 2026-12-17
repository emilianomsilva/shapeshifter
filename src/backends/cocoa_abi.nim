## Pure-Nim macOS Cocoa / AppKit + OpenGL Core ABI & Keycode Translators (ZERO SDL2).
## Cross-platform mac keycode & Retina scaling helpers compile cleanly on Linux too.

import contracts/events
import ./platform_common

const
  NsPfaDoubleBuffer* = 5'u32
  NsPfaColorSize* = 8'u32
  NsPfaAlphaSize* = 11'u32
  NsPfaDepthSize* = 12'u32
  NsPfaOpenGlProfile* = 99'u32
  NsProfileVersion32Core* = 0x3200'u32
  ## NSOpenGLPixelFormat attribute list: 3.2 Core, 24-bit color + 8-bit alpha
  ## (previously ColorSize=8, which could yield a low-color buffer), 24-bit
  ## depth, double buffered.
  CocoaPixelFormatAttrs*: array[11, uint32] = [
    NsPfaOpenGlProfile, NsProfileVersion32Core,
    NsPfaColorSize, 24'u32, NsPfaAlphaSize, 8'u32,
    NsPfaDepthSize, 24'u32, NsPfaDoubleBuffer, 1'u32, 0'u32]

func mapMacKeyCode*(vk: uint16; cmd, shift: bool): KeyAction =
  if cmd:
    let ch = case vk
      of 0x08'u16: 'c'
      of 0x07'u16: 'x'
      of 0x09'u16: 'v'
      of 0x00'u16: 'a'
      of 0x06'u16: 'z'
      of 0x10'u16: 'y'
      else: '\0'
    if ch != '\0': return shortcutAction(ch, shift)
  case vk
  of 0x33'u16: kaBackspace
  of 0x75'u16: kaDelete
  of 0x7B'u16: kaLeft
  of 0x7C'u16: kaRight
  of 0x7E'u16: kaUp
  of 0x7D'u16: kaDown
  of 0x73'u16: kaHome
  of 0x77'u16: kaEnd
  of 0x24'u16, 0x4C'u16: kaEnter
  of 0x30'u16: kaTab
  of 0x35'u16: kaEscape
  of 0x72'u16: kaInsert   # Help / Insert
  of 0x74'u16: kaPageUp   # Page Up
  of 0x79'u16: kaPageDown # Page Down
  else: kaNone

when defined(macosx):
  const
    ObcLib* = "libobjc.A.dylib"
    CocoaFw* = "/System/Library/Frameworks/Cocoa.framework/Cocoa"
    NsGlFw* = "/System/Library/Frameworks/OpenGL.framework/OpenGL"
    NsWindowMask* = 15'u64 # Titled | Closable | Miniaturizable | Resizable
    NsPanelPopupMask* = 128'u64 # Borderless | NSWindowStyleMaskNonactivatingPanel (1 shl 7)

  type
    ObcId* = pointer
    ObcSel* = pointer
    NSPoint* {.bycopy.} = object
      x*, y*: float64
    NSSize* {.bycopy.} = object
      w*, h*: float64
    NSRect* {.bycopy.} = object
      origin*: NSPoint
      size*: NSSize

  proc selRegisterName*(name: cstring): ObcSel {.importc: "sel_registerName", dynlib: ObcLib.}
  proc objcGetClass*(name: cstring): ObcId {.importc: "objc_getClass", dynlib: ObcLib.}
  proc objcMsg0*(obj: ObcId; sel: ObcSel): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsg1Ptr*(obj: ObcId; sel: ObcSel; a: pointer): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsg2Ptr*(obj: ObcId; sel: ObcSel; a, b: pointer): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsg1U64*(obj: ObcId; sel: ObcSel; a: uint64): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsg1F64*(obj: ObcId; sel: ObcSel; a: float64): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsg2U64*(obj: ObcId; sel: ObcSel; a, b: uint64): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgSize*(obj: ObcId; sel: ObcSel; s: NSSize): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgWinInit*(obj: ObcId; sel: ObcSel; r: NSRect; mask, backing: uint64; d: uint8): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetF64*(obj: ObcId; sel: ObcSel): float64 {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetU64*(obj: ObcId; sel: ObcSel): uint64 {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetU16*(obj: ObcId; sel: ObcSel): uint16 {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetU8*(obj: ObcId; sel: ObcSel): uint8 {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetCstr*(obj: ObcId; sel: ObcSel): cstring {.importc: "objc_msgSend", dynlib: ObcLib.}
  when defined(amd64):
    proc objcMsgGetRect*(obj: ObcId; sel: ObcSel): NSRect {.importc: "objc_msgSend_stret", dynlib: ObcLib.}
  else:
    proc objcMsgGetRect*(obj: ObcId; sel: ObcSel): NSRect {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgGetPt*(obj: ObcId; sel: ObcSel): NSPoint {.importc: "objc_msgSend", dynlib: ObcLib.}
  proc objcMsgNextEvent*(app: ObcId; sel: ObcSel; mask: uint64; until, mode: ObcId; deq: uint8): ObcId {.importc: "objc_msgSend", dynlib: ObcLib.}
