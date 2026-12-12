# ADR-007: Nim-Only Target (Supersedes ADR-003)

- **Status**: Accepted (supersedes ADR-003)
- **Date**: 2026-12-11
- **Deciders**: project owner (Emiliano) — Phase 15 planning decision D3

## Context

ADR-003 (2026-12-09) committed shapeshifter to clean-room re-implementations in
Rust, Python, Go, Odin, Zig, and C, each passing 100% of
`spec/conformance/*.json`. Through Phase 14 only the flagship Nim target was
ever implemented: `src/cli/shapeshifter_cli.nim` routes every non-Nim target to
`unimplementedTargetExit`, and no `targets/<lang>/` tree exists.

Maintaining the *possibility* of six additional runtimes imposes real costs on
every core change (spec-first parity for ports nobody has started) while
delivering no shipped value. The in-repo audit also forbids `.py` files
(`tools/audit/audit.nim:14`), which conflicts with an in-repo Python target.

## Decision

1. **Nim is the only target.** `shapeshifter build|check -nim` is the sole
   supported target. No in-repo clean-room ports are planned.
2. **ADR-003 is superseded.** Its multi-target commitment is withdrawn. The
   file remains in-tree as historical record with a superseded status pointer.
3. **The frozen contracts stay.** `spec/*.json` schemas and
   `spec/conformance/*.json` golden suites remain the language-agnostic,
   machine-verifiable definition of core behavior, and
   `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md` remains as the frozen contract
   reference. An external party may still port the engine against them; that
   is simply no longer a project roadmap item.
4. **The CLI keeps rejecting other targets explicitly.** The `TargetLang`
   enum (`tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`) and
   `unimplementedTargetExit` stay in place so `-rust` etc. fail loudly with a
   pointer to this ADR instead of being silently accepted. Removing the enum
   variants would churn `src/contracts/target_types.nim`, the audit enum
   registry, and CLI dispatch for no user benefit.
5. **Reversal path:** a future multi-target effort requires a new superseding
   ADR with a concrete, funded port plan (starting with one language and one
   conformance subset), per AGENTS.md Invariant 12.

## Decision D2 (recorded here, 2026-12-11)

Platform/media scope is frozen at current documented state until explicitly
revisited:

- Win32 and Cocoa backends remain **ABI-checked on Linux only — unverified on
  physical Windows/macOS hardware**.
- Wayland clipboard (`wl_data_device`) and cursor shapes
  (`wp_cursor_shape_manager_v1`) were **implemented in Phase 19.1** after this
  section was first written (live-verified on the reference compositor);
  serving happens during the poll/dispatch loop.
- WebP decoding remains **deferred** pending a vendoring/license review
  (`vendor/stb_image.h` has no WebP); PNG/JPEG/GIF-first-frame only.
  Animated GIF playback, glTF skeletal animation, and spatial audio are
  likewise deferred (documented non-goals, `docs/13` Section 10).

These remain documented limitations (`docs/13_FLUTTER_STYLE_WIDGET_SPEC.md`
Section 10, `README.md` "Current Limitations"), not roadmap commitments.

### Sign-off record (2026-12-11, post-audit closure)

Owner decisions D1/D2/D3 were given in session on 2026-12-11 and are the
authority for this ADR and ADR-008/ADR-009. D2 scope accepted as-is:
Win32/Cocoa stay **unverified** (CI runs Windows/macOS legs non-blocking;
verification checklist in `docs/HARDWARE_VERIFICATION.md` — flip CI to
blocking only after its Windows/macOS sections are signed off on real
hardware), and WebP/animated-GIF/glTF/spatial-audio stay deferred until a
specific feature request with acceptance criteria. No silent scope creep:
revisiting any of these requires recording the trigger here or in a
superseding ADR.

**Owner sign-off (2026-12-12):** the project owner (Emiliano) explicitly
approved this D2 scope as-is on 2026-12-12 ("Approve D2 scope as-is"),
covering: Win32/Cocoa hardware-unverified status with non-blocking CI legs
until per-OS sign-off in `docs/HARDWARE_VERIFICATION.md`, and the deferral
of WebP decoding, animated GIF playback, glTF skeletal animation, and
spatial audio. The checklist's acceptance-of-unverified-status was likewise
approved by the owner on 2026-12-12 (see that document's header).

## Consequences

- **Positive**: Core changes carry spec-first governance for correctness
  without hypothetical multi-target parity overhead. Development focuses on
  the shipped Nim engine (Phases 15-20).
- **Trade-offs**: The "zero-bindings multi-language" headline is retired. If
  external ports appear, they start from the frozen spec/conformance suites,
  which are kept green regardless.
- **Neutral**: Fixed-width contract numerics (Invariant 9) are retained —
  they cost nothing and keep the frozen spec honest.

## Verification Rule

`nimble gate` MUST stay green; `shapeshifter build -rust` (and every other
non-Nim target) MUST exit `2` with a message citing this ADR. Docs claiming
active multi-target development (`README.md`, `docs/10_*`, CLI `--help`) MUST
NOT describe other targets as roadmap items.
