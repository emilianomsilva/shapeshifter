# Package
version       = "0.5.3"
author        = "Emiliano M. Silva"
description   = "Build-time HTML/CSS to native desktop UI compiler and engine (100% pure-Nim toolchain, Nim-only target per ADR-007)"
license       = "MIT"
srcDir        = "src"
bin           = @["cli/shapeshifter_cli"]
binDir        = "bin"

# Dependencies
# Zero external Nimble packages required for MVP core, CLI, and CDP extractor.
# Uses Nim 2.x standard library + pinned vendor/stb_truetype.h + system SDL2/OpenGL.
requires "nim >= 2.4.2"

# Portable fixture staging: copy the committed showcase fixtures into build/
# when missing (no POSIX `cp` shell dependency; works on Windows/macOS too).
proc ensureFixtures() =
  mkDir("build")
  for screen in ["main", "showcase_phase9", "cloud_pipeline_p10",
                 "media_vault_p11", "quant_desk_p12",
                 "studio_3d_table_p13", "hybrid_widgets_p14"]:
    let src = "tests/fixtures/" & screen & ".ssir.json"
    let dst = "build/" & screen & ".ssir.json"
    if not fileExists(dst):
      cpFile(src, dst)

# Portable host paths: NimScript `exec` runs through the host shell, so local
# executables must use host-native separators and the Windows `.exe` suffix.
proc hostBinPath(name: string): string =
  if hostOS == "windows":
    result = "build\\bin\\" & name & ".exe"
  else:
    result = "build/bin/" & name

proc hostLibPath(): string =
  if hostOS == "windows":
    result = "build\\lib\\shapeshifter.dll"
  elif hostOS == "macosx":
    result = "build/lib/libshapeshifter.dylib"
  else:
    result = "build/lib/libshapeshifter.so"

proc runBuiltCli(args: string) =
  exec hostBinPath("shapeshifter") & " " & args

# ==============================================================================
# Standardized Tasks (Human & LLM Agent Interface)
# ------------------------------------------------------------------------------
# Policy: NEVER pass --hints:off (doing so silently disables --hintAsError rules
# in nim.cfg). Every task compiles under the repository nim.cfg strict rules.
# ==============================================================================

task build_cli, "Compile the unified shapeshifter CLI (includes pure-Nim Chrome/Chromium CDP extractor)":
  mkDir("build/bin")
  exec "nim c -o:" & hostBinPath("shapeshifter") & " src/cli/shapeshifter_cli.nim"

task extract, "Bake starter and phase showcase HTML/CSS screens into build/*.ssir.json and validate them":
  exec "nimble build_cli"
  runBuiltCli("extract ui/main.html -o build/main.ssir.json")
  runBuiltCli("validate build/main.ssir.json")
  runBuiltCli("extract ui/showcase_phase9.html -o build/showcase_phase9.ssir.json")
  runBuiltCli("validate build/showcase_phase9.ssir.json")
  runBuiltCli("extract ui/cloud_pipeline_p10.html -o build/cloud_pipeline_p10.ssir.json --w1=1120 --h1=740 --w2=1280 --h2=840")
  runBuiltCli("validate build/cloud_pipeline_p10.ssir.json")
  runBuiltCli("extract ui/media_vault_p11.html -o build/media_vault_p11.ssir.json --w1=1140 --h1=740 --w2=1280 --h2=840")
  runBuiltCli("validate build/media_vault_p11.ssir.json")
  runBuiltCli("extract ui/quant_desk_p12.html -o build/quant_desk_p12.ssir.json --w1=1140 --h1=700 --w2=1280 --h2=840")
  runBuiltCli("validate build/quant_desk_p12.ssir.json")
  runBuiltCli("extract ui/studio_3d_table_p13.html -o build/studio_3d_table_p13.ssir.json --w1=1160 --h1=720 --w2=1320 --h2=860")
  runBuiltCli("validate build/studio_3d_table_p13.ssir.json")
  runBuiltCli("extract ui/hybrid_widgets_p14.html -o build/hybrid_widgets_p14.ssir.json --w1=1100 --h1=720 --w2=1280 --h2=840")
  runBuiltCli("validate build/hybrid_widgets_p14.ssir.json")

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

task test_watchdog, "Run suite_watchdog self-test (timeout override/env exit 124, healthy/disabled exit 0)":
  mkDir("build/bin")
  exec "nim c -r -o:" & hostBinPath("suite_watchdog") & " tests/suite_watchdog.nim -- --self-test"

