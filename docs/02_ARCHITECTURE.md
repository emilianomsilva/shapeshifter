# 02 - System Architecture

This document defines the runtime and build-time architecture of `shapeshifter`, its strict four-layer Ship-of-Theseus isolation boundaries, the unified CLI routing pipeline, the event-driven frame loop, and the HiDPI coordinate model.

---

## 1. Two-Stage Pipeline (Build Time vs. Runtime)

`shapeshifter` splits HTML/CSS processing cleanly across two completely isolated execution stages:

```mermaid
flowchart LR
    subgraph BuildTime["Build Time (Developer / CI Machine)"]
        HTML["ui/*.html (HTML5 + CSS Grid/Flexbox)"]
        CLI["tools/extractor/ (100% Pure Nim CDP)"]
        Chrome["Local Chrome / Chromium / Edge (--headless=new)"]
        IR["build/*.ssir.json (Universal IR v2.0.0; v1.0.0 compatible)"]
        Val["ir_validator*.nim (Schema + Strict Semantic Gate)"]
        HTML --> CLI
        CLI <--> Chrome
        CLI --> Val --> IR
    end

    subgraph Runtime["Runtime (End-User Native Binary - Zero Browser)"]
        Embed["staticRead(main.ssir.json + locales/*.json + fonts)"]
        Core["src/core/ + src/widgets/ (Anchor Solver, Interaction, UTF-8 Text, i18n, VirtualList, Flex/Widgets, DrawBuilder)"]
        DrawCmd["Flat seq[DrawCmd] (Painter's Order)"]
        Backends["src/backends/ (platform_native X11/Wayland/Win32/Cocoa or legacy platform_sdl; render_gl SDF or opt-in Vulkan; font_stb/FreeType/HarfBuzz)"]
        GPU["Native OS Window + OpenGL 3.3 Core (default) / optional Vulkan 1.x"]
        IR -.-> Embed
        Embed --> Core --> DrawCmd --> Backends --> GPU
        Backends -- "UiInputState + TextInputEvent" --> Core
    end
```

- **Build time** runs exclusively in `tools/extractor/` (invoked via `src/cli/shapeshifter_cli.nim`). It requires a Chromium-family browser installed locally and **never** ships to end users.
- **Runtime** compiles into a single stripped native executable (tiny `-nim` release `<= 2,000,000 B`, ~1.22 MiB; full four-weight release ~3.63 MiB, guarded at 4 MiB; CLI release ~0.82 MiB) containing zero browser engine, zero HTML/CSS parser, and zero JS VM.

---

## 2. Four-Layer Ship-of-Theseus Architecture & Dependency Matrix

Every `.nim` module belongs to exactly one layer. Upward or cross-layer imports are rejected automatically by `tools/audit/audit.nim`.

| Directory | Layer | Permitted Imports | Strictly Forbidden Imports |
|---|---|---|---|
| `src/contracts/` | Layer 1 (Contracts) | `std/tables` (optional `std/options`) | `core`, `widgets`, `backends`, `app`, `cli`, `tools`, `os`, `osproc`, `net`, `times`, C FFI (`importc`, `passL`, `passC`) |
| `src/core/` | Layer 2 (Pure Engine) | `src/contracts/*`, pure Nim stdlib allowlist (`unicode`, `json`, `tables`, `strutils`, `math`, `algorithm`, `sets`, `strformat`, ...) | `widgets`, `backends`, `app`, `cli`, `tools`, `os`, `osproc`, `net`, `times`, SDL2, OpenGL, Win32, Wayland, `importc`, `passL`, `passC` |
| `src/widgets/` | Layer 2.5 (Pure Widgets) | `src/contracts/*`, `src/core/*`, sibling widget modules, pure Nim stdlib allowlist | `backends`, `app`, `cli`, `tools`, `os`, `osproc`, `net`, `times`, SDL2, OpenGL, `importc`, `passL`, `passC` |
| `src/backends/` | Layer 3 (OS/GPU Adapters) | `src/contracts/*`, minimal `{.importc.}` / dynlib C bindings, `std/unicode` (glyph lookup only) | `src/core/*` internals, `src/widgets/*`, `src/app/*`, `src/cli/*`, `tools/*` |
| `tools/extractor/` | Build Tooling | `src/contracts/*`, Nim stdlib (`os`, `osproc`, `net`, `httpclient`, `json`, `base64`, `bitops`, `strutils`, `strformat`, `times`, `math`, `sysrand`) | `src/backends/*`, `src/core/*`, `src/widgets/*`, SDL2, OpenGL, Python, Node.js, deprecated `std/sha1` |
| `tools/audit/` | Build Tooling | Nim stdlib (`os`, `strutils`, `pegs`/`re`, `sequtils`, `algorithm`) | `src/backends/*`, external packages |
| `src/cli/` | Build CLI | `src/contracts/target_types`, `src/core/ir_loader*`, `tools/extractor/*`, `std/[os, osproc, parseopt, strutils]` | `src/backends/*`, `src/app/*`, `src/widgets/*`, SDL2, OpenGL |
| `src/app/` | Layer 4 (Composition Root) | `src/contracts/*`, `src/core/*`, `src/widgets/*`, `src/backends/*`, `std/[strutils, tables]` | Direct raw OpenGL/SDL2 C calls bypassing `src/backends/` facade |

