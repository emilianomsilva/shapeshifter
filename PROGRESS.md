# PROGRESS.md — Session Handoff State

- **Project**: `shapeshifter` (Nim 2.x only per ADR-007; package `v0.5.1`, post-v0.5.1 AUDIT closeout)
- **Current Phase**: Post-v0.5.1 AUDIT closeout complete — STEP-01..28 implemented/verified; closure matrix in `AUDIT.md` §9 with post-`ecd466b` residual fixes merged (docs-residual, test-harness TA-03, perf-residual at `0608150`, Final Hardening at `010603b`: setup-nim composite action, Ubuntu 24.04 pin, two-way widget-kind/constructor drift guard).
- **Last Verified Nim Version**: Nim 2.4.2 (Linux x86_64, strict `nim.cfg`, 0 warnings/errors)
- **Last Updated**: 2026-12-15

## Completed Milestones (Audit Waves 0–5)

- **Wave 0 (P0 correctness/gate)**: headless gate without Chrome; extractor motion/overlay merge fix + loud lossy warnings; Win32 popup and macOS SF Symbol fixes; GL 3D compositing order/sRGB; Vulkan lifecycle/frame-sync fixes; audit loopholes closed (comment-stripped cfg, scripts/templates audited, `.codegraph` skipped, unresolved include errors); portable pure-Nim `test_install` helper.
- **Wave 1 (docs/spec/guards)**: docs/spec truth + drift guards; IR/DrawCmd schema/validator/loader alignment; catalog constructors/quickref sync; deterministic embedded-text golden (stb rasterizer + pinned settings); ADR-018 renumber and template/prompt cleanup.
- **Wave 2 (core/widget parity)**: BoxFit draw wiring; a11y roles/activation/focus/semantics; shared form/table/viewport/document/rich-text shadows + outlines; live AnimatedBuilder/ExpansionTile/PageView/Carousel; overlay/navigator/tabs/snapshot/gesture/scope behavior; DocumentView host pipeline; metrics threading; RTL rich split; theme reskinning.
- **Wave 3 (performance)**: indexed core lookups + persistent app animator/overlay; text/rich/table/document caching; measured gains ~197x shaping, ~29x tessellation, ~1.7x software render; backend shape/atlas/VBO/platform hot-path caches; residual draw/widget allocation trims + hybrid theme memo.
- **Wave 4 (Vulkan/platform/WASM)**: Vulkan explicit parity subset (CPU-grid 2D shadows/gradients, 1px AA, per-edge borders, `srcRect`, rounded polygon clips, per-vertex 3D; no depth buffer/shadow map/MSAA/offscreen layers) + emoji fallback; Wayland text-input-v3/key-repeat/async clipboard/fractional scaling, X11 `canImeSync=false`, Cocoa/Win32 ops, honest D-Bus a11y announcement bridge; WASM ABI v2 (i18n/a11y/clipboard/overlays/9-float events, builder/export/pin guards).
- **Wave 5 (dedup/splits/CI)**: shared leaf sizing (CL-01) + dead-code/helper dedup; all `src/`/`tools/` files within 350 raw lines, 450-line hard cap and include-expanded `>450` now fatal; portable Nimble tasks/showcase/CLI per-OS flags; `check_size` 2.0 MB + `release` 4 MiB budget guards; CI caching/timeouts/`setup-node`/portable `test_serve`; repo-root CWD helper for runners/standalone tests (TA-03); 42 unit suites (5 direct-coverage modules inlined); 18/18 conformance vectors extended.
- **Repository state**: local-only commits, no remote pushes; `v0.5.1` tag/history intact; local branches/worktrees retained as backups; all AUDIT waves merged on local `main`.

## Quality Gate Status (2026-12-15, verified with isolated cache)

- [x] `nimble audit` — 0 violations (strict cfg, layers, enums, LOC/anti-drift/template/fixture guards)
- [x] `nim c -r tests/test_all.nim` / `nimble test` — 42 unit test suites, 100% headless, 0 warnings/errors
- [x] `nimble conformance` — 18/18 language-agnostic JSON conformance suites passing (100%)
- [x] `nimble gate` — exit 0 (audit + unit + conformance + native WASM ABI + templates/showcase `nim check` + 8 app type-checks + WASM host tests + `test_serve`)
- [x] `nimble cross_check` — exit 0 (Win32/macOS backend compile checks)
- [x] Live suites — `nimble test_live` (Chrome CDP, all 7 screens), `test_native_gl_smoke` (X11/GLX + Wayland/EGL, 4K, 120Hz), `test_gpu_smoke`, `nimble test_vulkan` (live Vulkan 2D/3D + lifecycle), `nimble test_install` (isolated `NIMBLE_DIR` + consumer), WASM (`nimble wasm_spike`, `wasm_test`, `wasm_host_test`) all pass
- [x] Release sizes (approximate; build-dependent within ~4 KiB / one linker page, measured 2026-12-15 on Linux x86_64): `shapeshifter_app` ~3.63 MiB (~3.80 MB; exact `<= 4,194,304 B` guard), `shapeshifter_app_tiny` ~1.22 MiB (~1.28 MB; exact `<= 2,000,000 B` guard); CLI ~860 KB (~0.82 MiB); `audit_showcase` ~4.17 MiB (~4.38 MB) / tiny ~1.67 MiB (~1.75 MB); `nimble check_size` exit 0

## Active Blockers & Deferred Items

- **Hardware-only sign-off** (all checkboxes open per ADR-007 D2 + `docs/HARDWARE_VERIFICATION.md`): Windows/macOS physical runs, Wayland external inter-client clipboard/cursor-hover/IME/key-repeat, X11/GNOME probes, Vulkan long-session checklist, manual browser WASM demo. Windows/macOS CI legs stay experimental/non-blocking until signed off.
- **Owner-gated deferrals**: WebP decode, animated GIF playback, glTF skeletal animation, spatial audio; full AT-SPI2/UIA/NSAccessibility accessible trees (announcement bridge only); ADR-015 headless layer/backdrop-blur/dash/fill-rule producers are contract-only.
- **Residual P2/P3 hygiene**: TA-07 (single-process runners lack per-suite timeouts); CI-04 residual (setup-nim composite action landed at `010603b`, but the choosenim `init.sh` download is not checksum-pinned because the optional `checksum` input is unset); CI-09 residual (Ubuntu 24.04 is pinned, while Windows/macOS `*-latest` runners and `apt-get` package versions remain unpinned); `AUDIT.md` §9 needs closure-lane reconciliation for the Final Hardening merge (TA-06/CI-04/CI-09 rows and the stale docs/03 note-only reference).

## Next Atomic Task

Reconcile `AUDIT.md` §9 with the Final Hardening merge (`010603b`) and close the remaining hygiene residuals (CI-04 checksum pin, CI-09 apt/runner pins, TA-07 per-suite timeouts), then run `nimble gate`.
