## Headless unit tests for src/backends/font_stb.nim and render_gl.intersectRect.
## Requires zero GPU or SDL2 window.

import std/[strutils, unicode]
import contracts/[events, geometry, nodes, style]
import backends/[font_stb, gl_shaders, gl_shaders3d, platform_common,
                 platform_sdl, render_gl, render_gl_types, uri_list, visual_math]
import ./backend_unit_gl_cases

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
