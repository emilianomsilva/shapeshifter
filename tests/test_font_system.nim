## Wave T typography tests: named-face registry, weight buckets, system-font
## registration, embedded Inter weights, and software-renderer letterSpacing.
## Headless; system-font assertions degrade gracefully on bare CI (no fonts).

import std/os
import contracts/[draw_cmd, geometry]
import backends/[font_stb, font_system, render_software]

const
  EmbeddedInterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testWeightBucket() =
  doAssert weightBucket(400'i32) == 400'i32
  doAssert weightBucket(0'i32) == 400'i32
  doAssert weightBucket(399'i32) == 400'i32
  doAssert weightBucket(450'i32) == 500'i32
  doAssert weightBucket(500'i32) == 500'i32
  doAssert weightBucket(550'i32) == 500'i32
  doAssert weightBucket(551'i32) == 600'i32
  doAssert weightBucket(600'i32) == 600'i32
  doAssert weightBucket(650'i32) == 600'i32
  doAssert weightBucket(651'i32) == 700'i32
  doAssert weightBucket(700'i32) == 700'i32
  doAssert weightBucket(900'i32) == 700'i32

proc testNamedFontProbe() =
  var uploads = 0
  let onUpload: GlyphUploadProc = proc (x, y, w, h: int32;
                                        pixels: openArray[uint8]) {.gcsafe, raises: [].} =
    discard x; discard y; discard w; discard h; discard pixels
    inc uploads
  let eng = initFontEngine(EmbeddedInterRegular, "", onUpload, nil)
  doAssert not registerNamedFont(nil, "probe", 500'i32, EmbeddedInterRegular)
  doAssert not registerNamedFont(eng, "probe", 500'i32, "")
  doAssert not registerNamedFontFile(eng, "probe", 500'i32, "/nonexistent/probe.ttf")
  doAssert registerNamedFont(eng, "probe", 500'i32, EmbeddedInterRegular),
    "registerNamedFont(probe,500) must succeed for embedded Inter-Regular"
  doAssert registeredFaceCount(eng) >= 1,
    "registeredFaceCount=" & $registeredFaceCount(eng)
  setPrimaryFamily(eng, "Probe") # stored lowercase; resolution is case-insensitive
  let measure = eng.makeTextMeasurer()
  doAssert measure("Hello", 16.0'f32, 500'i32) > 0.0'f32
  doAssert measure("ação", 16.0'f32, 500'i32) > 0.0'f32
  doAssert uploads == 0, "measurer must not rasterize, uploads=" & $uploads
  let g = eng.ensureGlyph(int32(ord('A')), 32.0'f32, 500'i32, 1.0'f32)
  doAssert g.bmpW > 0'i32 and g.bmpH > 0'i32
  doAssert uploads >= 1, "ensureGlyph('A',500) must upload, uploads=" & $uploads

proc testNamedFontFileRead() =
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let tmp = getTempDir() / "shapeshifter_named_font_test.ttf"
  try:
    writeFile(tmp, EmbeddedInterRegular)
    doAssert registerNamedFontFile(eng, "tmpfamily", 400'i32, tmp)
    doAssert registeredFaceCount(eng) >= 1
    let m = eng.makeTextMeasurer()
    doAssert m("ação €100", 16.0'f32, 400'i32) > 0.0'f32
  finally:
    if fileExists(tmp): removeFile(tmp)

proc testSystemFonts() =
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let count = registerSystemFonts(eng, @["DejaVu Sans", "Noto Sans"])
  doAssert count >= 0, "registerSystemFonts count=" & $count
  echo "test_font_system: registerSystemFonts(DejaVu Sans, Noto Sans) count=" & $count
  if count > 0:
    let measure = eng.makeTextMeasurer()
    doAssert measure("Hello world", 16.0'f32, 400'i32) > 0.0'f32
    doAssert measure("Hello world", 16.0'f32, 700'i32) > 0.0'f32
  doAssert preferredUiFamilies().len > 0

proc testEmbeddedInterWeights() =
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let count = registerEmbeddedInterWeights(eng)
  # Plan A (Step-0 probe: FreeType rasterizes the CFF OTFs, stb parses
  # cmap/hmtx for advances): Medium+SemiBold+Bold must all register.
  doAssert count == 3, "Plan A registerEmbeddedInterWeights count=" & $count
  if count >= 1:
    setPrimaryFamily(eng, "inter")
    let measure = eng.makeTextMeasurer()
    doAssert measure("Hello", 16.0'f32, 700'i32) > 0.0'f32
    doAssert measure("Hello", 16.0'f32, 600'i32) > 0.0'f32
    doAssert measure("ação", 16.0'f32, 500'i32) > 0.0'f32

proc rightmostNonBgX(surf: SoftwareSurface): int32 =
  result = -1'i32
  for y in 0'i32 ..< surf.height:
    for x in 0'i32 ..< surf.width:
      let off = (int(y) * int(surf.width) + int(x)) * 4
      if surf.rgba[off] != 0'u8 or surf.rgba[off + 1] != 0'u8 or
         surf.rgba[off + 2] != 0'u8:
        if x > result: result = x

proc testLetterSpacingSoftware() =
  let font = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let bg = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let fg = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  proc textCmd(spacing: float32): DrawCmd =
    DrawCmd(kind: cmdText, x: 10.0'f32, y: 10.0'f32, lineHeight: 40.0'f32,
            text: "HH", fontSize: 32.0'f32, fontWeight: 400'i32, color: fg,
            italic: false, monospace: false, letterSpacing: spacing)
  let surfTight = renderToRgba(220'i32, 80'i32, bg, [textCmd(0.0'f32)], font)
  let surfWide = renderToRgba(220'i32, 80'i32, bg, [textCmd(20.0'f32)], font)
  let xTight = rightmostNonBgX(surfTight)
  let xWide = rightmostNonBgX(surfWide)
  doAssert xTight > 10'i32, "unspaced HH rightmost x=" & $xTight
  doAssert xWide > xTight,
    "spaced HH must end right of unspaced: wide=" & $xWide & " tight=" & $xTight

proc testUtf8MeasureSanity() =
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let measure = eng.makeTextMeasurer()
  doAssert measure("日本語€100", 16.0'f32, 400'i32) >
           measure("aa", 16.0'f32, 400'i32)
  doAssert measure("coração", 16.0'f32, 400'i32) >
           measure("coraçã", 16.0'f32, 400'i32)

proc testCjkFallback() =
  ## TTC collections cannot be parsed by stb_truetype; the named-face path
  ## must resolve CJK codepoints via FreeType containment + FT advances.
  const CjkPath = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
  if not fileExists(CjkPath):
    return
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  discard registerEmbeddedInterWeights(eng)
  let count = registerSystemFonts(eng, preferredUiFamilies())
  doAssert count >= 10, "system+CJK fallback registration count=" & $count
  let measure = eng.makeTextMeasurer()
  let jpW = measure("日本語", 14.0'f32, 400'i32)
  doAssert jpW > 30.0'f32, "CJK full-width measure must exceed tofu: jpW=" & $jpW
  let g = eng.ensureGlyph(0x65E5'i32, 28.0'f32, 400'i32, 1.0'f32)
  doAssert g.advanceLogical > 20.0'f32 and g.bmpW > 12'i32,
    "CJK glyph advance/bmp: adv=" & $g.advanceLogical & " bmpW=" & $g.bmpW

proc runFontSystemTests*() =
  testWeightBucket()
  testNamedFontProbe()
  testNamedFontFileRead()
  testSystemFonts()
  testEmbeddedInterWeights()
  testLetterSpacingSoftware()
  testUtf8MeasureSanity()
  testCjkFallback()
  echo "test_font_system.nim passed (weightBucket, named faces, system fonts, embedded Inter weights, letterSpacing, UTF-8, CJK TTC fallback)."

when isMainModule:
  runFontSystemTests()
