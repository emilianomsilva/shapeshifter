# Package
version       = "0.5.1"
author        = "Emiliano M. Silva"
description   = "Build-time HTML/CSS to native desktop UI compiler and engine (100% pure-Nim toolchain, Nim-only target per ADR-007)"
license       = "MIT"
srcDir        = "src"
bin           = @["cli/shapeshifter_cli"]
binDir        = "bin"

# Dependencies
# Zero external Nimble packages required for MVP core, CLI, and CDP extractor.
# Uses Nim 2.x standard library + pinned vendor/stb_truetype.h + system SDL2/OpenGL.
requires "nim >= 2.4.0"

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

task wasm_spike, "Phase B (ADR-010): build the toolchain spike to wasm32-wasi and run the Node harness":
  exec "nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/spike/ss_spike.nim out=build/wasm/ss_spike.wasm exports=ssAdd,ssFscale,ssSinSum nimcache=build/wasm-nimcache-spike"
  exec "node tools/wasm/spike/test_spike.js build/wasm/ss_spike.wasm"

task wasm_build, "Phase C (ADR-010): build the embeddable engine module to build/wasm/shapeshifter.wasm":
  exec "nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/shapeshifter_wasm.nim out=build/wasm/shapeshifter.wasm exports=malloc,free,ss_abi_version,ss_load_ir,ss_reset,ss_resize,ss_pointer,ss_wheel,ss_text,ss_key,ss_set_rows,ss_frame,ss_drawcmd_count,ss_drawcmd_at,ss_drawcmd_text,ss_drawcmd_path,ss_drawcmd_grad,ss_asset_count,ss_asset_id,ss_asset_mime,ss_asset_b64,ss_event_count,ss_event_at,ss_event_target,ss_event_payload nimcache=build/wasm-nimcache"

task wasm_test, "Phase C (ADR-010): native ABI logic test + Node instantiation/determinism harness":
  exec "nim c -r tests/test_wasm_api.nim"
  exec "nimble wasm_build"
  exec "node tools/wasm/test_wasm.js build/wasm/shapeshifter.wasm tests/fixtures/main.ssir.json"
  exec "node tools/wasm/test_wasm.js build/wasm/shapeshifter.wasm tests/fixtures/wasm_coverage.ssir.json 17253410917909473264 800 600 rows"

task golden_update, "Dry-run golden-pixel hash diff (pass -- --confirm on a clean tree to write)":
  exec "nim c -r tools/golden_update.nim"

task check_apps_compile, "Compile-only check of all eight demo mains (copies fixtures to build/ if missing)":
  mkDir("build")
  mkDir("build/check-apps")
  if not fileExists("build/main.ssir.json"):
    exec "cp tests/fixtures/*.ssir.json build/"
  for app in ["main", "showcase_main", "pipeline_main", "vault_main", "studio_main", "desk_main", "hybrid_main", "audit_showcase_main"]:
    exec "nim c -o:build/check-apps/" & app & " src/app/" & app & ".nim"

task cross_check, "Compile-only cross-OS check of Windows/macOS backend branches":
  exec "nim check --os:windows --cpu:amd64 src/backends/icon_system.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/os_services.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_win32.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/win32_abi.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_win32_popup.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/native_popup.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_native.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/render_backend.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/render_gl_3d.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/icon_system.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/os_services.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_cocoa.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_cocoa_popup.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/native_popup.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_native.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/render_backend.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/render_gl_3d.nim"

task check_apps, "Compile-only check of all eight demo mains (runs extract first)":
  exec "nimble extract"
  exec "nimble check_apps_compile"

task wasm_host_test, "Phase D (ADR-010): Node mock-canvas tests for the Canvas2D host translator":
  exec "node tools/wasm/host/test_host.js"

task test_serve, "Loopback regression test for the WASM demo static server (tools/wasm/serve.nim)":
  exec "nim c -r tests/test_serve.nim"

task test_install, "Clean-room Nimble install smoke: isolated NIMBLE_DIR install + downstream consumer (umbrella + font_stb/vendor)":
  exec "rm -rf /tmp/opencode/nimble-test && mkdir -p /tmp/opencode/nimble-test"
  exec "NIMBLE_DIR=/tmp/opencode/nimble-test nimble install -y"
  exec "test -f /tmp/opencode/nimble-test/pkgs2/shapeshifter-*/vendor/stb_truetype.h"
  exec "test -f /tmp/opencode/nimble-test/pkgs2/shapeshifter-*/vendor/stb_image.h"
  exec "test -f /tmp/opencode/nimble-test/pkgs2/shapeshifter-*/vendor/stb_image.LICENSE"
  exec "cd /tmp/opencode/nimble-test/pkgs2/shapeshifter-*/vendor && sha256sum -c MANIFEST"
  exec "nim c -o:/tmp/opencode/nimble-test/consumer --path:/tmp/opencode/nimble-test/pkgs2/shapeshifter-*/ tests/package_consumer.nim"
  exec "/tmp/opencode/nimble-test/consumer src/vendor/fonts/Inter-Regular.ttf"

task wasm_demo, "Phase D (ADR-010): stage and serve the browser demo (blocks; Ctrl-C to stop)":
  exec "nimble wasm_build"
  mkDir("build/wasm-demo")
  exec "cp tools/wasm/host/index.html build/wasm-demo/index.html"
  exec "cp tools/wasm/host/host.js build/wasm-demo/host.js"
  exec "cp build/wasm/shapeshifter.wasm build/wasm-demo/shapeshifter.wasm"
  exec "cp tests/fixtures/main.ssir.json build/wasm-demo/main.ssir.json"
  exec "nim c -r tools/wasm/serve.nim 8080 build/wasm-demo"

task gate, "Run full automated quality gate (static audit + unit tests + conformance suite + app compile check)":
  exec "nimble audit"
  exec "nimble test"
  exec "nimble conformance"
  exec "nim c -r tests/test_wasm_api.nim"
  exec "nim check templates/contracts_reference.nim"
  exec "nim check templates/cdp_extractor_skeleton.nim"
  exec "nimble check_apps_compile"

# NOTE: there is deliberately no `check` task -- Nimble's builtin `nimble check`
# only validates package metadata. The full quality gate is `nimble gate`.

task dev, "Extract HTML/CSS, run full quality gate, and launch the native Nim app (debug)":
  exec "nimble extract"
  exec "nimble gate"
  exec "nim c -r src/app/main.nim"

task release, "Extract HTML/CSS (or fall back to committed fixtures if Chrome is absent), run full quality gate, and build stripped single-binary release (-nim)":
  mkDir("build/bin")
  if not fileExists("build/main.ssir.json"):
    exec "cp tests/fixtures/*.ssir.json build/"
  exec "nimble gate"
  exec "nim c -d:release -d:shapeshifterGui -o:build/bin/shapeshifter_app src/app/main.nim"

task release_tiny, "Build size-optimized stripped binary (-nim) with linker GC, minimal font, and GL-only 2D":
  mkDir("build/bin")
  if not fileExists("build/main.ssir.json"):
    exec "cp tests/fixtures/*.ssir.json build/"
  exec "nimble gate"
  exec "nim c -d:release -d:shapeshifterGui -d:shapeshifterTiny --opt:size --passC:-ffunction-sections --passC:-fdata-sections --passL:-Wl,--gc-sections --passL:-s -o:build/bin/shapeshifter_app_tiny src/app/main.nim"
