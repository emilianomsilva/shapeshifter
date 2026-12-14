# PROGRESS.md - Session Handoff State

- **Project**: `shapeshifter` (Only target: `-nim` per ADR-007)
- **Current Phase**: `AUDIT.md` backlog (`IMP-01..34`), text phases 1-5, Wayland protocols, Native OS Popups, and `GestureArena` completed.
- **Last Verified Nim Version**: Nim 2.4.2 (Linux amd64)
- **Last Updated**: 2026-12-13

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
  - `audit_showcase_main.nim` + `showcase_3d_ext.nim`: `singleChildScroll` scrollbar, native window controls (min/max/close with `maximizeIconSpec`), animated OpenGL 3.3 3D scene, Native OS Popup button, and DnD status reporting.
  - `src/core/gesture_arena.nim` + `gesture_recognizers.nim`: deterministic Flutter-style pointer gesture arena integrated into `GestureTracker`.
  - `src/app/native_popup_host.nim`: automatic native OS popup promotion for `select`, `popupMenu`, and `toolTip`.
  - `font_ft_hinter.nim` + `font_stb.nim` + `render_gl_text_inc.nim` + `render_software.nim`: full HarfBuzz glyph-ID shaping, `FT_LOAD_COLOR` BGRA color emoji rendering, `FT_Set_Var_Design_Coordinates` variable-font axes, and true italic (`isItalic`) face selection.
  - `scripts/showcase.nim`: executable shebang launcher (`--rebuild`, `--build-only`).

## Quality Gate Status (2026-12-13)

- [x] `nimble gate` exit 0 (audit 0 violations, 100% unit tests, 18/18 conformance suites, 8/8 apps compiled, templates checked)
- [x] `nimble cross_check` exit 0 (Windows + macOS backend checks clean)
- [x] Live Wayland/EGL smoke (`tests/test_native_gl_smoke.nim`) exit 0
