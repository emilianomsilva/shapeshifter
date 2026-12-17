## Wayland wl_pointer / wl_keyboard / wl_seat input callbacks.
## Layer 3 (backends): imports wayland_abi, wayland_clipboard,
## wayland_keyrepeat, platform_wayland_win, contracts/*, and std/* ONLY.

import std/[posix, times]
import contracts/events
import ./[platform_common, wayland_abi, wayland_clipboard, wayland_keyrepeat, platform_wayland_win]

proc onPtrEnter*(data, pr: pointer; ser: uint32; surf: pointer; fx, fy: int32) {.cdecl.} =
  discard pr; discard surf
  let wp = cast[WaylandPlatform](data)
  wp.lastSerial = ser; wp.enterSerial = ser
  ## A new enter is authoritative: drop any grab state a swallowed button
  ## release left behind, and force the cursor shape to be re-sent with the
  ## fresh serial (a stale shape would otherwise never be re-applied).
  wp.mouseDown = false; wp.moveStarted = false; wp.resizing = false
  wp.lastCursorShape = 0'u32
  wp.lastX = float32(fx) / 256.0'f32; wp.lastY = float32(fy) / 256.0'f32; wp.redrawn = true

proc onPtrLeave*(data, pr: pointer; ser: uint32; surf: pointer) {.cdecl.} =
  discard pr; discard ser; discard surf
  let wp = cast[WaylandPlatform](data)
  ## Leaving the surface must never leave the pointer stuck in a pressed or
  ## compositor-grab state: the release may be delivered to another client.
  wp.mouseDown = false; wp.moveStarted = false; wp.resizing = false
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
  if btn == 0x110'u32 and st == 1'u32:
    ## A compositor move/resize grab can swallow the button release. A fresh
    ## left press is authoritative: re-synchronize instead of staying frozen
    ## in resize mode (which used to ignore every later click).
    wp.resizing = false
    wp.moveStarted = false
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

proc wheelDelta*(raw: float32; value120: float32; has120: bool): float32 =
  ## One wl_pointer axis group -> wheel notches (+1 per notch). The v8
  ## high-resolution value120 wins over the continuous axis value when both
  ## are delivered for the same axis in a frame.
  if has120: value120 / 120.0'f32 else: raw / 256.0'f32 / 10.0'f32

proc onPtrAxis*(data, pr: pointer; tm, axis: uint32; val: int32) {.cdecl.} =
  discard pr; discard tm
  let wp = cast[WaylandPlatform](data)
  if axis == 0'u32: wp.axisRawY += float32(val)
  elif axis == 1'u32: wp.axisRawX += float32(val)

proc onPtrAxisValue120*(data, pr: pointer; axis: uint32; val: int32) {.cdecl.} =
  ## wl_pointer v8 high-resolution scroll (touchpads, free-spinning wheels).
  discard pr
  let wp = cast[WaylandPlatform](data)
  if axis == 0'u32: wp.axis120Y += float32(val); wp.has120Y = true
  elif axis == 1'u32: wp.axis120X += float32(val); wp.has120X = true

proc onPtrFrame*(data, pr: pointer) {.cdecl.} =
  ## Commits one axis group: continuous and value120 deltas never double-apply.
  discard pr
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.pendWheelY -= wheelDelta(wp.axisRawY, wp.axis120Y, wp.has120Y)
  wp.pendWheelX -= wheelDelta(wp.axisRawX, wp.axis120X, wp.has120X)
  wp.axisRawY = 0.0'f32; wp.axisRawX = 0.0'f32
  wp.axis120Y = 0.0'f32; wp.axis120X = 0.0'f32
  wp.has120Y = false; wp.has120X = false
  wp.redrawn = true
proc onPtrAxisSrc*(data, pr: pointer; src: uint32) {.cdecl.} = (discard data; discard pr; discard src)
proc onPtrAxisStop*(data, pr: pointer; tm, ax: uint32) {.cdecl.} = (discard data; discard pr; discard tm; discard ax)
proc onPtrAxisDisc*(data, pr: pointer; ax: uint32; d: int32) {.cdecl.} = (discard data; discard pr; discard ax; discard d)

const MaxTouchSlots* = 10

