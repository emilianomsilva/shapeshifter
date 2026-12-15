# 09 - Long-Term Vision: Full WebView Parity in Pure Compiled Nim (Phases 7-20)

The MVP (Phases 0-6) proves that build-time HTML/CSS baking paired with a pure native engine delivers sub-2 MB binaries, < 20 MB RAM, and < 40 ms startup with zero browser runtime. Because `shapeshifter` enforces Ship-of-Theseus 4-layer isolation (`adr/ADR-006`) and Spec-First governance, it evolves incrementally from MVP toward **full WebView feature parity while remaining 100% pure compiled native Nim with zero browser engine**. Phases 7-12 were the original parity table below; Phases 13-20 (feature ledger at the end of this document) are the subsequent widget/media/platform/renderer waves.

Every post-MVP phase follows the exact same workflow:
1. Extend `spec/` (new schema minor or `v2` JSON Schema) and add golden conformance vectors to `spec/conformance/`.
2. Extend `tools/extractor/` to bake the new CSS/HTML capability from Chrome/Chromium.
3. Extend `src/contracts/` + `src/core/` (pure headless) until conformance passes 100%.
4. Extend or swap `src/backends/` modules with zero breakage to existing apps.

---

## 1. Post-MVP Evolution Matrix (Phases 7-12)

| Phase | Capability Domain | WebView Parity Unlocked | Spec, Core & Backend Additions | Footprint Target |
|---|---|---|---|---|
| **Phase 7** | **Rich Visuals & Media** | Soft Gaussian SDF `box-shadow`, per-side border widths (`border-bottom`, `border-right`) & per-corner radii, linear/radial CSS gradients, PNG/JPEG/GIF images (`src/vendor/stb_image.h`; shipped Phase 18.3 — WebP deferred per ADR-007 D2), baked vector `<svg>` paths (extracted/flattened at build time), custom scrollbar styling, opacity groups. | `ir_schema_v2.json`, `draw_cmd_schema_v2.json` (`cmdImage`, `cmdShadow`, `cmdGradient`, `cmdPath`, plus ADR-015 `cmdLayerPush`/`cmdLayerPop` and extra fields), `render_gl.nim` shader extensions, `render_software.nim` (CPU golden-pixel CI screenshots). | Binary < 2.5 MB, RAM < 22 MB |
| **Phase 8** | **CSS Transitions, Keyframes & Overlays** | GPU-interpolated CSS transitions (`transition: background-color 150ms cubic-bezier(...)`), `@keyframes` spinners/pulses, 2D transforms (`translate`, `scale`), slide-in drawers, modals, dropdown popovers, tooltips, and z-layer focus trapping. | `src/core/animator.nim` (deterministic `dt` easing & cubic-bezier solver), `src/core/overlay.nim` (popover stack & click-outside dismissal), extracted CSS timing metadata in IR v2. | Binary < 2.7 MB, RAM < 24 MB |
| **Phase 9** | **Rich Typography, Multi-Line Text & Full BiDi/i18n** | `<textarea>` multi-line editing (soft word-wrap, line numbers, vertical/horizontal scroll, Undo/Redo stack, `Ctrl+Left/Right` word jump, double/triple-click selection), rich inline spans (`<b>`, `<i>`, `<code>`, `<a>` links), full Unicode UAX #29 grapheme stepping, UAX #9 BiDi + RTL automatic layout mirroring, CLDR `few`/`many` plurals, HarfBuzz + FreeType shaping, emoji & CJK font fallback. | `src/core/multiline_text.nim`, `src/core/rich_text.nim`, optional swappable `src/backends/font_harfbuzz.nim` (leaving `font_stb.nim` available for minimal Latin binaries). | Binary < 3.5 MB (with HarfBuzz opt-in), RAM < 26 MB |
| **Phase 10** | **Hybrid Dynamic Layout Engine (Runtime Flexbox & Grid)** | True DOM-like runtime reflow when dynamic content expands/collapses (accordions, dynamic tag chips, live show/hide pushing siblings, responsive `@media` viewport breakpoints) without re-running Chrome — seamlessly combining baked chrome with pure-Nim runtime layout containers. | `src/core/flex_solver.nim` (~700-900 LOC pure Nim Flexbox + track Grid solver, zero C deps), IR v2 container layout constraints (`flexDirection`, `gap`, `wrap`, `grow`, `shrink`, breakpoints), `test_flex_solver_v2.json` conformance suite. | Binary < 3.8 MB, RAM < 28 MB |
| **Phase 11** | **Zero-Dependency Native OS Backends & Accessibility** | Eliminate SDL2 via pure-Nim OS adapters: native Win32 (WGL) / Cocoa (GL) ABI adapters + Linux X11/GLX + Wayland/EGL shipped (hardware-verification pending for Win32/Cocoa per ADR-007 D2); optional Vulkan 1.x subset implemented (opt-in, OpenGL default; see `docs/06` §7 for gaps); native OS file/folder dialogs, system tray, native menu bar, OS file drag-and-drop; deterministic `A11yTree` + Linux AT-SPI2 D-Bus announcement bridge (full UIA/AT-SPI/NSAccessibility tree not implemented — AUDIT BE-09). | New isolated adapters in `src/backends/` (`platform_win32.nim`, `platform_wayland.nim`, `platform_cocoa.nim`, `render_vulkan.nim`/`vulkan_*.nim`, `a11y_linux.nim`) — **0 lines changed in `src/core/`**. | Binary < 4.0 MB (0 external DLLs!), RAM < 28 MB |
| **Phase 12** | **Reactive State, Multi-Window & Built-In Inspector** | Declarative reactive data binding (`data-bind="user.name"`), compiled CSS class state toggling (`addClass("selected")` / `removeClass("error")` switching pre-baked numeric style deltas extracted at build time), native multi-window & split-docking, and a debug-only built-in DevTools Inspector overlay (box model, live `DrawCmd` count, frame time). | `src/core/reactive.nim`, `src/core/class_deltas.nim`, `src/core/inspector.nim` (compiled only when `not defined(release)`). | Binary < 5.0 MB, RAM < 30 MB |

