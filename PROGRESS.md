# PROGRESS.md — Session Handoff State

- **Project**: `shapeshifter` (Nim 2.x only per ADR-007; package `v0.5.3`, post-v0.5.1 AUDIT closeout complete)
- **Last Updated**: 2026-12-16
- **Last Verified Nim Version**: Nim 2.4.2 + 2.4.4 (Linux x86_64, strict `nim.cfg`, 0 warnings/errors; CI pins 2.4.4, package floor >= 2.4.2)
- **Closure status** (`AUDIT.md` §9): 92 findings = **84 CLOSED / 8 SCOPED-DOCUMENTED / 0 OPEN** (scoped: WF-20, CL-04, BE-07, BE-09, WM-01, TA-07, CI-04, CI-09; hardware-only sign-off remains owner-accepted unverified per ADR-007 D2 and `docs/HARDWARE_VERIFICATION.md`).

## Current Phase: Embedded Terminal (ADR-019) landed; CI green-up in flight

Embedded PTY terminal (T0–T4): CI fixes (stdin choosenim pin honoured, Nim 2.4.4 ObservableStores cleanups, libsdl2 runtime in gate job, wasm `-lsetjmp` probe); T1 pure VT grid/parser + `test_terminal_v1` conformance (19/19); T2 POSIX forkpty backend (`backends/pty_posix.nim`) + live round-trip test; T3 `wkTerminal` widget (lazy spawn, poll/feed, keys, selection, wheel, blink) + `draw_terminal` hosts plumbing; T4 hybrid demo wiring (Terminal toggle button + panel, Vault-style cwd default process dir). Follow-up: Windows ConPTY backend (`backends/pty_win32.nim`, dynamic kernel32 lookup, graceful unavailable pre-1809) wired via `platform_native.makeTerminalOps`; terminal cell geometry now measures the monospace face (`mono = true`) fixing character spacing in the showcase. HTML baking remains a later follow-up. Lucide companion package `pkgs/shapeshifter-lucide-icons` (60 icons, ISC/MIT with `LICENSE` in repo, pure-Nim importer tool, `fallbackIconProvider` hook in `core/icon_fallback`) replaces the geometric fallback vectors when `initLucideIcons()` is called; selection is swappable by re-running the importer. Release `v0.5.3` includes the 2.4.4 compile fixes the published `v0.5.2` lacked (registry users on Nim 2.4.4 could not build v0.5.2).

All post-v0.5.1 AUDIT lanes are merged on local `main` (local-only commits, no remote pushes; `v0.5.1` tag/history intact). Every finding is closed or scoped/documented with evidence in `AUDIT.md` §9; the release handoff is complete, with only optional P2/hardware-sign-off work remaining.

## Completed Milestones (post-v0.5.1)

- **Audit Waves 0–5 (archived summary)**: P0 gate headless/correctness fixes; docs/spec/drift-guard truth; Wave 2 core/widget parity (BoxFit, a11y, forms/tables/document, theme reskin, RTL); Wave 3 performance (indexed lookups, text/rich/table/document caches, persistent animator/overlay, backend caches); Wave 4 Vulkan subset, Wayland/X11/Win32/Cocoa hardening, WASM ABI v2; Wave 5 dedup/LOC splits, portable tasks, CI cache/timeouts, repo-root CWD helper, 42 unit suites, 18/18 conformance.
- **Final hardening & docs**: composite `setup-nim` action + Ubuntu 24.04 pin, two-way widget-kind/catalog-constructor drift guard, include-expanded >450 hard error, docs/03/11/CONTRIBUTING sync, link/reference sweep, closure matrix reconciled (84/8/0), `audit_showcase_tiny` naming fix, per-OS `nim.cfg` release flags + README build commands and size docs sync.
- **Deep-review bug fixes**: isolated document height cache per host (`src/widgets/flex_leaf_sizing.nim`) and validated themed baked-screen cache content (`src/widgets/theme.nim`), each with regression tests; no open correctness regressions found in post-v0.5.1 automation changes.
- **Final residual bug fixes** (`audit/residual-bugs` + clean-ABI fix): tab-bar underline resolves `:tab:<idx>` by id instead of child index; Vulkan out-of-date retry reuses the 3D `preDrawCb` so the retried frame keeps 3D scenes; byte-budgeted per-thread image-dim cache (max 64 entries, 1 MiB/thread, 256 KiB/entry, validated against a payload snapshot on hit); reactive binding sync bumps `taState.textRevision` for textareas; empty `ss_set_rows` payload returns 0 rows (not one empty row), asserted in WASM tests and `abi_stress`. Regression tests added for each.
- **Python `.so` target**: `nimble build_so` builds the linker-stripped native shared library (`build/lib/libshapeshifter.so` on Linux, ~523 KiB / ~0.51 MiB, SONAME `libshapeshifter.so`; `.dylib` with `-x` + install name `@rpath/libshapeshifter.dylib` / `.dll` with `-s` per host) reusing flat C ABI v2; `nimble test_so` (`tools/so_smoke.nim` via `std/dynlib`, checks `SS_HASH`/`SS_HASH_COV` pins) is wired into `nimble gate`; documented in `docs/14_PYTHON_SHARED_LIBRARY.md`.
- **C ABI header, stress tool & drift guard**: portable C11 `include/shapeshifter_abi.h` (34 `ss_*` prototypes, constants, slot layouts; `NimMain()` runtime init) + `docs/15_C_ABI_REFERENCE.md`; `tools/audit/drift_abi.nim` guards header exports/constants/enum ordinals in `nimble audit`; `tools/abi_stress.nim` covers error codes, bounds, UTF-8 text, events, a11y, i18n, overlays, and hash determinism; wired into `nimble gate` via `nimble test_abi_stress` (compiles to `build/bin/abi_stress`), and also runnable standalone via `nim c -r -o:build/bin/abi_stress tools/abi_stress.nim`.
- **Suite watchdog (TA-07 scoped/documented)**: `tests/suite_watchdog.nim` adds a per-suite timeout (`SS_SUITE_TIMEOUT_MS`, default 120000 ms, `0` disables, exit 124) wired into both `tests/test_all.nim` (42 suites) and `tests/test_conformance.nim` (19 suites); its self-test runs in `nimble gate` via `nimble test_watchdog`; single-process sequential runners and panic-abort cleanup remain future P2 work.
- **Docs links**: `README.md`, `PROGRESS.md`, and `llms.txt` link `docs/14_PYTHON_SHARED_LIBRARY.md`, `docs/15_C_ABI_REFERENCE.md`, `include/shapeshifter_abi.h`, `tools/abi_stress.nim`, and the `.so` build/test commands.

