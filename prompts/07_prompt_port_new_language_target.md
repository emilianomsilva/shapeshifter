# Prompt 07 - RETIRED: Multi-Language Target Ports (Redirect to ADR-007)

**Status: Retired.** This prompt previously described building clean-room targets under `targets/<lang>/` for `-rust`, `-odin`, `-go`, `-zig`, `-c`, and `-py`. That plan (ADR-003) was superseded by **ADR-007 (2026-12-11): Nim is the only target.** Do not create `targets/<lang>/` directories, do not register new CLI target flags, and do not exempt any language from the repository's zero-Python/zero-Node audit rules.

If you are an agent reading this file:

1. Read `AGENTS.md` and `adr/ADR-007-nim-only-target.md`.
2. Work on the Nim engine (`src/`, `tools/`, `spec/`, `docs/`) only. Non-Nim CLI flags (`-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) must keep exiting with code `2` and the ADR-007 message.
3. `spec/*.json`, `spec/conformance/*.json` (18 suites), and `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md` remain the frozen, language-agnostic contract reference for any future external port — they are not an active roadmap. Keep them accurate (for example by updating `spec/ir_schema_v2.json`, `spec/draw_cmd_schema_v2.json`, `spec/css_supported_subset.md`, and `docs/10` when contracts change) but do not implement or schedule external targets.
4. Follow the scheduled work in `AUDIT.md` and the current `PROGRESS.md` instead.
