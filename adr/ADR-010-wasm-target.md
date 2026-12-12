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
`SS_WASM_LD_DIR`, `SS_WASM_RESOURCE_DIR`); `tools/wasm/nim_wasm.cfg` is the
human-readable mirror. The strict repo `nim.cfg` is never weakened — the
builder passes `--cpu:wasm32 --os:linux --threads:off --mm:orc` on top of it
and uses a dedicated `--nimcache` so host objects can never be reused.

## Decision

1. **Embeddable engine first (Phase C):** `tools/wasm/shapeshifter_wasm.nim`
   exports a flat C ABI over ptr+len (`ss_load_ir`, `ss_resize`,
   `ss_pointer/ss_wheel/ss_text/ss_key`, `ss_frame`, `ss_drawcmd_*`,
   `ss_asset_*`, `ss_abi_version`), single-instance state, built-in
   deterministic measurer (runeLen × fs × 0.5, same formula as the test
   mocks). It imports contracts/core/widgets ONLY (audit-enforced via
   `WasmEngineForbiddenPrefixes`). No Nim callbacks cross the boundary in v1.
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
4. **Determinism:** core arithmetic is IEEE float32 in both native and wasm
   builds; the Phase C Node test compares DrawCmd count + FNV-1a hash of the
   serialized cmd stream against the native build on a real `.ssir.json`.
   Any divergence is a bug to fix, not a golden to regenerate blindly.

## Consequences

- Accepted: wasm build is debug-profile (`--opt:none` from `nim.cfg`); the
  release profile's `-flto`/gc-sections pass flags are GCC-oriented and are
  not applied to the wasm reactor in v1. ORC GC grows memory monotonically
  within a session (no `oracle`/`arc` tuning in v1).
- Revisit trigger: a second WASM host (e.g. WASI CLI renderer) or WebGL
  host requires updating this ADR's host list, not a new ADR.