## Quality Gate Status (2026-12-15, verified with isolated cache)

- [x] `nimble audit` — 0 violations (strict cfg, layers, enums, LOC/anti-drift/template/fixture/C ABI header-guard rules)
- [x] `nim c -r tests/test_all.nim` / `nimble test` — 42 unit test suites, 100% headless, suite watchdog active, 0 warnings/errors
- [x] `nimble conformance` — 18/18 language-agnostic JSON conformance suites passing (100%), suite watchdog active
- [x] `nimble gate` — exit 0 (audit + unit + conformance + suite watchdog self-test `test_watchdog` + C ABI stress `test_abi_stress` [`tools/abi_stress.nim` → `build/bin/abi_stress`] + native WASM ABI + native shared-library `test_so` build/smoke + templates/showcase `nim check` + 8 app type-checks + WASM Canvas2D host tests + `test_serve`)
- [x] `nimble test_abi_stress` — pass (C ABI stress: errors/boundaries/UTF-8/events/a11y/i18n/overlays/hash determinism; inside gate; standalone `nim c -r -o:build/bin/abi_stress tools/abi_stress.nim` also works)
- [x] `nimble test_watchdog` — pass (suite watchdog self-test; inside gate)
- [x] `nimble test_so` — pass (stripped `.so` ~523 KiB / ~0.51 MiB, SONAME `libshapeshifter.so` on Linux; `tools/so_smoke.nim`; inside gate)
- [x] `nimble cross_check` — exit 0 (Win32/macOS backend compile checks)
- [x] Live sweep (separate from gate, all passing 2026-12-15) — `nimble test_live` (Chrome CDP, all 7 screens), `test_native_gl_smoke` (X11/GLX + Wayland/EGL, 4K, 120Hz), `test_gpu_smoke`, `nimble test_vulkan` (live Vulkan 2D/3D + lifecycle), `nimble test_install` (isolated `NIMBLE_DIR` + consumer), WASM (`nimble wasm_spike`, `wasm_test`, `wasm_host_test`)
- [x] Release budgets (approximate, build-dependent within ~4 KiB/one linker page, measured 2026-12-15 on Linux x86_64) — `shapeshifter_app` ~3.63 MiB (~3.80 MB; exact `<= 4,194,304 B` guard via `nimble release`), `shapeshifter_app_tiny` ~1.22 MiB (~1.28 MB; exact `<= 2,000,000 B` guard via `nimble check_size`/`release_tiny`), CLI ~860 KB (~0.82 MiB), `audit_showcase` ~4.33 MiB/tiny ~1.77 MiB (terminal+Lucide integrated; tiny excludes Lucide data), native `libshapeshifter.so` ~523 KiB (~0.51 MiB; stripped, SONAME on Linux)

## Final Verification Commands (repository root, 2026-12-15)

Run from the repository root; optionally prefix commands with an isolated
`XDG_CACHE_HOME=/tmp/shapeshifter-cache` (or any writable cache directory).

```bash
nimble audit
nim c -r tests/test_all.nim
nimble conformance
nimble gate
nimble test_abi_stress
nimble test_watchdog
nimble test_so
```

## Deferred / Owner-Gated Items

- **Hardware-only sign-off** (all checkboxes open in `docs/HARDWARE_VERIFICATION.md`; owner accepted unverified status 2026-12-12): Windows/macOS physical runs, Wayland external inter-client clipboard/cursor-hover/IME/key-repeat, X11/GNOME probes, Vulkan long-session checklist, manual browser WASM demo; Windows/macOS CI legs stay experimental/non-blocking per ADR-007 D2.
- **Scoped/documented residuals (8, not open blockers)**: WF-20 (ADR-015 contract-only), CL-04 (ADR-012 frozen fields), BE-07 (Vulkan subset), BE-09 (D-Bus announcement bridge only), WM-01 (ABI v2 subset), TA-07 (subprocess-per-suite isolation future P2), CI-04 (upstream choosenim `init.sh` unversioned checksum), CI-09 (apt versions and experimental Windows/macOS `-latest` runners).
- **Owner-gated deferrals**: WebP decode, animated GIF playback, glTF skeletal animation, spatial audio; full AT-SPI2/UIA/NSAccessibility accessible trees.

## Next Atomic Task

None required — audit closeout and release handoff are complete (0 OPEN findings; 92/92 closed or scoped). Optional future work: owner-gated hardware verification per `docs/HARDWARE_VERIFICATION.md`, or P2 TA-07 subprocess-per-suite isolation/abort-safe cleanup.
