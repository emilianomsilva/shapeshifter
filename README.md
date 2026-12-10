# shapeshifter

[![Nim 2.x](https://img.shields.io/badge/Nim-2.4%2B-FFE953?style=for-the-badge&logo=nim&logoColor=111827)](#stack--architecture)
[![OpenGL 3.3 Core](https://img.shields.io/badge/OpenGL-3.3%20Core-5586A4?style=for-the-badge&logo=opengl&logoColor=white)](#stack--architecture)
[![Zero WebView](https://img.shields.io/badge/Runtime%20WebView-Zero-10B981?style=for-the-badge)](#architecture-in-one-minute)
[![Chrome CDP](https://img.shields.io/badge/Extractor-Pure--Nim%20CDP-4285F4?style=for-the-badge&logo=googlechrome&logoColor=white)](#build-time-baking--dual-authoring)
[![Wayland & X11](https://img.shields.io/badge/Linux-Wayland%2FEGL%20%2B%20X11%2FGLX-FCC624?style=for-the-badge&logo=linux&logoColor=111827)](#verified-binaries--quality-gate)
[![FreeType & HarfBuzz](https://img.shields.io/badge/Typography-FreeType%20%2B%20HarfBuzz%20%2B%20BiDi-8B5CF6?style=for-the-badge)](#implemented-capabilities)
[![2D & 3D Engine](https://img.shields.io/badge/Graphics-2D%20Vector%2FPixel%20%2B%203D%20Meshes-EC4899?style=for-the-badge)](#2d--3d-engine-parity)
[![Conformance](https://img.shields.io/badge/Conformance-14%2F14%20JSON%20Suites-059669?style=for-the-badge)](#verified-binaries--quality-gate)
[![License: MIT](https://img.shields.io/badge/License-MIT-334155?style=for-the-badge)](#repository-governance)

**Build-time HTML/CSS to native desktop UI compiler and pure-Nim 2D/3D desktop engine.**
Zero runtime Chromium, zero WebView, zero Node.js, zero Python, and zero `libSDL2` required in native release binaries (`1.1 MB – 1.4 MB` on Linux x86_64).

---

## GitHub About (Copy-Paste Metadata)

- **Description** (`211 chars`):
  > Build-time HTML/CSS to native desktop UI compiler & pure-Nim engine: pure-Nim headless Chrome CDP baking, Flutter-style retained widgets, OpenGL 3.3 SDF & 3D rendering, Wayland/X11 native backends, zero WebView.
- **Topics / Stack Tags**:
  `nim` · `nim-lang` · `gui` · `desktop-ui` · `html-to-native` · `zero-webview` · `opengl` · `opengl-3-3` · `chrome-devtools-protocol` · `flutter-style-widgets` · `sdf-rendering` · `2d-engine` · `3d-engine` · `wayland` · `x11` · `harfbuzz` · `freetype` · `i18n` · `cross-platform`

---

## Stack & Architecture

| Layer | Purpose | Key Technologies / Constraints |
|---|---|---|
| **Tools & Extractor** (`tools/extractor/`, `tools/audit/`) | Build-time HTML/CSS baking & static architectural gate | Pure Nim 2.x, headless Chromium CDP over custom RFC 6455 WebSocket + FIPS 180-4 SHA-1, strict LOC (`<= 350` soft / `450` hard) & import boundary enforcement |
| **Contracts** (`src/contracts/`) | Language-agnostic IR, scene, event, widget, and draw schemas | Fixed-width primitives (`float32`, `int32`, `uint8`), zero OS/GPU/FFI imports, 1:1 with `spec/*.json` |
| **Pure Headless Core** (`src/core/`) | Deterministic runtime engine (compiles & tests with no GPU/display) | Anchor solver, Flexbox/Grid reflow, reverse Z-order hit-test, UTF-8 rune editing, UAX #29/#9 BiDi, i18n 5-step fallback, `VirtualList`, sortable `Table`, form widgets, `Scene2D`, `Scene3D`, `art2d` PNG/Bezier/Anime |
| **Widget Layer** (`src/widgets/`) | Flutter-style declarative UI + hybrid HTML embedding | Constraints-Down / Sizes-Up 3-pass flex layout, scoped keyed reconciler, Light/Dark CSS theme reskinning, `BakedView`, `mountWidgetsInViewport` |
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
- **Interactive Controls**: Sortable multi-column `nkTable`, `nkVirtualList` with draggable scrollbars, multi-line `nkTextArea` with Undo/Redo & line numbers, rich inline text (`nkRichText`), and `nkCheckbox` / `nkRadio` / `nkSelect` / `nkSlider`.

---

## Verified Binaries & Quality Gate

Verified on Linux x86_64 (Nim 2.4.2, zero warnings, zero errors under strict `nim.cfg`):

| Check / Artifact | Measured Result |
|---|---|
| `nimble audit` | **0 violations, 0 notes** (all `.nim` files in `src/` & `tools/` `<= 349` LOC) |
| `nimble test` | **16/16** headless unit test suites passing |
| `nimble conformance` | **14/14** language-agnostic JSON conformance suites passing |
| Live GPU & Chrome CDP Suites | `test_native_gl_smoke.nim` (X11/GLX + Wayland/EGL, 4K, 120Hz), `test_gpu_smoke.nim`, `test_extractor_cdp.nim` all passing |
| `build/bin/shapeshifter_app` | **1.1 MB** (`nimble release`, zero `libSDL2`) |
| `build/bin/shapeshifter_hybrid` | **1.4 MB** (`-d:release`, zero `libSDL2`, HTML shell + Flutter widgets + 2D/3D) |
| `build/bin/shapeshifter_studio` | **1.1 MB** (`-d:release`, formatted table + form controls + 2D/3D viewport) |
| `build/bin/shapeshifter_desk` | **1.2 MB** (`-d:release`, Quant Workbench + `ClassDeltas` + split-docking) |
| `build/bin/shapeshifter` | **3.9 MB** (Unified CLI + Chrome CDP extractor + IR validator) |

---

## Quick Start

### Prerequisites
- **Nim >= 2.0.0** (verified on Nim 2.4.2)
- **Google Chrome, Chromium, Brave, or Edge** (used **only** at build time for `extract`)
- **System dev headers**: OpenGL / X11 / Wayland client headers on Linux (zero `libSDL2` needed for native zero-SDL2 builds; optional SDL2 dev headers for `test_gpu_smoke.nim`)

### Build, Verify & Run

```bash
# 1. Extract all sample HTML/CSS screens via headless Chrome CDP
nimble extract

# 2. Run static audit + all 16 unit suites + all 14 JSON conformance suites
nimble gate

# 3. Build stripped single-binary release (-nim)
nimble release

# 4. Build & launch showcase binaries directly
nim c -d:release -o:build/bin/shapeshifter_hybrid src/app/hybrid_main.nim && ./build/bin/shapeshifter_hybrid
nim c -d:release -o:build/bin/shapeshifter_studio src/app/studio_main.nim && ./build/bin/shapeshifter_studio
nim c -d:release -o:build/bin/shapeshifter_desk   src/app/desk_main.nim   && ./build/bin/shapeshifter_desk
```

### Multi-Target CLI Vision

```bash
shapeshifter extract ui/main.html -o build/main.ssir.json
shapeshifter validate build/main.ssir.json
shapeshifter check -nim
shapeshifter build -nim --release
# Future clean-room targets (same IR & conformance suites, zero FFI bindings):
# shapeshifter build -rust | -odin | -go | -zig | -c | -py
```

---

## Current Limitations

Documented transparently in [docs/13_FLUTTER_STYLE_WIDGET_SPEC.md](docs/13_FLUTTER_STYLE_WIDGET_SPEC.md#10-theme-parity-2d3d-engine-parity--current-limitations) and [docs/09_WEBVIEW_PARITY_VISION.md](docs/09_WEBVIEW_PARITY_VISION.md#4-current-implementation-status--known-limitations):

- **Media Formats**: Runtime image decoding (`vendor/stb_image.h`) covers **PNG and JPEG only** (no runtime PDF, WebP, animated GIF, or arbitrary SVG XML DOM parsing); GPU textures sample with `GL_LINEAR` without mipmaps.
- **3D & 2D Feature Ceiling**: 3D supports Blinn-Phong + hemisphere/rim lighting and wireframe, without shadow maps, PBR metallic-roughness maps, skeletal glTF animation, or MSAA offscreen targets yet; `Sprite2DNode.blend` (`bmAdditive`, `bmMultiply`) currently renders with standard alpha blending.
- **OS Backends**: Native Linux X11/GLX and Wayland/EGL paths run live GPU tests; Win32 and Cocoa adapters are ABI-checked on Linux and remain untested on physical Windows/macOS hardware; Wayland clipboard persistence (`wl_data_source`) and compositor cursor shape protocol remain unimplemented.

---

## Repository Map & Documentation

### Specifications & Guides
- **Plain-English Onboarding**: [docs/00_NON_CODER_GUIDE.md](docs/00_NON_CODER_GUIDE.md) · [docs/01_GLOSSARY.md](docs/01_GLOSSARY.md) · [docs/12_TROUBLESHOOTING_AND_FAQ.md](docs/12_TROUBLESHOOTING_AND_FAQ.md)
- **Architecture & Strict Quality**: [docs/02_ARCHITECTURE.md](docs/02_ARCHITECTURE.md) · [docs/03_STRICT_COMPILATION_AND_QUALITY.md](docs/03_STRICT_COMPILATION_AND_QUALITY.md) · [docs/11_TESTING_AND_CONFORMANCE.md](docs/11_TESTING_AND_CONFORMANCE.md)
- **Subsystems**: [docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md](docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md) · [docs/05_INTERACTION_AND_TEXT_ENGINE.md](docs/05_INTERACTION_AND_TEXT_ENGINE.md) · [docs/06_RENDERER_AND_PLATFORM_SPEC.md](docs/06_RENDERER_AND_PLATFORM_SPEC.md) · [docs/07_I18N_AND_L10N_SPEC.md](docs/07_I18N_AND_L10N_SPEC.md)
- **Roadmap, Flutter-Style Widgets & Targets**: [docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md](docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md) · [docs/09_WEBVIEW_PARITY_VISION.md](docs/09_WEBVIEW_PARITY_VISION.md) · [docs/10_MULTI_LANGUAGE_TARGET_SPEC.md](docs/10_MULTI_LANGUAGE_TARGET_SPEC.md) · [docs/13_FLUTTER_STYLE_WIDGET_SPEC.md](docs/13_FLUTTER_STYLE_WIDGET_SPEC.md)

### Schemas, Conformance & Showcase Fixtures
- **Schemas**: [spec/ir_schema_v1.json](spec/ir_schema_v1.json) · [spec/ir_schema_v2.json](spec/ir_schema_v2.json) · [spec/draw_cmd_schema_v1.json](spec/draw_cmd_schema_v1.json) · [spec/draw_cmd_schema_v2.json](spec/draw_cmd_schema_v2.json) · [spec/i18n_catalog_schema_v1.json](spec/i18n_catalog_schema_v1.json) · [spec/css_supported_subset.md](spec/css_supported_subset.md)
- **Conformance Suites (`spec/conformance/`)**: 14 cross-language JSON vector suites covering v1 core, v2 rich visuals/motion/typography/flex/a11y/reactive/tables/forms, and widget layout/reconciliation.
- **Showcase UIs (`ui/`)**: `main.html`, `showcase_phase9.html`, `cloud_pipeline_p10.html`, `media_vault_p11.html`, `quant_desk_p12.html`, `studio_3d_table_p13.html`, `hybrid_widgets_p14.html`.

### Repository Governance
- [AGENTS.md](AGENTS.md) · [CONTRIBUTING_LLM.md](CONTRIBUTING_LLM.md) · [PROGRESS.md](PROGRESS.md) · [nim.cfg](nim.cfg) · [shapeshifter.nimble](shapeshifter.nimble) · `adr/ADR-001`..`ADR-006`