---

## 2. Why Full Phase 12 Parity Still Stays < 5 MB & < 30 MB RAM

Even after completing all 12 phases, a `shapeshifter` executable stays an order of magnitude smaller and lighter than Chromium/WebView2/Electron because of three structural invariants:

1. **Zero Legacy Web Platform Surface**: No Quirks Mode, no XSLT, no WebRTC, no WebAudio, no Service Workers, no HTTP/3 disk cache, no multi-process Mojo IPC sandbox, and no V8 JIT compiler (~40 MB alone).
2. **Whole-Program Compile-Time Tree-Shaking (`-flto`, `--gc-sections`)**: Because Nim compiles ahead-of-time, any application that does not import `multiline_text`, `flex_solver`, `svg`, or `font_harfbuzz` pays **zero bytes** for them in its release executable.
3. **Build-Time CSS Cascade Resolution**: Even in Phase 12 when runtime class toggling (`addClass("active")`) is supported, Chrome resolves all CSS specificity, variables, and cascade inheritance **at build time** into tiny numeric style deltas in the IR — the runtime binary never ships a CSS selector parser or specificity engine.

---

## 3. Non-Negotiable Compatibility Invariants Across Phases 7-12

- **Zero Browser Runtime Forever**: `adr/ADR-001` remains permanently enforced; runtime binaries never link Chromium/WebView/QuickJS.
- **v1 Backward Compatibility**: `ir_schema_v1.json` apps continue to compile and pass all 5 v1 conformance suites even after `ir_schema_v2.json` is introduced (18 total suites in `spec/conformance/`).
- **Frozen-Spec Sync (ADR-007, 2026-12-11)**: shapeshifter is Nim-only; ADR-003's multi-target plan is superseded. Every new core phase (`animator`, `multiline_text`, `flex_solver`) still ships with formal `spec/conformance/*_v2.json` vectors — they remain the frozen, language-agnostic behavioral contract (see `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md`), just no longer tied to an in-repo port roadmap.

