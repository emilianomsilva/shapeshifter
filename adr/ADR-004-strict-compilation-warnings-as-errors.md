# ADR-004: Strict Compilation (Warnings & Defect Hints as Errors) and Static Audit Gate

- **Status**: Accepted
- **Date**: 2026-12-09
- **Deciders**: shapeshifter architecture baseline

## Context

`shapeshifter` is authored and maintained over the long term by AI coding agents and operated by humans who may not inspect compiler output closely. Permissive builds allow subtle defects to accumulate silently: unused imports, shadowed `result` variables, uninitialized fields, unsafe enum casts, style drift, bare `except:` blocks catching fatal defects, and layer-boundary leaks.

Empirical verification on Nim 2.4.2 established three critical toolchain facts:
1. `--warningAsError:on` is **not** a valid Nim flag (it emits `Warning: unknown warning: on` and enforces nothing). Each warning must be explicitly promoted via `--warningAsError:<Name>:on`.
2. Unused declarations (`XDeclaredButNotUsed`) and duplicate imports (`DuplicateModuleImport`) are **hints**, not warnings, and require `--hintAsError:<Name>:on` — which is silently disabled if `--hints:off` is ever passed.
3. Bare `except:` and non-exhaustive `else:` branches on core enum `case` statements are not reliably rejected by the Nim compiler alone.

## Decision

Quality enforcement uses two mandatory, non-bypassable layers:

1. **Verified Strict `nim.cfg`**:
   - `--mm:orc`, `--threads:on`, `--panics:on`, `--experimental:strictFuncs`, `--styleCheck:error`.
   - Explicit `--warning:<Name>:on` for all opt-in defect warnings (`ProveField`, `ObservableStores`, `AnyEnumConv`, `BareExcept`, `StdPrefix`, `ImplicitCyclicImport`, `ImplicitRangeConversion`).
   - Explicit `--warningAsError:<Name>:on` for every active defect warning (52 rules) and `--hintAsError:<Name>:on` for 5 defect hints (`XDeclaredButNotUsed`, `DuplicateModuleImport`, `ConvFromXtoItselfNotNeeded`, `ConvToBaseNotNeeded`, `ExprAlwaysX`).
   - Debug profile enables all runtime checks (`--checks:on`, `--assertions:on`, `--stackTrace:on`, `--lineTrace:on`). Release profile enables `--opt:size`, `--define:strip`, `-flto=auto`, `-ffunction-sections`, `-fdata-sections`, and linker GC (`--gc-sections` / `-dead_strip`).
2. **Pure-Nim Static Audit Gate (`tools/audit/audit.nim`, executed by `nimble audit` & `nimble check`)**:
   - Enforces Ship-of-Theseus import boundaries (`src/contracts/`, `src/core/`, `src/backends/`, `tools/extractor/`, `src/cli/`, `src/app/`).
   - Rejects any Node.js or Python scripts/manifests in the repo.
   - Rejects `{.push warning[...]: off.}` outside `src/backends/` (and requires an inline justification comment inside `src/backends/`).
   - Rejects bare `except:` statements.
   - Rejects `else:` branches inside `case` statements switching on core enum variables.
   - Enforces the 450-LOC hard file ceiling (warns at > 350 LOC).

## Consequences

- **Positive**:
  - AI agents receive immediate, deterministic compile/audit errors before broken code can land.
  - Long-term entropy is structurally blocked across sessions and different LLM models.
- **Trade-offs**:
  - Every Nimble task and agent command MUST NOT pass `--hints:off` (pure noise hints like `Processing`, `CC`, `Link`, `Conf`, `Exec` are already silenced individually in `nim.cfg`).
  - Deprecated stdlib modules (like `std/sha1`) fail compilation immediately, forcing clean replacements.

## Verification Rule

`nimble check` ALWAYS executes `nimble audit`, `nimble test`, and `nimble conformance` under `nim.cfg`. All three must exit `0` with zero warnings and zero errors.
