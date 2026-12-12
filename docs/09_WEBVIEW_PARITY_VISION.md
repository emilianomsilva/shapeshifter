# 09 - Long-Term Vision: Full WebView Parity in Pure Compiled Nim (Phases 7-12)

The MVP (Phases 0-6) proves that build-time HTML/CSS baking paired with a pure native engine delivers sub-2 MB binaries, < 20 MB RAM, and < 40 ms startup with zero browser runtime. Because `shapeshifter` enforces Ship-of-Theseus 4-layer isolation (`adr/ADR-006`) and Spec-First governance, it evolves incrementally from MVP toward **full WebView feature parity while remaining 100% pure compiled native Nim with zero browser engine**.

Every post-MVP phase follows the exact same workflow:
1. Extend `spec/` (new schema minor or `v2` JSON Schema) and add golden conformance vectors to `spec/conformance/`.
2. Extend `tools/extractor/` to bake the new CSS/HTML capability from Chrome/Chromium.
3. Extend `src/contracts/` + `src/core/` (pure headless) until conformance passes 100%.
4. Extend or swap `src/backends/` modules with zero breakage to existing apps.

---

## 1. Post-MVP Evolution Matrix (Phases 7-12)

| Phase | Capability Domain | WebView Parity Unlocked | Spec, Core & Backend Additions | Footprint Target |
|---|---|---|---|---|
| **Phase 7** | **Rich Visuals & Media** | Soft Gaussian SDF `box-shadow`, per-side border widths (`border-bottom`, `border-right`) & per-corner radii, linear/radial CSS gradients, PNG/JPEG/GIF images (`src/src/vendor/stb_image.h`; shipped Phase 18.3 — WebP deferred per ADR-007 D2), baked vector `<svg>` paths (extracted/flattened at build time), custom scrollbar styling, opacity groups. | `ir_schema_v2.json`, `draw_cmd_schema_v2.json` (`cmdImage`, `cmdShadow`, `cmdGradient`, `cmdPath`), `render_gl.nim` shader extensions, `render_software.nim` (CPU golden-pixel CI screenshots). | Binary < 2.5 MB, RAM < 22 MB |
| **Phase 8** | **CSS Transitions, Keyframes & Overlays** | GPU-interpolated CSS transitions (`transition: background-color 150ms cubic-bezier(...)`), `@keyframes` spinners/pulses, 2D transforms (`translate`, `scale`), slide-in drawers, modals, dropdown popovers, tooltips, and z-layer focus trapping. | `src/core/animator.nim` (deterministic `dt` easing & cubic-bezier solver), `src/core/overlay.nim` (popover stack & click-outside dismissal), extracted CSS timing metadata in IR v2. | Binary < 2.7 MB, RAM < 24 MB |
| **Phase 9** | **Rich Typography, Multi-Line Text & Full BiDi/i18n** | `<textarea>` multi-line editing (soft word-wrap, line numbers, vertical/horizontal scroll, Undo/Redo stack, `Ctrl+Left/Right` word jump, double/triple-click selection), rich inline spans (`<b>`, `<i>`, `<code>`, `<a>` links), full Unicode UAX #29 grapheme stepping, UAX #9 BiDi + RTL automatic layout mirroring, CLDR `few`/`many` plurals, HarfBuzz + FreeType shaping, emoji & CJK font fallback. | `src/core/multiline_text.nim`, `src/core/rich_text.nim`, optional swappable `src/backends/font_harfbuzz.nim` (leaving `font_stb.nim` available for minimal Latin binaries). | Binary < 3.5 MB (with HarfBuzz opt-in), RAM < 26 MB |
| **Phase 10** | **Hybrid Dynamic Layout Engine (Runtime Flexbox & Grid)** | True DOM-like runtime reflow when dynamic content expands/collapses (accordions, dynamic tag chips, live show/hide pushing siblings, responsive `@media` viewport breakpoints) without re-running Chrome — seamlessly combining baked chrome with pure-Nim runtime layout containers. | `src/core/flex_solver.nim` (~700-900 LOC pure Nim Flexbox + track Grid solver, zero C deps), IR v2 container layout constraints (`flexDirection`, `gap`, `wrap`, `grow`, `shrink`, breakpoints), `test_flex_solver_v2.json` conformance suite. | Binary < 3.8 MB, RAM < 28 MB |
| **Phase 11** | **Zero-Dependency Native OS Backends & Accessibility** | Eliminate SDL2 completely via pure-Nim OS adapters: native Win32 (WGL) / Cocoa (GL) ABI adapters + Linux X11/GLX + Wayland/EGL shipped (Phase 11; hardware-verification pending per ADR-007 D2); Vulkan remains probe-only (`render_vulkan.nim`); native OS file/folder dialogs, system tray, native menu bar, OS file drag-and-drop, native Accessibility trees (Windows UI Automation, Linux AT-SPI2, macOS NSAccessibility) for screen readers & keyboard navigation. | New isolated adapters in `src/backends/` (`platform_win32.nim`, `platform_wayland.nim`, `platform_cocoa.nim`, `render_vulkan.nim`, `a11y_*.nim`) — **0 lines changed in `src/core/`**. | Binary < 4.0 MB (0 external DLLs!), RAM < 28 MB |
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
- **v1 Backward Compatibility**: `ir_schema_v1.json` apps continue to compile and pass all 5 v1 conformance suites even after `ir_schema_v2.json` is introduced.
- **Frozen-Spec Sync (ADR-007, 2026-12-11)**: shapeshifter is Nim-only; ADR-003's multi-target plan is superseded. Every new core phase (`animator`, `multiline_text`, `flex_solver`) still ships with formal `spec/conformance/*_v2.json` vectors — they remain the frozen, language-agnostic behavioral contract (see `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md`), just no longer tied to an in-repo port roadmap.

