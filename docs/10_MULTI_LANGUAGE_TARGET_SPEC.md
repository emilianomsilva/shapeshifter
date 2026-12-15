# 10 - Multi-Language Target Specification (`docs/10_MULTI_LANGUAGE_TARGET_SPEC.md`)

**Status**: **FROZEN CONTRACT REFERENCE (schema v2.0.0)** (Updated for 18 conformance suites, ADR-015 DrawCmd fields, Tables/Forms, Cross-Platform Zero-SDL2 Backends & 2D/3D Engines)  
**Active Implementation Language**: **Nim 2.x (`-nim`)** following incremental **Ship-of-Theseus** modular refinement (contracts 15, core 55, widgets 35, extractor 22, backends 97 modules).
**Multi-Language Policy**: **Superseded by ADR-007 (2026-12-11): Nim is the only target.** No other language target (`-rust`, `-go`, `-odin`, `-zig`, `-c`, `-py`) is planned; the CLI rejects them explicitly with exit code 2. This document is retained as the frozen, language-agnostic contract reference (schemas + conformance suites) that any future external port would implement 1:1 with zero cross-language FFI bindings. The remainder of this spec describes that frozen contract, not an active roadmap; `targets/<lang>/` trees are not part of this repository.

---

## 1. Purpose & Clean-Room Guarantee

**shapeshifter** guarantees bit-equivalent / float-tolerant deterministic UI, layout, interaction, table/form, and 2D/3D scene behavior across independent language runtimes without ever linking Nim libraries via C FFI. All build-time HTML/CSS extraction happens inside `tools/extractor/` (headless Chrome/Chromium CDP -> `.ssir.json`), while each runtime consumes `.ssir.json` purely in native code.

---

## 2. Frozen Specification Artifacts (`spec/`)

Every target implements against these frozen Draft 2020-12 JSON Schemas and universal test suites:

| Artifact | Scope |
|---|---|
| `spec/ir_schema_v2.json` | Frozen ScreenIR v2 schema: node kinds (`panel`, `button`, `textInput`, `viewport`, `textArea`, `richText`, `table`, `checkbox`, `radio`, `select`, `slider`, `switch`, `progress`, `icon`, `document`), VisualStyle (incl. ADR-015 shadows/outlines, monospace, letterSpacing), Transform2D rotation/origin, IconSpec, VectorPathOp curve ops, Flexbox/Grid/@media, ClassDeltas, Reactive bindings, SplitDock, A11y roles, TableSpec, FormControlSpec, scene2d/scene3d payloads, widgetHint. |
| `spec/draw_cmd_schema_v2.json` | Painter's-order 2D DrawCmd v2 output: `cmdRect` (incl. `hasRadii`/`hasEdgeBorders`), `cmdText` (`letterSpacing`, `fontRole`), `cmdClipPush` (`clipRadii`, `hasClipRadii`), `cmdClipPop`, `cmdShadow`, `cmdGradient`, `cmdImage` (`srcRect`, `hasSrcRect`), `cmdPath` (`strokeCap`, `strokeJoin`, `dashArray`, `fillRule`), `cmdLayerPush`, `cmdLayerPop`. |
| `spec/i18n_catalog_schema_v1.json` | BCP-47 catalog, `{var}` interpolation, CLDR plural rules, 5-step fallback chain. |
| `spec/ir_schema_v1.json`, `spec/draw_cmd_schema_v1.json` | Frozen v1 backward-compatible baseline contracts. |

### Universal Conformance Test Matrix (18/18 Suites)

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
15. `test_widget_events_v1.json`
16. `test_widget_forms_v1.json`
17. `test_widget_wrap_v1.json`
18. `test_golden_pixels_v1.json`

---

## 3. Fixed-Width Contract & Architecture Layer Rules

Every target isolates code strictly into 4 unidirectional layers (`src/contracts/` -> `src/core/` -> `src/backends/` -> `src/app/`):

### Layer 1: Pure Value Contracts (`src/contracts/`, 15 modules)
Numeric primitives must use fixed widths (`float32`, `int32`, `uint8`, `uint32`, `bool`, `string`):
- `animation_types.nim`, `draw_cmd.nim`, `events.nim`, `geometry.nim`, `i18n_types.nim`, `layout_ext_types.nim`, `layout_types.nim`, `nodes.nim`, `os_types.nim`, `reactive_types.nim`, `scene_types.nim`, `style.nim`, `target_types.nim`, `typography_types.nim`, `widget_types.nim`

