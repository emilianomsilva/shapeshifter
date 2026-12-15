## Pure-Nim Clean-Room macOS Cocoa / AppKit + OpenGL 3.2+ Core OS Window (ZERO SDL2).
## Layer 3 (backends): imports contracts/*, cocoa_abi, and std/* ONLY.

when defined(macosx):
  import std/[dynlib, math, times]
  import contracts/[events, i18n_types, nodes, style]
  import ./cocoa_abi

  type
    CocoaPlatform* = ref object
      nsApp*, nsWin*, nsView*, glCtx*: ObcId
      dpiScale*: float32
      closed*, f12Pressed*, mouseDown*, wasVisible*: bool
      lastNs: int64
      curKind: CursorKind
      lastHoverIdx: int
      keyQueue*: seq[TextInputEvent]
      keyHead: int

  var cachedGlLib: LibHandle
  proc cocoaGlGetProc*(name: cstring): pointer {.cdecl.} =
    # Load the OpenGL framework once and keep the handle: returned symbol
    # pointers must stay valid for the process lifetime.
    if cachedGlLib == nil:
      cachedGlLib = loadLib(NsGlFw)
    if cachedGlLib != nil:
      return cachedGlLib.symAddr(name)
    nil

  proc nsString(s: string): ObcId =
    objcMsg1Ptr(objcGetClass("NSString".cstring), selRegisterName("stringWithUTF8String:".cstring), s.cstring)

  proc initCocoaPlatform*(title: string; width, height, minW, minH: int32; hidden = false): CocoaPlatform =
    discard loadLib(CocoaFw); discard loadLib(NsGlFw)
    let app = objcMsg0(objcGetClass("NSApplication".cstring), selRegisterName("sharedApplication".cstring))
    discard objcMsg1U64(app, selRegisterName("setActivationPolicy:".cstring), 0'u64)
    let rect = NSRect(origin: NSPoint(x: 100.0, y: 100.0), size: NSSize(w: float64(width), h: float64(height)))
    let winAlloc = objcMsg0(objcGetClass("NSWindow".cstring), selRegisterName("alloc".cstring))
    let win = objcMsgWinInit(winAlloc, selRegisterName("initWithContentRect:styleMask:backing:defer:".cstring),
                             rect, NsWindowMask, 2'u64, 0'u8)
    discard objcMsg1Ptr(win, selRegisterName("setTitle:".cstring), nsString(title))
    discard objcMsgSize(win, selRegisterName("setMinSize:".cstring), NSSize(w: float64(minW), h: float64(minH)))
    let view = objcMsg0(win, selRegisterName("contentView".cstring))
    if win == nil or view == nil:
      raise newException(IOError, "Cocoa NSWindow/contentView creation failed.")
    discard objcMsg1U64(view, selRegisterName("setWantsBestResolutionOpenGLSurface:".cstring), 1'u64)
    let pAttrs = CocoaPixelFormatAttrs
    let pfAlloc = objcMsg0(objcGetClass("NSOpenGLPixelFormat".cstring), selRegisterName("alloc".cstring))
    let pf = objcMsg1Ptr(pfAlloc, selRegisterName("initWithAttributes:".cstring), unsafeAddr pAttrs[0])
    if pf == nil:
      raise newException(IOError, "Cocoa NSOpenGLPixelFormat creation failed.")
    let ctxAlloc = objcMsg0(objcGetClass("NSOpenGLContext".cstring), selRegisterName("alloc".cstring))
    let glCtx = objcMsg2Ptr(ctxAlloc, selRegisterName("initWithFormat:shareContext:".cstring), pf, nil)
    if glCtx == nil:
      raise newException(IOError, "Cocoa OpenGL 3.2+ context creation failed.")
    discard objcMsg1Ptr(glCtx, selRegisterName("setView:".cstring), view)
    ## AUDIT Tier 3: enable VSync (was never set — tearing + busy flushBuffer).
    discard objcMsg1U64(glCtx, selRegisterName("setSwapInterval:".cstring), 1'u64)
    discard objcMsg0(glCtx, selRegisterName("makeCurrentContext".cstring))
    if not hidden:
      discard objcMsg1Ptr(win, selRegisterName("makeKeyAndOrderFront:".cstring), nil)
      discard objcMsg1U64(app, selRegisterName("activateIgnoringOtherApps:".cstring), 1'u64)
    let sc = clamp(float32(objcMsgGetF64(win, selRegisterName("backingScaleFactor".cstring))), 1.0'f32, 4.0'f32)
    result = CocoaPlatform(
      nsApp: app, nsWin: win, nsView: view, glCtx: glCtx,
      dpiScale: sc, lastNs: int64(epochTime() * 1e9)
    )

  proc getSizes*(p: CocoaPlatform): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
    p.dpiScale = clamp(float32(objcMsgGetF64(p.nsWin, selRegisterName("backingScaleFactor".cstring))), 1.0'f32, 4.0'f32)
    discard objcMsg0(p.glCtx, selRegisterName("update".cstring))
    let bounds = objcMsgGetRect(p.nsView, selRegisterName("bounds".cstring))
    let lw = max(1'i32, int32(round(bounds.size.w))); let lh = max(1'i32, int32(round(bounds.size.h)))
    let s = max(1.0'f32, p.dpiScale)
    (lw, lh, max(1'i32, int32(round(float32(lw) * s))), max(1'i32, int32(round(float32(lh) * s))))

  proc swapBuffers*(p: CocoaPlatform) = discard objcMsg0(p.glCtx, selRegisterName("flushBuffer".cstring))
  proc setWindowTitle*(p: CocoaPlatform; title: string) =
    discard objcMsg1Ptr(p.nsWin, selRegisterName("setTitle:".cstring), nsString(title))
  proc popF12Pressed*(p: CocoaPlatform): bool = (result = p.f12Pressed; p.f12Pressed = false)

  proc makeCocoaClipboardOps*(p: CocoaPlatform): ClipboardOps =
    discard p
    ClipboardOps(
      getText: proc (): string {.gcsafe, raises: [].} =
        let pb = objcMsg0(objcGetClass("NSPasteboard".cstring), selRegisterName("generalPasteboard".cstring))
        let ns = objcMsg1Ptr(pb, selRegisterName("stringForType:".cstring), nsString("public.utf8-plain-text"))
        if ns == nil: return ""
        let c = objcMsgGetCstr(ns, selRegisterName("UTF8String".cstring))
        if c != nil: $c else: "",
      setText: proc (t: string) {.gcsafe, raises: [].} =
        let pb = objcMsg0(objcGetClass("NSPasteboard".cstring), selRegisterName("generalPasteboard".cstring))
        discard objcMsg0(pb, selRegisterName("clearContents".cstring))
        discard objcMsg2U64(pb, selRegisterName("setString:forType:".cstring),
                            cast[uint64](nsString(t)), cast[uint64](nsString("public.utf8-plain-text")))
    )

  proc pollEvents*(p: CocoaPlatform; timeoutMs: int32; input: var UiInputState;
                   keyEv: var TextInputEvent; dt: var float32; hadInput: var bool): bool =
    input.mouseJustPressed = false; input.mouseJustReleased = false; input.wheelDeltaY = 0.0'f32
    input.wheelDeltaX = 0.0'f32; input.rightMouseDown = false; input.middleMouseDown = false
    keyEv = TextInputEvent(); hadInput = false
    let pool = objcMsg0(objcMsg0(objcGetClass("NSAutoreleasePool".cstring), selRegisterName("alloc".cstring)), selRegisterName("init".cstring))
    var until = objcMsg1F64(objcGetClass("NSDate".cstring), selRegisterName("dateWithTimeIntervalSinceNow:".cstring),
                            float64(max(0'i32, timeoutMs)) / 1000.0)
    ## AUDIT IMP-09a: `untilDate: nil` means "block forever" in AppKit, so the
    ## poll must never pass nil after the first event. Subsequent iterations
    ## use a zero-interval date: already-queued events are drained without
    ## blocking, and an empty queue returns nil immediately.
    let drainUntil = objcMsg1F64(objcGetClass("NSDate".cstring),
                                 selRegisterName("dateWithTimeIntervalSinceNow:".cstring), 0.0)
    # Recreated per poll inside this call's autorelease pool: storing an
    # autoreleased NSString across pool drains would dangle.
    let mode = nsString("kCFRunLoopDefaultMode")
    while true:
      let ev = objcMsgNextEvent(p.nsApp, selRegisterName("nextEventMatchingMask:untilDate:inMode:dequeue:".cstring),
                                0xFFFFFFFFFFFFFFFF'u64, until, mode, 1'u8)
      until = drainUntil
      if ev == nil: break
      hadInput = true
      let et = objcMsgGetU64(ev, selRegisterName("type".cstring))
      let loc = objcMsgGetPt(ev, selRegisterName("locationInWindow".cstring))
      let bounds = objcMsgGetRect(p.nsView, selRegisterName("bounds".cstring))
      input.mouseX = float32(loc.x); input.mouseY = float32(bounds.size.h - loc.y)
      if et == 1'u64: input.mouseDown = true; input.mouseJustPressed = true
      elif et == 2'u64: input.mouseDown = false; input.mouseJustReleased = true
      elif et == 3'u64: input.rightMouseDown = true ## NSRightMouseDown
      elif et == 4'u64: input.rightMouseDown = false ## NSRightMouseUp
      elif et == 25'u64: ## NSOtherMouseDown (button 0 = middle)
        if objcMsgGetU64(ev, selRegisterName("buttonNumber".cstring)) == 0'u64:
          input.middleMouseDown = true
      elif et == 26'u64: ## NSOtherMouseUp
        if objcMsgGetU64(ev, selRegisterName("buttonNumber".cstring)) == 0'u64:
          input.middleMouseDown = false
      elif et == 6'u64: ## NSLeftMouseDragged
        input.mouseDown = true
      elif et == 7'u64: ## NSRightMouseDragged
        input.rightMouseDown = true
      elif et == 27'u64: ## NSOtherMouseDragged
        if objcMsgGetU64(ev, selRegisterName("buttonNumber".cstring)) == 0'u64:
          input.middleMouseDown = true
      elif et == 22'u64:
        let rawDy = float32(objcMsgGetF64(ev, selRegisterName("scrollingDeltaY".cstring)))
        let rawDx = float32(objcMsgGetF64(ev, selRegisterName("scrollingDeltaX".cstring)))
        let precise = objcMsgGetU8(ev, selRegisterName("hasPreciseScrollingDeltas".cstring)) != 0'u8
        input.wheelDeltaY += (if precise: rawDy / 12.0'f32 else: rawDy)
        input.wheelDeltaX += (if precise: rawDx / 12.0'f32 else: rawDx)
      elif et == 10'u64: # KeyDown
        let mods = objcMsgGetU64(ev, selRegisterName("modifierFlags".cstring))
        let vk = objcMsgGetU16(ev, selRegisterName("keyCode".cstring))
        if vk == 0x6F'u16: p.f12Pressed = true
        else:
          let cmd = (mods and (1'u64 shl 20)) != 0'u64; let sh = (mods and (1'u64 shl 17)) != 0'u64
          var k = TextInputEvent(shiftDown: sh, ctrlDown: cmd, keyAction: mapMacKeyCode(vk, cmd, sh))
          if k.keyAction == kaNone and not cmd:
            let chObj = objcMsg0(ev, selRegisterName("characters".cstring))
            if chObj != nil:
              let cs = objcMsgGetCstr(chObj, selRegisterName("UTF8String".cstring))
              if cs != nil: k.textInput = $cs
          p.keyQueue.add(k)
      discard objcMsg1Ptr(p.nsApp, selRegisterName("sendEvent:".cstring), ev)
    if p.keyHead < p.keyQueue.len:
      keyEv = p.keyQueue[p.keyHead]; inc p.keyHead; hadInput = true
      if p.keyHead >= p.keyQueue.len:
        p.keyQueue.setLen(0); p.keyHead = 0
      elif p.keyHead >= 64:
        p.keyQueue = p.keyQueue[p.keyHead .. ^1]; p.keyHead = 0
    ## Hidden-start windows (hidden=true) must not look like user closes; only
    ## a window that was visible and then vanished (not minimized/app-hidden) closes.
    if objcMsgGetU8(p.nsWin, selRegisterName("isVisible".cstring)) != 0'u8:
      p.wasVisible = true
    elif p.wasVisible and
         objcMsgGetU8(p.nsWin, selRegisterName("isMiniaturized".cstring)) == 0'u8 and
         objcMsgGetU8(p.nsApp, selRegisterName("isHidden".cstring)) == 0'u8:
      p.closed = true
    discard objcMsg0(pool, selRegisterName("drain".cstring))
    let nowNs = int64(epochTime() * 1e9)
    dt = clamp(float32(nowNs - p.lastNs) / 1.0e9'f32, 0.0'f32, 0.1'f32); p.lastNs = nowNs
    result = not p.closed

  proc setWindowMaximized*(p: CocoaPlatform; on: bool) =
    if p == nil or p.nsWin == nil: return
    let zoomed = objcMsgGetU8(p.nsWin, selRegisterName("isZoomed".cstring)) != 0'u8
    if zoomed != on:
      discard objcMsg1Ptr(p.nsWin, selRegisterName("zoom:".cstring), nil)

  proc setWindowFullscreen*(p: CocoaPlatform; on: bool) =
    if p == nil or p.nsWin == nil: return
    let mask = objcMsgGetU64(p.nsWin, selRegisterName("styleMask".cstring))
    let full = (mask and (1'u64 shl 14)) != 0'u64 # NSWindowStyleMaskFullScreen
    if full != on:
      discard objcMsg1Ptr(p.nsWin, selRegisterName("toggleFullScreen:".cstring), nil)

  proc minimizeWindow*(p: CocoaPlatform) =
    if p == nil or p.nsWin == nil: return
    discard objcMsg1Ptr(p.nsWin, selRegisterName("miniaturize:".cstring), nil)

  proc syncCursor*(p: CocoaPlatform; hoveredId: string; nodes: openArray[InteractiveNode]) =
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
    if want != p.curKind:
      p.curKind = want
      let cls = objcGetClass("NSCursor".cstring)
      let sel = case want
                of ckDefault: "arrowCursor"
                of ckPointer: "pointingHandCursor"
                of ckText: "IBeamCursor"
                of ckResizeEW: "resizeLeftRightCursor"
                of ckResizeNS: "resizeUpDownCursor"
                of ckResizeNWSE: "resizeLeftDownCursor"
                of ckResizeNESW: "resizeLeftUpCursor"
                of ckGrab, ckMove: "openHandCursor"
                of ckGrabbing: "closedHandCursor"
                of ckNotAllowed: "operationNotAllowedCursor"
                of ckWait: "arrowCursor"
                of ckCrosshair: "crosshairCursor"
      discard objcMsg0(objcMsg0(cls, selRegisterName(sel.cstring)), selRegisterName("set".cstring))

  proc destroy*(p: CocoaPlatform) =
    if p == nil or p.nsWin == nil: return
    discard objcMsg0(objcGetClass("NSOpenGLContext".cstring), selRegisterName("clearCurrentContext".cstring))
    discard objcMsg0(p.nsWin, selRegisterName("close".cstring))
    p.nsWin = nil

  proc describeCocoaBackend*(): string =
    let hasApp = objcGetClass("NSApplication".cstring) != nil
    "macOS Cocoa Pure-Nim Backend (NSApplication=" & $hasApp & ", NSOpenGLContext Core, NSPasteboard)"
else:
  proc describeCocoaBackend*(): string =
    "macOS Cocoa Pure-Nim Backend target (libobjc + AppKit NSWindow/NSOpenGL/NSPasteboard, active when compiled for macOS)"
