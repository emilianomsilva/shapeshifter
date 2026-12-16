# 11 - Testing Strategy & Universal Conformance Suite

Automated tests are the deterministic feedback loop that keeps AI-maintained code accurate across sessions and certifies exact behavior of the `-nim` engine against the frozen language-agnostic spec (ADR-007: Nim-only; non-Nim targets are not roadmap items).

---

## 1. The 6-Layer Verification Pyramid

| Layer | Location / Command | Headless (No GPU)? | Speed Target | Purpose |
|---|---|---|---|---|
| **1. Static Audit** | `tools/audit/audit.nim` (`nimble audit`) | YES | < 0.5 s | Enforces Ship-of-Theseus import boundaries, pure-layer stdlib allowlists, zero Node/Python/shell, JS only in `tools/wasm/`, file LOC limits, no bare `except:`, exhaustive core enum `case`, no `--hints:off`, strict cfg tokens, and anti-drift guards. |
| **2. Universal Conformance Suite** | `spec/conformance/*.json` + `tests/test_conformance.nim` (`nimble conformance`) | YES | ~1 s | Proves exact mathematical and behavioral parity of the `-nim` engine against the frozen spec (19 JSON suites, `inc suiteCount`/`Suite()` counts audit-guarded). |
| **3. Unit Tests** | `tests/test_all.nim` (`nimble test`, 42 suites) | YES | seconds | Tests contracts, `ws_client`, anchor/IR validators, core engine, phases, widgets parity A–H, backends/software render, app/CLI, document/forms/typography, icons/fonts, audit fixes/scroll, retained state, and `ir_hydrate`; also pulls `test_package_umbrella` transitively via `test_contracts` and invokes five `test_direct_coverage*.nim` modules directly in `main()`. |
| **4. Gate Extras** | `nimble gate` | YES | seconds | Native `tests/test_wasm_api.nim`, `nimble test_so` (native shared-library smoke), `nimble test_watchdog` (watchdog self-test), `nimble test_abi_stress` (C ABI v2 stress/boundary/UTF-8/determinism checks compiled to `build/bin/abi_stress`), `nim check` of both templates + `scripts/showcase.nim`, `nimble check_apps_compile` (`nim check` of 8 demo app mains), `nimble wasm_host_test` (Node mock-canvas translator tests), and `nimble test_serve` (loopback static-server regression). Template locale JSON/HTML and full fixture MANIFEST hashes are validated by `nimble audit`. |
| **5. Live Extractor Integration Test** | `tests/test_extractor_cdp.nim` (`nimble test_live`) | YES (headless Chrome) | 2-5 s | Runs extraction against real Chrome/Chromium and verifies valid IR schema, inferred anchors, `parentClipId`, pseudo-states, scenes/forms/widgets, and temp-profile cleanup. |
| **6. Live GPU / Standalone Tests** | `test_native_gl_smoke`, `test_gpu_smoke`, `nimble test_install`, `nimble test_vulkan`, `nimble test_package` | GPU / Chrome / Nimble install dependent | manual / CI `live`/`gate` | Live GL/Vulkan smokes (CI `live` job runs `nimble test_vulkan` under Xvfb), clean-room package install smoke (CI gate job Linux step), downstream umbrella smoke. `test_so`, `test_watchdog`, `test_abi_stress`, `test_serve`, and `wasm_host_test` are part of `nimble gate`. |

### 1.1 Standalone Test Allowlist (Audit-Guarded)

`tools/audit/drift_guards.nim` requires every `tests/test_*.nim` to be registered in `tests/test_all.nim` (imported directly or transitively, with its exported `run*Tests*` proc called) or listed in the explicit standalone allowlist: `test_conformance`, `test_extractor_cdp`, `test_gpu_smoke`, `test_native_gl_smoke`, `test_serve`, `test_vulkan_smoke`, and `test_wasm_api`. `test_package_umbrella` is imported by `test_contracts` and therefore runs inside `test_all` without adding a suite count.

### 1.2 Direct Coverage Modules (TA-08)

