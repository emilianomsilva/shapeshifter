## Wayland wl_pointer / wl_keyboard / wl_seat input callbacks.
## Layer 3 (backends): imports wayland_abi, wayland_clipboard,
## wayland_keyrepeat, platform_wayland_win, contracts/*, and std/* ONLY.

import std/[posix, strutils, times]
import contracts/events
import ./[wayland_abi, wayland_clipboard, wayland_keyrepeat, platform_wayland_win]

proc onPtrEnter*(data, pr: pointer; ser: uint32; surf: pointer; fx, fy: int32) {.cdecl.} =
  discard pr; discard surf
  let wp = cast[WaylandPlatform](data)
  wp.lastSerial = ser; wp.enterSerial = ser
  wp.lastX = float32(fx) / 256.0'f32; wp.lastY = float32(fy) / 256.0'f32; wp.redrawn = true

proc onPtrLeave*(data, pr: pointer; ser: uint32; surf: pointer) {.cdecl.} =
  discard pr; discard ser; discard surf
  let wp = cast[WaylandPlatform](data)
  wp.lastX = -1.0'f32; wp.lastY = -1.0'f32; wp.redrawn = true

proc onPtrMotion*(data, pr: pointer; tm: uint32; fx, fy: int32) {.cdecl.} =
  discard pr; discard tm
  let wp = cast[WaylandPlatform](data)
  wp.lastX = float32(fx) / 256.0'f32; wp.lastY = float32(fy) / 256.0'f32; wp.redrawn = true

proc wlEdgeAt(wp: WaylandPlatform): uint32 =
  ## xdg resize-edge bits for the current pointer position (8px margins).
  if wp.winW <= 0'i32 or wp.winH <= 0'i32: return 0'u32
  let m = 8.0'f32
  result = 0'u32
  if wp.lastY <= m: result = result or 1'u32
  if wp.lastY >= float32(wp.winH) - m: result = result or 2'u32
  if wp.lastX <= m: result = result or 4'u32
  if wp.lastX >= float32(wp.winW) - m: result = result or 8'u32

proc onPtrButton*(data, pr: pointer; ser, tm, btn, st: uint32) {.cdecl.} =
  discard pr; discard tm
  let wp = cast[WaylandPlatform](data)
  wp.lastSerial = ser
  if st == 0'u32:
    wp.moveStarted = false; wp.resizing = false
  if btn == 0x110'u32 and st == 1'u32 and not wp.resizing:
    ## AUDIT Tier 3: press on a window edge starts compositor resize
    ## (the press is consumed, never delivered to widgets).
    let edges = wlEdgeAt(wp)
    if edges != 0'u32:
      wp.resizing = true
      discard startWindowResizeWl(wp, edges)
      wp.redrawn = true
      return
  if wp.resizing: return
  if btn == 0x110'u32: ## BTN_LEFT
    if st == 1'u32: wp.mouseDown = true; wp.pendPress = true else: wp.mouseDown = false; wp.pendRelease = true
    wp.redrawn = true
  elif btn == 0x111'u32 and st == 1'u32: ## BTN_RIGHT (context menus)
    wp.pendRightPress = true; wp.redrawn = true
  elif btn == 0x112'u32 and st == 1'u32: ## BTN_MIDDLE
    wp.pendMiddlePress = true; wp.redrawn = true

