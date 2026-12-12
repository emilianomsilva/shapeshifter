# Package
version       = "0.2.0"
author        = "Emiliano M. Silva"
description   = "Build-time HTML/CSS to native desktop UI compiler and engine (100% pure-Nim toolchain, Nim-only target per ADR-007)"
license       = "MIT"
srcDir        = "src"
bin           = @["cli/shapeshifter_cli"]
binDir        = "bin"

# Dependencies
# Zero external Nimble packages required for MVP core, CLI, and CDP extractor.
# Uses Nim 2.x standard library + pinned vendor/stb_truetype.h + system SDL2/OpenGL.
requires "nim >= 2.0.0"

# ==============================================================================
# Standardized Tasks (Human & LLM Agent Interface)
# ------------------------------------------------------------------------------
# Policy: NEVER pass --hints:off (doing so silently disables --hintAsError rules
# in nim.cfg). Every task compiles under the repository nim.cfg strict rules.
# ==============================================================================

task build_cli, "Compile the unified shapeshifter CLI (includes pure-Nim Chrome/Chromium CDP extractor)":
  mkDir("build/bin")
  exec "nim c -o:build/bin/shapeshifter src/cli/shapeshifter_cli.nim"

task extract, "Bake starter and phase showcase HTML/CSS screens into build/*.ssir.json and validate them":
  exec "nimble build_cli"
  exec "build/bin/shapeshifter extract ui/main.html -o build/main.ssir.json"
  exec "build/bin/shapeshifter validate build/main.ssir.json"
  exec "build/bin/shapeshifter extract ui/showcase_phase9.html -o build/showcase_phase9.ssir.json"
  exec "build/bin/shapeshifter validate build/showcase_phase9.ssir.json"
  exec "build/bin/shapeshifter extract ui/cloud_pipeline_p10.html -o build/cloud_pipeline_p10.ssir.json --w1=1120 --h1=740 --w2=1280 --h2=840"
  exec "build/bin/shapeshifter validate build/cloud_pipeline_p10.ssir.json"
  exec "build/bin/shapeshifter extract ui/media_vault_p11.html -o build/media_vault_p11.ssir.json --w1=1140 --h1=740 --w2=1280 --h2=840"
  exec "build/bin/shapeshifter validate build/media_vault_p11.ssir.json"
  exec "build/bin/shapeshifter extract ui/quant_desk_p12.html -o build/quant_desk_p12.ssir.json --w1=1140 --h1=700 --w2=1280 --h2=840"
  exec "build/bin/shapeshifter validate build/quant_desk_p12.ssir.json"
  exec "build/bin/shapeshifter extract ui/studio_3d_table_p13.html -o build/studio_3d_table_p13.ssir.json --w1=1160 --h1=720 --w2=1320 --h2=860"
  exec "build/bin/shapeshifter validate build/studio_3d_table_p13.ssir.json"
  exec "build/bin/shapeshifter extract ui/hybrid_widgets_p14.html -o build/hybrid_widgets_p14.ssir.json --w1=1100 --h1=720 --w2=1280 --h2=840"
  exec "build/bin/shapeshifter validate build/hybrid_widgets_p14.ssir.json"

task audit, "Run static architecture, boundary, line-count, bare-except, and exhaustive-enum audit":
  exec "nim c -r tools/audit/audit.nim"

task test, "Run all headless unit tests under strict nim.cfg":
  exec "nim c -r tests/test_all.nim"

task conformance, "Run universal language-agnostic JSON conformance suite headlessly":
  exec "nim c -r tests/test_conformance.nim"

task test_live, "Run live Chrome CDP extractor tests (requires a local Chrome/Chromium install)":
  exec "nim c -r tests/test_extractor_cdp.nim"

task test_package, "Run downstream umbrella-module smoke test (import shapeshifter, headless)":
  exec "nim c -r tests/test_package_umbrella.nim"

task gate, "Run full automated quality gate (static audit + unit tests + conformance suite)":
  exec "nimble audit"
  exec "nimble test"
  exec "nimble conformance"

task check, "Alias for gate (note: built-in `nimble check` validates package; run `nimble gate` for tests)":
  exec "nimble gate"

task dev, "Extract HTML/CSS, run full quality gate, and launch the native Nim app (debug)":
  exec "nimble extract"
  exec "nimble gate"
  exec "nim c -r src/app/main.nim"

task release, "Extract HTML/CSS, run full quality gate, and build stripped single-binary release (-nim)":
  mkDir("build/bin")
  exec "nimble extract"
  exec "nimble gate"
  exec "nim c -d:release -d:shapeshifterGui -o:build/bin/shapeshifter_app src/app/main.nim"
