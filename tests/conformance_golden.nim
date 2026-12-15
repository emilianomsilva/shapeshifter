## Golden-pixel conformance runner for spec/conformance/test_golden_pixels_v1.json.
## Renders hand-built DrawCmd streams on the CPU software renderer and pins
## FNV-1a-64 framebuffer hashes + exact sample pixels (Phase 20.2).

import std/[json, os]
import contracts/geometry
import backends/[font_stb, render_software]
import golden_lib

const
  SuiteGoldenJson = staticRead("../spec/conformance/test_golden_pixels_v1.json")
  GoldenInterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
  GoldenEnvKeys = ["SHAPESHIFTER_HINTING", "SHAPESHIFTER_AA", "SHAPESHIFTER_LCD",
                   "SHAPESHIFTER_GAMMA", "SHAPESHIFTER_LCD_FILTER",
                   "SHAPESHIFTER_STEM_DARKENING"]
  GoldenEnvVals = ["slight", "1", "none", "1.0", "default", "1"]

proc initGoldenFont(): FontEngine =
  ## Deterministic embedded-text golden font: force render settings and use
  ## the built-in stb_truetype rasterizer (no system FreeType/fontconfig drift).
  var prev: array[GoldenEnvKeys.len, string] = [ "", "", "", "", "", "" ]
  for i in 0 ..< GoldenEnvKeys.len:
    prev[i] = getEnv(GoldenEnvKeys[i])
    putEnv(GoldenEnvKeys[i], GoldenEnvVals[i])
  result = initFontEngine(GoldenInterRegular, "", useFreeType = false)
  for i in 0 ..< GoldenEnvKeys.len:
    if prev[i].len > 0: putEnv(GoldenEnvKeys[i], prev[i])
    else: delEnv(GoldenEnvKeys[i])

proc runGoldenPixelsV1Suite*() =
  let rootDoc = parseJson(SuiteGoldenJson)
  var gFont: FontEngine = nil
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    let w = int32(c["width"].getInt())
    let h = int32(c["height"].getInt())
    let built = buildGoldenCmds(c)
    let cmds = built.cmds
    let useFont = if c.hasKey("texts"): (if gFont == nil: gFont = initGoldenFont(); gFont) else: nil
    let surf = renderToRgba(w, h, built.clear, cmds, useFont, built.assets)
    let gotHash = fnv1a64(surf.rgba)
    doAssert gotHash == c["expectedHash"].getStr(),
      cname & " golden hash mismatch: got " & gotHash & " expected " & c["expectedHash"].getStr()
    for si in 0 ..< c["expectedSamples"].len:
      let s = c["expectedSamples"][si]
      let off = (int(s["y"].getInt()) * int(w) + int(s["x"].getInt())) * 4
      let exp = jColorArr(s["rgba"])
      doAssert surf.rgba[off] == exp.r and surf.rgba[off + 1] == exp.g and
        surf.rgba[off + 2] == exp.b and surf.rgba[off + 3] == exp.a,
        cname & " sample " & $si & " mismatch"
  echo "  golden_pixels_v1 passed"
