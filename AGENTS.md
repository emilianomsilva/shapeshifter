# AGENTS.md - Master AI Coding Agent Constitution for shapeshifter

**MANDATORY DIRECTIVE**: Read this entire document before designing, editing, or generating any code in this repository. Every rule below is enforced as a hard build, audit, or review failure.

---

## 1. Mission, Product Identity & Operator Profile

You are building and maintaining **shapeshifter** - a build-time baked HTML/CSS desktop UI compiler and pure native engine whose **only target is Nim 2.x (`-nim`)** (ADR-007, 2026-12-11, superseding ADR-003's multi-target plan; non-Nim targets are rejected by the CLI and must not be described as roadmap items), evolving long-term toward **full WebView feature parity in pure compiled native binaries**. The `spec/` schemas and conformance suites remain the frozen language-agnostic contract reference.

### Operator Profile
The human project owner may have little or no programming background:
- **Never** leave `TODO`, unimplemented stubs, placeholder returns, or half-wired code for the human to finish.
- **Never** dump raw compiler stack traces onto the human without fixing them first.
- **Always** run `nimble gate` (which runs `nimble audit`, `nimble test`, `nimble conformance`, `nimble test_watchdog`, `nimble test_abi_stress`, `tests/test_wasm_api.nim`, `nimble test_so`, template + showcase `nim check`s, `nimble check_apps_compile`, `nimble wasm_host_test`, and `nimble test_serve`; audit also validates template locale JSON/HTML, fixture hashes, and C ABI header/export/constant sync) after every edit and confirm **0 warnings, 0 errors, 100% audit & test pass** before replying.
- **Always** report results in clear, plain language alongside the exact single command to run or verify.

### Quick Widget Discovery (AI-Friendly)
Before scanning `src/widgets/*.nim`, read `docs/WIDGET_QUICKREF.md` (1-page cheat sheet covering all 75 canonical `WidgetKind`s, constructors/alias presets, HTML/CDP attrs, and gotchas) or run `shapeshifter widgets --json` (`spec/widgets_catalog.json`). Use `hydrateWidgetTree` (`src/widgets/ir_hydrate.nim`) to instantiate live widget trees directly from `.ssir.json`.

---

## 2. The 12 Non-Negotiable Architecture Invariants

1. **Zero Browser / Zero WebView at Runtime**: Never embed Chromium, WebView2, WebKitGTK, CEF, QuickJS, or an HTML/CSS parser inside the runtime application binary (`src/contracts/`, `src/core/`, `src/backends/`, `src/app/`). All browser interaction occurs exclusively at build time inside `tools/extractor/`.
2. **100% Pure-Nim Build Toolchain (Zero Python, Zero Node.js, Zero External Nimble Packages for MVP)**: Do **not** add Python scripts, Node.js scripts, `package.json`, Playwright, Puppeteer, or third-party Nimble packages to the repository. Sole exception (ADR-010): browser-host JS under `tools/wasm/` only, no npm dependencies. `tools/extractor/` MUST be pure Nim 2.x using only the Nim standard library, launching locally installed Chrome/Chromium/Brave/Edge (`--headless=new --remote-debugging-port=0`) and speaking Chrome DevTools Protocol (CDP) over a minimal RFC 6455 WebSocket client with a pure-Nim FIPS 180-4 SHA-1 helper (do not import deprecated `std/sha1`).
3. **Strict Compilation & Static Audit Gate**:
   - `nim.cfg` promotes every defect-class warning (`--warningAsError:<Name>:on`) and hint (`--hintAsError:<Name>:on`) to a hard compiler error, enables `--panics:on`, `--experimental:strictFuncs`, `--styleCheck:error`, and `--mm:orc`.
   - **NEVER** pass `--hints:off` when compiling (it silently disables all `--hintAsError` rules).
   - **NEVER** weaken `nim.cfg` or add `{.push warning[...]: off.}` inside `src/contracts/`, `src/core/`, `tools/extractor/`, `tools/audit/`, or `src/cli/`.
   - Only inside `src/backends/` (C FFI wrappers for SDL2/OpenGL/`stb_truetype`) may a single narrowly scoped `{.push warning[SpecificName]: off.} ... {.pop.}` block exist, paired with a mandatory 1-line justification comment directly above it.
   - `tools/audit/audit.nim` enforces every invariant the Nim compiler cannot enforce on its own (layer imports, zero Node/Python files, file line limits, no bare `except:`, no `else:` on core enums, pragma containment).
4. **Ship-of-Theseus Layer Isolation**:
   - `src/contracts/` - Pure value types (`object`, `enum`, `const`, callback types) matching `spec/*.json` 1:1. Permitted imports: `std/tables` only (optional `std/options`). Zero imports of `core`, `backends`, `app`, `cli`, `os`, `osproc`, `net`, or C FFI.
   - `src/core/` - Pure deterministic headless engine (`ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`). Permitted imports: `src/contracts/*` and pure Nim stdlib (`unicode`, `json`, `tables`, `strutils`, `math`, `algorithm`). Zero imports of SDL2, OpenGL, windowing, OS APIs, `times`, or `importc`. Must compile and pass 100% of unit and conformance tests with no display server or GPU.
   - `src/widgets/` - Layer 2.5 declarative widget engine (`constraints`, `flex_layout`/`flex_leaf`, `reconciler`/`reconciler_mount`, `event_router`, `theme`, `catalog`): pure Flutter-style BoxConstraints layout + keyed reconciler emitting the same `InteractiveNode` stream as baked HTML. Imports `src/contracts/*`, `src/core/*`, sibling widget modules, pure stdlib. Never `src/backends/` or OS/FFI. (Added Phase 13; ADR-008 events.)
   - `src/backends/` - Isolated C FFI adapters (`platform_*.nim`, `render_gl*.nim`, `font_*.nim`, `wayland_*.nim`, ...). Imports `src/contracts/*` and sibling backend modules ONLY (never `src/core/`/`src/widgets/` internals).
   - `tools/extractor/` - Pure-Nim Chrome/Chromium CDP extractor. Imports `src/contracts/*` and Nim stdlib; never `src/backends/`, `src/core/`, or `src/widgets/`.
   - `src/cli/` - Unified CLI (top layer): imports `src/contracts/*`, sanctioned `src/core/ir_loader`, and `tools/extractor/*`; never `src/backends/`.
   - `src/app/` - Thin application glue connecting `contracts`, `core`, `widgets`, `backends`, and user callbacks. Never makes raw GL/SDL2 calls bypassing `src/backends/`.
   - `src/shapeshifter.nim` - Public Nimble umbrella (`import shapeshifter`): re-exports Layer 1 contracts, core engine entry points, and the widgets barrel ONLY. Never `src/backends/`, `src/app/`, `src/cli/`, or `tools/` (audit-enforced via `UmbrellaForbiddenPrefixes`).
5. **Zero-Bindings Cross-Language Parity**: Every core algorithm (anchor inference/evaluation, reverse Z-order hit-testing, pointer state machine, UTF-8 rune editing, i18n lookup/pluralization/overflow, `VirtualList`, `DrawCmd` emission) MUST strictly obey `spec/*.json` and pass all suites in `spec/conformance/*.json` (count derived + audit-guarded, currently 18). When changing core behavior: **update `spec/*.json`, `spec/conformance/*.json`, and `docs/*.md` FIRST**, then update Nim code.
6. **UTF-8 Rune Safety Everywhere**: Every text index (`caretRuneIdx`, `selectionAnchor`, word boundaries, ellipsis truncation, click-to-caret) operates on **Unicode code points (runes)** via `std/unicode`, never raw UTF-8 byte offsets. Every text routine MUST be tested with multi-byte strings (`"ação"`, `"coração"`, `"über"`, `"€100"`, `"日本語"`).
7. **i18n-First Architecture**: Every visible label and placeholder supports `data-i18n` / `data-i18n-placeholder` resolved at runtime from `locales/<bcp47>.json`, obeying the exact 5-step fallback chain (`activeLocale -> baseLang -> fallbackLocale -> htmlFallback -> rawKey`) and runtime overflow policy (`opEllipsis`, `opClip`, `opShrinkToFit`).
8. **Deterministic, Allocation-Disciplined Core**: Never read wall-clock time (`epochTime()`, `now()`) inside `src/core/`; accept explicit `dt: float32` so every frame transition is deterministic in headless tests. Reuse per-frame buffers (`cmds.setLen(0)`, `events.setLen(0)`) so steady-state frame allocations stay near zero.
9. **Fixed-Width Contract Numerics**: Every numeric field in `src/contracts/` MUST use fixed-width primitives (`float32`, `int32`, `uint8`, `uint32`, `bool`, `string`) so numeric behavior matches Rust, Go, Odin, Zig, C, and Python identically across 32-bit and 64-bit platforms.
10. **Context-Hygiene File Size Limit**: Target **120-300 lines** per `.nim` file in `src/`+`tools/`; soft cap **350 lines** (audit note); hard audit failure at **450 lines** (tests/ carry the hard cap only). Split along data boundaries before adding features.
11. **Exhaustive Enums & Explicit Field Construction**: Never use `else:` on core enum `case` statements (`NodeKind`, `DrawCmdKind`, `UiEventKind`, `KeyAction`, `OverflowPolicy`, `TextAlign`, `TextVAlign`, `CursorKind`, `LayoutDirection`, `MessageKind`, `TargetLang`). Every variant must be handled explicitly so the compiler catches missing branches when a schema evolves. Construct contract structs with named fields (e.g., `Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)`).
12. **Respect Settled ADRs**: Read `adr/ADR-001` through `adr/ADR-020` before proposing architectural changes. Never overturn a settled ADR without explicit human approval and a superseding ADR file. (ADR-007 supersedes ADR-003: Nim-only. ADR-008: widget events = portable router + Nim closure sugar, implemented Phase 17. Historical ADR-009/015/016/017 citations to the retired 2026-12-13 `AUDIT.md` backlog are historical; the root `AUDIT.md` is the current post-v0.5.1 playbook.)

---

## 3. Repository Directory Structure

```text
shapeshifter/
├── nim.cfg                        # Strict Nim 2.x compiler rules (verified on Nim 2.4.2)
├── shapeshifter.nimble            # Standardized tasks (gate, test_live, extract, release, ...)
├── AGENTS.md / CONTRIBUTING_LLM.md / PROGRESS.md (< 80 lines)
├── adr/                           # Twenty ADR files (ADR-001..020; ADR-007 supersedes ADR-003)
├── docs/                          # Human & LLM specifications (00..15; docs/14 Python .so, docs/15 C ABI v2)
├── spec/                          # JSON Schemas (IR v1/v2, DrawCmd v1/v2, i18n) + conformance suites (19, count audit-guarded)
├── prompts/                       # Copy-paste LLM prompt recipes (01..07 + PLAYBOOK)
├── templates/                     # Verified starter Nim contracts, CDP skeleton, HTML, locales
├── pkgs/                          # Companion Nimble packages (shapeshifter-lucide-icons: Lucide icons ISC/MIT, ADR-019 follow-up)
├── ui/                            # User HTML/CSS screens (7 showcases: main, phase9, p10..p14)
├── locales/                       # Runtime i18n JSON catalogs (en-US, pt-BR, ar-SA)
├── src/vendor/fonts/              # Embedded open-source fonts (Inter Regular/Medium/SemiBold/Bold + OFL); stb headers in src/vendor/
├── include/                       # shapeshifter_abi.h (portable C11 declarations for C ABI v2, docs/15)
├── .github/workflows/ci.yml       # CI gate matrix (Linux blocking; Win/macOS non-blocking per ADR-007 D2)
├── tools/
│   ├── audit/
│   │   ├── audit.nim              # Static gate: layers, LOC, enums, pragmas, anti-drift checks
│   │   ├── drift_checks.nim       # Drift rules: docs/13 kinds, fixture MANIFEST hashes, conformance calls
│   │   └── drift_{guards,doc_guards,wasm,templates,abi}.nim  # test registration, suite/ADR/header counts, WASM exports, templates, C ABI header sync
│   ├── golden_lib.nim               # Shared golden-case builders (conformance runner + golden_update tool)
│   ├── golden_update.nim            # Golden hash recomputation tool (requires --confirm)
│   ├── wasm/                        # WASM32/WASI engine + builder + Canvas2D host + static server (ADR-010; only place JS lives)
│   └── extractor/                 # Pure-Nim Chrome CDP extractor (22 files: browser_detect, sha1_pure,
│                                  # ws_client, cdp_session, extractor_main, anchor_infer, ir_validator*, cdp_scripts_*)
├── src/
│   ├── shapeshifter.nim           # Umbrella module (`import shapeshifter`, Phase A): contracts + core entry points + widgets barrel ONLY (audit-enforced, no backends/tools)
│   ├── vendor/                    # Pinned single-header C files inside srcDir so Nimble installs carry them (stb_truetype.h, stb_image.h + LICENSE)
│   ├── contracts/                 # Layer 1: pure value types (16 files, ZERO OS/C imports)
│   ├── core/                      # Layer 2: pure deterministic headless engine (63 files, ZERO OS/GPU/C)
│   ├── widgets/                   # Layer 2.5: declarative widgets (38 files: constraints, widget_types, theme/theme_ext,
│   │                              # flex_layout/flex_leaf/flex_layout_ext, reconciler*/event_router/scope, catalog*/catalog_{chrome,media,icons,surfaces},
│   │                              # scroll_widgets/gesture_dispatch/animation/navigator/notifier/semantics_widgets/document_widget/ir_hydrate/widget_inspector, widgets*)
│   ├── backends/                  # Layer 3: swappable OS/GPU adapters (ONLY C FFI layer; 108 files:
│   │                              # platform_{sdl,native,x11,wayland,win32,cocoa,wayland_win,x11_*,*_popup}, render_{gl,gl_3d,software,vulkan,backend},
│   │                              # font_{stb,ft_hinter,harfbuzz (wired via bootstrap unless SHAPESHIFTER_HARFBUZZ=0),system,config,metrics,faces}, wayland_{abi,load,descriptors,clipboard,probe,popup,text_input}, pty_{posix,win32}, ...)
│   ├── cli/                       # Unified CLI: shapeshifter_cli.nim (extract|validate|build|check|widgets)
│   └── app/                       # Layer 4: demo apps (main/showcase/pipeline/vault/studio/desk/hybrid + states/scenes)
└── tests/
    ├── test_all.nim               # Headless unit runner (43 suites)
    ├── test_conformance.nim       # Conformance runner (19 suites, derived count)
    ├── conformance_v2*.nim, conformance_golden.nim
    ├── test_extractor_cdp.nim     # Live Chrome CDP tests (nimble test_live; not in gate)
    ├── test_native_gl_smoke.nim / test_gpu_smoke.nim  # Live GPU smokes (manual/CI-live)
    ├── fixtures/                  # Committed .ssir.json fixtures (clean-checkout gate) + HTML fixtures + tiny.png
    └── mocks/mock_backends.nim    # Deterministic TextMeasurer & ClipboardOps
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
5. **Run Full Quality Gate**: Execute `nimble gate` (`audit` + `test` + `conformance` + `test_watchdog` + `test_abi_stress` + `test_so` + WASM ABI/host/server/template/app checks). Confirm **0 warnings, 0 errors, 100% pass**.
6. **Update `PROGRESS.md` & Report Plainly**: Rewrite `PROGRESS.md` (< 80 lines), report what changed in plain language, state `"0 warnings, 0 errors, X/X tests passed"`, and name the single next atomic task.
7. **Single-Copy Local Nimble Policy**: Whenever installing `shapeshifter` locally via `nimble install -y`, prune older `~/.nimble/pkgs2/shapeshifter-*` directories so only the latest local build remains installed (`nimble path shapeshifter` resolves unambiguously).