### Layer 2: Pure Deterministic Headless Engine (`src/core/`, 55 modules)
Must compile and pass all tests with zero display server, GPU, C FFI, or wall-clock calls (explicit `dt: float32`):
- **IR Loading & Baseline**: `ir_loader`, `ir_loader_parse_inc`, `ir_loader_v2`, `ir_loader_v2_layout_inc`, `ir_loader_scene`, `ir_loader_widgets`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `text_wrap`, `text_wrap_decorations_inc`, `multiline_text`, `multiline_text_draw_inc`, `rich_text`, `rich_text_emit_inc`, `bidi`, `virtual_list`, `draw_builder`, `draw_builder_emit_inc`, `draw_primitives`, `draw_viewport`
- **Visuals, Motion & Frame**: `easing`, `animator`, `overlay`, `overlay_queries_inc`, `physics`, `frame_step`, `inspector`
- **Layout & OS Core**: `flex_solver`, `grid_solver`, `breakpoint_solver`, `a11y_tree`, `split_dock`
- **Reactive & Gestures**: `reactive`, `class_deltas`, `gesture_arena`, `gesture_recognizers`
- **Tables, Forms & Documents**: `widgets_table`, `widgets_forms`, `widgets_forms_draw_inc`, `document_view`, `document_view_emit_inc`
- **2D (PixiJS-style) & 3D (Three.js-style) Scene Engines**: `math3d`, `mesh3d_forms`, `mesh_builders`, `scene2d`, `scene3d`, `art2d`
- **Icons & Text Include**: `icon_draw`, `icon_fallback`, `icon_vec_a`, `icon_vec_b`, `text_area_scrollbars_inc` (include-expanded into `multiline_text`)

### Layer 2.5: Pure Flutter-Style Declarative Widget Layer (`src/widgets/`, 35 modules)
Runs strictly inside the pure headless boundary (`contracts/` + `core/` only; `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`):
- `constraints`, `widget_types`, `theme`, `theme_ext`, `theme_reskin_inc`, `flex_leaf`, `flex_leaf_sizing`, `flex_layout`, `flex_layout_ext`, `flex_layout_sections_inc`, `reconciler`, `reconciler_emit_inc`, `reconciler_mount`, `reconciler_overlay_inc`, `reconciler_state`, `reconciler_state_props_inc`, `event_router`, `scope`, `catalog`, `catalog_layout_inc`, `catalog_chrome`, `catalog_surfaces`, `catalog_media`, `catalog_icons`, `scroll_widgets`, `gesture_dispatch`, `animation`, `navigator`, `notifier`, `semantics_widgets`, `document_widget`, `ir_hydrate`, `widget_runtime`, `widgets_core`, `widgets`

### Layer 3: Swappable Zero-SDL2 Native Backends (`src/backends/`, 97 modules)
- **Display & Windowing (Zero SDL2)**: Linux Wayland (`wayland_abi`, `platform_wayland`, `platform_wayland_win`, `wayland_{load,input,keyrepeat,probe,descriptors,clipboard,popup,text_input}` + `EGL`; full text-input-v3, key repeat, fractional scaling, async clipboard), Linux X11/GLX (`platform_x11`, `platform_x11_multi`, `platform_x11_win`, `platform_x11_popup`, `x11_clipboard_dnd`, `x11_gl_abi`; `canImeSync=false`), Windows (`win32_abi`, `platform_win32`, `platform_win32_popup` + `WGL`), macOS (`cocoa_abi`, `platform_cocoa`, `platform_cocoa_popup` + `NSOpenGL`), dispatched uniformly by `platform_native.nim`; Win32/Cocoa popup modules are ABI/compile-checked on Linux only and runtime-unverified on physical hardware (ADR-007 D2); legacy `platform_sdl`/`sdl_abi` retained for three demo apps.
- **4K HiDPI & 120Hz Rendering Contract**: Support fractional/integer DPI scales up to `4.0x` (`3840x2160+`), adaptive swap interval (`setSwapInterval`), FreeType light hinting + stem darkening + HarfBuzz shaping (`font_ft_hinter.nim`, `font_harfbuzz.nim` wired via `font_metrics.nim`/`font_shape_cache.nim`/bootstrap; `font_faces.nim`, `font_metrics.nim`, `2048x2048` banded atlas in `font_stb.nim`), pixel-snapped OpenGL 3.3 Core 2D SDF (`render_gl.nim`, `gl_shaders*.nim`, `render_gl_layer.nim`), hardware Blinn-Phong + PBR 3D mesh/depth pipeline with shadows/MSAA (`render_gl_3d.nim`), headless CPU software renderer (`render_software.nim`), and optional partial Vulkan 1.x subset (`vulkan_*.nim`, `render_vulkan.nim`; see `docs/06` §7).

---

## 4. Frozen-Spec Implementer Checklist (External Ports Only — Not an Active Roadmap)

The Nim repository is the only maintained implementation (ADR-007). An external party choosing to implement the frozen contract should:

1. Implement all 15 contract modules' value semantics, pure headless core behavior, and declarative widget behavior from the frozen schemas/conformance vectors with zero FFI bindings to Nim.
2. Provide deterministic mock `TextMeasurer` (`runeLen(text) * (fontSize * 0.5)`, ignoring the optional `mono` flag) and in-memory `ClipboardOps` passing **all 18 suites** in `spec/conformance/*.json` (`<= 0.01` float tolerance).
3. Follow `docs/13` and `spec/css_supported_subset.md` for widget/catalog/authoring behavior; there is no in-repo `targets/<lang>/` directory or CLI target registration (non-Nim CLI targets intentionally exit 2).
