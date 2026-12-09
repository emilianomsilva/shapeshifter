# Prompt 07 - Clean-Room Multi-Language Target Port (`-rust`, `-odin`, `-go`, `-zig`, `-c`, `-py`)

Use this prompt to build a clean-room native target of `shapeshifter` for any additional programming language — with **zero FFI bindings to Nim** and **100% conformance parity**:

```text
Read AGENTS.md, adr/ADR-003-multi-target-zero-bindings-architecture.md, docs/10_MULTI_LANGUAGE_TARGET_SPEC.md, docs/11_TESTING_AND_CONFORMANCE.md, spec/ir_schema_v1.json, spec/draw_cmd_schema_v1.json, spec/i18n_catalog_schema_v1.json, and all 5 JSON files inside `spec/conformance/` completely before writing any code.

Task: Build a certified clean-room native `shapeshifter` target for `<TARGET_LANG>` (replace with `rust` | `odin` | `go` | `zig` | `c` | `py`) inside `targets/<target_lang>/`:

1. ZERO FFI or C-ABI bindings to Nim - implement the entire pure core natively in idiomatic `<TARGET_LANG>` using fixed-width types matching `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md` Section 4.
2. Configure `<TARGET_LANG>`'s strictest warnings-as-errors compiler/linter flags (e.g., `#![deny(warnings)]` + `clippy -D warnings` in Rust, `-vet -strict-style` in Odin, `go vet` + `staticcheck` in Go, `-std=c11 -Wall -Wextra -Werror -Wpedantic` in C, `mypy --strict` + `ruff` in Python).
3. Maintain strict 4-layer Ship-of-Theseus isolation (`contracts/` -> `core/` -> `backends/` -> `app/`) with every core module <= 350 LOC:
   - `ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`.
4. Implement the deterministic mock `TextMeasurer` (`runeLen(text) * (fontSize * 0.5)`) and in-memory `ClipboardOps`, plus a headless conformance test runner that loads and executes 100% of vectors across ALL 5 files in `spec/conformance/`:
   - `test_anchor_solver_v1.json`
   - `test_interaction_v1.json`
   - `test_utf8_text_editing_v1.json`
   - `test_i18n_v1.json`
   - `test_virtual_list_and_draw_v1.json`
   (using float tolerance `<= 0.01` and exact equality on integers, enums, strings, events, and DrawCmd counts).
5. Implement the `<TARGET_LANG>` GPU renderer + windowing adapter consuming `DrawCmd` (SDL2/winit + OpenGL 3.3 SDF + glyph atlas) and a starter demo app embedding `build/main.ssir.json` and `locales/*.json`.
6. Register `<TARGET_LANG>` in `src/cli/shapeshifter_cli.nim` so `shapeshifter check -<target_lang>` and `shapeshifter build -<target_lang> [--release]` execute cleanly, and add `targets/<target_lang>/README.md`.

Verification Gate:
- Confirm 100% pass rate on all 5 conformance suites + 0 compiler/linter warnings in `<TARGET_LANG>`.
- Run `nimble check` to confirm flagship `-nim` checks remain 100% green (note: update `tools/audit/audit.nim` to exempt `targets/py/` ONLY if `<TARGET_LANG>` is `py`, while continuing to forbid Python/Node in root, `tools/`, and `src/`).
- Update `PROGRESS.md` and report certification results clearly.
```
