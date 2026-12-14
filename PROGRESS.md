# PROGRESS.md - Session Handoff State

- **Project**: `shapeshifter` (Only target: `-nim` per ADR-007)
- **Current Phase**: `v0.5.1` — `AUDIT.md` backlog (`IMP-01..34`) completed & retired, text phases 1-5, Wayland protocols, Native OS Popups, `GestureArena`, optional Vulkan 1.x backend, `--tiny` presets, `widgetHint`/`hydrateWidgetTree`, and AI-friendly `llms.txt`/`WIDGET_QUICKREF.md`/`shapeshifter widgets`.
- **Last Verified Nim Version**: Nim 2.4.2 (Linux amd64)
- **Last Updated**: 2026-12-14

## Completed Milestones (EN-US)

- **Audit Backlog (`IMP-01..34`) & Text Phases 1-5**:
  - `.gitignore`, font dedup, `tools/audit/` allowlists, strict IR validator, retained state & sweep, HarfBuzz shaping + LCD subpixel rendering + linear-light sRGB pipeline + fontconfig/stem darkening, `bootstrap.nim`, WASM ABI v2, UAX #29/CLDR BiDi, `PlatformCapabilities`, and `src/vendor/MANIFEST`.
- **Wayland Protocols (`wl_surface.frame`, DnD receive, `text-input-v3`)**:
  - `platform_wayland_win.nim` + `platform_wayland.nim`: `wl_surface.frame` pacing with `eglSwapInterval(0)` to prevent occlusion stalls.
  - `wayland_descriptors.nim` + `wayland_clipboard.nim`: `wl_data_device` drag-and-drop receive + RFC 2483 `parseUriList` (`popDroppedFiles`).
  - `wayland_text_input.nim`: `zwp_text_input_manager_v3` / `zwp_text_input_v3` IME preedit/commit sync with UTF-8 byte-to-rune cursor mapping.
- **Cross-Platform Native OS Popups (`NativePopupSpec`)**:
  - `contracts/os_types.nim`, `popup_math.nim`, `native_popup.nim`, `wayland_popup.nim` (`xdg_popup`), `platform_x11_popup.nim` (`override_redirect`), `platform_win32_popup.nim` (`WS_POPUP`), `platform_cocoa_popup.nim` (`NSPanel`).
- **Showcase & Widget Enhancements**:
  - `audit_showcase_main.nim` + `showcase_3d_ext.nim`: `singleChildScroll` scrollbar (incl. `scrollHover` click-and-drag fix in `virtual_list.nim`), native window controls (min/max/close with `maximizeIconSpec`), 3-level hierarchical `Scene3D` + animated `Scene2D` + `pageView` + `carousel` + `documentView` + `Stack`, Native OS Popup button, live FPS + active GPU backend status bar, and DnD status reporting.
  - `src/core/gesture_arena.nim` + `gesture_recognizers.nim`: deterministic Flutter-style pointer gesture arena integrated into `GestureTracker`.
  - `src/app/native_popup_host.nim`: automatic native OS popup promotion for `select`, `popupMenu`, and `toolTip`.
  - `font_ft_hinter.nim` + `font_stb.nim` + `render_gl_text_inc.nim` + `render_software.nim`: full HarfBuzz glyph-ID shaping, `FT_LOAD_COLOR` BGRA color emoji rendering, `FT_Set_Var_Design_Coordinates` variable-font axes, and true italic (`isItalic`) face selection.
  - `scripts/showcase.nim`: executable shebang launcher (`--rebuild`, `--build-only`).
- **Vulkan Backend (Stages 1-5 of 5 completed)**:
  - Stage 1 DONE: `vulkan_abi.nim` + `vulkan_device.nim` + `render_vulkan.nim` (`VkInstance`, `VkDevice`, `VkQueue`, `VkCommandPool`, `VkBuffer`).
  - Stage 2 DONE: `vulkan_abi_wsi.nim` + `vulkan_swapchain.nim` (Wayland/X11/Win32 `VkSurfaceKHR`, `VkSwapchainKHR`, `VkRenderPass`, sRGB-to-linear `colorToLinearF4`, double-buffered present).
  - Stage 3 DONE: `vulkan_spirv.nim` (pure-Nim SPIR-V 1.0), `vulkan_abi_pipe.nim`, `vulkan_pipeline.nim`, `vulkan_renderer.nim` (`DrawCmd` 2D pipelines + stack-triangulated `CornerRadii` rounded rects + textures + clipping).
  - Stage 4 DONE: `vulkan_3d.nim` (`Scene3DFrame` projection, lighting, depth sort) + `cmdLayerPush`/`cmdClipPush` + `preDrawCb` 3D hook in `render_backend.nim`.
  - Stage 5 DONE: `render_backend.nim` (OpenGL 3.3 Core default via `gl|auto`; opt-in `SHAPESHIFTER_BACKEND=vulkan` with transparent GL fallback), `tests/test_vulkan_smoke.nim`, and `docs/06_RENDERER_AND_PLATFORM_SPEC.md`.
- **Local Nimble Hygiene**:
  - Pruned older `~/.nimble/pkgs2/shapeshifter-*` copies; single latest local build (`shapeshifter-0.4.0-8e84a091c5ba5ab805288d1d29b06fe1c78f0cf9`).
- **Tiny-Binary Efficiency Patches (Patches 1-4)**:
  - Patch 1: `nimble release_tiny`, `scripts/showcase.nim --tiny`, and `shapeshifter build --tiny` (`--opt:size --passC:-ffunction-sections --passC:-fdata-sections --passL:-Wl,--gc-sections --passL:-s`).
  - Patch 2: `-d:shapeshifterMinimalFonts` / `-d:shapeshifterTiny` in `bootstrap.nim` & `font_system.nim` (embeds only `Inter-Regular.ttf`, saving ~1.85 MB).
  - Patch 3: `-d:shapeshifterNoVulkan` / `-d:shapeshifterNo3D` / `-d:shapeshifterTiny` guards in `render_backend.nim`.
  - Patch 4: `src/widgets/widgets_core.nim` lightweight core widget barrel (`widgets.nim` re-exports `widgets_core` + extended widgets).
  - Measured results: `audit_showcase` `4.5 MB` -> `1.7 MB` (`--tiny`); `shapeshifter_app_tiny` (`main.nim`) = `1.2 MB`.
- **HTML WidgetHint & `hydrateWidgetTree` (Phases A & B)**:
  - `contracts/nodes.nim`, `spec/ir_schema_v2.json`, `ir_validator_strict*`, `ir_loader_v2.nim`, and `cdp_scripts_widgets.nim`: extracts `widgetHint` (`widgetKind`, `action`, `variant`, `gap`, `wrap`, `scrollY`, `flexGrow`, `crossAlign`, `mainAlign`, `docBlocks`).
  - `src/widgets/ir_hydrate.nim`: `hydrateWidgetTree(screen, actions, theme)` converts baked `.ssir.json` directly into live `Widget` trees with `BoxConstraints` flex reflow, `DocumentView`, and `data-action` binding. Verified via `tests/test_ir_hydrate.nim` and `nimble test_live`.

## Quality Gate Status (2026-12-14)

- [x] `nimble gate` exit 0 (audit 0 violations, 100% unit tests, 18/18 conformance suites, 8/8 apps compiled, templates checked)
- [x] `nimble cross_check` exit 0 (Windows + macOS backend checks clean)
- [x] Live Wayland/EGL smoke (`tests/test_native_gl_smoke.nim`) exit 0
