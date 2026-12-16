# PROGRESS.md — Session Handoff State

- **Project**: `shapeshifter` (Nim 2.x only per ADR-007; package `v0.5.3`, post-v0.5.1 AUDIT closeout complete)
- **Last Updated**: 2026-12-16
- **Last Verified Nim Version**: Nim 2.4.2 + 2.4.4 (Linux x86_64, strict `nim.cfg`, 0 warnings/errors)
- **Closure status** (`AUDIT.md` §9): 92 findings = **84 CLOSED / 8 SCOPED-DOCUMENTED / 0 OPEN** (historical closure matrix; widget consolidation below is a new 2026-12-16 change set).
- **Working tree**: uncommitted changes by explicit owner request (commit only when the owner asks).

## Current Phase: Widget Catalog Consolidation, Naming Standardization & Runtime Speed (2026-12-16)

Cleanup of duplicate widgets and naming confusion, with all existing constructor names kept as thin presets and all canonical `WidgetKind`s reduced **84 → 75**:

- **Merged duplicate kinds**: `wkTextInput` ← `searchBar`; `wkSlider` ← `rangeSlider` (`isRange`); `wkListView` ← `virtualList`; `wkPageView` ← `carousel`; `wkButton` ← `iconButton`/`fallbackIconButton` (`iconOnly`, 48px square, required semantic label); `wkTabBar` ← `navigationBar`/`navigationRail`/`segmented` (`TabGroupStyle`: `tgTabs`/`tgNavBar`/`tgNavRail`/`tgSegmented`); `wkAnimatedContainer` ← `animatedOpacity`.
- **Shared implementations**: one `makeTabGroup`/`restyleTabButtons` path for all tab/navigation/segmented strips, one joined-segment style helper, one `setAllStatePadding`/`setAllStateRadius` helper, one slider/range slider style and draw/event path, unified viewport emission for list/grid/page/scroll/document, conditional icon resolution, and static shared default transitions.
- **Correctness fixes**: `leafTextInfo` measures with `style.monospace`; `fitTextToWidthCached` keys on `mono` + `letterSpacing` and reports spacing-aware `fittedWidth`; `fitTextToWidth`/`fitEllipsis` accept mono; table cell fitting forwards `letterSpacing`; terminal cell width already uses `mono = true` (previous fix); `blankRow` zero-init and ASCII cell string reuse for VT throughput.
- **Speed work**: retained-state mutations are in-place (`withValue`/pointer; no full `RetainedWidgetState` copies in `syncRetainedState`, prop reconciliation and event handling); `prepareRetainedWidgets` uses a changed-flag recursive pass so unchanged subtrees allocate no children sequences; `NodeIndex` precomputes integer parent/clip links reused by frame draw/overlay/a11y/virtual-list walks; `DrawFrame` reuses index storage and a precomputed motion-track map; `resolveNodeMotion` uses integer ancestor links and optional track map; duplicate transform transition lookup removed; CSI parsing uses a reusable thread-local scratch buffer; `populateNodeIndex` reuses table/seq storage.
- **Docs & catalog**: 75 canonical kinds with constructor aliases documented in `docs/WIDGET_QUICKREF.md`, `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`, `spec/widgets_catalog.json`, and the new full widget catalog in `llms.txt`; stale widget references updated in `README.md`, `AGENTS.md`, `AUDIT.md`, `adr/ADR-012-flutter-parity-roadmap.md`; audit fixture/fallback lists synced.
- **Regression tests**: `test_direct_coverage_widgets` asserts canonical kinds/flags for every merged alias (`searchBar`, `rangeSlider`, `carousel`, `iconButton`, `navigationBar`/`navigationRail`/`segmented`, `animatedOpacity`) and adds `testMonoTextMetricsAndFitCache` (dual proportional/mono measurer, fit cache keys and spacing width).
- **Showcase coverage (2026-12-16)**: the AUDIT showcase now exercises every consolidated host in canonical form side by side with its preset (`textInput`/`searchBar`, `slider`/`rangeSlider`, `listView`/`virtualList`, `pageView`/`carousel`, icon-only buttons, all four `wkTabBar` styles, both animation hosts) plus previously uncovered parity kinds (layout boxes, `tabView`, `navigator`, absorb/ignore pointer, merged/excluded semantics, `wkImage`, `customViewport`, string snapshots) via `src/app/showcase_canonical_ext.nim`.
- **Input/cursor robustness (2026-12-16)**: Wayland pointer state now recovers from swallowed compositor-grab releases (reset on enter/leave/fresh press), the cursor shape is re-sent with the fresh enter serial, keypad/ISO keysyms (`KP_Enter`, `KP_Home/End/Left/Right/Up/Down/Delete`, `ISO_Left_Tab`) map exactly like X11, modifier-only keys no longer queue empty events, and Win32/SDL cursor setters never apply a nil cursor. Regression coverage: `test_native_os_p11` (`hoveredCursor` arrow fallback + `waylandSymAction`).
- **Perf diagnosis (2026-12-16)**: no memory leak (RSS ~299 MB and occupied heap ~126 MB flat over 300+ frames / 65 s). The AUDIT showcase ran ~117 ms/frame (~8.5 FPS, one saturated core) because every frame rebuilds/reconciles the whole tree; gprof shows Nim's `=dup` on `seq[Widget]` deep-copies subtrees on every by-value `Widget` pass. Applied: `reconciler_emit_inc` aliases `ln.widget` via template (no copy) and `scripts/showcase.nim` builds `--opt:speed` (~94 ms/frame). Remaining options pending owner decision: broader `lent`/`sink` Widget params (views is unavailable in Nim 2.4.4) or an incremental frame loop.
- **Showcase launcher (2026-12-16)**: `scripts/showcase.nim` is now a bash/sh polyglot: a shell invocation re-execs `nim r` instead of parsing Nim as shell (which spawned ImageMagick's `import` on the import line and grabbed the pointer). `bash scripts/showcase.nim`, `./scripts/showcase.nim` and `nim r scripts/showcase.nim` all launch.

## Previous Milestones (continued)

- **Embedded Terminal (ADR-019)**: POSIX `forkpty` + Windows ConPTY backend (`src/backends/pty_win32.nim`, dynamic kernel32 lookup, unavailable state pre-1809), pure VT grid/parser/SGR in `src/core/terminal*.nim`, `wkTerminal` widget + draw host plumbing, live round-trip and flood tests; monospace cell geometry fixed (`measure(..., mono = true)`) in `draw_terminal.nim`/`terminal_widget.nim`.
- **Lucide companion package**: `pkgs/shapeshifter-lucide-icons` (60 icons, ISC/MIT, pure-Nim importer, `initLucideIcons()` fallback provider); showcase integration commit `576d3f3` added terminal toggle + Lucide + stress suite.
- **AUDIT closeout & release `v0.5.3`**: all post-v0.5.1 findings closed or scoped/documented (`AUDIT.md` §9); C ABI v2 header/stress/guard; native `.so`; WASM ABI v2; restored fixtures and docs; Nim 2.4.4 compile fixes.

## Quality Gate Status (verified 2026-12-16)

- [x] `nimble audit` — 0 violations, no soft LOC notes
- [x] `nimble gate` — exit 0 on Nim 2.4.2 (42 unit suites, 19/19 conformance, watchdog, ABI stress, WASM API, `.so` smoke, templates/showcase checks, 8 app type-checks, WASM host, Lucide, serve)
- [x] `nimble gate` — exit 0 on Nim 2.4.4 (same full gate; zero warnings/errors)
- [x] `nimble cross_check` — Windows/macOS backend `nim check` branches clean
- [x] Focused regression runs: `test_widgets`, `test_widgets_parity_{a,c,d,e,f,g,h}`, `test_direct_coverage_widgets`, `test_core_unit`, `test_native_os_p11`, `test_contracts`, `test_conformance` (19/19)

## Deferred / Owner-Gated Items

- Hardware-only sign-off (`docs/HARDWARE_VERIFICATION.md`): Windows/macOS physical runs, Wayland external clipboard/cursor/IME, Vulkan long-session; Windows/macOS CI legs experimental/non-blocking per ADR-007 D2.
- Scoped/documented residuals (8): WF-20, CL-04, BE-07, BE-09, WM-01, TA-07, CI-04, CI-09.
- Owner-gated deferrals: WebP, animated GIF, glTF skeletal animation, spatial audio; full AT-SPI2/UIA/NSAccessibility accessible trees; HTML baking of terminal widget.

## Next Atomic Task

Owner review/approval of the uncommitted widget consolidation + docs + speed fixes; then commit/push only on explicit owner request and check CI.
