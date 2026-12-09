# ADR-006: Ship-of-Theseus 4-Layer Isolation Toward Full WebView Parity

- **Status**: Accepted
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

Shipping an MVP rapidly requires pragmatic Day-1 dependencies (SDL2 for window/IME/clipboard, OpenGL 3.3 for rendering, `stb_truetype` for glyph rasterization, 2-resolution linear anchors for resize). However, the long-term vision requires evolving toward full WebView parity (rich visuals, shadows/SVG/images, animations, multi-line rich text + HarfBuzz BiDi, hybrid runtime Flexbox/Grid reflow, zero-DLL native Win32/Wayland/Cocoa backends, accessibility, reactive bindings) without rewriting the engine or letting OS/GPU code contaminate core logic.

## Decision

`shapeshifter` enforces strict **Ship-of-Theseus 4-Layer Isolation**:

1. **Layer 1 (`src/contracts/`)**: Pure fixed-width value types, enums, and callback interfaces (`TextMeasurer`, `ClipboardOps`). Depends on nothing except `std/tables`.
2. **Layer 2 (`src/core/`)**: Pure deterministic headless engine (`ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`). Depends ONLY on Layer 1 and pure Nim stdlib. Reads no wall-clock time, performs no I/O, invokes no C FFI.
3. **Layer 3 (`src/backends/`)**: Swappable OS, GPU, and font adapters (`platform_sdl.nim`, `render_gl.nim`, `font_stb.nim`). Depends ONLY on Layer 1 (`src/contracts/`). Never imports `src/core/` internals.
4. **Layer 4 (`src/app/`)**: Thin composition root wiring Layer 2 + Layer 3 + domain callbacks.

Because every seam passes pure `src/contracts/` structs (`ScreenIR`, `UiInputState`, `TextInputEvent`, `UiEvent`, `DrawCmd`), any plank of the ship can be replaced independently in Phases 7-12:
- `platform_sdl.nim` -> `platform_win32.nim` / `platform_wayland.nim` / `platform_cocoa.nim` (Phase 11, zero external DLLs).
- `render_gl.nim` -> `render_software.nim` (headless screenshot tests), `render_vulkan.nim`, `render_d3d11.nim`, `render_metal.nim` (Phases 7-11).
- `font_stb.nim` -> `font_harfbuzz.nim` (Phase 9, full BiDi/shaping/fallback).
- `anchor_solver.nim` -> augmented with `flex_solver.nim` (Phase 10, hybrid runtime reflow).

## Consequences

- **Positive**:
  - 100% of core logic runs and tests headlessly in < 2 seconds on any CI box without a display server or GPU.
  - Swapping SDL2, OpenGL, or `stb_truetype` requires **zero edits** to `src/core/` or user app business logic.
  - Ahead-of-time compilation with LTO (`--gc-sections`) tree-shakes unused Phase 7-12 capabilities so minimal apps remain < 2 MB and full-parity apps remain < 5 MB.
- **Trade-offs**:
  - Strict discipline is required so convenience shortcuts (e.g., calling `SDL_GetTicks` inside `src/core/`) never creep in.

## Verification Rule

`tools/audit/audit.nim` scans every `.nim` file's imports and pragmas on every `nimble check` and fails immediately on any cross-layer import violation.