---

## 1b. Phase 13–20 Feature Ledger (Real Code Map)

Phases 13–20 are used by feature names and tests throughout the tree; this ledger maps each number to concrete code:

| Phase | Theme | Landed Code / Spec |
|---|---|---|
| **13** | Flutter-style declarative widget layer + hybrid authoring | `src/widgets/*` (27 modules: constraints/flex/reconciler/catalog/theme/hydrate/hybrid mounts), `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`, `spec/ir_schema_v2.json` theme/widget fields, `ui/hybrid_widgets_p14.html` |
| **14** | Dual Light/Dark theme parity & Chrome↔Widget 2D/3D parity | `themeTokens`/`lightThemeTokens` extraction (`cdp_scripts_widgets.nim`, `cdp_scripts_scene.nim`), `applyThemeToScreen`, `scene2dView`/`scene3dView`, procedural 3D forms (`mesh3d_forms.nim`), 2D pixel/vector/anime art (`art2d.nim`) |
| **15** | DX & audit-backlog closure | Strict IR validator (`tools/extractor/ir_validator_strict*.nim`), fixture manifest/cross-checks, retained-state/kernel regressions and docs refresh from the retired 2026-12-13 audit backlog |
| **16** | Widget forms/table catalog | `table`, `textArea`, `richText`, `radio`, `select`, `slider` constructors in `catalog.nim`; `core/widgets_table.nim`, `widgets_forms.nim`, `multiline_text.nim`, `rich_text.nim`; `spec/conformance/test_widget_forms_v1.json` |
| **17** | Widget events, wrap flow & word-wrapping text | ADR-008 `event_router.nim` + closure sugar, `wkWrap` greedy layout, `wrapText` lines, `spacer()`; `test_widget_events_v1.json`, `test_widget_wrap_v1.json` |
| **18** | Media & 2D richness | 18.1 `DrawCmd.blend` additive/multiply; 18.2 trilinear image mipmaps; 18.3 PNG/JPEG/GIF-first-frame decode (`image_stb.nim`); 18.4 `<ss-sprite kind="image" src=...>` bake-time local/data inlining |
| **19** | Native platform hardening | 19.1 Wayland `wl_data_device` clipboard + `wp_cursor_shape_manager_v1` cursor shapes; 19.2 Win32/Cocoa remain ABI-checked on Linux and CI legs non-blocking until hardware sign-off (`docs/HARDWARE_VERIFICATION.md`) |
| **20** | GL/golden hardening | 20.1 4x MSAA resolve; 20.2 deterministic CPU golden pixels (`test_golden_pixels_v1.json`); 20.3 directional shadow mapping (`castShadow`/`receiveShadow`); 20.4 PBR metallic/roughness terms |

## 4. Current Implementation Status & Known Limitations