proc touchPointerState*(active: openArray[bool]): tuple[primary, second: int; count: int32] =
  ## Lowest active touch slot is the primary pointer; the next active slot
  ## feeds pinch/multi-pointer state. Pure mapping helper (unit-tested).
  result = (primary: -1, second: -1, count: 0'i32)
  for i in 0 ..< min(active.len, MaxTouchSlots):
    if not active[i]: continue
    if result.primary < 0: result.primary = i
    else: result.second = i; break
  result.count = if result.primary < 0: 0'i32 elif result.second < 0: 1'i32 else: 2'i32

proc onTouchDown*(data, t: pointer; serial, tm: uint32; surf: pointer; id: int32;
                  fx, fy: int32) {.cdecl.} =
  discard t; discard serial; discard tm; discard surf
  let wp = cast[WaylandPlatform](data)
  if wp == nil or id < 0'i32 or id >= int32(MaxTouchSlots): return
  let wasEmpty = touchPointerState(wp.touchActive).count == 0'i32
  wp.touchActive[int(id)] = true
  wp.touchX[int(id)] = float32(fx) / 256.0'f32
  wp.touchY[int(id)] = float32(fy) / 256.0'f32
  if wasEmpty: wp.touchPressPending = true
  wp.redrawn = true

proc onTouchUp*(data, t: pointer; serial, tm: uint32; id: int32) {.cdecl.} =
  discard t; discard serial; discard tm
  let wp = cast[WaylandPlatform](data)
  if wp == nil or id < 0'i32 or id >= int32(MaxTouchSlots): return
  wp.touchActive[int(id)] = false
  if touchPointerState(wp.touchActive).count == 0'i32: wp.touchReleasePending = true
  wp.redrawn = true

proc onTouchMotion*(data, t: pointer; tm: uint32; id: int32; fx, fy: int32) {.cdecl.} =
  discard t; discard tm
  let wp = cast[WaylandPlatform](data)
  if wp == nil or id < 0'i32 or id >= int32(MaxTouchSlots) or not wp.touchActive[int(id)]: return
  wp.touchX[int(id)] = float32(fx) / 256.0'f32
  wp.touchY[int(id)] = float32(fy) / 256.0'f32
  wp.redrawn = true

proc onTouchFrame*(data, t: pointer) {.cdecl.} = (discard data; discard t)

proc onTouchCancel*(data, t: pointer) {.cdecl.} =
  discard t
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  for i in 0 ..< MaxTouchSlots: wp.touchActive[i] = false
  wp.touchCancelPending = true
  wp.redrawn = true

proc onTouchShape*(data, t: pointer; id: int32; major, minor: int32) {.cdecl.} =
  discard data; discard t; discard id; discard major; discard minor

proc onTouchOrientation*(data, t: pointer; id, degrees: int32) {.cdecl.} =
  discard data; discard t; discard id; discard degrees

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
    wp.altHeld = false
    wp.superHeld = false

proc waylandSymAction*(sym: uint32; ctrlHeld, shiftHeld: bool): KeyAction =
  ## Pure xkb keysym -> KeyAction mapping shared by key press, repeat and
  ## tests. Keypad and ISO variants map exactly like the X11 backend
  ## (KP_Enter, KP_Home/End/Left/Right/Up/Down/Prior/Next/Insert/Delete,
  ## ISO_Left_Tab).
  if ctrlHeld and sym <= 0xFF'u32:
    result = shortcutAction(char(sym), shiftHeld)
    if result != kaNone: return
  result =
    case sym
    of 0xFF08'u32: kaBackspace                       # BackSpace
    of 0xFFFF'u32, 0xFF9F'u32: kaDelete               # Delete, KP_Delete
    of 0xFF51'u32, 0xFF96'u32: kaLeft                 # Left, KP_Left
    of 0xFF53'u32, 0xFF98'u32: kaRight                # Right, KP_Right
    of 0xFF52'u32, 0xFF97'u32: kaUp                   # Up, KP_Up
    of 0xFF54'u32, 0xFF99'u32: kaDown                 # Down, KP_Down
    of 0xFF50'u32, 0xFF95'u32: kaHome                 # Home, KP_Home
    of 0xFF57'u32, 0xFF9C'u32: kaEnd                  # End, KP_End
    of 0xFF0D'u32, 0xFF8D'u32: kaEnter                # Return, KP_Enter
    of 0xFF09'u32, 0xFE20'u32: kaTab                  # Tab, ISO_Left_Tab
    of 0xFF1B'u32: kaEscape
    of 0xFF63'u32, 0xFF9E'u32: kaInsert                # Insert, KP_Insert
    of 0xFF55'u32, 0xFF9A'u32: kaPageUp                # Prior, KP_Prior
    of 0xFF56'u32, 0xFF9B'u32: kaPageDown              # Next, KP_Next
    else: kaNone

proc isModifierSym*(sym: uint32): bool =
  ## Modifier/lock keysyms carry no text and no KeyAction. They are consumed
  ## quietly instead of queueing empty key events.
  (sym >= 0xFFE1'u32 and sym <= 0xFFEE'u32) or sym == 0xFF7F'u32 or
    (sym >= 0xFE00'u32 and sym <= 0xFE0F'u32)

proc buildWaylandKeyEvent*(wp: WaylandPlatform; key: uint32; ev: var TextInputEvent): bool =
  ## Maps an xkb keycode to a TextInputEvent; false when consumed (F12 toggle
  ## or a modifier-only key).
  ev = TextInputEvent(shiftDown: wp.shiftHeld, ctrlDown: wp.ctrlHeld,
                      altDown: wp.altHeld, superDown: wp.superHeld)
  if wp.xkbState == nil: return true
  let sym = wp.libs.xkb.xkbKeySym(wp.xkbState, key + 8'u32)
  if sym == 0xFFC9'u32: wp.f12Pressed = true; wp.redrawn = true; return false
  ev.keyAction = waylandSymAction(sym, wp.ctrlHeld, wp.shiftHeld)
  if ev.keyAction != kaNone: return true
  if isModifierSym(sym): return false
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
    ev.keyAction in {kaBackspace, kaDelete, kaLeft, kaRight, kaUp, kaDown,
                     kaHome, kaEnd, kaPageUp, kaPageDown}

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
  wp.altHeld = (dep and 8'u32) != 0'u32
  wp.superHeld = (dep and 64'u32) != 0'u32
  if wp.xkbState != nil: discard wp.libs.xkb.xkbUpdateMask(wp.xkbState, dep, lat, loc, 0'u32, 0'u32, grp)
  if wp.keyRepeat.active:
    wp.repeatEvent.shiftDown = wp.shiftHeld
    wp.repeatEvent.ctrlDown = wp.ctrlHeld
    wp.repeatEvent.altDown = wp.altHeld
    wp.repeatEvent.superDown = wp.superHeld

proc onKbdRepeat*(data, k: pointer; r, d: int32) {.cdecl.} =
  discard k
  let wp = cast[WaylandPlatform](data)
  if wp != nil: setRepeatInfo(wp.keyRepeat, r, d)

proc onSeatCaps*(data, seat: pointer; caps: uint32) {.cdecl.} =
  let wp = cast[WaylandPlatform](data)
  if (caps and WlSeatCapPointer) != 0'u32 and wp.pointerObj == nil:
    ## New pointer object: any serial from the previous one is stale.
    wp.enterSerial = 0'u32
    wp.lastCursorShape = 0'u32
    var args = [wlArgP(nil)]
    wp.pointerObj = wp.wlMarshal(seat, WlSeatGetPointer, wp.libs.wl.ifacePointer, wp.libs.wl.wlProxyVersion(seat), 0'u32, addr args[0])
    if wp.pointerObj != nil: discard wp.libs.wl.wlAddListener(wp.pointerObj, addr wp.ptrL, cast[pointer](wp))
  if (caps and WlSeatCapKeyboard) != 0'u32 and wp.kbdObj == nil:
    var args = [wlArgP(nil)]
    wp.kbdObj = wp.wlMarshal(seat, WlSeatGetKeyboard, wp.libs.wl.ifaceKeyboard, wp.libs.wl.wlProxyVersion(seat), 0'u32, addr args[0])
    if wp.kbdObj != nil: discard wp.libs.wl.wlAddListener(wp.kbdObj, addr wp.kbdL, cast[pointer](wp))
  if (caps and WlSeatCapTouch) != 0'u32 and wp.touchObj == nil:
    var args = [wlArgP(nil)]
    wp.touchObj = wp.wlMarshal(seat, WlSeatGetTouch, wp.libs.wl.ifaceTouch, wp.libs.wl.wlProxyVersion(seat), 0'u32, addr args[0])
    if wp.touchObj != nil: discard wp.libs.wl.wlAddListener(wp.touchObj, addr wp.touchL, cast[pointer](wp))
  ensureWlDataDevice(wp)

proc onSeatName*(data, s: pointer; n: cstring) {.cdecl.} = (discard data; discard s; discard n)
