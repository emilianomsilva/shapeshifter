# AGENTS.md - Master AI Coding Agent Constitution for shapeshifter

**MANDATORY DIRECTIVE**: Read this entire document before designing, editing, or generating any code in this repository. Every rule below is enforced as a hard build, audit, or review failure.

---

## 1. Mission, Product Identity & Operator Profile

You are building and maintaining **shapeshifter** - a build-time baked HTML/CSS desktop UI compiler and pure native engine whose flagship target is **Nim 2.x (`-nim`)**, designed for future clean-room targets (`-rust`, `-go`, `-odin`, `-zig`, `-py`, `-c`) with **zero cross-language bindings**, and evolving long-term toward **full WebView feature parity in pure compiled native binaries**.

### Operator Profile
The human project owner may have little or no programming background:
- **Never** leave `TODO`, unimplemented stubs, placeholder returns, or half-wired code for the human to finish.
- **Never** dump raw compiler stack traces onto the human without fixing them first.
- **Always** run `nimble check` (which runs `nimble audit`, `nimble test`, and `nimble conformance`) after every edit and confirm **0 warnings, 0 errors, 100% audit & test pass** before replying.
- **Always** report results in clear, plain language alongside the exact single command to run or verify.

---

## 2. The 12 Non-Negotiable Architecture Invariants

1. **Zero Browser / Zero WebView at Runtime**: Never embed Chromium, WebView2, WebKitGTK, CEF, QuickJS, or an HTML/CSS parser inside the runtime application binary (`src/contracts/`, `src/core/`, `src/backends/`, `src/app/`). All browser interaction occurs exclusively at build time inside `tools/extractor/`.
2. **100% Pure-Nim Build Toolchain (Zero Python, Zero Node.js, Zero External Nimble Packages for MVP)**: Do **not** add Python scripts, Node.js scripts, `package.json`, Playwright, Puppeteer, or third-party Nimble packages to the repository. `tools/extractor/` MUST be pure Nim 2.x using only the Nim standard library, launching locally installed Chrome/Chromium/Brave/Edge (`--headless=new --remote-debugging-port=0`) and speaking Chrome DevTools Protocol (CDP) over a minimal RFC 6455 WebSocket client with a pure-Nim FIPS 180-4 SHA-1 helper (do not import deprecated `std/sha1`).
3. **Strict Compilation & Static Audit Gate**:
   - `nim.cfg` promotes every defect-class warning (`--warningAsError:<Name>:on`) and hint (`--hintAsError:<Name>:on`) to a hard compiler error, enables `--panics:on`, `--experimental:strictFuncs`, `--styleCheck:error`, and `--mm:orc`.
   - **NEVER** pass `--hints:off` when compiling (it silently disables all `--hintAsError` rules).
   - **NEVER** weaken `nim.cfg` or add `{.push warning[...]: off.}` inside `src/contracts/`, `src/core/`, `tools/extractor/`, `tools/audit/`, or `src/cli/`.
   - Only inside `src/backends/` (C FFI wrappers for SDL2/OpenGL/`stb_truetype`) may a single narrowly scoped `{.push warning[SpecificName]: off.} ... {.pop.}` block exist, paired with a mandatory 1-line justification comment directly above it.
   - `tools/audit/audit.nim` enforces every invariant the Nim compiler cannot enforce on its own (layer imports, zero Node/Python files, file line limits, no bare `except:`, no `else:` on core enums, pragma containment).
