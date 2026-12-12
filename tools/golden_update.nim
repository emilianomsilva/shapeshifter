## Golden hash recomputation tool (Phase 21 audit fix).
## Re-renders every case in spec/conformance/test_golden_pixels_v1.json through
## the shared buildGoldenCmds/fnv1a64 code path (tests/conformance_golden.nim)
## and rewrites expectedHash values in place. Run ONLY with a reviewed
## rendering change: `nimble golden_update` (passes --confirm), or
## `nim c -r tools/golden_update.nim -- --confirm`. Without --confirm the
## tool prints would-be hash deltas and exits 1 without writing.
## Samples in the JSON remain the independent analytic oracle.

import std/[json, os]
import golden_lib
import backends/render_software

const GoldenPath = "spec/conformance/test_golden_pixels_v1.json"

proc main() =
  let confirmed = "--confirm" in commandLineParams()
  let doc = parseJson(readFile(GoldenPath))
  for c in doc["cases"]:
    let built = buildGoldenCmds(c)
    let w = int32(c["width"].getInt())
    let h = int32(c["height"].getInt())
    let surf = renderToRgba(w, h, built.clear, built.cmds, nil, built.assets)
    let newHash = fnv1a64(surf.rgba)
    echo c["name"].getStr(), ": ", c["expectedHash"].getStr(), " -> ", newHash
    c["expectedHash"] = %newHash
  if not confirmed:
    echo "golden_update: dry run only -- re-run with --confirm to write ", GoldenPath
    quit(1)
  writeFile(GoldenPath, $doc & "\n")
  echo "golden hashes updated in ", GoldenPath

when isMainModule:
  main()