Five headless modules (`test_direct_coverage`, `test_direct_coverage_core_b`, `test_direct_coverage_widgets`, `test_direct_coverage_widgets_b`, `test_direct_coverage_backends`) import previously transitive-only modules directly and assert their behavior with the deterministic mock measurer: core breakpoint/easing/grid/icon vectors/IR loaders; mesh builders, docking, inspector, class deltas, physics, text wrap/scrollbars, document view, and scene2d; widget catalog chrome/icons/media/surfaces, theme_ext, scope, animation, notifier, scroll/semantics/widgets_core; event router, navigator, reconciler mount/state, and document_widget; and headless backend helpers (SDL ABI/popup math, Wayland descriptors, SVG, software/GL-3D mock/Vulkan shapes, font fallback). `tests/test_all.nim` imports all five and invokes their exported `run*Tests*` procs directly from `main()` (no wrapper), so the audit's guarded unit-suite count includes them and totals 42 (37 plus 5). Keep suite counts in README, AGENTS, CONTRIBUTING, docs/03, docs/09, and docs/11 aligned whenever a suite is added or removed.

### 1.3 Per-Suite Timeout Watchdog (TA-07)

`tests/test_all.nim` and `tests/test_conformance.nim` wrap each suite call in `withSuiteWatchdog("<name>")` from `tests/suite_watchdog.nim`. After `ensureRepoRoot()`, the runner calls `watchdogInit()`, which reads env `SS_SUITE_TIMEOUT_MS` (default `120000` ms; `0` disables the watchdog). A lightweight background thread polls the active suite name and `std/monotimes` start time; if a suite exceeds the limit it prints `SUITE TIMEOUT: <name> exceeded <limit>ms ...` to stderr and exits immediately with code `124`. `watchdogShutdown()` stops and joins the thread at the end of `main()` (also via `defer`), so healthy runs exit normally without the thread keeping the process alive.

Limitations: this watchdog detects hangs only; it does not provide process isolation. Suites still run sequentially in a single process, and a `doAssert` panic under `--panics:on` aborts without unwinding `defer`/cleanup, so per-suite subprocess isolation and abort-safe cleanup remain future work. Self-test: `nimble test_watchdog` (run inside `nimble gate`; compiles to `build/bin/suite_watchdog` so no binary lands in `tests/`) verifies timeout override/env exit `124` with the named diagnostic, healthy shutdown exit `0`, and `0`-disabled exit `0`.

---

## 2. Deterministic Headless Mocks (`tests/mocks/mock_backends.nim`)

To verify text selection, horizontal scroll, click-to-caret, ellipsis truncation, `shrinkToFit`, clipboard, and `DrawCmd` generation with zero SDL2/OpenGL dependencies, the Nim conformance runner implements these exact two mocks:

### 2.1 Conformance `TextMeasurer` (Exact Formula)
Every Unicode code point (rune) — regardless of UTF-8 byte length (`'a'`, `'ç'`, `'ã'`, `'€'`, `'日'`) and regardless of `fontWeight` — has exact logical advance width:

$$\text{width}(\text{text}, \text{fontSize}, \text{fontWeight}, \text{mono}) = \text{float32}(\text{runeLen}(\text{text})) \times (\text{fontSize} \times 0.5)$$

At `fontSize = 16.0'f32`, every Unicode rune is exactly `8.0'f32` logical pixels wide. The mock accepts the optional `mono: bool = false` argument (ADR-018) and ignores it.

### 2.2 Conformance `ClipboardOps`
Backed by an in-memory `var clipText: string = ""` string captured by closure (`getText` returns `clipText`, `setText` assigns `clipText`).

---

## 3. The Golden Conformance Suites (`spec/conformance/`)