### Layer Communication Contracts
- **Core -> Backend (Rendering)**: flat `openArray[DrawCmd]` (`cmdRect`, `cmdText`, `cmdClipPush`, `cmdClipPop`, `cmdShadow`, `cmdGradient`, `cmdImage`, `cmdPath`, `cmdLayerPush`, `cmdLayerPop`; see `spec/draw_cmd_schema_v2.json`).
- **Core -> Backend (Measurement)**: `TextMeasurer = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool = false): float32 {.closure, gcsafe, raises: [].}` (plus ADR-016 `TextMetricsMeasurer` for baselines).
- **Core -> Backend (Clipboard)**: `ClipboardOps` (`getText`, `setText`).
- **Backend -> Core (Input)**: `UiInputState` (pointer + wheel + press/release edge flags) and `TextInputEvent` (committed UTF-8 string + `KeyAction` + `shiftDown`/`ctrlDown`).
- **Core -> App (Domain Events)**: `seq[UiEvent]` (`evClick`, `evMouseEnter`, `evMouseLeave`, `evFocus`, `evBlur`, `evChange`, `evSubmit`, `evListSelect`, overlay/link/pointer/gesture kinds).

---

## 3. Unified CLI Routing (`src/cli/shapeshifter_cli.nim`)

The CLI binary (`build/bin/shapeshifter`) handles target-independent commands and target-specific dispatch via an exhaustive `TargetLang` enum (`tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`):

| Command | Behavior |
|---|---|
| `shapeshifter extract <in.html> [-o <out.ssir.json>] [--theme-out=<file>] [--browser=<path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--timeout=<ms>]` | Runs the pure-Nim CDP extractor + strict validator. |
| `shapeshifter validate <file.ssir.json>` | Validates JSON structure and all semantic invariants; exits `0` on pass, `1` on failure. |
| `shapeshifter build -<lang> [--release] [--tiny]` (or `--target=<lang>`) | For `-nim`: resolves the repo root and builds `src/app/main.nim` under strict `nim.cfg` (auto-extracts `ui/main.html` if `build/main.ssir.json` is missing). For unsupported targets: prints the ADR-007 Nim-only message and exits `2`. |
| `shapeshifter check -<lang>` | For `-nim`: runs the repository check sequence in `src/cli/cli_platform.nim` (audit, `test_all`, conformance, native WASM ABI, template + `scripts/showcase.nim` checks, 8 demo app `nim check`s, WASM Canvas2D host tests, static-server test). `nimble gate` additionally runs `test_watchdog`, `test_abi_stress`, and `test_so`. |
| `shapeshifter widgets [--json]` | Prints the built-in widget catalog (`spec/widgets_catalog.json` embedded at compile time). |

There is no `shapeshifter init` subcommand in the CLI.

---

## 4. Event-Driven Runtime Loop (< 0.5% Idle CPU)

