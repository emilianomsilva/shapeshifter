# ADR-010: WebAssembly (wasm32-wasi) Engine Target

- **Status**: Accepted
- **Date**: 2026-12-12
- **Deciders**: project owner direction (WASM phases approved 2026-12-12: embeddable engine first, browser demo second; Canvas2D host first)
- **Supersedes**: nothing. ADR-001's zero-browser rule still governs desktop
  binaries; ADR-007's Nim-only rule stands (WASM output is still Nim-compiled,
  no new language target).

## Context

`src/contracts` + `src/core` + `src/widgets` are pure, deterministic, OS-free
(audit-enforced) and emit platform-neutral `DrawCmd`s — the same split the
desktop apps use with `src/backends`. The extractor (spawns Chrome) and the
native backends (SDL/OS/GL) can never run in a WASM sandbox, so WASM means:
the pure engine in a reactor module + a thin host that renders `DrawCmd`s and
feeds input/clipboard/measuring back in.

## Phase B spike (2026-12-12, this environment)

Nim 2.4.2 → C → clang 19 `--target=wasm32-wasi` reactor, instantiated under
Node 24 WASI: `ssAdd(2,3)=5`, `ssFscale(4.0)=6`, `sin` (libm) linked and ran.
Spike kept as regression fixture: `tools/wasm/spike/ss_spike.nim` +
`test_spike.js`, run by `nimble wasm_spike`. Emscripten is **not** required;
the sysroot is wasi-libc. Debian/Ubuntu notes proven here: clang seeks
`wasm-ld-19` (provide via `SS_WASM_LD_DIR` shim dir), wasm compiler-rt
builtins live in `libclang-rt-19-dev-wasm32` (point `-resource-dir` at a
merged tree via `SS_WASM_RESOURCE_DIR`), and Nim's Linux C paths need
`-D_WASI_EMULATED_MMAN/-D_WASI_EMULATED_SIGNAL/-D_WASI_EMULATED_GETPID` plus
`-lwasi-emulated-mman -lwasi-emulated-signal` at link. Two further wasm
requirements proven while building the Phase C engine (both in
`wasm_build.nim`): `-Wl,-z,stack-size=8388608` (default 64KB reactor stack
overflows deep JSON/layout recursion) and `-d:nimAllocPagesViaMalloc`
(ORC's posix page allocator assumes page-aligned `mmap` arenas; wasi-libc
emulated-mman returns malloc-aligned pointers, which corrupts the heap —
isolated as: C `mmap` works, Nim raise/catch works, Nim allocation traps;
malloc-backed pages fix it). Flags are owned by
`tools/wasm/wasm_build.nim` (env: `SS_WASM_SYSROOT`, `SS_WASM_CLANG`,
`SS_WASM_LD_DIR`, `SS_WASM_RESOURCE_DIR`; Debian/Ubuntu split sysroot
overrides `SS_WASM_WASI_LIB_DIR` / `SS_WASM_WASI_INC_DIR`; and
`SS_WASM_BUILD_TIMEOUT_MS`). The builder now consumes `tools/wasm/nim_wasm.cfg`
as the single source of load-bearing flags (the cfg is no longer a passive
mirror), passes strict flags from `nim.cfg` explicitly, and auto-discovers every
`{.exportc.}` proc in `tools/wasm/shapeshifter_wasm.nim` so the `exports=` list
cannot silently omit ABI symbols (`nimble audit` cross-checks the list). The
strict repo `nim.cfg` is never weakened — the builder passes
`--cpu:wasm32 --os:linux --threads:off --mm:orc` on top of it and uses a
dedicated `--nimcache` so host objects can never be reused.

## Decision

1. **Embeddable engine first (Phase C, ABI v2):** `tools/wasm/shapeshifter_wasm.nim`
   exports a flat C ABI over ptr+len (`ss_load_ir`, `ss_reset`, `ss_resize`,
   `ss_pointer/ss_wheel/ss_text/ss_key`, `ss_set_rows`, `ss_frame`,
   `ss_drawcmd_*`, `ss_asset_*`, `ss_event_*`, `ss_abi_version`, i18n
   `ss_load_locale`/`ss_set_locale`, in-engine clipboard
   `ss_clipboard_set`/`ss_clipboard_get`, and a11y `ss_a11y_*`), single-instance
   state, built-in deterministic measurer (runeLen × fs × 0.5, same formula as
   the test mocks). It imports contracts/core ONLY (audit-enforced via
   `WasmEngineAllowed`; `src/widgets/` is scoped out of the WASM engine).
   Explicit ABI v2 subset/scoped-out surface: no widgets/reconciler/flex/
   hydrator/catalog, no scene2d/scene3d rendering ABI, no host callbacks
   (browser clipboard/measurer bridge), and no multi-touch pointer id input —
   event fields use the full 9-float stride and clipboard/i18n/a11y are in-engine.
   No Nim callbacks cross the boundary.
2. **Browser demo second (Phase D):** Canvas2D JS host under `tools/wasm/host/`
   (pure cmd→calls translator, Node-testable), served by a pure-Nim static
   server (`tools/wasm/serve.nim`, stdlib only); real-time browser evidence
   via the committed CDP harness `tools/wasm/cdp_verify.js`. WebGL only if measured FPS
   on the hybrid scene proves Canvas2D insufficient (record the measurement
   in `docs/09` before any WebGL work).
3. **JavaScript confinement:** `.js` files exist ONLY under `tools/wasm/`
   (audit-enforced); no `package.json`/npm dependencies ever (Invariant 2's
   zero-Node rule otherwise stands — Node is used only to *test* the module,
   never as build tooling for the desktop product).
4. **Determinism and hash pins:** core arithmetic is IEEE float32 in both
   native and wasm builds; the Phase C Node test compares DrawCmd count +
   FNV-1a hashes of the serialized cmd stream against the native build on real
   fixtures (`main.ssir.json`, `wasm_coverage.ssir.json`). Pins live in
   `tools/wasm/hash_pins.txt`, generated/refreshed by
   `nim c -r tools/wasm/hash_pins.nim -- --write`; `tests/test_wasm_api.nim`
   reads the same pins, `wasm_test` passes `-` as the hash argument so the
   harness reads the pin file, audit guards the export list/hash argument/pin
   keys, and CI runs the generator + `git diff --exit-code` drift check. Any
   divergence is a bug to fix, not a golden to regenerate blindly.

## Consequences

- Accepted: wasm build is debug-profile (`--opt:none` from `nim.cfg`); the
  release profile's `-flto`/gc-sections pass flags are GCC-oriented and are
  not applied to the wasm reactor in v1. ORC GC grows memory monotonically
  within a session (no `oracle`/`arc` tuning in v1).
- Host approximations (ABI v2): uniform corner radius, radial gradients
  circular-approximated, per-corner radii/edge borders approximated, backdrop
  blur approximated via `ctx.filter` (group opacity via `globalAlpha`), image
  tint alpha-only, and no `letterSpacing` host slot (default 0).
- Revisit trigger: a second WASM host (e.g. WASI CLI renderer) or WebGL
  host requires updating this ADR's host list, not a new ADR.
