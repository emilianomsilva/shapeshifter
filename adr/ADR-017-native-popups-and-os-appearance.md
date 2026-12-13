# ADR-017: Native Popup Windows & Live OS Appearance

- **Status**: Accepted (2026-12-13, AUDIT.md Tier 3)
- **Supersedes**: none. Platform-layer only (`src/backends/`); core/widgets unchanged.

## Context

AUDIT.md §8: no backend can show a menu/tooltip outside the main window; no OS
dark-mode/accent/font-scale/reduced-motion detection; Wayland lacks fractional
scaling/popup/IME/frame pacing; Win32 lacks DWM dark titlebar and freezes during
resize; Cocoa lacks VSync/IME; only 3 cursors; left-click only.

## Decision

1. **Popup windows** per backend capability, all behind the existing
   `PlatformWindow` surface (new opt-in procs, default no-op):
   - Wayland: `xdg_popup` + `xdg_positioner` (ABI entries added; created when the
     compositor exports xdg-shell, else in-window overlay fallback).
   - X11: override-redirect `Window` with `_NET_WM_WINDOW_TYPE_POPUP_MENU`.
   - Win32: `WS_POPUP | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE` detached window
     (existing `DetachedWin32Window` wired up).
   - Cocoa: borderless child `NSPanel`; SDL2: second `SDL_Window` popup.
2. **OS appearance**: `queryOsAppearance()` in backends — Linux portal Settings /
   gsettings fallback, Windows registry + `SPI_GETCLIENTAREAANIMATION` /
   high-contrast, macOS `NSAppearance`/`controlAccentColor`/reduced-motion.
   Returns the existing `OsServicesSpec`-style value object; apps may theme-sync.
3. **Wayland**: bind `wl_output` scale + fractional-scale/viewporter when the
   compositor advertises them (ABI added, runtime-guarded), key-repeat via
   `wl_keyboard.repeat_info` handler forwarding, `wl_surface.frame` callback
   pacing replaces blocking swap where available; decorations via
   `zxdg_decoration_manager_v1` when present.
4. **Win32**: `dwmapi` dark-mode + corner preference + backdrop type, live
   redraw in the modal resize loop, `AdjustWindowRectExForDpi`, `imm32` IME.
5. **Cocoa**: `NSOpenGLCPSwapInterval` VSync on, live resize repaint,
   `NSTextInputClient` conformance hooks, dark appearance sync.
6. **Input**: right/middle buttons and horizontal wheel flow into
   `UiInputState.rightMouseDown/middleMouseDown/wheelDeltaX`; full cursor set
   (`CursorKind` extended per ADR-015) mapped in every backend.

## Consequences

All new OS calls are runtime-guarded (missing protocol/symbol = old behavior).
Hardware verification on Win32/macOS remains owner-gated per ADR-007 D2; Linux
Wayland/X11 paths are exercised by the live smoke suites when a compositor is
present and compile-checked otherwise.