proc onPtrAxis*(data, pr: pointer; tm, axis: uint32; val: int32) {.cdecl.} =
  discard pr; discard tm
  if axis == 0'u32:
    let wp = cast[WaylandPlatform](data)
    wp.pendWheelY -= (float32(val) / 256.0'f32) / 10.0'f32; wp.redrawn = true
  elif axis == 1'u32: ## WL_POINTER_AXIS_HORIZONTAL_SCROLL
    let wp = cast[WaylandPlatform](data)
    wp.pendWheelX -= (float32(val) / 256.0'f32) / 10.0'f32; wp.redrawn = true

proc onPtrFrame*(data, pr: pointer) {.cdecl.} = (discard data; discard pr)
proc onPtrAxisSrc*(data, pr: pointer; src: uint32) {.cdecl.} = (discard data; discard pr; discard src)
proc onPtrAxisStop*(data, pr: pointer; tm, ax: uint32) {.cdecl.} = (discard data; discard pr; discard tm; discard ax)
proc onPtrAxisDisc*(data, pr: pointer; ax: uint32; d: int32) {.cdecl.} = (discard data; discard pr; discard ax; discard d)

proc onKbdKeymap*(data, k: pointer; fmt: uint32; fd: cint; sz: uint32) {.cdecl.} =
  discard k
  let wp = cast[WaylandPlatform](data)
  if fd < 0: return
  if wp != nil and wp.libs != nil and wp.libs.xkb.xkbCtxNew != nil and fmt == 1'u32 and sz > 0'u32:
    let mapPtr = mmap(nil, int(sz), PROT_READ, MAP_PRIVATE, fd, 0)
    if mapPtr != MAP_FAILED:
      if wp.xkbState != nil: wp.libs.xkb.xkbStateUnref(wp.xkbState); wp.xkbState = nil
      if wp.xkbKeymap != nil: wp.libs.xkb.xkbKeymapUnref(wp.xkbKeymap); wp.xkbKeymap = nil
      if wp.xkbCtx == nil: wp.xkbCtx = wp.libs.xkb.xkbCtxNew(0)
      if wp.xkbCtx != nil:
        wp.xkbKeymap = wp.libs.xkb.xkbKeymapStr(wp.xkbCtx, cast[cstring](mapPtr), 1, 0)
        if wp.xkbKeymap != nil: wp.xkbState = wp.libs.xkb.xkbStateNew(wp.xkbKeymap)
      discard munmap(mapPtr, int(sz))
  discard close(fd)

proc onKbdEnter*(data, k: pointer; s: uint32; surf: pointer; keys: ptr WlArrayObj) {.cdecl.} =
  discard k; discard surf; discard keys
  let wp = cast[WaylandPlatform](data)
  if wp != nil: wp.lastSerial = s

proc onKbdLeave*(data, k: pointer; s: uint32; surf: pointer) {.cdecl.} =
  discard k; discard s; discard surf
  let wp = cast[WaylandPlatform](data)
  if wp != nil:
    stopAnyRepeat(wp.keyRepeat)
    wp.shiftHeld = false
    wp.ctrlHeld = false

proc buildWaylandKeyEvent*(wp: WaylandPlatform; key: uint32; ev: var TextInputEvent): bool =
  ## Maps an xkb keycode to a TextInputEvent; false when consumed (F12 toggle).
  ev = TextInputEvent(shiftDown: wp.shiftHeld, ctrlDown: wp.ctrlHeld)
  if wp.xkbState == nil: return true
  let sym = wp.libs.xkb.xkbKeySym(wp.xkbState, key + 8'u32)
  if sym == 0xFFC9'u32: wp.f12Pressed = true; wp.redrawn = true; return false
  if wp.ctrlHeld and sym <= 0xFF'u32:
    case toLowerAscii(char(sym))
    of 'c': ev.keyAction = kaCopy
    of 'x': ev.keyAction = kaCut
    of 'v': ev.keyAction = kaPaste
    of 'a': ev.keyAction = kaSelectAll
    of 'z': ev.keyAction = if wp.shiftHeld: kaRedo else: kaUndo
    of 'y': ev.keyAction = kaRedo
    else: discard
    if ev.keyAction != kaNone: return true
  case sym
  of 0xFF08'u32: ev.keyAction = kaBackspace
  of 0xFFFF'u32: ev.keyAction = kaDelete
  of 0xFF51'u32: ev.keyAction = kaLeft
  of 0xFF53'u32: ev.keyAction = kaRight
  of 0xFF52'u32: ev.keyAction = kaUp
  of 0xFF54'u32: ev.keyAction = kaDown
  of 0xFF50'u32: ev.keyAction = kaHome
  of 0xFF57'u32: ev.keyAction = kaEnd
  of 0xFF0D'u32: ev.keyAction = kaEnter
  of 0xFF09'u32: ev.keyAction = kaTab
  of 0xFF1B'u32: ev.keyAction = kaEscape
  else:
    var buf = newString(32)
    let n = wp.libs.xkb.xkbKeyUtf8(wp.xkbState, key + 8'u32, buf.cstring, 31)
    if n > 0:
      var clean = ""
      for bi in 0 ..< min(int(n), 31):
        if uint8(buf[bi]) >= 32'u8 and uint8(buf[bi]) != 127'u8: clean.add(buf[bi])
      ev.textInput = clean
  result = true

proc repeatableKey(ev: TextInputEvent): bool =
  ev.textInput.len > 0 or
    ev.keyAction in {kaBackspace, kaDelete, kaLeft, kaRight, kaUp, kaDown, kaHome, kaEnd}

proc onKbdKey*(data, k: pointer; ser, tm, key, st: uint32) {.cdecl.} =
  discard k; discard ser; discard tm
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  if st == 0'u32:
    stopRepeat(wp.keyRepeat, key)
    return
  let nowNs = int64(epochTime() * 1e9)
  var ev = TextInputEvent()
  if not buildWaylandKeyEvent(wp, key, ev): return
  wp.keyQueue.add(ev)
  wp.redrawn = true
  if wp.keyRepeat.rateHz > 0'i32 and repeatableKey(ev):
    wp.repeatEvent = ev
    startRepeat(wp.keyRepeat, key, nowNs)

proc onKbdMods*(data, k: pointer; ser, dep, lat, loc, grp: uint32) {.cdecl.} =
  discard k; discard ser
  let wp = cast[WaylandPlatform](data)
  wp.shiftHeld = (dep and 1'u32) != 0'u32
  wp.ctrlHeld = (dep and 4'u32) != 0'u32
  if wp.xkbState != nil: discard wp.libs.xkb.xkbUpdateMask(wp.xkbState, dep, lat, loc, 0'u32, 0'u32, grp)
  if wp.keyRepeat.active:
    wp.repeatEvent.shiftDown = wp.shiftHeld
    wp.repeatEvent.ctrlDown = wp.ctrlHeld

proc onKbdRepeat*(data, k: pointer; r, d: int32) {.cdecl.} =
  discard k
  let wp = cast[WaylandPlatform](data)
  if wp != nil: setRepeatInfo(wp.keyRepeat, r, d)

proc onSeatCaps*(data, seat: pointer; caps: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  if (caps and WlSeatCapPointer) != 0'u32 and wp.pointerObj == nil:
    var args = [wlArgP(nil)]
    wp.pointerObj = wp.wlMarshal(seat, WlSeatGetPointer, wp.libs.wl.ifacePointer, wp.libs.wl.wlProxyVersion(seat), 0'u32, addr args[0])
    if wp.pointerObj != nil: discard wp.libs.wl.wlAddListener(wp.pointerObj, addr wp.ptrL, cast[pointer](wp))
  if (caps and WlSeatCapKeyboard) != 0'u32 and wp.kbdObj == nil:
    var args = [wlArgP(nil)]
    wp.kbdObj = wp.wlMarshal(seat, WlSeatGetKeyboard, wp.libs.wl.ifaceKeyboard, wp.libs.wl.wlProxyVersion(seat), 0'u32, addr args[0])
    if wp.kbdObj != nil: discard wp.libs.wl.wlAddListener(wp.kbdObj, addr wp.kbdL, cast[pointer](wp))
  ensureWlDataDevice(wp)

proc onSeatName*(data, s: pointer; n: cstring) {.cdecl.} = (discard data; discard s; discard n)