task test_abi_stress, "Run headless C ABI v2 stress, boundary, UTF-8, and determinism checks (tools/abi_stress.nim)":
  mkDir("build/bin")
  exec "nim c -r -o:" & hostBinPath("abi_stress") & " tools/abi_stress.nim"

task wasm_spike, "Phase B (ADR-010): build the toolchain spike to wasm32-wasi and run the Node harness":
  exec "nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/spike/ss_spike.nim out=build/wasm/ss_spike.wasm exports=ssAdd,ssFscale,ssSinSum nimcache=build/wasm-nimcache-spike"
  exec "node tools/wasm/spike/test_spike.js build/wasm/ss_spike.wasm"

task wasm_build, "Phase C (ADR-010): build the embeddable engine module to build/wasm/shapeshifter.wasm":
  exec "nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/shapeshifter_wasm.nim out=build/wasm/shapeshifter.wasm exports=malloc,free,ss_abi_version,ss_load_ir,ss_reset,ss_resize,ss_pointer,ss_wheel,ss_text,ss_key,ss_set_rows,ss_set_widget_mode,ss_frame,ss_drawcmd_count,ss_drawcmd_at,ss_drawcmd_text,ss_drawcmd_path,ss_drawcmd_grad,ss_asset_count,ss_asset_id,ss_asset_mime,ss_asset_b64,ss_event_count,ss_event_at,ss_event_target,ss_event_payload,ss_clipboard_set,ss_clipboard_get,ss_load_locale,ss_set_locale,ss_a11y_count,ss_a11y_at,ss_a11y_id,ss_a11y_parent,ss_a11y_name,ss_a11y_value,ss_a11y_hint nimcache=build/wasm-nimcache"

task wasm_test, "Phase C (ADR-010): wasm build + Node determinism harness against tools/wasm/hash_pins.txt (native ABI test runs in gate)":
  exec "nimble wasm_build"
  exec "node tools/wasm/test_wasm.js build/wasm/shapeshifter.wasm tests/fixtures/main.ssir.json"
  exec "node tools/wasm/test_wasm.js build/wasm/shapeshifter.wasm tests/fixtures/wasm_coverage.ssir.json - 800 600 rows"

task build_so, "Build native shared library exposing the flat engine C ABI v2 for ctypes/FFI callers":
  mkDir("build/lib")
  # Linker hardening per host: strip symbol table and set the runtime SONAME /
  # install name (Windows/MinGW has no ELF SONAME; only linker strip applies).
  let linkFlags =
    if hostOS == "windows":
      " --passL:-s"
    elif hostOS == "macosx":
      " --passL:-Wl,-x --passL:-Wl,-install_name,@rpath/libshapeshifter.dylib"
    else:
      " --passL:-s --passL:-Wl,-soname,libshapeshifter.so"
  exec "nim c -d:release --app:lib --noMain" & linkFlags &
    " -o:" & hostLibPath() & " tools/wasm/shapeshifter_wasm.nim"

task test_so, "Build native shared library and exercise the C ABI via std/dynlib (tools/so_smoke.nim)":
  exec "nimble build_so"
  mkDir("build/bin")
  exec "nim c -r -o:" & hostBinPath("so_smoke") & " tools/so_smoke.nim"

task golden_update, "Dry-run golden-pixel hash diff (pass -- --confirm on a clean tree to write)":
  exec "nim c -r tools/golden_update.nim"

task test_vulkan, "Run live Vulkan backend smoke test (requires display + Vulkan driver)":
  exec "nim c -r tests/test_vulkan_smoke.nim"

task check_apps_compile, "Type-check all eight demo mains against committed fixtures (nim check, no binary link)":
  ensureFixtures()
  for app in ["main", "showcase_main", "pipeline_main", "vault_main", "studio_main", "desk_main", "hybrid_main", "audit_showcase_main"]:
    exec "nim check src/app/" & app & ".nim"

task cross_check, "Compile-only cross-OS check of Windows/macOS backend branches":
  exec "nim check --os:windows --cpu:amd64 src/backends/icon_system.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/os_services.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_win32.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/pty_win32.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/win32_abi.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_win32_popup.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/native_popup.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/platform_native.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/render_backend.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/render_gl_3d.nim"
  exec "nim check --os:windows --cpu:amd64 src/backends/render_vulkan.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/icon_system.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/os_services.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_cocoa.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_cocoa_popup.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/native_popup.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/platform_native.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/render_backend.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/render_gl_3d.nim"
  exec "nim check --os:macosx --cpu:arm64 src/backends/render_vulkan.nim"

