# PROGRESS.md - Session Handoff State

- **Project**: `shapeshifter` (Only target: `-nim` per ADR-007)
- **Current Phase**: Phases 15–20 + Phase A (v0.2.0, tagged) published PUBLIC; WASM Phases B–E implemented (v0.3.0): toolchain spike, embeddable wasm32-wasi engine, Canvas2D browser demo (60 fps headless-verified), CI wasm job. Next: 3 agnostic auditor passes + fix all findings.
- **Last Verified Nim Version**: Nim 2.4.2 (Linux amd64)
- **Last Updated**: 2026-12-12

## Publish State (2026-12-12)

- Repo `emilianomsilva/shapeshifter` is PUBLIC; anonymous `git ls-remote` HEAD verified at `58127d2` (Phases 15–20 tree) before Phase A.
- Phase A (Nimble v0.2.0): `LICENSE` (MIT code + Inter OFL-1.1 / stb public-domain notices), umbrella `src/shapeshifter.nim` (audit-enforced pure surface), `binDir="bin"`, `nimble test_package` + umbrella regression inside contracts suite. Clean-room downstream consumer (isolated `NIMBLE_DIR`, `/tmp` project importing only `shapeshifter`) builds+runs: nodes=2, cmds=24 on `main.ssir.json`; installed CLI binary `--help` exit 0. Not submitted to the public Nimble registry (owner decision).

## WASM State (ADR-010, 2026-12-12)

- Phase B spike: Nim→clang wasm32-wasi reactor under Node (`nimble wasm_spike` SPIKE OK). Phase C: `tools/wasm/shapeshifter_wasm.nim` C ABI; native↔wasm `SS_HASH=4022278378363615973` identical (`nimble wasm_test`). Key fixes: 8MB stack, `-d:nimAllocPagesViaMalloc` (ORC arena/mmap alignment trap isolated + documented in ADR-010).
- Phase D demo: Canvas2D host + pure-Nim server; headless Chrome CDP real-time: `cmds=24 fps=60`, screenshot 404 sampled colors, 0 JS exceptions. Phase E: CI `wasm` job (non-blocking until first green), README/docs WASM sections, version 0.3.0.

## Quality Gate Status (re-verified 2026-12-12, Phase A)

- [x] `nimble gate` exit 0: audit 0 violations/0 notes, test 16/16, conformance **18/18** 100%
- [x] Clean checkout: tests pass with `build/*.ssir.json` removed (committed fixtures in `tests/fixtures/`)
- [x] Live: CDP extractor suite, Wayland/EGL GL smoke incl. GPU readback asserts (multiply blend, shadow differential, mipmap midpoint)

## Auditor Backlog — Disposition (3 agnostic audits, 2026-12-11)

- **Fixed — critical/high**: WlDataSourceListener `target` field (48-byte struct pin); FNV-1a basis corrected + generator (`tools/golden_update.nim`) + image/blend golden cases; clean-checkout fixtures; GL blend-state hygiene in 3D pass; software/GL blend+alpha semantics unified; clipboard EOF loop, offer destruction, enter-serial split, bind-retry creation, closure-captured platform (threadvar eliminated); audit bypass hardening (canonical imports, cli/extractor branches, pragma/token/comment fixes) + adversarial fixtures; IR loader guards (kind checks, i32 clamps, rowSpan/fontSize caps, malformed-IR test); extractor path containment + magic sniff + 16 MB cap; Wayland nil-checked `loadSym`; image pixel cap via `stbi_info`.
- **Fixed — medium/low**: `draw_primitives.nim` extraction kills both `{.cyclic.}` pairs (0 cyclic imports remain; hybrid types split to `hybrid_types.nim`); `WaylandLibs` split into wl/xdg/cursor/egl/xkb sub-objects; `wlM`→`wlMarshal`, `L`→`libs` renames; dead code removed (`gCocoaGetProc`, broken XDisplayWidth macros) or pinned (`getReactive*`, `registerWidgetEvent`/`dispatchEvents` unit asserts); font_harfbuzz LP64 offset guard + bitmap sanity cap; ws_client assembly/frame caps; browser start-failure profile cleanup; MSAA failed-size memo; exact DrawCmd-count pins (5 / 43); docs/11 regenerated, docs/09 matrix annotated, AGENTS §2/§3 rewritten, tests hard-cap in audit + invariant-10 note.
- **Backlog-closure batch (2026-12-12)**:
  1. Link-failure leak: `gl_loader.linkPrograms` batch linker deletes already-linked programs on partial failure (fake-GL unit pin `testLinkProgramsCleanupOnFailure`); constructors no longer leak.
  2. Draw cycles broken: `draw_primitives.nim` (canonical scaleAlpha/emit helpers, deduped in 6 core modules) + `hybrid_types.nim`; **zero `{.cyclic.}` imports remain**.
  3. `WaylandLibs` split into wl/xdg/cursor/egl/xkb sub-objects; clipboard ops capture the platform (threadvar eliminated; listeners cast `data`).
  4. Double re-exports removed (flex_leaf, mesh builders/forms, wayland_probe) — consumers import owning modules.
  5. GPU readback asserts live in `test_native_gl_smoke` (multiply blend pixel, shadow differential >50px, mipmap midpoint); golden generator `tools/golden_update.nim` + image/blend cases; exact cmd-count pins (5/43).
  6. Dispositions recorded: ADR-009 (god-object/barrel rationale + revisit trigger), ADR-007 D2 sign-off record (2026-12-11 owner decisions), `docs/HARDWARE_VERIFICATION.md` checklists (Win/macOS/inter-client clipboard) for future sign-off.
  7. Accepted residuals (owner decisions, not open defects): Win32/Cocoa hardware unverified (D2, CI non-blocking); WebP/animated-GIF/glTF/spatial-audio deferred (D2).

## Capabilities

Baked HTML/CSS + declarative widgets (forms/table catalog, events router+closures, wrap, text-wrap) → same `InteractiveNode`/`DrawCmd` engine; 2D blend modes, scenes with shadows/MSAA/PBR terms, PNG/JPEG/GIF decode, sprite image inlining, Wayland data-device clipboard + cursor shapes. Nim-only (ADR-007). Full detail: `docs/09` §4, `docs/13` §10, README limitations.
