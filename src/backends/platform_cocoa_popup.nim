## Native macOS NSPanel Popup Surface sharing NSOpenGLContext (Layer 3 backends).

when defined(macosx):
  import std/math
  import contracts/os_types
  import ./[cocoa_abi, platform_cocoa, popup_math]

  type
    CocoaPopup* = ref object
      parent*: CocoaPlatform
      nsPanel, nsView, glCtx: ObcId
      winW*, winH*: int32
      dismissed*: bool

  proc openCocoaPopup*(p: CocoaPlatform; spec: NativePopupSpec): CocoaPopup =
    if p == nil or p.nsWin == nil or p.glCtx == nil: return nil
    let lw = max(16'i32, spec.width)
    let lh = max(16'i32, spec.height)
    let (ox, oy) = computePopupOrigin(spec)
    let parentFrame = objcMsgGetRect(p.nsWin, selRegisterName("frame".cstring))
    let contentRect = objcMsgGetRect(p.nsView, selRegisterName("bounds".cstring))
    let cocoaX = parentFrame.origin.x + float64(ox)
    let cocoaY = parentFrame.origin.y + contentRect.size.h - float64(oy + lh)
    let rect = NSRect(origin: NSPoint(x: cocoaX, y: cocoaY),
                      size: NSSize(w: float64(lw), h: float64(lh)))
    let panelAlloc = objcMsg0(objcGetClass("NSPanel".cstring), selRegisterName("alloc".cstring))
    let panel = objcMsgWinInit(panelAlloc, selRegisterName("initWithContentRect:styleMask:backing:defer:".cstring),
                               rect, NsPanelPopupMask, 2'u64, 0'u8)
    if panel == nil: return nil
    discard objcMsg1U64(panel, selRegisterName("setLevel:".cstring), 101'u64) # NSPopUpMenuWindowLevel
    discard objcMsg1U64(panel, selRegisterName("setHasShadow:".cstring), 1'u64)
    let view = objcMsg0(panel, selRegisterName("contentView".cstring))
    if view == nil:
      discard objcMsg0(panel, selRegisterName("close".cstring)); return nil
    discard objcMsg1U64(view, selRegisterName("setWantsBestResolutionOpenGLSurface:".cstring), 1'u64)
    var pAttrs = [99'u32, 0x3200'u32, 73'u32, 12'u32, 8'u32, 8'u32, 11'u32, 8'u32, 5'u32, 0'u32]
    let pfAlloc = objcMsg0(objcGetClass("NSOpenGLPixelFormat".cstring), selRegisterName("alloc".cstring))
    let pf = objcMsg1Ptr(pfAlloc, selRegisterName("initWithAttributes:".cstring), addr pAttrs[0])
    let ctxAlloc = objcMsg0(objcGetClass("NSOpenGLContext".cstring), selRegisterName("alloc".cstring))
    let glCtx = objcMsg2Ptr(ctxAlloc, selRegisterName("initWithFormat:shareContext:".cstring), pf, p.glCtx)
    if glCtx == nil:
      discard objcMsg0(panel, selRegisterName("close".cstring)); return nil
    discard objcMsg1Ptr(glCtx, selRegisterName("setView:".cstring), view)
    discard objcMsg1Ptr(panel, selRegisterName("orderFront:".cstring), nil)
    result = CocoaPopup(parent: p, nsPanel: panel, nsView: view, glCtx: glCtx, winW: lw, winH: lh, dismissed: false)

  proc getCocoaPopupSizes*(pop: CocoaPopup): tuple[logicalW, logicalH, drawableW, drawableH: int32] =
    if pop == nil or pop.parent == nil: return (1'i32, 1'i32, 1'i32, 1'i32)
    let s = max(1.0'f32, pop.parent.dpiScale)
    (pop.winW, pop.winH, max(1'i32, int32(round(float32(pop.winW) * s))), max(1'i32, int32(round(float32(pop.winH) * s))))

  proc makeCurrentCocoaPopup*(pop: CocoaPopup): bool =
    if pop == nil or pop.glCtx == nil: return false
    discard objcMsg0(pop.glCtx, selRegisterName("makeCurrentContext".cstring))
    true

  proc makeCurrentCocoaMain*(pop: CocoaPopup): bool =
    if pop == nil or pop.parent == nil or pop.parent.glCtx == nil: return false
    discard objcMsg0(pop.parent.glCtx, selRegisterName("makeCurrentContext".cstring))
    true

  proc swapCocoaPopupBuffers*(pop: CocoaPopup) =
    if pop == nil or pop.glCtx == nil: return
    discard objcMsg0(pop.glCtx, selRegisterName("flushBuffer".cstring))

  proc closeCocoaPopup*(pop: CocoaPopup) =
    if pop == nil or pop.nsPanel == nil: return
    if pop.parent != nil and pop.parent.glCtx != nil:
      discard objcMsg0(pop.parent.glCtx, selRegisterName("makeCurrentContext".cstring))
    discard objcMsg0(pop.nsPanel, selRegisterName("close".cstring))
    pop.nsPanel = nil; pop.glCtx = nil; pop.dismissed = true
