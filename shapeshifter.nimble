# Package
version       = "0.1.0"
author        = "shapeshifter contributors"
description   = "Build-time HTML/CSS to native desktop UI compiler and engine (100% pure-Nim toolchain, multi-target architecture)"
license       = "MIT"
srcDir        = "src"
bin           = @["cli/shapeshifter_cli"]
binDir        = "build/bin"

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

task extract, "Bake ui/main.html into build/main.ssir.json using the pure-Nim CDP extractor and validate it":
  exec "nimble build_cli"
  exec "build/bin/shapeshifter extract ui/main.html -o build/main.ssir.json"
  exec "build/bin/shapeshifter validate build/main.ssir.json"

task audit, "Run static architecture, boundary, line-count, bare-except, and exhaustive-enum audit":
  exec "nim c -r tools/audit/audit.nim"

task test, "Run all headless unit tests under strict nim.cfg":
  exec "nim c -r tests/test_all.nim"

task conformance, "Run universal language-agnostic JSON conformance suite headlessly":
  exec "nim c -r tests/test_conformance.nim"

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

task app_manager, "Extract SolidJS App Manager UI and build native pure-Nim App Manager binary":
  mkDir("build/bin")
  exec "nimble build_cli"
  exec "build/bin/shapeshifter extract tests/fixtures/app_manager_solid.html -o build/app_manager_solid.ssir.json"
  exec "nimble gate"
  exec "nim c -d:release -d:shapeshifterGui -o:build/bin/app_manager src/app/am_main.nim"
