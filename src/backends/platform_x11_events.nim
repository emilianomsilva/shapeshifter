## X11 key/event dispatch helpers (split from platform_x11).
## Layer 3 (backends): imports contracts/*, sibling backends and std/* ONLY.

import contracts/[events, os_types]
import ./[os_services, platform_common, platform_x11_types, x11_clipboard_dnd, x11_gl_abi]

proc handleKeyPress(p: X11Platform; kev: var XKeyEv) =
  var buf = newString(64)
  var ks: uint64 = 0'u64; var status: cint = 0
  let n = if p.xic != nil: xutf8LookupString(p.xic, addr kev, buf.cstring, 63, addr ks, addr status)
          else: xLookupString(addr kev, buf.cstring, 63, addr ks, nil)
  var outEv = TextInputEvent(shiftDown: (kev.state and ShiftMask) != 0'u32,
                             ctrlDown: (kev.state and ControlMask) != 0'u32,
                             altDown: (kev.state and Mod1Mask) != 0'u32,
                             superDown: (kev.state and Mod4Mask) != 0'u32)
  if outEv.ctrlDown and ks <= 0xFF'u64:
    outEv.keyAction = shortcutAction(char(uint8(ks)), outEv.shiftDown)
    if outEv.keyAction != kaNone: p.keyQueue.add(outEv); return
  case ks
  of XkBackSpace: outEv.keyAction = kaBackspace
  of XkDelete, XkKpDelete: outEv.keyAction = kaDelete
  of XkLeft, XkKpLeft: outEv.keyAction = kaLeft
  of XkRight, XkKpRight: outEv.keyAction = kaRight
  of XkUp, XkKpUp: outEv.keyAction = kaUp
  of XkDown, XkKpDown: outEv.keyAction = kaDown
  of XkHome, XkKpHome: outEv.keyAction = kaHome
  of XkEnd, XkKpEnd: outEv.keyAction = kaEnd
  of XkReturn, XkKpEnter: outEv.keyAction = kaEnter
  of XkTab, XkIsoLeftTab: outEv.keyAction = kaTab
  of XkEscape: outEv.keyAction = kaEscape
  of XkInsert, XkKpInsert: outEv.keyAction = kaInsert
  of XkPrior, XkKpPrior: outEv.keyAction = kaPageUp
  of XkNext, XkKpNext: outEv.keyAction = kaPageDown
  of 0xFFC9'u64:
    p.f12Pressed = true
    return
  else:
    if n > 0 and not outEv.ctrlDown:
      for i in 0 ..< int(n):
        if uint8(buf[i]) >= 32'u8 and uint8(buf[i]) != 127'u8: outEv.textInput.add(buf[i])
  p.keyQueue.add(outEv)

proc dispatchX11Event*(p: X11Platform; ev: var XEventRaw; input: var UiInputState; quitReq, redrawn: var bool) =
  let invS = 1.0'f32 / max(1.0'f32, p.dpiScale)
  if p.auxWin != 0'u64 and ev.anyEv.window == p.auxWin:
    case ev.evType
    of ExposeEv: p.auxDirty = true
    of ConfigureNotifyEv:
      if ev.configure.width != p.auxW or ev.configure.height != p.auxH:
        p.auxW = max(1'i32, int32(ev.configure.width)); p.auxH = max(1'i32, int32(ev.configure.height)); p.auxDirty = true
    of MotionNotifyEv:
      p.auxMouseX = float32(ev.motion.x) * invS; p.auxMouseY = float32(ev.motion.y) * invS; p.auxDirty = true
    of ButtonPressEv:
      p.auxMouseX = float32(ev.button.x) * invS; p.auxMouseY = float32(ev.button.y) * invS
      if ev.button.button == 1'u32: p.auxMouseDown = true; p.auxMouseJustPressed = true
      elif ev.button.button == 2'u32: p.auxMiddleMouseDown = true
      elif ev.button.button == 3'u32: p.auxRightMouseDown = true
      elif ev.button.button == 4'u32: p.auxWheelDeltaY += 1.0'f32
      elif ev.button.button == 5'u32: p.auxWheelDeltaY -= 1.0'f32
      elif ev.button.button == 6'u32: p.auxWheelDeltaX -= 1.0'f32
      elif ev.button.button == 7'u32: p.auxWheelDeltaX += 1.0'f32
      p.auxDirty = true
    of ButtonReleaseEv:
      p.auxMouseX = float32(ev.button.x) * invS; p.auxMouseY = float32(ev.button.y) * invS
      if ev.button.button == 1'u32: p.auxMouseDown = false; p.auxMouseJustReleased = true
      p.auxDirty = true
    of KeyPressEv:
      var buf = newString(8); var ks: uint64 = 0'u64
      discard xLookupString(addr ev.key, buf.cstring, 7, addr ks, nil)
      if ks == 0xFFC9'u64: p.f12Pressed = true; redrawn = true
    of ClientMessageEv:
      if uint64(ev.client.dataL[0]) == p.atomWmDelete: p.auxClosed = true; p.auxDirty = true
    else: discard
    return
  case ev.evType
  of ExposeEv: redrawn = true
  of ConfigureNotifyEv:
    if ev.configure.width != p.winW or ev.configure.height != p.winH:
      p.winW = max(1'i32, int32(ev.configure.width)); p.winH = max(1'i32, int32(ev.configure.height)); redrawn = true
  of MotionNotifyEv:
    p.lastMouseX = float32(ev.motion.x) * invS; p.lastMouseY = float32(ev.motion.y) * invS
    input.mouseX = p.lastMouseX; input.mouseY = p.lastMouseY; redrawn = true
  of ButtonPressEv:
    p.lastMouseX = float32(ev.button.x) * invS; p.lastMouseY = float32(ev.button.y) * invS
    input.mouseX = p.lastMouseX; input.mouseY = p.lastMouseY
    if ev.button.button == 1'u32: input.mouseDown = true; input.mouseJustPressed = true
    elif ev.button.button == 2'u32: input.middleMouseDown = true
    elif ev.button.button == 3'u32: input.rightMouseDown = true
    elif ev.button.button == 4'u32: input.wheelDeltaY += 1.0'f32
    elif ev.button.button == 5'u32: input.wheelDeltaY -= 1.0'f32
    elif ev.button.button == 6'u32: input.wheelDeltaX -= 1.0'f32
    elif ev.button.button == 7'u32: input.wheelDeltaX += 1.0'f32
    redrawn = true
  of ButtonReleaseEv:
    p.lastMouseX = float32(ev.button.x) * invS; p.lastMouseY = float32(ev.button.y) * invS
    input.mouseX = p.lastMouseX; input.mouseY = p.lastMouseY
    if ev.button.button == 1'u32: input.mouseDown = false; input.mouseJustReleased = true
    redrawn = true
  of KeyPressEv: handleKeyPress(p, ev.key); redrawn = true
  of SelectionRequestEv: handleX11SelectionRequest(p.dpy, p.atomClipboard, p.atomTargets, p.atomUtf8, p.clipOwnedText, ev.selReq)
  of SelectionNotifyEv:
    if ev.selNotify.selection == p.atomXdndSel:
      let paths = if ev.selNotify.property != 0'u64: parseUriDropList(readWindowStringProp(p.dpy, p.win, ev.selNotify.property)) else: @[]
      if paths.len > 0: p.pendingDrops.add(DropFileEvent(paths: paths, mouseX: p.lastMouseX, mouseY: p.lastMouseY))
      if p.xdndSourceWin != 0'u64:
        var fin: XEventRaw
        fin.client = XClientMessageEv(evType: ClientMessageEv, display: p.dpy, window: p.xdndSourceWin,
                                      messageType: p.atomXdndFinished, format: 32,
                                      dataL: [int64(p.win), if paths.len > 0: 1'i64 else: 0'i64, int64(p.atomActionCopy), 0'i64, 0'i64])
        discard xSendEvent(p.dpy, p.xdndSourceWin, 0, 0, addr fin); discard xFlush(p.dpy)
      redrawn = true
  of ClientMessageEv:
    if uint64(ev.client.dataL[0]) == p.atomWmDelete: quitReq = true
    elif ev.client.messageType == p.atomXdndEnter: p.xdndSourceWin = XWindow(ev.client.dataL[0])
    elif ev.client.messageType == p.atomXdndPosition:
      p.xdndSourceWin = XWindow(ev.client.dataL[0])
      let rx = cint(int16(uint16((ev.client.dataL[2] shr 16) and 0xFFFF'i64)))
      let ry = cint(int16(uint16(ev.client.dataL[2] and 0xFFFF'i64)))
      var lx, ly: cint = 0; var chWin: XWindow = 0'u64
      if xTranslateCoordinates(p.dpy, p.rootWin, p.win, rx, ry, addr lx, addr ly, addr chWin) != 0:
        p.lastMouseX = float32(lx) * invS; p.lastMouseY = float32(ly) * invS
        input.mouseX = p.lastMouseX; input.mouseY = p.lastMouseY
      sendXdndStatusMsg(p.dpy, p.win, p.xdndSourceWin, p.atomXdndStatus, p.atomActionCopy, true)
    elif ev.client.messageType == p.atomXdndDrop:
      p.xdndSourceWin = XWindow(ev.client.dataL[0])
      discard xConvertSelection(p.dpy, p.atomXdndSel, p.atomUriList, p.atomXSelProp, p.win, uint64(ev.client.dataL[2]))
      discard xFlush(p.dpy)
  else: discard
