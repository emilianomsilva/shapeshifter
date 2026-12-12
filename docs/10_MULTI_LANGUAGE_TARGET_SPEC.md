# 10 - Multi-Language Target Specification (`docs/10_MULTI_LANGUAGE_TARGET_SPEC.md`)

**Status**: **FROZEN v2.0.0 SPECIFICATION** (Updated for 4K/120Hz, Tables/Forms, Cross-Platform Zero-SDL2 Backends & 2D/3D Engines)  
**Active Implementation Language**: **Nim 2.x (`-nim`)** following incremental **Ship-of-Theseus** modular refinement.  
**Multi-Language Policy**: **Superseded by ADR-007 (2026-12-11): Nim is the only target.** No other language target (`-rust`, `-go`, `-odin`, `-zig`, `-c`, `-py`) is planned; the CLI rejects them explicitly. This document is retained as the frozen, language-agnostic contract reference (schemas + conformance suites) that any future external port would implement 1:1 with zero cross-language FFI bindings. The remainder of this spec describes that frozen contract, not an active roadmap.

---

## 1. Purpose & Clean-Room Guarantee

**shapeshifter** guarantees bit-equivalent / float-tolerant deterministic UI, layout, interaction, table/form, and 2D/3D scene behavior across independent language runtimes without ever linking Nim libraries via C FFI. All build-time HTML/CSS extraction happens inside `tools/extractor/` (headless Chrome/Chromium CDP -> `.ssir.json`), while each runtime consumes `.ssir.json` purely in native code.

---

## 2. Frozen Specification Artifacts (`spec/`)

Every target implements against these frozen Draft 2020-12 JSON Schemas and universal test suites:

| Artifact | Scope |
|---|---|
| `spec/ir_schema_v2.json` | Frozen ScreenIR v2 schema (`nkPanel`, `nkButton`, `nkTextInput`, `nkViewport`, `nkTextArea`, `nkRichText`, `nkTable`, `nkCheckbox`, `nkRadio`, `nkSelect`, `nkSlider`, Flexbox/Grid/@media, ClassDeltas, Reactive bindings, SplitDock, A11y, TableSpec, FormControlSpec). |
| `spec/draw_cmd_schema_v2.json` | Painter's-order 2D DrawCmd v2 output (`cmdRect`, `cmdText`, `cmdClipPush`, `cmdClipPop`, `cmdShadow`, `cmdGradient`, `cmdImage`, `cmdPath`). |
| `spec/i18n_catalog_schema_v1.json` | BCP-47 catalog, `{var}` interpolation, CLDR plural rules, 5-step fallback chain. |
| `spec/ir_schema_v1.json`, `spec/draw_cmd_schema_v1.json` | Frozen v1 backward-compatible baseline contracts. |

### Universal Conformance Test Matrix (14/14 Suites)

Any clean-room implementation must execute and pass **100% of vectors** in `spec/conformance/` (`abs(actual - expected) <= 0.01`):

1. `test_anchor_solver_v1.json`
2. `test_interaction_v1.json`
3. `test_utf8_text_editing_v1.json`
4. `test_i18n_v1.json`
5. `test_virtual_list_and_draw_v1.json`
6. `test_phase7_visuals_v2.json`
7. `test_phase8_animation_and_overlay_v2.json`
8. `test_phase9_typography_bidi_v2.json`
9. `test_flex_solver_v2.json`
10. `test_a11y_and_os_v2.json`
11. `test_phase12_reactive_v2.json`
12. `test_phase13_tables_forms_v2.json`
13. `test_widget_layout_v1.json`
14. `test_widget_reconciler_v1.json`

---

## 3. Fixed-Width Contract & Architecture Layer Rules

Every target isolates code strictly into 4 unidirectional layers (`src/contracts/` -> `src/core/` -> `src/backends/` -> `src/app/`):

### Layer 1: Pure Value Contracts (`src/contracts/`, 14 modules)
Numeric primitives must use fixed widths (`float32`, `int32`, `uint8`, `uint32`, `bool`, `string`):
- `geometry.nim`, `style.nim`, `nodes.nim`, `events.nim`, `draw_cmd.nim`, `i18n_types.nim`, `target_types.nim`
- `animation_types.nim`, `typography_types.nim`, `layout_types.nim`, `os_types.nim`, `reactive_types.nim`, `widget_types.nim`, `scene_types.nim`

### Layer 2: Pure Deterministic Headless Engine (`src/core/`, 29 modules)
Must compile and pass all tests with zero display server, GPU, C FFI, or wall-clock calls (explicit `dt: float32`):
- **Core Baseline**: `ir_loader`, `ir_loader_v2`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`
- **Visuals, Motion & Typography**: `easing`, `animator`, `overlay`, `bidi`, `multiline_text`, `rich_text`
- **Layout & OS Core**: `flex_solver`, `grid_solver`, `breakpoint_solver`, `a11y_tree`
- **Reactive & Tooling**: `reactive`, `class_deltas`, `split_dock`, `inspector`
- **Tables & Form Controls**: `ir_loader_widgets`, `widgets_table`, `widgets_forms`
- **2D (PixiJS-style) & 3D (Three.js-style) Scene Engines**: `math3d`, `scene2d`, `scene3d`

### Layer 2.5: Pure Flutter-Style Declarative Widget Layer (`src/widgets/`, 7 modules)
Runs strictly inside the pure headless boundary (`contracts/` + `core/` only; `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`):
- `constraints`, `widget_types`, `theme`, `flex_layout`, `reconciler`, `catalog`, `widgets`

### Layer 3: Swappable Zero-SDL2 Native Backends (`src/backends/`)
- **Display & Windowing (Zero SDL2)**: Linux Wayland (`wayland_abi`, `platform_wayland` + `EGL`), Linux X11/GLX (`platform_x11`, `platform_x11_multi`, `x11_clipboard_dnd`, `x11_gl_abi`), Windows (`win32_abi`, `platform_win32` + `WGL`), macOS (`cocoa_abi`, `platform_cocoa` + `NSOpenGL`), dispatched uniformly by `platform_native.nim`.
- **4K HiDPI & 120Hz Rendering Contract**: Support fractional/integer DPI scales up to `4.0x` (`3840x2160+`), adaptive swap interval (`setSwapInterval`), FreeType full X+Y autohinting + outline-space bold (`font_ft_hinter.nim`, `font_harfbuzz.nim`, `2048x2048` atlas in `font_stb.nim`), pixel-snapped OpenGL 3.3 Core 2D SDF (`render_gl.nim`, `gl_shaders.nim`), hardware Blinn-Phong 3D mesh/depth pipeline (`render_gl_3d.nim`), and headless CPU software renderer (`render_software.nim`) parity.

---

## 4. Target Checklist for Future Clean-Room Ports (`targets/<lang>/`)

1. Implement all 14 contract modules, 29 pure headless core modules, and 7 declarative widget modules inside `targets/<lang>/` with zero FFI bindings.
2. Provide deterministic mock `TextMeasurer` (`runeLen(text) * (fontSize * 0.5)`) and in-memory `ClipboardOps` passing **all 14 suites** in `spec/conformance/*.json` (`<= 0.01` float tolerance).
3. Pass strict zero-warning compilation, register `-<lang>` in `src/cli/shapeshifter_cli.nim`, and document prerequisites in `targets/<lang>/README.md`.