---

## 4. Current Implementation Status & Known Limitations

- **WASM engine (ADR-010, Phases B–D)**: the pure contracts+core engine compiles to a wasm32-wasi reactor (`tools/wasm/shapeshifter_wasm.nim`, flat C ABI, deterministic built-in measurer) and runs in a browser via a thin Canvas2D host (`tools/wasm/host/`, pure-Nim static server `tools/wasm/serve.nim`). Native↔wasm DrawCmd-stream hash is pinned identical (`SS_HASH` in `tests/test_wasm_api.nim` vs `tools/wasm/test_wasm.js`). Measured in headless Chrome (CDP, real time): `cmds=24 fps=60` on `main.ssir.json` — Canvas2D is sufficient at this scene scale, so no WebGL host was built (revisit if a future scene drops below ~50 fps). WASM build is debug-profile and ORC uses malloc-backed pages (see ADR-010 allocator/stack notes); the extractor and native backends remain desktop-only by design.

- **Implemented Parity**: Phases 7–20 are implemented in pure Nim 2.x (`nimble audit`, 16/16 unit suites, 18/18 JSON conformance suites, OpenGL 3.3 Core X11/Wayland smoke tests, and live Chrome CDP extraction): rich SDF visuals/shadows/gradients/SVG path baking, deterministic cubic-bezier transitions & modal/drawer/tooltip overlays, UAX #29/#9 BiDi + FreeType/HarfBuzz shaping, runtime Flexbox/Grid `@media` reflow, zero-SDL2 Linux X11/GLX + Wayland/EGL backends (plus Win32/Cocoa ABI adapters), reactive `ClassDeltas` + multi-window docking, formatted sortable tables + `<input>`/`<select>`/`<slider>` widgets, Flutter-style declarative widget tree + `BakedView` (`docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`), Phase 16 widget forms/table catalog (`table`, `textArea`, `richText`, `radio`, `select`, `slider` with retained state), dual Light/Dark `:root[data-theme="light"]` extraction & reskinning, procedural 3D forms (`box`, `sphere`, `plane`, `cylinder`, `cone`, `torus`, `icosphere`, `helix`, heightfield `customMesh`), and 2D pixel/Bezier/cel-shaded anime scenes across **both** Chrome CLI and Widget engines.
- **Known Limitations** (full engineering breakdown in `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 10):
  1. Runtime image decode covers PNG/JPEG/GIF (first frame only; Phase 18.3) — no runtime PDF, WebP, animated GIF playback, or arbitrary SVG XML DOM parsing. GPU image textures are trilinear-mipmapped (Phase 18.2).
  2. 3D renderer: Blinn-Phong + PBR metallic/roughness terms (Phase 20.4), directional shadow mapping (Phase 20.3, opt-in per-mesh flags), 4x MSAA resolve in GL (Phase 20.1); still no skeletal glTF animation or spatial audio. 2D blend modes implemented in both renderers (Phase 18.1). Wireframe meshes do not cast shadows.
  3. Live hardware GPU tests run on Linux X11/GLX and Wayland/EGL; Win32 and Cocoa backends are ABI-checked on Linux only (unverified per ADR-007 D2; CI non-blocking). Wayland clipboard (`wl_data_device`) and cursor shapes (`wp_cursor_shape_manager_v1`) implemented in Phase 19.1.