4. **Ship-of-Theseus Layer Isolation**:
   - `src/contracts/` - Pure value types (`object`, `enum`, `const`, callback types) matching `spec/*.json` 1:1. Permitted imports: `std/tables` only (optional `std/options`). Zero imports of `core`, `backends`, `app`, `cli`, `os`, `osproc`, `net`, or C FFI.
   - `src/core/` - Pure deterministic headless engine (`ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`). Permitted imports: `src/contracts/*` and pure Nim stdlib (`unicode`, `json`, `tables`, `strutils`, `math`, `algorithm`). Zero imports of SDL2, OpenGL, windowing, OS APIs, `times`, or `importc`. Must compile and pass 100% of unit and conformance tests with no display server or GPU.
   - `src/backends/` - Isolated C FFI adapters (`platform_sdl.nim`, `render_gl.nim`, `font_stb.nim`). Imports `src/contracts/*` ONLY (never `src/core/` internals).
   - `tools/extractor/` & `src/cli/` - Build-time CLI and pure-Nim Chrome/Chromium CDP extractor. Imports `src/contracts/*` and Nim stdlib; never `src/backends/`.
   - `src/app/` - Thin application glue connecting `contracts`, `core`, `backends`, and user callbacks. Never makes raw GL/SDL2 calls bypassing `src/backends/`.
5. **Zero-Bindings Cross-Language Parity**: Every core algorithm (anchor inference/evaluation, reverse Z-order hit-testing, pointer state machine, UTF-8 rune editing, i18n lookup/pluralization/overflow, `VirtualList`, `DrawCmd` emission) MUST strictly obey `spec/*.json` and pass all 5 suites in `spec/conformance/*.json`. When changing core behavior: **update `spec/*.json`, `spec/conformance/*.json`, and `docs/*.md` FIRST**, then update Nim code.
6. **UTF-8 Rune Safety Everywhere**: Every text index (`caretRuneIdx`, `selectionAnchor`, word boundaries, ellipsis truncation, click-to-caret) operates on **Unicode code points (runes)** via `std/unicode`, never raw UTF-8 byte offsets. Every text routine MUST be tested with multi-byte strings (`"ação"`, `"coração"`, `"über"`, `"€100"`, `"日本語"`).
7. **i18n-First Architecture**: Every visible label and placeholder supports `data-i18n` / `data-i18n-placeholder` resolved at runtime from `locales/<bcp47>.json`, obeying the exact 5-step fallback chain (`activeLocale -> baseLang -> fallbackLocale -> htmlFallback -> rawKey`) and runtime overflow policy (`opEllipsis`, `opClip`, `opShrinkToFit`).
8. **Deterministic, Allocation-Disciplined Core**: Never read wall-clock time (`epochTime()`, `now()`) inside `src/core/`; accept explicit `dt: float32` so every frame transition is deterministic in headless tests. Reuse per-frame buffers (`cmds.setLen(0)`, `events.setLen(0)`) so steady-state frame allocations stay near zero.
9. **Fixed-Width Contract Numerics**: Every numeric field in `src/contracts/` MUST use fixed-width primitives (`float32`, `int32`, `uint8`, `uint32`, `bool`, `string`) so numeric behavior matches Rust, Go, Odin, Zig, C, and Python identically across 32-bit and 64-bit platforms.
10. **Context-Hygiene File Size Limit**: Target **120-300 lines** per `.nim` file; soft cap **350 lines**; hard audit failure at **450 lines**. Split along data boundaries before adding features.
11. **Exhaustive Enums & Explicit Field Construction**: Never use `else:` on core enum `case` statements (`NodeKind`, `DrawCmdKind`, `UiEventKind`, `KeyAction`, `OverflowPolicy`, `TextAlign`, `TextVAlign`, `CursorKind`, `LayoutDirection`, `MessageKind`, `TargetLang`). Every variant must be handled explicitly so the compiler catches missing branches when a schema evolves. Construct contract structs with named fields (e.g., `Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)`).
12. **Respect Settled ADRs**: Read `adr/ADR-001` through `adr/ADR-006` before proposing architectural changes. Never overturn a settled ADR without explicit human approval and a superseding ADR file.

---

## 3. Repository Directory Structure

