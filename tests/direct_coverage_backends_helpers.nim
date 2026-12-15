## Backend helper extracts for tests/test_direct_coverage_backends.nim.

import std/math
import contracts/[geometry, scene_types]
import backends/[gl_loader, native_popup, platform_sdl, popup_math, render_gl_3d,
                 sdl_abi]

proc near*(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc testSdlAndPopups() =
  doAssert SdlInitVideo == 0x00000020'u32 and SdlWindowOpenGl == 0x00000002'u32 and
           SdlWindowBorderless == 0x00000010'u32 and SdlWindowHidden == 0x00000008'u32 and
           SdlWindowResizable == 0x00000020'u32 and SdlWindowAllowHighDpi == 0x00002000'u32 and
           SdlWindowMinimized == 0x00000040'u32 and SdlWindowMaximized == 0x00000080'u32
  doAssert SdlGlContextMajorVersion == 17'i32 and SdlGlContextMinorVersion == 18'i32 and
           SdlGlContextProfileMask == 21'i32 and SdlGlFramebufferSrgbCapable == 23'i32
  doAssert SdlWindowEvent == 0x200'u32 and SdlKeyDown == 0x300'u32 and
           SdlTextInput == 0x303'u32 and SdlMouseButtonDown == 0x401'u32 and
           SdlDropFile == 0x1000'u32 and SdlWindowEvResized == 5'u8 and
           SdlButtonLeft == 1'u8 and SdlkReturn == 13'i32 and SdlkEscape == 27'i32 and
           SdlkHome == ((1'i32 shl 30) or 74'i32) and KmodShift == 0x0003'u16
  var p: SdlPlatform = nil
  setWindowTitle(p, "x")
  setWindowBordered(p, true)
  showWindow(p)
  minimizeWindow(p)
  toggleMaximizeWindow(p)
  doAssert not isMaximized(p)
  moveWindowTo(p, 10, 20)
  doAssert getWindowPosition(p) == (x: 0'i32, y: 0'i32)
  doAssert popDroppedFiles(p).len == 0
  destroy(p)
  var empty = SdlPlatform()
  destroy(empty)
  destroy(empty)
  let ops = makeClipboardOps()
  doAssert ops.getText != nil and ops.setText != nil
  let anchor = Rect(x: 100.0'f32, y: 50.0'f32, w: 200.0'f32, h: 40.0'f32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paTopLeft, offsetX: 4'i32, offsetY: 2'i32)) == (104'i32, 52'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paBottomLeft, offsetX: 4'i32, offsetY: 2'i32)) == (104'i32, 92'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paTopRight, offsetX: 4'i32, offsetY: 2'i32)) == (224'i32, 52'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paBottomRight, offsetX: 4'i32, offsetY: 2'i32)) == (224'i32, 92'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 1'i32,
    anchor: paTopRight)) == (284'i32, 50'i32)
  var pop: NativePopup = nil
  doAssert getPopupSizes(pop) == (logicalW: 1'i32, logicalH: 1'i32,
    drawableW: 1'i32, drawableH: 1'i32)
  doAssert not makeCurrentPopup(pop) and not makeCurrentParent(pop)
  swapPopupBuffers(pop)
  doAssert isPopupDismissed(pop)
  closePopup(pop)
  let emptyPop = NativePopup()
  doAssert isPopupDismissed(emptyPop)


type
  Gl3DLog = ref object
    scissors: seq[array[4, int32]]
    viewports: seq[array[4, int32]]
    clearCol: array[4, float32]
    u1fs: seq[float32]
