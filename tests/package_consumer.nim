## Clean-room downstream consumer for `nimble test_install` (auditor H3):
## imports the umbrella AND a backend that needs the vendored stb headers,
## compiled against an isolated NIMBLE_DIR install (not the repo path).
## Proves the installed package carries src/vendor/stb_truetype.h.
## Usage: package_consumer <font.ttf>

import std/os
import shapeshifter
import backends/font_stb

proc main() =
  doAssert hitTest(newSeq[InteractiveNode](), 0.0'f32, 0.0'f32) == "" # umbrella symbol
  let eng = initFontEngine(readFile(paramStr(1)))
  let measure = makeTextMeasurer(eng)
  let w = measure("héllo", 16.0'f32, 400'i32)
  doAssert w > 0.0'f32
  echo "package consumer ok: measure(héllo@16)=", w

when isMainModule:
  main()
