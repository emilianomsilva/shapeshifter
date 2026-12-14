# shapeshifter

[![Nim 2.x](https://img.shields.io/badge/Nim-2.4%2B-FFE953?style=for-the-badge&logo=nim&logoColor=111827)](#stack--architecture)
[![OpenGL 3.3 Core](https://img.shields.io/badge/OpenGL-3.3%20Core-5586A4?style=for-the-badge&logo=opengl&logoColor=white)](#stack--architecture)
[![Zero WebView](https://img.shields.io/badge/Runtime%20WebView-Zero-10B981?style=for-the-badge)](#architecture-in-one-minute)
[![Chrome CDP](https://img.shields.io/badge/Extractor-Pure--Nim%20CDP-4285F4?style=for-the-badge&logo=googlechrome&logoColor=white)](#build-time-baking--dual-authoring)
[![Wayland & X11](https://img.shields.io/badge/Linux-Wayland%2FEGL%20%2B%20X11%2FGLX-FCC624?style=for-the-badge&logo=linux&logoColor=111827)](#verified-binaries--quality-gate)
[![FreeType & HarfBuzz](https://img.shields.io/badge/Typography-FreeType%20%2B%20HarfBuzz%20%2B%20BiDi-8B5CF6?style=for-the-badge)](#implemented-capabilities)
[![2D & 3D Engine](https://img.shields.io/badge/Graphics-2D%20Vector%2FPixel%20%2B%203D%20Meshes-EC4899?style=for-the-badge)](#2d--3d-engine-parity)
[![Conformance](https://img.shields.io/badge/Conformance-18%2F18%20JSON%20Suites-059669?style=for-the-badge)](#verified-binaries--quality-gate)
[![License: MIT](https://img.shields.io/badge/License-MIT-334155?style=for-the-badge)](#repository-governance)

**Build-time HTML/CSS to native desktop UI compiler and pure-Nim 2D/3D desktop engine.**
Zero runtime Chromium, zero WebView, zero Node.js, zero Python, and zero `libSDL2` required in native release binaries (`1.1 MB – 1.4 MB` on Linux x86_64).

---

## Stack & Architecture

| Layer | Purpose | Key Technologies / Constraints |
|---|---|---|
| **Tools & Extractor** (`tools/extractor/`, `tools/audit/`) | Build-time HTML/CSS baking & static architectural gate | Pure Nim 2.x, headless Chromium CDP over custom RFC 6455 WebSocket + FIPS 180-4 SHA-1, strict LOC (`<= 350` soft / `450` hard) & import boundary enforcement |
| **Contracts** (`src/contracts/`) | Language-agnostic IR, scene, event, widget, and draw schemas | Fixed-width primitives (`float32`, `int32`, `uint8`), zero OS/GPU/FFI imports, 1:1 with `spec/*.json` |
| **Pure Headless Core** (`src/core/`) | Deterministic runtime engine (compiles & tests with no GPU/display) | Anchor solver, Flexbox/Grid reflow, reverse Z-order hit-test, UTF-8 rune editing, UAX #29/#9 BiDi, i18n 5-step fallback, `VirtualList`, sortable `Table`, form widgets, `Scene2D`, `Scene3D`, `art2d` PNG/Bezier/Anime |
| **Widget Layer** (`src/widgets/`) | Flutter-style declarative UI + hybrid HTML embedding | Constraints-Down / Sizes-Up 3-pass flex layout, scoped keyed reconciler, Light/Dark CSS theme reskinning, `BakedView`, `mountWidgetsInViewport`, `table`/`textArea`/`richText`/`radio`/`select`/`slider` widgets (Phase 16), `wrap` flow layout, `spacer`, word-wrapping text, and ADR-008 event router + closure sugar (Phase 17) |
| **Swappable Backends** (`src/backends/`) | Native windowing, GPU shaders, typography & image decoding | Zero-SDL2 Linux `X11/GLX` & `Wayland/EGL`, Win32/Cocoa ABI adapters, OpenGL 3.3 Core SDF & Blinn-Phong 3D (`GLSL 330`), CPU RGBA rasterizer, FreeType + HarfBuzz + `stb_truetype` + `stb_image` (PNG/JPEG) |

---

## Architecture in One Minute

At **build time**, `tools/extractor/` drives locally installed Chrome/Chromium/Brave/Edge via Chrome DevTools Protocol across two reference resolutions (e.g. `1000x700` & `1200x800`), resolves CSS Grid/Flexbox rects, pseudo-states (`:hover`, `:active`, `:focus`), typography, `:root` + `:root[data-theme="light"]` tokens, linear resize anchors, tables, form controls, `<svg>` paths, and declarative `<ss-sprite>` / `<ss-mesh>` scenes into `build/*.ssir.json`.

At **runtime**, your Nim binary embeds the `.ssir.json` (and optional locales/fonts via `staticRead`) and runs **100% natively**:
1. Input events update deterministic state in `src/core/` & `src/widgets/`.
2. The UI emits `DrawCmd` and `Scene3DFrame` buffers.
3. `src/backends/` renders crisp SDF rounded rectangles, shadows, gradients, GPU glyphs, 2D sprites/paths, and Z-buffered 3D geometry directly to OpenGL 3.3 Core with an event-driven idle loop.

---

## Implemented Capabilities

### Build-Time Baking & Dual Authoring
- **100% Pure-Nim Chrome CDP Extractor**: No Node.js, Python, Playwright, or Puppeteer.
- **Hybrid Dual Authoring**: Author screens in HTML/CSS (`ui/*.html`), in declarative Flutter-style Nim widgets (`src/widgets/`), or mix both — embed `.ssir.json` cards inside widgets via `bakedView` or mount live widget trees inside HTML `data-viewport` via `mountWidgetsInViewport`.
- **Dual Light & Dark Theme Parity**: `:root` and `:root[data-theme="light"]` extract sparse `themeTokens` and `lightThemeTokens` (supporting both `--bg-*` and `--ss-bg-*` prefixes), reskinning baked HTML shells, embedded `BakedView` cards, borders, gradients, `<select>` popups, `<textarea>` gutters, rich code pills, scrollbars, and 3D viewports consistently.

### 2D & 3D Engine Parity
Equal 2D and 3D scene capabilities work through **both** the Chrome CLI (`data-scene2d` / `<ss-sprite>`, `data-scene3d` / `<ss-mesh>` / `<ss-camera>` / `<ss-light>`) and the Widget Engine (`scene2dView`, `scene3dView`), running on both OpenGL 3.3 Core hardware acceleration and the headless CPU rasterizer:
- **Complex 3D Forms** (`src/core/mesh3d_forms.nim`, `src/core/scene3d.nim`, `src/backends/render_gl_3d.nim`): `g3Box`, `g3Sphere`, `g3Plane`, `g3Cylinder`, `g3Cone`, `g3Torus`, `g3Icosphere`, `g3Helix`, and wave heightfield `g3CustomMesh` with Blinn-Phong specular, hemisphere bounce, Fresnel rim lighting, wireframe mode, and ancestor/clip viewport scissoring.
- **2D Pixel, Vector & Anime Art** (`src/core/art2d.nim`, `src/core/scene2d.nim`): Pure-Nim zlib-stored RGBA8 PNG encoder (`encodeRgbaToPngBase64`), integer-upscaled animated pixel sprites (`pixel_knight_0`/`1`), Cubic Bezier vector compass, and animated cel-shaded anime character (eye blink, scarf flutter, aura pulse) plus dual 2D-over-3D HUD overlay pass.

### Text, Typography, Forms & Native OS Integration
- **Unicode & BiDi**: UTF-8 rune indexing everywhere, UAX #29 graphemes, UAX #9 BiDi + RTL mirroring, CLDR pluralization, 5-step locale fallback (`activeLocale -> baseLang -> fallbackLocale -> htmlFallback -> rawKey`), FreeType/HarfBuzz shaping + `stb_truetype` atlas.
- **Interactive Controls**: Sortable multi-column `nkTable`, `nkVirtualList` with draggable scrollbars, multi-line `nkTextArea` with Undo/Redo & line numbers, rich inline text (`nkRichText`), and `nkCheckbox` / `nkRadio` / `nkSelect` / `nkSlider` — all also available as declarative widgets (`table`, `textArea`, `richText`, `radio`, `select`, `slider`) with retained sort/scroll/undo state across rebuilds (Phase 16, `spec/conformance/test_widget_forms_v1.json`).

---

## Verified Binaries & Quality Gate

Verified on Linux x86_64 (Nim 2.4.2, zero warnings, zero errors under strict `nim.cfg`); baseline re-verified 2026-12-11 (Phases 15.1 + 16): `nimble gate` + `nimble extract` (7 screens) exit 0, release binaries rebuilt with `-d:release -d:shapeshifterGui`:

| Check / Artifact | Measured Result |
|---|---|
| `nimble audit` | **0 violations** (strict `nim.cfg`, layer allowlists, derived enum exhaustiveness) |
| `nimble test` | **100% passing** headless unit test suites |
| `nimble conformance` | **18/18** language-agnostic JSON conformance suites passing |
| Live GPU & Chrome CDP Suites | `test_native_gl_smoke.nim` (X11/GLX + Wayland/EGL, 4K, 120Hz), `test_gpu_smoke.nim`, `test_extractor_cdp.nim` all passing |
| `build/bin/shapeshifter_app` | **1,064,736 B (1.02 MiB)** (`-d:release`, `ldd`: only `libm`/`libc`, zero `libSDL2`) |
| `build/bin/shapeshifter_hybrid` | **1,392,664 B (1.33 MiB)** (`-d:release`, zero `libSDL2`, HTML shell + Flutter widgets + Phase 17 forms/wrap panel + 2D/3D) |
| `build/bin/shapeshifter_studio` | **1,080,896 B (1.03 MiB)** (`-d:release`, formatted table + form controls + 2D/3D viewport) |
| `build/bin/shapeshifter_desk` | **1,178,600 B (1.12 MiB)** (`-d:release`, Quant Workbench + `ClassDeltas` + split-docking) |
| `build/bin/shapeshifter` | **788,144 B (0.75 MiB)** release (Unified CLI + Chrome CDP extractor + IR validator; debug builds are larger) |

---

## Quick Start

### Prerequisites
- **Nim >= 2.4.0** (verified on Nim 2.4.2)
- **Google Chrome, Chromium, Brave, or Edge** (used **only** at build time for `extract`)
- **System dev headers**: OpenGL / X11 / Wayland client headers on Linux (zero `libSDL2` needed for native zero-SDL2 builds; optional SDL2 dev headers for `test_gpu_smoke.nim`)

### Build, Verify & Run

```bash
# 1. Extract all sample HTML/CSS screens via headless Chrome CDP
nimble extract

# 2. Run static audit + all 16 unit suites + all 18 JSON conformance suites
nimble gate

# 3. Build stripped single-binary release (-nim)
nimble release

# 4. Build & launch showcase binaries directly
nim c -d:release -o:build/bin/shapeshifter_hybrid src/app/hybrid_main.nim && ./build/bin/shapeshifter_hybrid
nim c -d:release -o:build/bin/shapeshifter_studio src/app/studio_main.nim && ./build/bin/shapeshifter_studio
nim c -d:release -o:build/bin/shapeshifter_desk   src/app/desk_main.nim   && ./build/bin/shapeshifter_desk
nim c -d:release -o:build/bin/shapeshifter_pipeline src/app/pipeline_main.nim && ./build/bin/shapeshifter_pipeline
nim c -d:release -o:build/bin/shapeshifter_showcase src/app/showcase_main.nim && ./build/bin/shapeshifter_showcase
nim c -d:release -o:build/bin/shapeshifter_vault    src/app/vault_main.nim    && ./build/bin/shapeshifter_vault
nim c -d:release -o:build/bin/shapeshifter_main    src/app/main.nim          && ./build/bin/shapeshifter_main
```

### Nim-Only CLI (ADR-007)

shapeshifter is **Nim-only**: [`adr/ADR-007-nim-only-target.md`](adr/ADR-007-nim-only-target.md) (2026-12-11) supersedes ADR-003's multi-target plan. The `spec/*.json` schemas and `spec/conformance/*.json` suites remain the frozen, language-agnostic contract reference, and non-Nim targets (`-rust`, `-odin`, `-go`, `-zig`, `-c`, `-py`) are rejected explicitly with exit code 2.

```bash
shapeshifter extract ui/main.html -o build/main.ssir.json
shapeshifter validate build/main.ssir.json
shapeshifter check -nim
shapeshifter build -nim --release
```

### Use as a Nimble Package (v0.3.1)

shapeshifter is publish-ready as a Nimble package (MIT for the code; the bundled
Inter font stays SIL OFL-1.1 and the vendored stb headers stay public domain —
see [`LICENSE`](LICENSE)). It is **not yet submitted to the public Nimble
registry**; install from a local clone:

```bash
git clone https://github.com/emilianomsilva/shapeshifter.git
cd shapeshifter
nimble install
```

Note: the binary Nimble installs from this package is named
`shapeshifter_cli` (the `bin` entry); the repo-local `build_cli` task outputs
`build/bin/shapeshifter` instead. In your consuming package, declare the
dependency in your `.nimble` file
(`requires "shapeshifter >= 0.3.1"`). Verified with an isolated
`NIMBLE_DIR` clean-room consumer: `nimble install` succeeds (CLI binary built
and installed) and a downstream program importing only `shapeshifter` builds
and runs headlessly.

Then, in your own Nim program, the umbrella module exposes the pure headless
surface (contracts + core engine entry points + the widget layer — no display,
GPU, or browser required):

```nim
import shapeshifter

var screen = parseScreenIr(staticRead("main.ssir.json"))
# ... build a widget tree with row()/button()/..., reconcileAndLayout(...),
# step input with updateInteraction(...)/processTextInput(...), and emit
# painter's-order DrawCmds with buildFrameDrawCmds(...).
```

Deeper modules remain importable by full path (e.g. `shapeshifter/core/scene3d`,
`shapeshifter/widgets/widgets`, `shapeshifter/backends/font_stb` — the vendored
stb headers ship inside the package under `vendor/`). Native backends are
deliberately **not** re-exported by the umbrella; import them by full path only
in desktop apps. The Chrome CDP extractor (`tools/extractor/`) is a repo-local
build-time tool and is **not** part of the installed package: clone the repo
and run `nimble extract` there to bake HTML.
Verify the package surface headlessly with `nimble test_package`.

### WebAssembly Engine + Browser Demo (ADR-010)

The pure engine (contracts + core, no extractor/backends) also compiles to a
**wasm32-wasi reactor module** with a flat C ABI (`ss_load_ir`, `ss_pointer`,
`ss_text`, `ss_key`, `ss_frame`, `ss_drawcmd_*`, `ss_asset_*`, `ss_event_*`),
driven by a thin **Canvas2D browser host** served by a pure-Nim static server.
Native and wasm builds are pinned to the same DrawCmd-stream hash
(`SS_HASH`, `tests/test_wasm_api.nim` ↔ `tools/wasm/test_wasm.js`); measured
in headless Chrome: **cmds=24, fps=60** on the main showcase screen.

```bash
# Toolchain: wasi-sdk, OR Debian/Ubuntu: apt install clang lld wasi-libc libclang-rt-dev-wasm32
nimble wasm_spike     # Phase B toolchain proof (Node harness)
nimble wasm_test      # Phase C: native ABI tests + wasm determinism harness
nimble wasm_host_test # Phase D: Canvas2D translator mock-canvas tests
nimble wasm_demo      # Phase D: build + serve http://127.0.0.1:8080 (Ctrl-C to stop)
```

Machine-specific paths go through `SS_WASM_SYSROOT` / `SS_WASM_CLANG` /
`SS_WASM_LD_DIR` / `SS_WASM_RESOURCE_DIR` (see `tools/wasm/wasm_build.nim`);
the strict repo `nim.cfg` is never weakened. v1 limits: debug-profile wasm,
deterministic built-in text measurer + empty clipboard inside the module,
uniform corner radius in the Canvas2D host. Full rationale: `adr/ADR-010-wasm-target.md`.

---

## Current Limitations

Documented transparently in [docs/13_FLUTTER_STYLE_WIDGET_SPEC.md](docs/13_FLUTTER_STYLE_WIDGET_SPEC.md#10-theme-parity-2d3d-engine-parity--current-limitations) and [docs/09_WEBVIEW_PARITY_VISION.md](docs/09_WEBVIEW_PARITY_VISION.md#4-current-implementation-status--known-limitations):

- **Media Formats**: Runtime image decoding (`src/vendor/stb_image.h`) covers **PNG, JPEG, and GIF (first frame only)** (no runtime PDF, WebP, animated GIF playback, or arbitrary SVG XML DOM parsing); GPU image textures use trilinear mipmaps (Phase 18.2), glyph atlases stay un-mipmapped. `<ss-sprite kind="image" src=...>` local/data-URI sources are inlined at bake time (Phase 18.4); remote http(s) sprite sources are not fetched. (For offline/CI builds without Chrome, copy committed fixtures: `mkdir -p build && cp tests/fixtures/*.ssir.json build/`.)
- **3D & 2D Feature Ceiling**: 3D supports Blinn-Phong + PBR metallic/roughness terms (Phase 20.4), hemisphere/rim lighting, wireframe, directional shadow mapping (Phase 20.3, opt-in `castShadow`/`receiveShadow`), and a 4x MSAA resolve (Phase 20.1) in the GL renderer (software renderer: shadows + PBR terms, no MSAA). Still absent: shadow-casting wireframes, glTF skeletal animation, and spatial audio. `Sprite2DNode.blend` additive/multiply modes are implemented in both renderers (Phase 18.1).
- **OS Backends**: Native Linux X11/GLX and Wayland/EGL paths run live GPU tests. Wayland clipboard via `wl_data_device` (selection source/offer, `src/backends/wayland_clipboard.nim`) and `wp_cursor_shape_manager_v1` cursor shapes are implemented (Phase 19.1, live-verified on this compositor; serve-on-poll semantics). Win32 and Cocoa adapters remain ABI-checked on Linux and **unverified on physical Windows/macOS hardware** per ADR-007 decision D2 — CI runs them non-blocking (`.github/workflows/ci.yml`).
- **Widget Event Handling**: Widgets are descriptive trees; events are dispatched by widget `id` from the `seq[UiEvent]` stream. ADR-008 (accepted 2026-12-11, implementation in Phase 17) adds both a portable event-by-ID router and Nim closure sugar (`onPress`-style fields) on top of it.
- **Targets**: Nim only (ADR-007, superseding ADR-003). Other `-<lang>` targets exit 2 by design.

---

## Repository Map & Documentation

### Specifications & Guides
- **Plain-English Onboarding**: [docs/00_NON_CODER_GUIDE.md](docs/00_NON_CODER_GUIDE.md) · [docs/01_GLOSSARY.md](docs/01_GLOSSARY.md) · [docs/12_TROUBLESHOOTING_AND_FAQ.md](docs/12_TROUBLESHOOTING_AND_FAQ.md)
- **Architecture & Strict Quality**: [docs/02_ARCHITECTURE.md](docs/02_ARCHITECTURE.md) · [docs/03_STRICT_COMPILATION_AND_QUALITY.md](docs/03_STRICT_COMPILATION_AND_QUALITY.md) · [docs/11_TESTING_AND_CONFORMANCE.md](docs/11_TESTING_AND_CONFORMANCE.md)
- **Subsystems**: [docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md](docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md) · [docs/05_INTERACTION_AND_TEXT_ENGINE.md](docs/05_INTERACTION_AND_TEXT_ENGINE.md) · [docs/06_RENDERER_AND_PLATFORM_SPEC.md](docs/06_RENDERER_AND_PLATFORM_SPEC.md) · [docs/07_I18N_AND_L10N_SPEC.md](docs/07_I18N_AND_L10N_SPEC.md)
- **Roadmap, Flutter-Style Widgets & Targets**: [docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md](docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md) · [docs/09_WEBVIEW_PARITY_VISION.md](docs/09_WEBVIEW_PARITY_VISION.md) · [docs/10_MULTI_LANGUAGE_TARGET_SPEC.md](docs/10_MULTI_LANGUAGE_TARGET_SPEC.md) · [docs/13_FLUTTER_STYLE_WIDGET_SPEC.md](docs/13_FLUTTER_STYLE_WIDGET_SPEC.md)

### Schemas, Conformance & Showcase Fixtures
- **Schemas**: [spec/ir_schema_v1.json](spec/ir_schema_v1.json) · [spec/ir_schema_v2.json](spec/ir_schema_v2.json) · [spec/draw_cmd_schema_v1.json](spec/draw_cmd_schema_v1.json) · [spec/draw_cmd_schema_v2.json](spec/draw_cmd_schema_v2.json) · [spec/i18n_catalog_schema_v1.json](spec/i18n_catalog_schema_v1.json) · [spec/css_supported_subset.md](spec/css_supported_subset.md)
- **Conformance Suites (`spec/conformance/`)**: 18 cross-language JSON vector suites covering v1 core, v2 rich visuals/motion/typography/flex/a11y/reactive/tables/forms, and widget layout/reconciliation.
- **Showcase UIs (`ui/`)**: `main.html`, `showcase_phase9.html`, `cloud_pipeline_p10.html`, `media_vault_p11.html`, `quant_desk_p12.html`, `studio_3d_table_p13.html`, `hybrid_widgets_p14.html`.

### Repository Governance
- [AGENTS.md](AGENTS.md) · [CONTRIBUTING_LLM.md](CONTRIBUTING_LLM.md) · [PROGRESS.md](PROGRESS.md) · [nim.cfg](nim.cfg) · [shapeshifter.nimble](shapeshifter.nimble) · `adr/ADR-001`..`ADR-011` (ADR-007 supersedes ADR-003: Nim-only) · [`LICENSE`](LICENSE) (MIT; Inter font OFL-1.1, stb headers public domain)
