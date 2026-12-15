## Pure-Nim Native Linux X11/XWayland GLX 3.3 Core window + Xdnd Drag-Drop + Clipboard (ZERO SDL2).
## X11 IME sync is not implemented (capabilities.canImeSync = false).
## Layer 3 (backends): imports contracts/*, os_services, x11_gl_abi, and std/* ONLY.

import std/[math, os, posix, strutils, times]
import contracts/[events, i18n_types, nodes, os_types, style]
import ./[gl_loader, os_services, x11_clipboard_dnd, x11_gl_abi]

type
  X11Platform* = ref object
    dpy*: XDisplay
    win*: XWindow
    rootWin*: XWindow
    cmap*: XColormap
    glxCtx*: GlxContext
    visualPtr*: pointer
    viDepth*: cint
    atomWmDelete*: XAtom
    xim, xic: pointer
    atomClipboard, atomUtf8, atomTargets, atomXSelProp: XAtom
    atomXdndAware, atomXdndEnter, atomXdndPosition, atomXdndStatus: XAtom
    atomXdndDrop, atomXdndFinished, atomXdndSel, atomUriList, atomActionCopy: XAtom
    curArrow*, curHand*, curIbeam*: XCursor
    curCache: array[CursorKind, XCursor]
    currentCursor: CursorKind
    lastHoverIdx: int
    winW, winH: int32
    dpiScale*: float32
    clipOwnedText, clipReadBuf: string
    xdndSourceWin: XWindow
    pendingDrops*: seq[DropFileEvent]
    keyQueue*: seq[TextInputEvent]
    keyHead: int
    lastMouseX, lastMouseY: float32
    lastNs: int64
    auxWin*: XWindow
    auxW*, auxH*: int32
    auxDirty*, auxClosed*, f12Pressed*: bool
    auxMouseX*, auxMouseY*, auxWheelDeltaY*, auxWheelDeltaX*: float32
    auxMouseDown*, auxMouseJustPressed*, auxMouseJustReleased*: bool
    auxRightMouseDown*, auxMiddleMouseDown*: bool


proc x11ClipboardGet(p: X11Platform): string {.gcsafe, raises: [].} =
  {.cast(gcsafe).}:
    if p == nil or p.dpy == nil: return ""
    if xGetSelectionOwner(p.dpy, p.atomClipboard) == p.win:
      return p.clipOwnedText
    let utf8Res = requestClipboardTarget(p.dpy, p.win, p.atomClipboard, p.atomUtf8, p.atomXSelProp)
    if utf8Res.ok: return utf8Res.text
    result = requestClipboardTarget(p.dpy, p.win, p.atomClipboard, XaString, p.atomXSelProp).text