var gGl3DLog {.threadvar.}: Gl3DLog
proc gfb(t: GlEnum; f: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, f)
proc gCap(c: GlEnum) {.cdecl, gcsafe, raises: [].} = discard c
proc gScissor(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.scissors.add([int32(x), int32(y), int32(w), int32(h)])
proc gViewport(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.viewports.add([int32(x), int32(y), int32(w), int32(h)])
proc gClearColor(r, gg, b, a: GlFloat) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.clearCol = [r, gg, b, a]
proc gClear(m: GlBitfield) {.cdecl, gcsafe, raises: [].} = discard m
proc gUid(a: GlUint) {.cdecl, gcsafe, raises: [].} = discard a
proc gU1f(l: GlInt; v: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard l
  gGl3DLog.u1fs.add(v)
proc gU3f(l: GlInt; x, y, z: GlFloat) {.cdecl, gcsafe, raises: [].} = discard (l, x, y, z)
proc gU4f(l: GlInt; x, y, z, w: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (l, x, y, z, w)
proc gU1i(l: GlInt; v: GlInt) {.cdecl, gcsafe, raises: [].} = discard (l, v)
proc gUmat(l: GlInt; n: GlSizei; tr: GlBool; p: ptr GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (l, n, tr, p)
proc gGenFb(n: GlSizei; p: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  discard n
  if p != nil: p[] = 7'u32
proc gGenRb(n: GlSizei; p: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  discard n
  if p != nil: p[] = 8'u32
proc gRbStorage(t: GlEnum; s: GlSizei; f: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  discard (t, s, f, w, h)
proc gFbRb(t, a, rbt: GlEnum; rb: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, a, rbt, rb)
proc gCheckFb(t: GlEnum): GlEnum {.cdecl, gcsafe, raises: [].} =
  discard t
  0'u32
proc gBindRb(t: GlEnum; rb: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, rb)
proc gPoly(t, m: GlEnum) {.cdecl, gcsafe, raises: [].} = discard (t, m)
proc gActive(t: GlEnum) {.cdecl, gcsafe, raises: [].} = discard t
proc gBindTex(t: GlEnum; tex: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, tex)
proc testRenderGl3dWithMockGl() =
  gGl3DLog = Gl3DLog()
  let fake = GlProcs(bindFramebuffer: gfb, enable: gCap, disable: gCap,
    scissor: gScissor, viewport: gViewport, clearColor: gClearColor, clear: gClear,
    useProgram: gUid, uniform1f: gU1f, uniform3f: gU3f, uniform4f: gU4f,
    uniform1i: gU1i, uniformMatrix4fv: gUmat, bindVertexArray: gUid,
    polygonMode: gPoly, activeTexture: gActive, bindTexture: gBindTex,
    genFramebuffers: gGenFb, deleteFramebuffers: gGenFb, genRenderbuffers: gGenRb,
    deleteRenderbuffers: gGenRb, bindRenderbuffer: gBindRb,
    renderbufferStorageMultisample: gRbStorage, framebufferRenderbuffer: gFbRb,
    checkFramebufferStatus: gCheckFb)
  let r = Gl3DRenderer(gl: fake)
  let frame = Scene3DFrame(clearColor: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8),
    light: Light3D(dx: 0.0'f32, dy: -1.0'f32, dz: 0.0'f32,
      color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.0'f32),
    ambientColor: Color(r: 10'u8, g: 10'u8, b: 10'u8, a: 255'u8))
  renderScene3D(nil, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32))
  doAssert gGl3DLog.scissors.len == 0
  renderScene3D(r, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32))
  doAssert gGl3DLog.scissors.len == 1 and
           gGl3DLog.scissors[0] == [20'i32, 100'i32, 100'i32, 60'i32]
  doAssert gGl3DLog.viewports.len == 2 and
           gGl3DLog.viewports[0] == [20'i32, 100'i32, 100'i32, 60'i32] and
           gGl3DLog.viewports[1] == [0'i32, 0'i32, 400'i32, 200'i32]
  doAssert gGl3DLog.clearCol[0] == 1.0'f32 and gGl3DLog.clearCol[3] == 1.0'f32
  doAssert gGl3DLog.u1fs.len > 0 and gGl3DLog.u1fs[0] == 0.0'f32
  gGl3DLog = Gl3DLog()
  let grayFrame = Scene3DFrame(clearColor: Color(r: 128'u8, g: 128'u8, b: 128'u8, a: 255'u8))
  renderScene3D(r, grayFrame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32), linearOn = true)
  doAssert near(gGl3DLog.clearCol[0], 0.2158'f32) and
           gGl3DLog.u1fs.len > 0 and gGl3DLog.u1fs[0] == 1.0'f32
  gGl3DLog = Gl3DLog()
  renderScene3D(r, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 1.0'f32, h: 1.0'f32))
  doAssert gGl3DLog.scissors.len == 0 and gGl3DLog.viewports.len == 0
  render_gl_3d.destroy(nil)
  let emptyGl = Gl3DRenderer()
  render_gl_3d.destroy(emptyGl)

proc runDirectCoverageBackendsExtras*() =
  testSdlAndPopups()
  testRenderGl3dWithMockGl()
