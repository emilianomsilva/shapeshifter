# ADR-003: Multi-Language Target Architecture with Zero Cross-Language Bindings

- **Status**: Superseded by ADR-007 (2026-12-11, Nim-only target)
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

The project's flagship target is Nim (`-nim`), with a long-term goal of supporting additional target languages (`-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) through one unified CLI (`shapeshifter build -<lang>`). Traditional cross-language GUI stacks expose a monolithic C/C++ library through generated FFI/C-ABI bindings. That creates:
- Ownership, lifetime, and string-encoding mismatches across every binding boundary.
- Complex cross-language build graphs (`bindgen`, `cgo`, `ctypes`, `c2nim`).
- High friction for AI agents trying to debug crashes across FFI seams.

## Decision

`shapeshifter` adopts a **Zero-Bindings Clean-Room Target Architecture**:

1. **Universal Build Frontend & Contracts (shared once across all targets)**:
   - `tools/extractor/` (pure-Nim Chrome/Chromium CDP extractor -> `*.ssir.json`)
   - `spec/ir_schema_v1.json`, `spec/draw_cmd_schema_v1.json`, `spec/i18n_catalog_schema_v1.json`
   - `spec/conformance/*.json` (5 golden machine-verifiable behavioral test suites)
   - User assets (`ui/*.html`, `build/*.ssir.json`, `locales/*.json`)
2. **Native Clean-Room Runtime Per Target (`src/` for flagship `-nim`, `targets/<lang>/` for future ports)**:
   - Each language implements the compact pure core (~1,500-2,500 LOC) natively using idiomatic constructs and fixed-width types (`float32`, `int32`, `uint8`, UTF-8 strings) with **zero FFI bindings to Nim**.
   - Every target proves exact mathematical and behavioral parity by passing **100% of `spec/conformance/*.json`** under that language's strictest warnings-as-errors toolchain.
3. **Unified CLI Routing**:
   - `src/cli/shapeshifter_cli.nim` parses an exhaustive `TargetLang` enum (`tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`) via shorthand (`-nim`, `-rust`, ...) or `--target=<lang>`.

## Consequences

- **Positive**:
  - Zero binding generators, zero C-ABI impedance mismatches, zero cross-language memory leaks.
  - Because core behavior is compact and defined by formal JSON schemas + golden vectors, an AI agent can certify a new clean-room target in days.
  - User screens (`ui/*.html`, `build/*.ssir.json`) and translations (`locales/*.json`) move across language targets with zero edits.
- **Trade-offs**:
  - Core behavior changes must be applied to each certified target (mitigated by strict Spec-First governance and automated conformance suites).

## Verification Rule

Every certified target MUST pass 100% of `spec/conformance/*.json` with float tolerance `<= 0.01` and zero compiler/linter warnings before being enabled in `src/cli/shapeshifter_cli.nim`.