proc x11ClipboardSet(p: X11Platform; text: string) {.gcsafe, raises: [].} =
  {.cast(gcsafe).}:
    if p == nil or p.dpy == nil: return
    p.clipOwnedText = text
    discard xSetSelectionOwner(p.dpy, p.atomClipboard, p.win, 0'u64)
    discard xFlush(p.dpy)

proc makeX11ClipboardOps*(p: X11Platform): ClipboardOps =
  # Closures capture the platform (no threadvar): constructing a second
  # X11Platform must not rebind the first platform's clipboard ops.
  ClipboardOps(
    getText: proc (): string {.gcsafe, raises: [].} = x11ClipboardGet(p),
    setText: proc (text: string) {.gcsafe, raises: [].} = x11ClipboardSet(p, text))

proc detectX11DpiScale(dpy: XDisplay): float32 =
  for envKey in ["SHAPESHIFTER_SCALE", "GDK_SCALE", "QT_SCALE_FACTOR"]:
    let v = getEnv(envKey).strip()
    if v.len > 0:
      try:
        let s = parseFloat(v)
        if s >= 1.0 and s <= 4.0: return clamp(float32(s), 1.0'f32, 4.0'f32)
      except ValueError: discard
  let res = xResourceManagerString(dpy)
  if res != nil:
    for line in ($res).splitLines():
      if line.startsWith("Xft.dpi:"):
        try:
          let dpi = parseFloat(line.split(':')[1].strip())
          if dpi >= 72.0 and dpi <= 480.0: return clamp(float32(dpi / 96.0), 1.0'f32, 4.0'f32)
        except ValueError: discard
  result = 1.0'f32

proc setSwapInterval*(p: X11Platform; interval: int32) =
  ## Controls GLX vsync interval (1 = compositor synced up to 120/144/240Hz, 0 = unlocked).
  if p == nil or p.dpy == nil or p.win == 0'u64: return
  let swapExt = cast[GlxSwapIntervalExtProc](glXGetProcAddressArb("glXSwapIntervalEXT".cstring))
  if swapExt != nil: swapExt(p.dpy, p.win, cint(interval))

proc initX11Platform*(title: string; width, height, minW, minH: int32; hidden = false): X11Platform =
  ## Opens a native pure-Nim X11/XWayland OpenGL 3.3 Core window (ZERO SDL2).
  let dpy = xOpenDisplay(nil)
  if dpy == nil: raise newException(IOError, "XOpenDisplay failed (no X11/XWayland server).")
  let scr = xDefaultScreen(dpy)
  let root = xRootWindow(dpy, scr)
  let dpi = detectX11DpiScale(dpy)
  let pixW = max(1'i32, int32(round(float32(width) * dpi)))
  let pixH = max(1'i32, int32(round(float32(height) * dpi)))

  ## MSAA first (sample buffers), plain fallback — crisp path/text edges.
  var fbs: ptr GlxFbConfig = nil
  var fbCount: cint = 0
  ## Phase 3: first pass requires an sRGB-capable framebuffer config.
  for srgbPass in 0 .. 1:
    if fbs != nil: break
    for samples in [4.cint, 0.cint]:
      var fbAttrs: seq[cint] = @[GlxXRenderable, GlxTrue, GlxDrawableType, GlxWindowBit, GlxRenderType, GlxRgbaBit,
                     GlxDoublebuffer, GlxTrue, GlxRedSize, 8, GlxGreenSize, 8, GlxBlueSize, 8,
                     GlxAlphaSize, 8, GlxDepthSize, 16]
      if srgbPass == 0:
        fbAttrs.add(GlxFramebufferSrgbCapableArb); fbAttrs.add(GlxTrue)
      if samples > 0.cint:
        fbAttrs.add(GlxSampleBuffers); fbAttrs.add(1.cint)
        fbAttrs.add(GlxSamples); fbAttrs.add(samples)
      fbAttrs.add(GlxNone)
      fbs = glXChooseFbConfig(dpy, scr, addr fbAttrs[0], addr fbCount)
      if fbs != nil and fbCount > 0:
        defaultFramebufferSrgbCapable = srgbPass == 0
        break
      fbs = nil
  if fbs == nil or fbCount <= 0:
    discard xCloseDisplay(dpy); raise newException(IOError, "glXChooseFBConfig failed.")
  let fb = fbs[]; let vi = glXGetVisualFromFbConfig(dpy, fb); discard xFree(fbs)
  if vi == nil:
    discard xCloseDisplay(dpy); raise newException(IOError, "glXGetVisualFromFBConfig failed.")

  let cmap = xCreateColormap(dpy, root, vi.visual, AllocNone)
  var swa = XSetWindowAttributes(colormap: cmap, borderPixel: 0'u64, backgroundPixel: 0x090e1a'u64,
    eventMask: ExposureMask or KeyPressMask or ButtonPressMask or ButtonReleaseMask or
               PointerMotionMask or StructureNotifyMask)
  let win = xCreateWindow(dpy, root, 0, 0, cuint(pixW), cuint(pixH), 0, vi.depth, InputOutput,
                          vi.visual, CwBorderPixel or CwBackPixel or CwColormap or CwEventMask, addr swa)
  if win == 0'u64:
    discard xFreeColormap(dpy, cmap); discard xFree(vi); discard xCloseDisplay(dpy)
    raise newException(IOError, "XCreateWindow failed.")
  let savedVis = vi.visual; let savedDepth = vi.depth
  discard xFree(vi)
  var hints = XSizeHints(flags: 1'i64 shl 4, minWidth: cint(round(float32(minW) * dpi)),
                         minHeight: cint(round(float32(minH) * dpi)))
  xSetWmNormalHints(dpy, win, addr hints); discard xStoreName(dpy, win, title.cstring)
  let atomDel = xInternAtom(dpy, "WM_DELETE_WINDOW".cstring, 0)
  var wmProtos = [atomDel]; discard xSetWmProtocols(dpy, win, addr wmProtos[0], 1)
  let atomXdndAware = xInternAtom(dpy, "XdndAware".cstring, 0)
  let atomTyp = xInternAtom(dpy, "XA_ATOM".cstring, 0); var dndVer = 5'u64
  discard xChangeProperty(dpy, win, atomXdndAware, if atomTyp != 0'u64: atomTyp else: 4'u64, 32, PropModeReplace, addr dndVer, 1)
  var ctxAttrs = [GlxCtxMajorVerArb, 3, GlxCtxMinorVerArb, 3, GlxCtxProfileMaskArb, GlxCtxCoreProfileBitArb, GlxNone]
  let createAttribs = cast[GlxCreateCtxAttribsProc](glXGetProcAddressArb("glXCreateContextAttribsARB".cstring))
  if createAttribs == nil:
    discard xDestroyWindow(dpy, win); discard xFreeColormap(dpy, cmap); discard xCloseDisplay(dpy)
    raise newException(IOError, "glXCreateContextAttribsARB unavailable.")
  let ctx = createAttribs(dpy, fb, nil, GlxTrue, addr ctxAttrs[0])
  if ctx == nil:
    discard xDestroyWindow(dpy, win); discard xFreeColormap(dpy, cmap); discard xCloseDisplay(dpy)
    raise newException(IOError, "Failed to create OpenGL 3.3 Core GLX context.")
  if glXMakeCurrent(dpy, win, ctx) == 0:
    glXDestroyContext(dpy, ctx)
    discard xDestroyWindow(dpy, win); discard xFreeColormap(dpy, cmap); discard xCloseDisplay(dpy)
    raise newException(IOError, "glXMakeCurrent failed for OpenGL 3.3 Core GLX context.")
  let swapExt = cast[GlxSwapIntervalExtProc](glXGetProcAddressArb("glXSwapIntervalEXT".cstring))
  if swapExt != nil: swapExt(dpy, win, 1.cint)
  if not hidden: discard xMapWindow(dpy, win); discard xFlush(dpy)
  let xim = xOpenIm(dpy, nil, nil, nil)
  let xic = if xim != nil: xCreateIc(xim, "inputStyle".cstring, XimStyleNothing, "clientWindow".cstring, win, nil) else: nil
  result = X11Platform(
    dpy: dpy, win: win, rootWin: root, cmap: cmap, glxCtx: ctx, visualPtr: savedVis, viDepth: savedDepth,
    xim: xim, xic: xic, atomWmDelete: atomDel,
    atomClipboard: xInternAtom(dpy, "CLIPBOARD".cstring, 0), atomUtf8: xInternAtom(dpy, "UTF8_STRING".cstring, 0),
    atomTargets: xInternAtom(dpy, "TARGETS".cstring, 0), atomXSelProp: xInternAtom(dpy, "SHAPESHIFTER_SEL".cstring, 0),
    atomXdndAware: atomXdndAware, atomXdndEnter: xInternAtom(dpy, "XdndEnter".cstring, 0),
    atomXdndPosition: xInternAtom(dpy, "XdndPosition".cstring, 0), atomXdndStatus: xInternAtom(dpy, "XdndStatus".cstring, 0),
    atomXdndDrop: xInternAtom(dpy, "XdndDrop".cstring, 0), atomXdndFinished: xInternAtom(dpy, "XdndFinished".cstring, 0),
    atomXdndSel: xInternAtom(dpy, "XdndSelection".cstring, 0),
    atomUriList: xInternAtom(dpy, "text/uri-list".cstring, 0),
    atomActionCopy: xInternAtom(dpy, "XdndActionCopy".cstring, 0),
    curArrow: xCreateFontCursor(dpy, XcLeftPtr), curHand: xCreateFontCursor(dpy, XcHand2),
    curIbeam: xCreateFontCursor(dpy, XcXterm), currentCursor: ckDefault,
    winW: pixW, winH: pixH, dpiScale: dpi, lastNs: int64(epochTime() * 1e9)
  )

proc setWindowTitle*(p: X11Platform; title: string) =
  if p != nil and p.dpy != nil:
    discard xStoreName(p.dpy, p.win, title.cstring); discard xFlush(p.dpy)

proc getSizes*(p: X11Platform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
  let s = max(1.0'f32, p.dpiScale)
  result = (logicalW: max(1'i32, int32(round(float32(p.winW) / s))),
            logicalH: max(1'i32, int32(round(float32(p.winH) / s))),
            drawableW: p.winW, drawableH: p.winH)

proc swapBuffers*(p: X11Platform) = glXSwapBuffers(p.dpy, p.win)

proc handleKeyPress(p: X11Platform; kev: var XKeyEv) =
  var buf = newString(64)
  var ks: uint64 = 0'u64; var status: cint = 0
  let n = if p.xic != nil: xutf8LookupString(p.xic, addr kev, buf.cstring, 63, addr ks, addr status)
          else: xLookupString(addr kev, buf.cstring, 63, addr ks, nil)
  var outEv = TextInputEvent(shiftDown: (kev.state and ShiftMask) != 0'u32,
                             ctrlDown: (kev.state and ControlMask) != 0'u32)
  if outEv.ctrlDown and ks <= 0xFF'u64:
    case toLowerAscii(char(uint8(ks)))
    of 'c': outEv.keyAction = kaCopy
    of 'x': outEv.keyAction = kaCut
    of 'v': outEv.keyAction = kaPaste
    of 'a': outEv.keyAction = kaSelectAll
    of 'z': outEv.keyAction = if outEv.shiftDown: kaRedo else: kaUndo
    of 'y': outEv.keyAction = kaRedo
    else: discard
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
  of 0xFFC9'u64:
    p.f12Pressed = true
    return
  else:
    if n > 0 and not outEv.ctrlDown:
      for i in 0 ..< int(n):
        if uint8(buf[i]) >= 32'u8 and uint8(buf[i]) != 127'u8: outEv.textInput.add(buf[i])
  p.keyQueue.add(outEv)

proc dispatchX11Event(p: X11Platform; ev: var XEventRaw; input: var UiInputState; quitReq, redrawn: var bool) =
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

proc pollEvents*(p: X11Platform; timeoutMs: int32; input: var UiInputState; keyEv: var TextInputEvent;
                 dt: var float32; hadInput: var bool): bool =
  ## Event-driven 0% idle sleep over POSIX poll(); delivers queued keystrokes reliably one-by-one.
  input.mouseJustPressed = false; input.mouseJustReleased = false; input.wheelDeltaY = 0.0'f32
  input.wheelDeltaX = 0.0'f32; input.rightMouseDown = false; input.middleMouseDown = false
  keyEv = TextInputEvent(); hadInput = false
  if p.keyHead >= p.keyQueue.len and xPending(p.dpy) == 0:
    var pfd = TPollfd(fd: xConnectionNumber(p.dpy), events: POLLIN)
    discard poll(addr pfd, 1, cint(timeoutMs))
  var quitReq = false; var redrawn = false; var ev: XEventRaw
  while xPending(p.dpy) > 0:
    discard xNextEvent(p.dpy, addr ev)
    dispatchX11Event(p, ev, input, quitReq, redrawn)
  if p.keyHead < p.keyQueue.len:
    keyEv = p.keyQueue[p.keyHead]; inc p.keyHead; redrawn = true
    if p.keyHead >= p.keyQueue.len:
      p.keyQueue.setLen(0); p.keyHead = 0
    elif p.keyHead >= 64:
      p.keyQueue = p.keyQueue[p.keyHead .. ^1]; p.keyHead = 0
  hadInput = redrawn
  let nowNs = int64(epochTime() * 1e9)
  dt = clamp(float32(nowNs - p.lastNs) / 1.0e9'f32, 0.0'f32, 0.1'f32)
  p.lastNs = nowNs; result = not quitReq

proc popDroppedFiles*(p: X11Platform): seq[DropFileEvent] =
  result = p.pendingDrops; p.pendingDrops.setLen(0)

proc popF12Pressed*(p: X11Platform): bool =
  result = p.f12Pressed; p.f12Pressed = false

proc x11CursorGlyph*(kind: CursorKind): cuint =
  ## X11 font-cursor glyph id for CursorKind (0 = cached arrow/hand/ibeam).
  case kind
  of ckDefault, ckPointer, ckText: 0'u32
  of ckResizeEW: 108'u32
  of ckResizeNS: 116'u32
  of ckResizeNWSE: 134'u32
  of ckResizeNESW: 136'u32
  of ckGrab, ckGrabbing, ckMove: 52'u32
  of ckNotAllowed: 92'u32
  of ckWait: 150'u32
  of ckCrosshair: 34'u32

proc x11CursorFor*(p: X11Platform; want: CursorKind): XCursor =
  ## Returns the shared cached X cursor for `want`, creating font cursors at
  ## most once per kind (freed in destroy()). Detached windows reuse this
  ## cache so cursor changes never leak X cursors.
  if p == nil or p.dpy == nil: return 0'u64
  if p.curCache[want] == 0'u64:
    if want == ckDefault: p.curCache[want] = p.curArrow
    elif want == ckPointer: p.curCache[want] = p.curHand
    elif want == ckText: p.curCache[want] = p.curIbeam
    else: p.curCache[want] = xCreateFontCursor(p.dpy, x11CursorGlyph(want))
  result = p.curCache[want]

proc syncCursor*(p: X11Platform; hoveredId: string; nodes: openArray[InteractiveNode]) =
  var want = ckDefault
  if hoveredId.len > 0:
    if p.lastHoverIdx >= 0 and p.lastHoverIdx <= nodes.high and
       nodes[p.lastHoverIdx].id == hoveredId:
      want = nodes[p.lastHoverIdx].cursor
    else:
      p.lastHoverIdx = -1
      for i in 0 .. nodes.high:
        if nodes[i].id == hoveredId:
          p.lastHoverIdx = i; want = nodes[i].cursor; break
  if want != p.currentCursor:
    let cur = x11CursorFor(p, want)
    if cur != 0'u64:
      p.currentCursor = want
      discard xDefineCursor(p.dpy, p.win, cur)

proc syncIme*(p: X11Platform; focusedId: string; nodes: openArray[InteractiveNode]) =
  ## X11 XIM preedit/spot sync is not implemented; capabilities report
  ## canImeSync=false so callers can gate IME-specific UI honestly.
  discard p; discard focusedId; discard nodes

proc destroy*(p: X11Platform) =
  if p == nil or p.dpy == nil: return
  if p.xic != nil: xDestroyIc(p.xic); p.xic = nil
  if p.xim != nil: discard xCloseIm(p.xim); p.xim = nil
  for k in CursorKind:
    let c = p.curCache[k]
    if c != 0'u64 and c != p.curArrow and c != p.curHand and c != p.curIbeam:
      discard xFreeCursor(p.dpy, c)
    p.curCache[k] = 0'u64
  discard xFreeCursor(p.dpy, p.curArrow); discard xFreeCursor(p.dpy, p.curHand); discard xFreeCursor(p.dpy, p.curIbeam)
  discard glXMakeCurrent(p.dpy, 0'u64, nil)
  if p.glxCtx != nil: glXDestroyContext(p.dpy, p.glxCtx)
  if p.auxWin != 0'u64: discard xDestroyWindow(p.dpy, p.auxWin); p.auxWin = 0'u64
  if p.win != 0'u64: discard xDestroyWindow(p.dpy, p.win); p.win = 0'u64
  if p.cmap != 0'u64: discard xFreeColormap(p.dpy, p.cmap)
  discard xCloseDisplay(p.dpy); p.dpy = nil