- **WASM engine (ADR-010, Phases B–E; ABI v2)**: the pure contracts+core engine compiles to a wasm32-wasi reactor (`tools/wasm/shapeshifter_wasm.nim`, flat C ABI v2: `ss_abi_version`, `ss_load_ir`/`ss_reset`, `ss_pointer`, `ss_text`, `ss_key`, `ss_frame`, `ss_drawcmd_*`, `ss_asset_*`, `ss_event_*`, i18n `ss_load_locale`/`ss_set_locale`, in-engine clipboard `ss_clipboard_set`/`get`, a11y `ss_a11y_*`) and runs in a browser via a thin Canvas2D host (`tools/wasm/host/`, pure-Nim static server `tools/wasm/serve.nim`). Native↔wasm DrawCmd-stream hashes (`SS_HASH`/`SS_HASH_COV`) are pinned in `tools/wasm/hash_pins.txt` (generated by `tools/wasm/hash_pins.nim -- --write`, checked by `tests/test_wasm_api.nim` vs `tools/wasm/test_wasm.js`, audit-guarded, and CI diff-checked). Measured in headless Chrome (CDP, real time): `cmds=24 fps=60` on `main.ssir.json` — Canvas2D is sufficient at this scene scale, so no WebGL host was built (revisit if a future scene drops below ~50 fps). WASM build is debug-profile and ORC uses malloc-backed pages (see ADR-010 allocator/stack notes); the builder consumes `tools/wasm/nim_wasm.cfg` and auto-discovers `{.exportc.}` exports; the extractor and native backends remain desktop-only by design. ABI v2 subset: in-engine clipboard/i18n/a11y, overlay/animator stepping in `ss_frame`, and full 9-float event stride; scoped out: widgets/reconciler/flex/hydrator/catalog, scene2d/scene3d ABI, host callbacks, and multi-touch pointer ids. Canvas2D host approximations: uniform corner radius, circular radial gradients, per-corner radii/edge borders, backdrop blur via `ctx.filter`, alpha-only image tint, and no `letterSpacing` slot (default 0).

- **Implemented Parity**: Phases 7–20 are implemented in pure Nim 2.x (`nimble audit`, 37 unit test suites, 18/18 JSON conformance suites, OpenGL 3.3 Core X11/Wayland smoke tests, and live Chrome CDP extraction): rich SDF visuals/shadows/gradients/SVG path baking, deterministic cubic-bezier transitions & modal/drawer/tooltip overlays, UAX #29/#9 BiDi + FreeType/HarfBuzz shaping, runtime Flexbox/Grid `@media` reflow, zero-SDL2 Linux X11/GLX + Wayland/EGL backends (plus Win32/Cocoa ABI adapters), reactive `ClassDeltas` + multi-window docking, formatted sortable tables + `<input>`/`<select>`/`<slider>` widgets, Flutter-style declarative widget tree + `BakedView` (`docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`), Phase 16 widget forms/table catalog (`table`, `textArea`, `richText`, `radio`, `select`, `slider` with retained state), dual Light/Dark `:root[data-theme="light"]` extraction & reskinning, procedural 3D forms (`box`, `sphere`, `plane`, `cylinder`, `cone`, `torus`, `icosphere`, `helix`, heightfield `customMesh`), and 2D pixel/Bezier/cel-shaded anime scenes across **both** Chrome CLI and Widget engines. Several widget/file rows are partial in the post-v0.5.1 audit (BoxFit draw wiring, baseline metrics threading, document host pipeline, some navigation/semantics state — see `AUDIT.md` §3.1 and `docs/13` §10).
- **Known Limitations** (full engineering breakdown in `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 10 and `AUDIT.md`):
  1. Runtime image decode covers PNG/JPEG/GIF (first frame only; Phase 18.3) — no runtime PDF, WebP, animated GIF playback, or arbitrary SVG XML DOM parsing. GPU image textures are trilinear-mipmapped (Phase 18.2).
  2. 3D renderer: Blinn-Phong + PBR metallic/roughness terms (Phase 20.4), directional shadow mapping (Phase 20.3, opt-in per-mesh flags), 4x MSAA resolve in GL (Phase 20.1); still no skeletal glTF animation or spatial audio. 2D blend modes implemented in both renderers (Phase 18.1). Wireframe meshes do not cast shadows. Optional Vulkan 1.x is a partial subset (see `docs/06` §7).
  3. Live hardware GPU tests run on Linux X11/GLX and Wayland/EGL; Win32 and Cocoa backends are ABI-checked on Linux only (unverified per ADR-007 D2; CI non-blocking). Wayland clipboard (`wl_data_device`) and cursor shapes (`wp_cursor_shape_manager_v1`) implemented in Phase 19.1; external inter-client clipboard/cursor checks remain open per `docs/HARDWARE_VERIFICATION.md`.

