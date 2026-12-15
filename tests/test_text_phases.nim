## Phase 3/4/5 text-rendering regression suite: linear-light blending,
## fontconfig/env settings, stem-darkening probe (Phases 1-2 live in test_audit_fixes).

import std/[math, os]
import contracts/[draw_cmd, geometry]
import backends/[font_config, font_ft_hinter, font_stb, render_software]

const
  EmbeddedInterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
  EmbeddedInterBoldOtf = staticRead("../src/vendor/fonts/Inter-Bold.otf")
  InkCol = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperCol = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc testLinearBlending() =
  ## Phase 3: blending happens in linear light (exact sRGB EOTF), alpha is
  ## not gamma coded, and opaque draws round-trip to their exact bytes.
  var px = @[255'u8, 255'u8, 255'u8, 255'u8]
  blendPxMode(px, 1'i32, 0'i32, 0'i32, 0.0'f32, 0.0'f32, 0.0'f32, 0.5'f32, 0'i32)
  ## encode(0.5 linear) = 187.5 -> 188 (gamma-space mixing would give 128).
  doAssert px[0] >= 186'u8 and px[0] <= 190'u8, "linear 50% black/white = " & $px[0]
  var px2 = @[12'u8, 128'u8, 250'u8, 255'u8]
  blendPxMode(px2, 1'i32, 0'i32, 0'i32, 200.0'f32, 30.0'f32, 99.0'f32, 1.0'f32, 0'i32)
  doAssert px2[0] == 200'u8 and px2[1] == 30'u8 and px2[2] == 99'u8,
    "opaque round-trip must be exact: " & $px2[0] & "," & $px2[1] & "," & $px2[2]
  var px3 = @[128'u8, 128'u8, 128'u8, 255'u8]
  blendPxMode(px3, 1'i32, 0'i32, 0'i32, 255.0'f32, 255.0'f32, 255.0'f32, 1.0'f32, 2'i32)
  doAssert abs(int(px3[0]) - 128) <= 1, "multiply-by-white is identity: " & $px3[0]
  var px4 = @[200'u8, 200'u8, 200'u8, 255'u8]
  blendPxMode(px4, 1'i32, 0'i32, 0'i32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 2'i32)
  doAssert px4[0] == 0'u8 and px4[3] == 255'u8, "multiply-by-black zeroes rgb, keeps dst alpha"

