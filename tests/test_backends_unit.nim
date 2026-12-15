## Headless unit tests for src/backends/font_stb.nim and render_gl.intersectRect.
## Requires zero GPU or SDL2 window.

import std/[os, strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, nodes, style]
import backends/[font_stb, gl_loader, gl_shaders, gl_shaders3d, platform_common, platform_sdl,
                 render_gl, render_gl_images, render_gl_layer, render_gl_types, uri_list,
                 visual_math]

const
  EmbeddedInterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testFontStbHeadless() =
  var uploads = 0
  var clears = 0
  var expectedBpp = 1 ## Phase 1/4: LCD engines upload RGBA (4ch) glyphs
  let onUpload: GlyphUploadProc = proc (x, y, w, h: int32;
                                        pixels: openArray[uint8]) {.gcsafe, raises: [].} =
    discard x; discard y
    doAssert w > 0'i32 and h > 0'i32
    doAssert pixels.len == int(w * h) * expectedBpp
    inc uploads
  let onClear: AtlasClearProc = proc (y, h: int32) {.gcsafe, raises: [].} =
    discard y; discard h
    inc clears

  let eng = initFontEngine(EmbeddedInterRegular, "", onUpload, onClear)
  expectedBpp = if eng.lcdMode: 4 else: 1
  let measure = eng.makeTextMeasurer()

  doAssert measure("", 16.0'f32, 400'i32) == 0.0'f32
  let wAcao = measure("ação", 16.0'f32, 400'i32)
  let wAca = measure("açã", 16.0'f32, 400'i32)
  let wEuro = measure("€100", 16.0'f32, 400'i32)
  doAssert wAcao > wAca and wAca > 0.0'f32
  doAssert wEuro > 0.0'f32

  let metrics = eng.getVerticalMetrics(16.0'f32, 400'i32)
  doAssert metrics.ascent > 0.0'f32 and metrics.descent < 0.0'f32

  # Rasterize multi-byte UTF-8 glyphs and verify caching
  for r in runes("ação coração über €100"):
    let g = eng.ensureGlyph(int32(r), 16.0'f32, 400'i32, 1.5'f32)
    if int32(r) != ord(' '):
      doAssert g.bmpW > 0'i32 and g.bmpH > 0'i32
      doAssert g.u0 >= 0.0'f32 and g.u1 <= 1.0'f32 and g.u1 > g.u0
      doAssert g.v0 >= 0.0'f32 and g.v1 <= 1.0'f32 and g.v1 > g.v0
  let countAfterFirst = eng.cachedGlyphCount()
  let uploadsAfterFirst = uploads
  discard eng.ensureGlyph(int32(Rune(0x00E7)), 16.0'f32, 400'i32, 1.5'f32) # 'ç' cache hit
  doAssert eng.cachedGlyphCount() == countAfterFirst
  doAssert uploads == uploadsAfterFirst

  # Stress shelf-packing until 2048x2048 4K-ready atlas overflows and resets cleanly
  for px in [160.0'f32, 200.0'f32, 240.0'f32, 280.0'f32, 320.0'f32, 360.0'f32]:
    for code in 0x0041'i32 .. 0x007A'i32:
      discard eng.ensureGlyph(code, px, 700'i32, 1.0'f32)
  doAssert clears >= 1, "Expected atlas reset on shelf overflow"

proc testFontMonoMeasurerFallback() =
  ## Mono plumbing (ADR-018): with no mono bytes loaded, mono=true measures
  ## through the regular face (graceful fallback) and never adds the
  ## synthetic-bold extra, mirroring ensureGlyph's mono synth-bold suppression.
  let engNoMono = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  doAssert not engNoMono.hasMono
  let m = engNoMono.makeTextMeasurer()
  doAssert m("", 16.0'f32, 400'i32, mono = true) == 0.0'f32
  doAssert m("ill", 16.0'f32, 400'i32, mono = true) == m("ill", 16.0'f32, 400'i32)
  doAssert m("ação", 16.0'f32, 400'i32, mono = true) == m("ação", 16.0'f32, 400'i32)
  doAssert m("ill", 16.0'f32, 700'i32, mono = true) == m("ill", 16.0'f32, 400'i32)
  doAssert m("ill", 16.0'f32, 700'i32) > m("ill", 16.0'f32, 400'i32)
  ## With mono bytes loaded (same face bytes here), the mono branch is taken
  ## and agrees with that face's advances; bold+mono stays that face (no synth).
  let engMono = initFontEngine(EmbeddedInterRegular, "", nil, nil,
                               monoFontBytes = EmbeddedInterRegular)
  doAssert engMono.hasMono
  let mm = engMono.makeTextMeasurer()
  doAssert mm("ill", 16.0'f32, 400'i32, mono = true) == mm("ill", 16.0'f32, 400'i32)
  doAssert mm("ill", 16.0'f32, 700'i32, mono = true) == mm("ill", 16.0'f32, 400'i32)

proc testIntersectRect() =
  let a = Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 80.0'f32)
  let b = Rect(x: 50.0'f32, y: 40.0'f32, w: 100.0'f32, h: 80.0'f32)
  let c = intersectRect(a, b)
  doAssert c.x == 50.0'f32 and c.y == 40.0'f32 and c.w == 60.0'f32 and c.h == 60.0'f32
  let disjoint = intersectRect(a, Rect(x: 300.0'f32, y: 300.0'f32, w: 20.0'f32, h: 20.0'f32))
  doAssert disjoint.w == 0.0'f32 and disjoint.h == 0.0'f32

# --- Fake-GL link cleanup pin (post-audit): partial link failure deletes
# --- programs already linked, via gl_loader.linkPrograms.
type FakeGlState = ref object
  nextShader: int
  nextProg: int
  shaderChecks: int
  deletedProgs: seq[GlUint]
var gFakeGl {.threadvar.}: FakeGlState

proc fakeCreateShader(kind: GlEnum): GlUint {.cdecl, gcsafe, raises: [].} =
  discard kind
  inc gFakeGl.nextShader
  result = GlUint(gFakeGl.nextShader)
proc fakeNoop1(s: GlUint) {.cdecl, gcsafe, raises: [].} = discard s
proc fakeShaderSource(s: GlUint; count: GlSizei; strings: ptr cstring; lengths: ptr GlInt) {.cdecl, gcsafe, raises: [].} =
  discard (s, count, strings, lengths)
proc fakeGetShaderiv(s: GlUint; pname: GlEnum; params: ptr GlInt) {.cdecl, gcsafe, raises: [].} =
  discard (s, pname)
  inc gFakeGl.shaderChecks
  params[] = if gFakeGl.shaderChecks >= 3: 0'i32 else: 1'i32 # 3rd shader (2nd program) fails
proc fakeGetShaderInfoLog(s: GlUint; maxLen: GlSizei; len: ptr GlSizei; buf: cstring) {.cdecl, gcsafe, raises: [].} =
  discard (s, maxLen, buf)
  len[] = 0
proc fakeCreateProgram(): GlUint {.cdecl, gcsafe, raises: [].} =
  inc gFakeGl.nextProg
  result = GlUint(100 + gFakeGl.nextProg)
proc fakeAttachShader(p, s: GlUint) {.cdecl, gcsafe, raises: [].} = discard (p, s)
proc fakeGetProgramiv(p: GlUint; pname: GlEnum; params: ptr GlInt) {.cdecl, gcsafe, raises: [].} =
  discard (p, pname)
  params[] = 1
proc fakeGetProgramInfoLog(p: GlUint; maxLen: GlSizei; len: ptr GlSizei; buf: cstring) {.cdecl, gcsafe, raises: [].} =
  discard (p, maxLen, buf)
  len[] = 0
proc fakeDeleteProgram(p: GlUint) {.cdecl, gcsafe, raises: [].} =
  gFakeGl.deletedProgs.add(p)

proc testLinkProgramsCleanupOnFailure() =
  gFakeGl = FakeGlState(nextShader: 0, nextProg: 0, shaderChecks: 0, deletedProgs: @[])
  let fake = GlProcs(
    createShader: fakeCreateShader,
    shaderSource: fakeShaderSource,
    compileShader: fakeNoop1,
    getShaderiv: fakeGetShaderiv,
    getShaderInfoLog: fakeGetShaderInfoLog,
    deleteShader: fakeNoop1,
    createProgram: fakeCreateProgram,
    attachShader: fakeAttachShader,
    linkProgram: fakeNoop1,
    getProgramiv: fakeGetProgramiv,
    getProgramInfoLog: fakeGetProgramInfoLog,
    deleteProgram: fakeDeleteProgram)
  var raised = false
  try:
    discard fake.linkPrograms([("vs1", "fs1"), ("vs2bad", "fs2")])
  except IOError:
    raised = true
  doAssert raised, "second program's shader failure must raise IOError"
  doAssert gFakeGl.deletedProgs.len == 1 and gFakeGl.deletedProgs[0] == 101'u32,
    "first linked program must be deleted on partial failure, deleted=" & $gFakeGl.deletedProgs

proc testSrgbLinearHelpers() =
  doAssert srgbToLinear(0.0'f32) == 0.0'f32
  doAssert abs(srgbToLinear(1.0'f32) - 1.0'f32) < 0.0001'f32
  doAssert abs(srgbToLinear(0.5'f32) - 0.214041'f32) < 0.001'f32
  doAssert srgbToLinear(64.0'f32 / 255.0'f32) < 0.06'f32
  let lc = linearColorF4(Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 128'u8))
  doAssert lc[0] == 1.0'f32 and lc[1] == 0.0'f32 and lc[2] == 0.0'f32
  doAssert abs(lc[3] - 128.0'f32 / 255.0'f32) < 0.0001'f32

# --- BE-05/BE-06 mock-GL ordering pin: 2D main -> 3D target -> overlay ->
# --- one final encode blit (no blit from overlay that can erase 3D).
type GlCallLog = ref object
  binds: seq[GlUint]
  draws: int
  lastProg: GlUint
  lastClear: array[4, float32]
  encode: float32
var gGlLog {.threadvar.}: GlCallLog

proc mockBindFramebuffer(target: GlEnum; framebuffer: GlUint) {.cdecl, gcsafe, raises: [].} =
  discard target
  gGlLog.binds.add(framebuffer)
proc mockViewport(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  discard (x, y, w, h)
proc mockEnableOrDisable(cap: GlEnum) {.cdecl, gcsafe, raises: [].} = discard cap
proc mockBlendFunc(sfactor, dfactor: GlEnum) {.cdecl, gcsafe, raises: [].} =
  discard (sfactor, dfactor)
proc mockClearColor(r, g, b, a: GlFloat) {.cdecl, gcsafe, raises: [].} =
  gGlLog.lastClear = [r, g, b, a]
proc mockClear(mask: GlBitfield) {.cdecl, gcsafe, raises: [].} = discard mask
proc mockScissor(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  discard (x, y, w, h)
proc mockUseProgram(prog: GlUint) {.cdecl, gcsafe, raises: [].} =
  gGlLog.lastProg = prog
proc mockUniform1f(loc: GlInt; v0: GlFloat) {.cdecl, gcsafe, raises: [].} =
  if loc == 7'i32: gGlLog.encode = v0
proc mockUniform1i(loc: GlInt; v0: GlInt) {.cdecl, gcsafe, raises: [].} =
  discard (loc, v0)
proc mockUniform2f(loc: GlInt; v0, v1: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (loc, v0, v1)
proc mockActiveTexture(texture: GlEnum) {.cdecl, gcsafe, raises: [].} = discard texture
proc mockBindTexture(target: GlEnum; texture: GlUint) {.cdecl, gcsafe, raises: [].} =
  discard (target, texture)
proc mockBindVertexArray(arr: GlUint) {.cdecl, gcsafe, raises: [].} = discard arr
proc mockBindBuffer(target: GlEnum; buffer: GlUint) {.cdecl, gcsafe, raises: [].} =
  discard (target, buffer)
proc mockBufferData(target: GlEnum; size: GlSizeiPtr; data: pointer;
                    usage: GlEnum) {.cdecl, gcsafe, raises: [].} =
  discard (target, size, data, usage)
proc mockDrawArrays(mode: GlEnum; first: GlInt; count: GlSizei) {.cdecl, gcsafe, raises: [].} =
  discard (mode, first, count)
  inc gGlLog.draws

proc makeMockGlProcs(): GlProcs =
  GlProcs(
    bindFramebuffer: mockBindFramebuffer, viewport: mockViewport,
    enable: mockEnableOrDisable, disable: mockEnableOrDisable,
    blendFunc: mockBlendFunc, clearColor: mockClearColor, clear: mockClear,
    scissor: mockScissor, useProgram: mockUseProgram, uniform1f: mockUniform1f,
    uniform1i: mockUniform1i, uniform2f: mockUniform2f,
    activeTexture: mockActiveTexture, bindTexture: mockBindTexture,
    bindVertexArray: mockBindVertexArray, bindBuffer: mockBindBuffer,
    bufferData: mockBufferData, drawArrays: mockDrawArrays)

proc testGlFrameOrderingAndEncodeOnce() =
  let gl = makeMockGlProcs()
  let bg = Color(r: 188'u8, g: 128'u8, b: 64'u8, a: 255'u8)
  let emptyCmds: seq[DrawCmd] = @[]
  ## encodeFinal (non-sRGB default FB): clears linear in surface FBO; 3D would
  ## target the same FBO via renderTargetFbo; overlay does not blit; finishFrame
  ## performs exactly one encode blit to FB0.
  gGlLog = GlCallLog(binds: @[], draws: 0, lastProg: 0'u32,
                     lastClear: [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32], encode: 0.0'f32)
  let log = gGlLog
  let r = GlRenderer(gl: gl, copyProg: 77'u32, encodeFinal: true, linearOn: true,
                     srgbProbed: true,
                     surfaceFbo: GlFbo(fbo: 9'u32, tex: 10'u32, w: 64'i32, h: 48'i32),
                     uCopyVp: 5'i32, uCopyTex: 6'i32, uCopyEncode: 7'i32,
                     drawableW: 64'i32, drawableH: 48'i32,
                     logicalW: 64.0'f32, logicalH: 48.0'f32)
  r.beginFrame(64'i32, 48'i32, 64'i32, 48'i32, bg)
  doAssert r.renderTargetFbo() == 9'u32, "3D must target the shared surface FBO"
  doAssert log.binds.len > 0 and log.binds[^1] == 9'u32
  doAssert log.draws == 0, "no encode blit before 3D/overlay passes finish"
  let expected = linearColorF4(bg)
  for i in 0 .. 3:
    doAssert abs(log.lastClear[i] - expected[i]) < 0.0001'f32
  r.submitFrameCmds(emptyCmds)
  let overlay = @[DrawCmd(kind: cmdClipPush, clipRect: Rect(x: 0.0'f32, y: 0.0'f32, w: 64.0'f32, h: 48.0'f32))]
  r.renderOverlayPass(64'i32, 48'i32, 64'i32, 48'i32, overlay)
  doAssert log.binds[^1] == 9'u32, "overlay stays in surface FBO"
  doAssert log.draws == 0, "overlay pass must not encode-blit over 3D"
  r.finishFrame()
  doAssert log.draws == 1, "exactly one final encode blit"
  doAssert log.lastProg == 77'u32 and log.encode == 1.0'f32
  doAssert log.binds[^1] == 0'u32
  ## Legacy encoded pipeline: no surface FBO, raw sRGB clear, no encode blit.
  gGlLog = GlCallLog(binds: @[], draws: 0, lastProg: 0'u32,
                     lastClear: [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32], encode: 0.0'f32)
  let logLegacy = gGlLog
  let rLegacy = GlRenderer(gl: gl, copyProg: 77'u32, encodeFinal: false, linearOn: false,
                           srgbProbed: true, drawableW: 64'i32, drawableH: 48'i32,
                           logicalW: 64.0'f32, logicalH: 48.0'f32)
  rLegacy.beginFrame(64'i32, 48'i32, 64'i32, 48'i32, bg)
  doAssert rLegacy.renderTargetFbo() == 0'u32
  doAssert logLegacy.binds[^1] == 0'u32
  let raw = colorF4(bg)
  for i in 0 .. 3:
    doAssert abs(logLegacy.lastClear[i] - raw[i]) < 0.0001'f32
  rLegacy.submitFrameCmds(emptyCmds)
  rLegacy.finishFrame()
  doAssert logLegacy.draws == 0


# --- BE-15: GL image same-size updates preserve mipmaps and honor sRGB changes.
type ImageGlLog = ref object
  nextTex: GlUint
  created, deleted: seq[GlUint]
  internalFormats: seq[GlInt]
  minFilters: seq[GlInt]
  subUploads, mipmaps: int
var gImgLog {.threadvar.}: ImageGlLog

proc imgGenTextures(n: GlSizei; tex: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  let arr = cast[ptr UncheckedArray[GlUint]](tex)
  for i in 0 ..< int(n):
    inc gImgLog.nextTex
    arr[i] = gImgLog.nextTex
    gImgLog.created.add(gImgLog.nextTex)
proc imgDeleteTextures(n: GlSizei; tex: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  let arr = cast[ptr UncheckedArray[GlUint]](tex)
  for i in 0 ..< int(n): gImgLog.deleted.add(arr[i])
proc imgBindTexture(target: GlEnum; tex: GlUint) {.cdecl, gcsafe, raises: [].} =
  discard (target, tex)
proc imgTexImage2D(target: GlEnum; level, internalFormat: GlInt; w, h: GlSizei;
                   border: GlInt; format, kind: GlEnum; pixels: pointer) {.cdecl, gcsafe, raises: [].} =
  discard (target, level, w, h, border, format, kind, pixels)
  gImgLog.internalFormats.add(internalFormat)
proc imgTexSubImage2D(target: GlEnum; level, xoff, yoff: GlInt; w, h: GlSizei;
                      format, kind: GlEnum; pixels: pointer) {.cdecl, gcsafe, raises: [].} =
  discard (target, level, xoff, yoff, w, h, format, kind, pixels)
  inc gImgLog.subUploads
proc imgTexParameteri(target, pname: GlEnum; param: GlInt) {.cdecl, gcsafe, raises: [].} =
  discard target
  if pname == GlTextureMinFilter: gImgLog.minFilters.add(param)
proc imgGenerateMipmap(target: GlEnum) {.cdecl, gcsafe, raises: [].} =
  discard target; inc gImgLog.mipmaps
proc imgPixelStorei(pname: GlEnum; param: GlInt) {.cdecl, gcsafe, raises: [].} =
  discard (pname, param)
proc makeImageGl(): GlProcs =
  GlProcs(genTextures: imgGenTextures, deleteTextures: imgDeleteTextures,
          bindTexture: imgBindTexture, texImage2D: imgTexImage2D,
          texSubImage2D: imgTexSubImage2D, texParameteri: imgTexParameteri,
          generateMipmap: imgGenerateMipmap, pixelStorei: imgPixelStorei)

proc testGlImageMipmapsSrgbAndDump() =
  gImgLog = ImageGlLog(nextTex: 0, created: @[], deleted: @[],
                       internalFormats: @[], minFilters: @[], subUploads: 0, mipmaps: 0)
  let gl = makeImageGl()
  var images = initTable[string, GlImageTex]()
  let rgba = newSeq[uint8](4 * 4 * 4)
  uploadRgbaImage(gl, images, "thumb", 4, 4, rgba, false)
  doAssert images["thumb"].texId == 1'u32 and not images["thumb"].srgb
  doAssert gImgLog.internalFormats == @[GlRgba8] and gImgLog.mipmaps == 1
  doAssert gImgLog.minFilters[^1] == GlLinearMipmapLinear
  uploadRgbaImage(gl, images, "thumb", 4, 4, rgba, false) # same-size video frame
  doAssert gImgLog.created.len == 1 and gImgLog.deleted.len == 0
  doAssert gImgLog.subUploads == 1 and gImgLog.mipmaps == 2
  doAssert gImgLog.minFilters[^1] == GlLinearMipmapLinear,
    "same-size update must keep trilinear filtering and regenerate mipmaps"
  uploadRgbaImage(gl, images, "thumb", 4, 4, rgba, true) # sRGB toggle recreates
  doAssert gImgLog.deleted == @[1'u32] and gImgLog.created.len == 2
  doAssert images["thumb"].texId == 2'u32 and images["thumb"].srgb
  doAssert gImgLog.internalFormats[^1] == GlSrgb8Alpha8
  uploadRgbaImage(gl, images, "bad", 0, 4, rgba, false)
  doAssert "bad" notin images

  proc fakeReadPixels(x, y: GlInt; w, h: GlSizei; format, kind: GlEnum;
                      pixels: pointer) {.cdecl, gcsafe, raises: [].} =
    discard (x, y, format, kind); inc gImgLog.subUploads
    if pixels != nil:
      let p = cast[ptr UncheckedArray[uint8]](pixels)
      for i in 0 ..< int(w * h * 4): p[i] = uint8(i mod 256)
  let r = GlRenderer(gl: GlProcs(readPixels: fakeReadPixels))
  dumpGlPpm(r, "", 2, 2)
  gImgLog.subUploads = 0
  dumpGlPpm(r, getTempDir() / "ss_no_such_dir_xyz" / "x.ppm", 2, 2)
  doAssert gImgLog.subUploads == 1, "empty path is a no-op; unwritable path is guarded"
  dumpGlPpm(r, getTempDir() / "ss_no_such_dir_xyz" / "x.ppm", 0, 2)
  doAssert gImgLog.subUploads == 1
  let dumpPath = getTempDir() / "shapeshifter_dump_test.ppm"
  dumpGlPpm(r, dumpPath, 2, 2)
  doAssert fileExists(dumpPath)
  let content = readFile(dumpPath)
  doAssert content.startsWith("P6\n2 2\n255\n") and
           content.len == "P6\n2 2\n255\n".len + 12
  removeFile(dumpPath)

type UploadLog = ref object
  bufferCalls, subCalls: int
  lastSize, subSize, subOffset: int
  lastDataNil, subHasData: bool
var gUploadLog {.threadvar.}: UploadLog

proc logBufferData(target: GlEnum; size: GlSizeiPtr; data: pointer;
                   usage: GlEnum) {.cdecl, gcsafe, raises: [].} =
  discard (target, usage)
  inc gUploadLog.bufferCalls
  gUploadLog.lastSize = int(size)
  gUploadLog.lastDataNil = data == nil
proc logBufferSubData(target: GlEnum; offset, size: GlSizeiPtr;
                      data: pointer) {.cdecl, gcsafe, raises: [].} =
  discard target
  inc gUploadLog.subCalls
  gUploadLog.subOffset = int(offset)
  gUploadLog.subSize = int(size)
  gUploadLog.subHasData = data != nil
proc logUniform1f(loc: GlInt; v: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (loc, v)

proc testGlUploadOrphanAndClipCache() =
  gUploadLog = UploadLog()
  let gl = GlProcs(bufferData: logBufferData, bufferSubData: logBufferSubData)
  let r = GlRenderer(gl: gl)
  var verts = [1.0'f32, 2.0'f32, 3.0'f32, 4.0'f32]
  r.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  doAssert gUploadLog.bufferCalls == 1 and gUploadLog.lastDataNil,
    "uploadVerts must orphan storage (glBufferData with nil data)"
  doAssert gUploadLog.subCalls == 1 and gUploadLog.subSize == 16 and
           gUploadLog.subOffset == 0 and gUploadLog.subHasData
  ## Minimal GlProcs without bufferSubData keeps the legacy glBufferData path.
  gUploadLog = UploadLog()
  let r2 = GlRenderer(gl: GlProcs(bufferData: logBufferData))
  r2.uploadVerts(GlArrayBuffer, addr verts[0], verts.len * sizeof(float32))
  doAssert gUploadLog.bufferCalls == 1 and not gUploadLog.lastDataNil and
           gUploadLog.subCalls == 0
  ## Clip-uniform program lookup populates the O(1) index cache.
  let rc = GlRenderer(gl: GlProcs(uniform1f: logUniform1f),
    clipUniforms: @[(prog: 11'u32, u: GlClipUniforms(onLoc: 1'i32)),
                    (prog: 22'u32, u: GlClipUniforms(onLoc: 2'i32))])
  rc.setClipUniforms(22'u32)
  rc.setClipUniforms(22'u32)
  doAssert rc.clipUniformIdx[22'u32] == 1

proc testSdlDropHelpers() =
  doAssert sdlDropPaths(nil).len == 0
  let emptyPath: cstring = ""
  doAssert sdlDropPaths(emptyPath).len == 0
  doAssert sdlDropPaths(cstring("/tmp/ação €100.png")) == @["/tmp/ação €100.png"]
  var p: SdlPlatform
  doAssert popDroppedFiles(p).len == 0

proc testSharedBackendHelpers() =
  doAssert parseUriLines("# c\r\nfile:///tmp/a%20b\r\nfile://localhost/home/u%2Fc\n") ==
    @["/tmp/a b", "/home/u/c"]
  doAssert uriLineToPath("/tmp/raw") == "/tmp/raw"
  doAssert uriLineToPath("file:///tmp/x%20y", decodeBarePaths = true, trimLine = true,
                         allowBarePaths = true) == "/tmp/x y"
  doAssert shortcutAction('c', false) == kaCopy
  doAssert shortcutAction('Z', false) == kaUndo
  doAssert shortcutAction('z', true) == kaRedo
  doAssert shortcutAction('q', false) == kaNone
  let nodes = @[
    InteractiveNode(id: "a", kind: nkPanel, cursor: ckDefault),
    InteractiveNode(id: "b", kind: nkButton, cursor: ckPointer)
  ]
  var idx = -1
  doAssert hoveredCursor("b", nodes, idx) == ckPointer and idx == 1
  doAssert hoveredCursor("missing", nodes, idx) == ckDefault and idx == -1
  doAssert hoveredCursor("", nodes, idx) == ckDefault
  doAssert srgbToLinear(0.0'f32) == 0.0'f32
  doAssert abs(srgbToLinear(1.0'f32) - 1.0'f32) < 0.0001'f32
  doAssert abs(srgbToLinear01(255.0'f32) - 1.0'f32) < 0.0001'f32
  doAssert abs(srgbByteToLinear(255'u8) - 1.0'f32) < 0.0001'f32
  let lc = colorToLinearF4(Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8), true)
  doAssert lc[0] == 1.0'f32 and lc[1] == 0.0'f32
  doAssert RectFragSrc.count("vec3 srgbToLinear3") == 1
  doAssert ImageFragSrc.count("float sdBox4") == 1
  doAssert Frag3DSrc.count("vec3 srgbToLinear3") == 1
  doAssert CopyFragSrc.count("linToSrgb3") == 2

proc runBackendsUnitTests*() =
  testFontStbHeadless()
  testFontMonoMeasurerFallback()
  testIntersectRect()
  testLinkProgramsCleanupOnFailure()
  testSrgbLinearHelpers()
  testGlFrameOrderingAndEncodeOnce()
  testGlImageMipmapsSrgbAndDump()
  testGlUploadOrphanAndClipCache()
  testSdlDropHelpers()
  testSharedBackendHelpers()
  echo "test_backends_unit.nim passed (font_stb UTF-8 + atlas eviction + intersectRect + GL frame ordering)."

when isMainModule:
  runBackendsUnitTests()

