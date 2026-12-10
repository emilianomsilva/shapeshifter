## Headless unit tests for src/backends/font_stb.nim and render_gl.intersectRect.
## Requires zero GPU or SDL2 window.

import std/[unicode]
import contracts/geometry
import backends/[font_stb, render_gl]

const
  EmbeddedInterRegular = staticRead("../assets/fonts/Inter-Regular.ttf")

proc testFontStbHeadless() =
  var uploads = 0
  var clears = 0
  let onUpload: GlyphUploadProc = proc (x, y, w, h: int32;
                                        pixels: openArray[uint8]) {.gcsafe, raises: [].} =
    discard x; discard y
    doAssert w > 0'i32 and h > 0'i32
    doAssert pixels.len == int(w * h)
    inc uploads
  let onClear: AtlasClearProc = proc () {.gcsafe, raises: [].} =
    inc clears

  let eng = initFontEngine(EmbeddedInterRegular, "", onUpload, onClear)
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

proc testIntersectRect() =
  let a = Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 80.0'f32)
  let b = Rect(x: 50.0'f32, y: 40.0'f32, w: 100.0'f32, h: 80.0'f32)
  let c = intersectRect(a, b)
  doAssert c.x == 50.0'f32 and c.y == 40.0'f32 and c.w == 60.0'f32 and c.h == 60.0'f32
  let disjoint = intersectRect(a, Rect(x: 300.0'f32, y: 300.0'f32, w: 20.0'f32, h: 20.0'f32))
  doAssert disjoint.w == 0.0'f32 and disjoint.h == 0.0'f32

proc runBackendsUnitTests*() =
  testFontStbHeadless()
  testIntersectRect()
  echo "test_backends_unit.nim passed (font_stb UTF-8 + atlas eviction + intersectRect)."

when isMainModule:
  runBackendsUnitTests()