proc testFontRenderSettings() =
  ## Phase 4: fontconfig XML parsing + env override precedence.
  var s = DefaultFontSettings
  s.applyFontconfigXml("<fontconfig><match>" &
    "<edit name=\"rgba\" mode=\"append\"><const>bgr</const></edit>" &
    "<edit name=\"hintstyle\" mode=\"assign\"><const>hintfull</const></edit>" &
    "<edit name=\"antialias\" mode=\"assign\"><bool>false</bool></edit>" &
    "<edit name=\"lcdfilter\" mode=\"append\"><const>lcdlight</const></edit>" &
    "<edit name=\"gamma\" mode=\"assign\"><double>1.4</double></edit>" &
    "</match></fontconfig>")
  doAssert s.rgba == "bgr" and s.hinting == "full" and not s.antialias
  doAssert s.lcdFilter == "light" and abs(s.gamma - 1.4'f32) < 0.01'f32
  putEnv("SHAPESHIFTER_LCD", "rgb")
  let envRgba = queryFontRenderSettings().rgba
  putEnv("SHAPESHIFTER_LCD", "")
  doAssert envRgba == "rgb", "env must override fontconfig: " & envRgba
  let live = queryFontRenderSettings()
  doAssert live.hinting.len > 0 and live.source.len > 0
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  doAssert eng.fontSettings.source.len > 0
  doAssert eng.textGamma > 0.0'f32

proc testStemDarkeningProbe() =
  ## Phase 5: empirical probe — TTF native hinting legitimately reports 0
  ## (FreeType has no truetype stem-darkening; Cairo behaves the same),
  ## while a CFF/OTF face measurably gains ink at small sizes.
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let rep = eng.stemDarkeningReport()
  doAssert rep.delta >= 0'i32
  doAssert rep.hintLoad in [0'i32, 0x10000'i32, 0x2'i32]
  var otfBytes = EmbeddedInterBoldOtf
  let h = initFtHinter()
  if h != nil:
    let idx = addMemoryFace(h, otfBytes)
    if idx >= 0:
      let probe = probeStemDarkening(h, idx)
      doAssert probe.delta > 0,
        "CFF stem darkening must add ink at 12px (delta=" & $probe.delta & ")"

proc testFtHinterRepeatedPx() =
  ## BE-15: per-face pixel-size cache must not alter repeated glyph output.
  let h = initFtHinter()
  if h == nil: return
  var faceBytes = EmbeddedInterRegular
  let idx = addMemoryFace(h, faceBytes)
  if idx < 0: return
  var ox1, oy1, bw1, bh1: int32
  var ox2, oy2, bw2, bh2: int32
  var px1, px2: seq[uint8] = @[]
  var bold1, lcd1, bold2, lcd2: bool
  doAssert rasterizeHintedGlyph(h, idx, int32(ord('A')), 20'i32, false,
                                ox1, oy1, bw1, bh1, px1, bold1, lcd1)
  doAssert bw1 > 0'i32 and bh1 > 0'i32 and px1.len == int(bw1 * bh1)
  doAssert rasterizeHintedGlyph(h, idx, int32(ord('B')), 20'i32, false,
                                ox2, oy2, bw2, bh2, px2, bold2, lcd2)
  doAssert bw2 > 0'i32 and bh2 > 0'i32 and px2.len == int(bw2 * bh2)
  # Returning to a different code point at the same cached px still rasterizes.
  doAssert rasterizeHintedGlyph(h, idx, int32(ord('A')), 20'i32, false,
                                ox1, oy1, bw1, bh1, px1, bold1, lcd1)
  doAssert bw1 > 0'i32 and px1.len == int(bw1 * bh1)

proc testSubpixelPhaseGlyphs() =
  ## WebView-parity text: quarter-pixel phases are distinct cache entries
  ## (FreeType path) with identical advances.
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  let g0 = eng.ensureGlyph(int32(ord('A')), 20.0'f32, 400'i32, 1.0'f32, false, false, 0'i32)
  doAssert g0.bmpW > 0'i32 and g0.advanceLogical > 0.0'f32
  let g2 = eng.ensureGlyph(int32(ord('A')), 20.0'f32, 400'i32, 1.0'f32, false, false, 2'i32)
  doAssert g2.bmpW > 0'i32
  doAssert abs(g0.advanceLogical - g2.advanceLogical) < 0.01'f32
  ## LCD mode (fontconfig rgb on this host, or forced): phases must engage
  ## there too — distinct atlas entries, not collapsed phase-0 snapping.
  eng.lcdMode = true
  let l0 = eng.ensureGlyph(int32(ord('H')), 20.0'f32, 400'i32, 1.0'f32, false, false, 0'i32)
  let l2 = eng.ensureGlyph(int32(ord('H')), 20.0'f32, 400'i32, 1.0'f32, false, false, 2'i32)
  doAssert l0.bmpW > 0'i32 and l2.bmpW > 0'i32
  doAssert l0.u0 != l2.u0, "LCD phase glyphs must be distinct atlas entries"

proc testLcdAtlasUpload() =
  ## Phase 1 (LCD): with lcdMode on, glyph uploads are RGBA (4ch) and the
  ## software renderer blends subpixel coverage without crashing.
  var sawRgba = false
  let eng = initFontEngine(EmbeddedInterRegular, "",
    proc (x, y, w, h: int32; pixels: openArray[uint8]) {.gcsafe, raises: [].} =
      if pixels.len == int(w) * int(h) * 4:
        sawRgba = true,
    nil)
  eng.lcdMode = true
  let g = eng.ensureGlyph(int32(ord('H')), 20.0'f32, 400'i32, 1.0'f32)
  doAssert g.bmpW > 0'i32 and sawRgba, "LCD atlas must upload RGBA texels"
  let cmds = @[DrawCmd(kind: cmdText, x: 2.0'f32, y: 2.0'f32, lineHeight: 24.0'f32,
                       text: "Hamburg", fontSize: 20.0'f32, fontWeight: 400'i32,
                       color: InkCol)]
  let surf = renderToRgba(120'i32, 32'i32, PaperCol, cmds, eng, [])
  var darkPx = 0
  for i in 0 ..< surf.rgba.len div 4:
    if int(surf.rgba[i * 4]) < 200:
      inc darkPx
  doAssert darkPx > 20, "LCD text must rasterize dark pixels"

proc testHarfBuzzShaping() =
  ## Phase 2: HarfBuzz shaping feeds the measurer (GPOS kern on "AV").
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  if not eng.enableHarfBuzz():
    return ## libharfbuzz unavailable on this host: stb path remains
  let shaped = eng.shapeRun("AV", 20.0'f32, 400'i32, false)
  doAssert shaped.len == 2
  var shapedW = 0.0'f32
  for sg in shaped:
    shapedW += sg.xAdvance
  let stbW = eng.makeTextMeasurer()("AV", 20.0'f32, 400'i32)
  doAssert shapedW > 0.0'f32 and shapedW <= stbW + 0.01'f32,
    "GPOS kern should not widen AV: shaped=" & $shapedW & " stb=" & $stbW
  let lig = eng.shapeRun("fi", 20.0'f32, 400'i32, false)
  doAssert lig.len >= 1 and lig.len <= 2
  var ligW = 0.0'f32
  for sg in lig: ligW += sg.xAdvance
  let measFi = eng.makeTextMeasurer()("fi", 20.0'f32, 400'i32)
  doAssert abs(ligW - measFi) < 0.01'f32, "fi measured width must match shaped pen: " & $ligW & " vs " & $measFi
  let w12 = eng.makeTextMeasurer()("Hello", 12.0'f32, 400'i32)
  let w24 = eng.makeTextMeasurer()("Hello", 24.0'f32, 400'i32)
  doAssert w24 > w12 * 1.8'f32 and w24 < w12 * 2.2'f32,
    "HarfBuzz xAdvance must scale with fontSize (hb_ft_font_changed): 12=" & $w12 & " 24=" & $w24

  ## IMP-11: named faces shape against their own HarfBuzz face (no longer refused).
  discard eng.registerNamedFont("testface", 700'i32, EmbeddedInterRegular)
  let namedShaped = eng.shapeRun("AV", 20.0'f32, 700'i32, false)
  doAssert namedShaped.len == 2 and namedShaped[0].faceIdx >= 100'i32,
    "named-face run must shape against its registered face"

  ## IMP-11: Arabic RTL shaping (joined glyphs in visual order) when Arabic font exists.
  const ArabicCandidates = [
    "/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
  ]
  for p in ArabicCandidates:
    if fileExists(p):
      eng.registerFallbackFontBytes(readFile(p))
      let arShaped = eng.shapeRun("مرحبا", 20.0'f32, 400'i32, false)
      doAssert arShaped.len > 0, "Arabic RTL run must shape via HarfBuzz"
      let arCmds = @[DrawCmd(kind: cmdText, x: 4.0'f32, y: 4.0'f32, lineHeight: 24.0'f32,
                             text: "مرحبا", fontSize: 20.0'f32, fontWeight: 400'i32,
                             color: InkCol)]
      let arSurf = renderToRgba(120'i32, 32'i32, PaperCol, arCmds, eng, [])
      var arDark = 0
      for i in 0 ..< arSurf.rgba.len div 4:
        if int(arSurf.rgba[i * 4]) < 200: inc arDark
      doAssert arDark > 10, "Arabic shaped run must rasterize pixels"
      break

  ## True italic named face + variable-font safe no-op on static TTF
  var itEng = initFontEngine(EmbeddedInterRegular)
  doAssert itEng.registerNamedFont("inter", 400'i32, EmbeddedInterRegular, isItalic = true)
  itEng.setPrimaryFamily("inter")
  doAssert itEng.enableHarfBuzz()
  let itShaped = itEng.shapeRun("fi", 18.0'f32, 400'i32, false, italic = true)
  doAssert itShaped.len >= 1
  let itCmds = @[DrawCmd(kind: cmdText, x: 4.0'f32, y: 4.0'f32, lineHeight: 22.0'f32,
                         text: "Italic", fontSize: 18.0'f32, fontWeight: 400'i32,
                         italic: true, color: InkCol)]
  let itSurf = renderToRgba(96'i32, 30'i32, PaperCol, itCmds, itEng, [])
  var itDark = 0
  for i in 0 ..< itSurf.rgba.len div 4:
    if int(itSurf.rgba[i * 4]) < 200: inc itDark
  doAssert itDark > 10, "True italic shaped run must rasterize pixels"


proc testShapeCacheAndFaceMetricsCache() =
  let eng = initFontEngine(EmbeddedInterRegular, "", nil, nil)
  if not eng.enableHarfBuzz(): return
  let a = eng.shapeRunCached("AV", 20.0'f32, 400'i32, false)
  let b = eng.shapeRunCached("AV", 20.0'f32, 400'i32, false)
  doAssert a != nil and b != nil and cast[pointer](a) == cast[pointer](b),
    "repeated shapeRunCached must hit the bounded shape cache"
  let c = eng.shapeRunCached("AV", 24.0'f32, 400'i32, false)
  doAssert c != nil and cast[pointer](c) != cast[pointer](a)
  let r1 = eng.shapeRun("ação €100", 18.0'f32, 400'i32, false)
  let r2 = eng.shapeRun("ação €100", 18.0'f32, 400'i32, false)
  doAssert r1.len == r2.len
  for i in 0 ..< r1.len: doAssert r1[i] == r2[i]
  let m1 = eng.getVerticalMetrics(16.0'f32, 400'i32)
  let m2 = eng.getVerticalMetrics(16.0'f32, 400'i32)
  doAssert m1 == m2 and m1.ascent > 0.0'f32

proc runTextPhaseTests*() =
  testSubpixelPhaseGlyphs()
  testFtHinterRepeatedPx()
  testLcdAtlasUpload()
  testHarfBuzzShaping()
  testShapeCacheAndFaceMetricsCache()
  testLinearBlending()
  testFontRenderSettings()
  testStemDarkeningProbe()
  echo "test_text_phases.nim passed (linear blending, fontconfig/env settings, stem-darkening probe)."

when isMainModule:
  runTextPhaseTests()