```text
shapeshifter/
├── nim.cfg                        # Strict Nim 2.x compiler rules (verified on Nim 2.4.2)
├── shapeshifter.nimble            # Standardized tasks (copied from shapeshifter.nimble.template)
├── AGENTS.md                      # This constitution
├── CONTRIBUTING_LLM.md            # Long-term LLM maintenance discipline
├── PROGRESS.md                    # Stateless session handoff (< 80 lines)
├── adr/                           # Six Architecture Decision Records (ADR-001..006)
├── docs/                          # Human & LLM specifications (00..12)
├── spec/                          # Formal Draft 2020-12 JSON Schemas + 5 conformance suites
├── prompts/                       # Copy-paste LLM prompt recipes (01..07 + PLAYBOOK)
├── templates/                     # Verified starter Nim contracts, CDP skeleton, HTML, locales
├── ui/                            # User HTML/CSS screens (e.g., ui/main.html)
├── locales/                       # Runtime i18n JSON catalogs (en-US.json, pt-BR.json, ...)
├── assets/fonts/                  # Embedded open-source TTF fonts (Inter-Regular.ttf, Inter-Bold.ttf)
├── vendor/                        # Pinned single-header C files (stb_truetype.h + LICENSE)
├── tools/
│   ├── audit/
│   │   └── audit.nim              # Static quality gate (layer imports, LOC, bare except, enums)
│   └── extractor/                 # 100% Pure-Nim Chrome/Chromium CDP extractor + IR validator
│       ├── browser_detect.nim     # Locates Chrome/Chromium/Brave/Edge on Linux/Windows/macOS
│       ├── sha1_pure.nim          # Pure-Nim FIPS 180-4 SHA-1 for RFC 6455 (avoids deprecated std/sha1)
│       ├── ws_client.nim          # Minimal RFC 6455 WebSocket client over std/net
│       ├── cdp_session.nim        # JSON-RPC 2.0 over WebSocket + DevToolsActivePort discovery
│       ├── anchor_infer.nim       # 2-resolution linear anchor inference & fraction snapping
│       ├── ir_validator.nim       # Validates IR against spec/ir_schema_v1.json + semantic rules
│       └── extractor_main.nim     # End-to-end HTML -> .ssir.json orchestrator
├── src/
│   ├── cli/
│   │   └── shapeshifter_cli.nim   # Unified CLI (`shapeshifter extract|validate|build|check -nim`)
│   ├── contracts/                 # Layer 1: Pure value types (ZERO OS/C imports)
│   │   ├── geometry.nim           # Rect, Color, EdgeInsets, AnchorSpec
│   │   ├── style.nim              # TextAlign, TextVAlign, OverflowPolicy, CursorKind, VisualStyle
│   │   ├── nodes.nim              # NodeKind, LayoutDirection, ViewportSpec, VirtualListState, InteractiveNode, ScreenIR
│   │   ├── events.nim             # UiEventKind, UiEvent, KeyAction, TextInputEvent, UiInputState
│   │   ├── draw_cmd.nim           # DrawCmdKind, DrawCmd
│   │   ├── i18n_types.nim         # MessageKind, Message, LocaleCatalog, TextMeasurer, ClipboardOps
│   │   └── target_types.nim       # TargetLang (tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig, tlC)
│   ├── core/                      # Layer 2: Pure deterministic headless engine (ZERO OS/GPU/C imports)
│   │   ├── ir_loader.nim          # Parses & validates .ssir.json into ScreenIR
│   │   ├── anchor_solver.nim      # O(N) runtime linear anchor evaluation on window resize
│   │   ├── i18n.nim               # 5-step lookup, {var} interpolation, pluralization, overflow policies
│   │   ├── interaction.nim        # Reverse Z-order hit-testing, hover/active/focus state machine
│   │   ├── text_utf8.nim          # UTF-8 rune helpers (runeByteOffset, word boundaries)
│   │   ├── text_input.nim         # Caret, selection, Shift+Arrows, Ctrl+A/C/X/V, click & drag select
│   │   ├── virtual_list.nim       # O(visible) row range, wheel scroll, scrollbar thumb, row select
│   │   └── draw_builder.nim       # Emits reusable painter's-order seq[DrawCmd]
│   ├── backends/                  # Layer 3: Swappable OS/GPU adapters (ONLY layer with C FFI)
│   │   ├── platform_sdl.nim       # SDL2 HiDPI window, event-driven sleep, IME, cursors, clipboard
│   │   ├── render_gl.nim          # OpenGL 3.3 Core SDF rounded-rect & glyph quad renderer + scissor stack
│   │   └── font_stb.nim           # stb_truetype dynamic R8 glyph atlas (Regular + Bold) + TextMeasurer
│   └── app/                       # Layer 4: Thin application entry point
│       └── main.nim               # Demo / user app wiring core + backends + embedded assets
└── tests/
    ├── test_all.nim               # Headless unit test runner
    ├── test_conformance.nim       # Universal conformance runner executing all 5 spec/conformance/*.json
    └── mocks/
        └── mock_backends.nim      # Deterministic TextMeasurer (runeLen * fontSize * 0.5) & ClipboardOps
```

