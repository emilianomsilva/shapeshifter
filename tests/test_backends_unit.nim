## Headless unit tests for src/backends/font_stb.nim and render_gl.intersectRect.
## Requires zero GPU or SDL2 window.

import std/[unicode]
import contracts/geometry
import backends/[font_stb, gl_loader, render_gl]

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
  ## Mono plumbing (ADR-013): with no mono bytes loaded, mono=true measures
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

proc runBackendsUnitTests*() =
  testFontStbHeadless()
  testFontMonoMeasurerFallback()
  testIntersectRect()
  testLinkProgramsCleanupOnFailure()
  echo "test_backends_unit.nim passed (font_stb UTF-8 + atlas eviction + intersectRect)."

when isMainModule:
  runBackendsUnitTests()

