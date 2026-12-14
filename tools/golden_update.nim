## Golden hash recomputation tool (Phase 21 audit fix).
## Re-renders every case in spec/conformance/test_golden_pixels_v1.json through
## the shared buildGoldenCmds/fnv1a64 code path (tests/conformance_golden.nim)
## and rewrites expectedHash values in place. Run ONLY with a reviewed
## rendering change: `nimble golden_update` (passes --confirm), or
## `nim c -r tools/golden_update.nim -- --confirm`. Without --confirm the
## tool prints would-be hash deltas and exits 1 without writing.
## Samples in the JSON remain the independent analytic oracle.

import std/[json, os, osproc, strutils]
import golden_lib
import backends/[font_stb, render_software]

const
  GoldenPath = "spec/conformance/test_golden_pixels_v1.json"
  GoldenInterRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc countNonClearPixels(rgba: openArray[uint8]; clear: tuple[r, g, b, a: uint8]): int =
  for i in 0 ..< (rgba.len div 4):
    let o = i * 4
    if rgba[o] != clear.r or rgba[o + 1] != clear.g or rgba[o + 2] != clear.b or rgba[o + 3] != clear.a:
      inc result

proc main() =
  let confirmed = "--confirm" in commandLineParams()
  let doc = parseJson(readFile(GoldenPath))
  var gFont: FontEngine = nil
  for c in doc["cases"]:
    let built = buildGoldenCmds(c)
    let w = int32(c["width"].getInt())
    let h = int32(c["height"].getInt())
    let useFont = if c.hasKey("texts"): (if gFont == nil: gFont = initFontEngine(GoldenInterRegular, ""); gFont) else: nil
    let surf = renderToRgba(w, h, built.clear, built.cmds, useFont, built.assets)
    let newHash = fnv1a64(surf.rgba)
    let nonClear = countNonClearPixels(surf.rgba, (built.clear.r, built.clear.g, built.clear.b, built.clear.a))
    echo c["name"].getStr(), ": ", c["expectedHash"].getStr(), " -> ", newHash,
         " (nonClearPx=", nonClear, "/", int(w * h), ")"
    c["expectedHash"] = %newHash
  if not confirmed:
    echo "golden_update: dry run only -- re-run with --confirm (on a clean git tree) to write ", GoldenPath
    quit(1)
  let gitOut = execProcess("git status --porcelain")
  if gitOut.strip().len > 0:
    stderr.writeLine("golden_update: refusing to write on a dirty git tree (commit or stash changes first).")
    quit(1)
  writeFile(GoldenPath, $doc & "\n")
  echo "golden hashes updated in ", GoldenPath

when isMainModule:
  main()