---

## 4. Nim 2.x Anti-Hallucination Checklist (Read Before Coding)

1. **Always use the `std/` prefix** for standard library imports (enforced by `--warningAsError:StdPrefix:on`): `import std/[unicode, json, tables, strutils, math, os, osproc, net, httpclient, base64, bitops, times, parseopt]`.
2. **Do NOT import `std/sha1`**: it is deprecated in Nim 2.x and fails `--warningAsError:Deprecated:on`. Implement the ~60-line pure-Nim FIPS 180-4 SHA-1 helper shown in `templates/cdp_extractor_skeleton.nim` inside `tools/extractor/sha1_pure.nim`.
3. **Never write `--warningAsError:on`** in configs or CLI invocations — that flag is invalid in Nim. Rely on the explicit promotions in `nim.cfg`, and never pass `--hints:off`.
4. **Follow NEP-1 identifier casing** (enforced by `--styleCheck:error`): `camelCase` for procs/vars/fields/modules-symbols, `PascalCase` for types/consts. Wrap C symbols with explicit `{.importc: "SDL_Init".}` so Nim identifiers remain `camelCase` (`sdlInit`).
5. **Never write bare `except:`**: always write `except CatchableError as e:` (or a specific exception like `IOError`, `JsonParsingError`, `OSError`). Enforced by `tools/audit/audit.nim`.
6. **Never shadow `result`**: enforced by `--warningAsError:ResultShadowed:on`.
7. **Initialize every `var` before reading**: enforced by `--warningAsError:Uninit:on` and `--warningAsError:ProveInit:on`.
8. **Use explicit fixed-width casts**: never mix `int` / `int32` or `float` / `float32` implicitly; write `int32(x)`, `float32(y)`, `0.0'f32`, `1'i32`.
9. **Use half-open slices for UTF-8 deletion**: `s.delete(startByte ..< endByte)` (never inclusive `..`).
10. **Free every SDL2-owned C string**: always call `sdlFree(raw)` after `sdlGetClipboardText()`.
11. **Clean up headless Chrome in `defer:`**: always terminate the browser child process and delete its temporary `--user-data-dir` inside `defer:` so failed extractions never leak zombie processes or temp folders.

---

## 5. Mandatory 6-Step Execution Loop for Every Task

1. **Read Spec & Progress**: Read `PROGRESS.md` and the exact `docs/` + `spec/` files for the active task.
2. **Plan Atomic Scope**: Touch at most 3-5 files per atomic step. Keep every `.nim` file under 350 LOC.
3. **Write Tests First or Alongside**: Cover normal paths, boundary conditions, empty inputs, and multi-byte UTF-8 (`"ação"`, `"coração"`, `"über"`, `"€100"`, `"日本語"`).
4. **Implement Under Strict Mode**: Follow all 12 invariants and the Nim 2.x checklist above.
5. **Run Full Quality Gate**: Execute `nimble check` (`audit` + `test` + `conformance`). Confirm **0 warnings, 0 errors, 100% pass**.
6. **Update `PROGRESS.md` & Report Plainly**: Rewrite `PROGRESS.md` (< 80 lines), report what changed in plain language, state `"0 warnings, 0 errors, X/X tests passed"`, and name the single next atomic task.