Desktop utilities MUST NOT spin at 100% CPU or burn GPU frames when idle. The application loop in `src/app/main.nim` uses a dirty-flag (`needsRedraw`) and bounded OS event wait (`platform_sdl.waitEventTimeout`; native apps use `platform_native.pollEvents` with bounded sleeps):

```mermaid
flowchart TD
    Wait["1. Sleep via waitEventTimeout(timeoutMs)"] --> Poll["2. Drain queued platform events -> UiInputState + TextInputEvent"]
    Poll --> Resize{"3. Logical (winW, winH) changed?"}
    Resize -- Yes --> Solve["resolveAnchors(screen, winW, winH); needsRedraw = true"]
    Resize -- No --> Interact
    Solve --> Interact["4. updateInteraction + updateTextMouseSelection + processTextInput + updateVirtualList"]
    Interact --> SyncOS["5. On transition only: sync OS cursor + IME Start/Stop/SetRect"]
    SyncOS --> Dispatch["6. Dispatch UiEvents to app callbacks"]
    Dispatch --> Dirty{"7. needsRedraw?"}
    Dirty -- Yes --> Build["cmds.setLen(0); buildFrameDrawCmds(...); renderFrame(cmds); swapBuffers()"]
    Dirty -- No --> Wait
    Build --> Wait
```

### Sleep Timeout Policy
| Runtime State | `waitEventTimeout` | Steady-State CPU |
|---|---|---|
| Idle (no focused `nkTextInput`, no active animation) | `500 ms` | `< 0.1%` |
| Focused `nkTextInput` (blinking caret every `530 ms`) | Remaining ms until next blink toggle (clamped `16..530 ms`) | `< 0.5%` |
| Active transition / smooth scroll (Phase 8+) | `16 ms` (~60 Hz) until settled, then revert to idle | Bounded during motion only |

### Steady-State Zero-Allocation Discipline
- Pre-allocate `var cmds = newSeqOfCap[DrawCmd](256)` and `var events = newSeqOfCap[UiEvent](16)` once before the main loop.
- Call `cmds.setLen(0)` and `events.setLen(0)` at the start of each tick to reuse backing capacity without per-frame heap churn.
- `src/core/` never queries `epochTime()` or `cpuTime()`; the platform adapter computes `dt: float32` (clamped to `0.0'f32 .. 0.1'f32` to prevent giant jump spikes after sleep/resume) and passes it explicitly.

---

## 5. HiDPI / Retina Coordinate Spaces

To guarantee 1:1 visual fidelity with Chrome CSS measurements across 100%, 125%, 150%, and 200% display scaling:

| Space | Units | Used By | Conversion |
|---|---|---|---|
| **Logical CSS Pixels** | `float32`, origin `(0, 0)` top-left | `ScreenIR`, `anchor_solver`, `interaction`, `text_input`, `virtual_list`, `draw_builder`, OpenGL ortho matrix | Canonical unit across all of `src/core/` |
| **Physical Framebuffer Pixels** | `int32`, origin `(0, 0)` bottom-left (OpenGL) | `glViewport`, `glScissor`, `stb_truetype` glyph rasterization | `dpiScale = float32(drawableW) / float32(logicalW)` |

Rules:
1. Mouse coordinates delivered by the platform adapter (`platform_sdl.nim` or `platform_native.nim`) are always in **logical pixels**.
2. `render_gl.nim` sets its orthographic projection matrix to `[0 .. logicalW] x [logicalH .. 0]` (top-left origin), while calling `glViewport(0, 0, drawableW, drawableH)`.
3. `glScissor` converts logical `Rect(x, y, w, h)` to physical bottom-left pixels:
   - `sx = int32(floor(r.x * dpiScale))`
   - `sy = int32(floor((logicalH - (r.y + r.h)) * dpiScale))`
   - `sw = int32(max(0.0'f32, ceil(r.w * dpiScale)))`
   - `sh = int32(max(0.0'f32, ceil(r.h * dpiScale)))`
4. `font_stb.nim` rasterizes glyph bitmaps at `round(fontSize * dpiScale)` physical pixels and renders quads scaled back to logical pixel dimensions (`glyphW / dpiScale`, `glyphH / dpiScale`). Text stays razor-sharp on 4K/Retina displays with zero HiDPI math inside `src/core/`.
