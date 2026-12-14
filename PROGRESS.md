# PROGRESS.md - Session Handoff State

- **Project**: `shapeshifter` (Only target: `-nim` per ADR-007)
- **Current Phase**: `AUDIT.md` backlog (`IMP-01..34`), text phases 1-5, Wayland protocols, Native OS Popups, and `GestureArena` completed.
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
  - Pruned older `~/.nimble/pkgs2/shapeshifter-*` copies; policy documented in `AGENTS.md` to always keep only the latest local version (`shapeshifter-0.4.0-282bf0b481f13083154fa611a93bc00ec554883d`).

## Quality Gate Status (2026-12-14)

- [x] `nimble gate` exit 0 (audit 0 violations, 100% unit tests, 18/18 conformance suites, 8/8 apps compiled, templates checked)
- [x] `nimble cross_check` exit 0 (Windows + macOS backend checks clean)
- [x] Live Wayland/EGL smoke (`tests/test_native_gl_smoke.nim`) exit 0