task check_apps, "Compile-only check of all eight demo mains (runs extract first)":
  exec "nimble extract"
  exec "nimble check_apps_compile"

task wasm_host_test, "Phase D (ADR-010): Node mock-canvas tests for the Canvas2D host translator":
  exec "node tools/wasm/host/test_host.js"

task test_serve, "Loopback regression test for the WASM demo static server (tools/wasm/serve.nim)":
  exec "nim c -r tests/test_serve.nim"

task test_lucide_icons, "Lucide icons companion package test (pkgs/shapeshifter-lucide-icons)":
  exec "nim c -r --path:src --path:pkgs/shapeshifter-lucide-icons/src pkgs/shapeshifter-lucide-icons/tests/test_lucide.nim"

task test_install, "Clean-room Nimble install smoke: isolated temp NIMBLE_DIR install + downstream consumer (umbrella + font_stb/vendor)":
  exec "nim c -r tools/install_smoke.nim"

task wasm_demo, "Phase D (ADR-010): stage and serve the browser demo (blocks; Ctrl-C to stop)":
  exec "nimble wasm_build"
  mkDir("build/wasm-demo")
  cpFile("tools/wasm/host/index.html", "build/wasm-demo/index.html")
  cpFile("tools/wasm/host/host.js", "build/wasm-demo/host.js")
  cpFile("build/wasm/shapeshifter.wasm", "build/wasm-demo/shapeshifter.wasm")
  cpFile("tests/fixtures/main.ssir.json", "build/wasm-demo/main.ssir.json")
  exec "nim c -r tools/wasm/serve.nim 8080 build/wasm-demo"

task gate, "Run full toolchain-free quality gate (audit + unit/conformance + watchdog self-test + C ABI stress + native WASM ABI + native shared-library smoke + host/server tests + templates/showcase checks + app type-check)":
  exec "nimble audit"
  exec "nimble test"
  exec "nimble conformance"
  exec "nimble test_watchdog"
  exec "nimble test_abi_stress"
  exec "nim c -r tests/test_wasm_api.nim"
  exec "nimble test_so"
  exec "nim check templates/contracts_reference.nim"
  exec "nim check templates/cdp_extractor_skeleton.nim"
  exec "nim check scripts/showcase.nim"
  exec "nimble check_apps_compile"
  exec "nimble wasm_host_test"
  exec "nimble test_serve"
  exec "nimble test_lucide_icons"

# NOTE: there is deliberately no `check` task -- Nimble's builtin `nimble check`
# only validates package metadata. The full quality gate is `nimble gate`.

task dev, "Extract HTML/CSS, run full quality gate, and launch the native Nim app (debug)":
  exec "nimble extract"
  exec "nimble gate"
  exec "nim c -r src/app/main.nim"

task check_size, "Build size-optimized stripped tiny binary and assert the docs/03 2.0 MB MVP size budget":
  ensureFixtures()
  mkDir("build/bin")
  let gcFlags = if hostOS == "macosx":
    "--passL:-Wl,-dead_strip"
  else:
    "--passC:-ffunction-sections --passC:-fdata-sections --passL:-Wl,--gc-sections"
  let tinyBin = hostBinPath("shapeshifter_app_tiny")
  exec "nim c -d:release -d:shapeshifterGui -d:shapeshifterTiny --opt:size " &
    gcFlags & " --passL:-s -o:" & tinyBin & " src/app/main.nim"
  exec "nim c -r tools/check_size.nim -- --self-test"
  exec "nim c -r tools/check_size.nim " & tinyBin & " 2000000"

task release, "Run full quality gate against committed fixtures, build linker-stripped single-binary release (-nim), and check its 4 MiB regression budget":
  ensureFixtures()
  mkDir("build/bin")
  exec "nimble gate"
  let appBin = hostBinPath("shapeshifter_app")
  exec "nim c -d:release -d:shapeshifterGui --passL:-s -o:" & appBin & " src/app/main.nim"
  exec "nim c -r tools/check_size.nim " & appBin & " 4194304"

task release_tiny, "Run full quality gate and build size-optimized stripped binary (-nim) with linker GC, minimal font, and no 3D/Vulkan":
  ensureFixtures()
  mkDir("build/bin")
  exec "nimble gate"
  exec "nimble check_size"