19 suites (count derived in `tests/test_conformance.nim` `main()` and audit-guarded against `README.md`, `AGENTS.md`, `CONTRIBUTING_LLM.md`, `docs/03`, `docs/11`, and the runner's `Suite()` + `inc suiteCount` counts; table summarizes the spec files):

| File | Coverage (generated summary) |
|---|---|
| [test_a11y_and_os_v2.json](../spec/conformance/test_a11y_and_os_v2.json) | screen-level. a11y_and_os_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_anchor_solver_v1.json](../spec/conformance/test_anchor_solver_v1.json) | 24 case(s). anchor_solver conformance vectors (screen-level assertions; see the JSON spec). |
| [test_flex_solver_v2.json](../spec/conformance/test_flex_solver_v2.json) | screen-level. flex_solver_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_golden_pixels_v1.json](../spec/conformance/test_golden_pixels_v1.json) | 8 case(s). Phase 20.2 deterministic CPU golden-pixel vectors: FNV-1a-64 hash (hex) over the full RGBA8 software-render... |
| [test_i18n_v1.json](../spec/conformance/test_i18n_v1.json) | 25 case(s). i18n conformance vectors (screen-level assertions; see the JSON spec). |
| [test_interaction_v1.json](../spec/conformance/test_interaction_v1.json) | screen-level. interaction conformance vectors (screen-level assertions; see the JSON spec). |
| [test_phase12_reactive_v2.json](../spec/conformance/test_phase12_reactive_v2.json) | screen-level. phase12_reactive_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_phase13_tables_forms_v2.json](../spec/conformance/test_phase13_tables_forms_v2.json) | screen-level. phase13_tables_forms_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_phase7_visuals_v2.json](../spec/conformance/test_phase7_visuals_v2.json) | screen-level. Verifies IR v2 parsing, emission of cmdShadow/cmdGradient/cmdImage/cmdPath, asymmetric radii/per-side borde... |
| [test_phase8_animation_and_overlay_v2.json](../spec/conformance/test_phase8_animation_and_overlay_v2.json) | 6 case(s). phase8_animation_and_overlay_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_phase9_typography_bidi_v2.json](../spec/conformance/test_phase9_typography_bidi_v2.json) | 26 case(s). phase9_typography_bidi_v2 conformance vectors (screen-level assertions; see the JSON spec). |
| [test_terminal_v1.json](../spec/conformance/test_terminal_v1.json) | 12 case(s). ADR-011 embedded terminal: VT byte-stream parser subset (ground/ESC/CSI/OSC, SGR, scroll regions, alternate... |
| [test_utf8_text_editing_v1.json](../spec/conformance/test_utf8_text_editing_v1.json) | 7 case(s). utf8_text_editing conformance vectors (screen-level assertions; see the JSON spec). |
| [test_virtual_list_and_draw_v1.json](../spec/conformance/test_virtual_list_and_draw_v1.json) | 24 case(s). virtual_list_and_draw conformance vectors (screen-level assertions; see the JSON spec). |
| [test_widget_events_v1.json](../spec/conformance/test_widget_events_v1.json) | 23 case(s). ADR-008 portable widget event router semantics (Phase 17): dispatch priority exact (id,kind) > kind wildcar... |
| [test_widget_forms_v1.json](../spec/conformance/test_widget_forms_v1.json) | 2 case(s). Phase 16 widget forms/table catalog: intrinsic layout rects (mock measurer runeLen*fontSize*0.5, base fontS... |
| [test_widget_layout_v1.json](../spec/conformance/test_widget_layout_v1.json) | 9 case(s). Language-agnostic conformance suite for Flutter-style BoxConstraints, 3-pass Flex layout, Alignments, Stack... |
| [test_widget_reconciler_v1.json](../spec/conformance/test_widget_reconciler_v1.json) | 2 case(s). Language-agnostic conformance suite for Flutter-style keyed reconciliation preserving UTF-8 TextInput caret... |
| [test_widget_wrap_v1.json](../spec/conformance/test_widget_wrap_v1.json) | 3 case(s). Phase 17 wkWrap greedy flow layout (docs/13 Section 5.2): children fill lines along the horizontal main axi... |

Layer-4 note: `nimble extract` builds the CLI and extracts+validates the 7 showcase screens; the live Chrome CDP suite is `tests/test_extractor_cdp.nim` (`nimble test_live`, not part of `nimble gate`).

**Golden-pixel determinism (deterministic stb path):** `tests/conformance_golden.nim` renders `spec/conformance/test_golden_pixels_v1.json` on the CPU software rasterizer. Its `embedded_text_render` case pins render environment settings (`SHAPESHIFTER_HINTING=slight`, `SHAPESHIFTER_AA=1`, `SHAPESHIFTER_LCD=none`, `SHAPESHIFTER_GAMMA=1.0`, `SHAPESHIFTER_LCD_FILTER=default`, `SHAPESHIFTER_STEM_DARKENING=1`) and loads the embedded `src/vendor/fonts/Inter-Regular.ttf` through `initFontEngine(..., useFreeType = false)` (stb_truetype fallback), so its FNV-1a-64 hash does not depend on host FreeType/fontconfig settings. `tools/golden_lib.nim` is shared with the update tool; recompute hashes only with `nimble golden_update -- --confirm` on a clean tree.

---

## 4. Floating-Point Comparison Policy

In `tests/test_conformance.nim`, compare all `float32` coordinates, dimensions, font sizes, and anchor coefficients with tolerance:

```nim
abs(actual - expected) <= 0.01'f32
```

Exact equality (`==`) is required for integers (`int32`, `uint8` color channels), booleans, enum tags, event sequences, strings, and command list lengths.
