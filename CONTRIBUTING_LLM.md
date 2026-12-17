# CONTRIBUTING_LLM.md - Long-Term LLM-Driven Maintenance Protocol

`shapeshifter` is engineered so that any AI coding agent - today or years from now - can enter the repository cold, verify every invariant mechanically, and evolve the Nim engine toward full WebView parity with zero architectural drift. The project is **Nim-only** (ADR-007, 2026-12-11, superseding ADR-003): non-Nim targets (`-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) are rejected by the CLI and are not to be described as roadmap items. `spec/*.json` + `spec/conformance/*.json` remain the frozen language-agnostic contract reference.

**AUDIT note**: the 2026-12-13 `IMP-01..34` audit backlog is retired; ADRs that still cite it (ADR-009/015/016/017) are historical references. The current post-v0.5.1 audit and continuity playbook is the root `AUDIT.md` (2026-12-15).

---

## 1. Anti-Entropy Rules

### 1.1 File Size Ceiling (Context Hygiene)
- **Target size**: 120-300 lines per `.nim` source file.
- **Soft cap**: 350 lines (triggers a warning during code review; split before adding new functionality).
- **Hard ceiling**: 450 lines (`tools/audit/audit.nim` exits non-zero if any `.nim` file exceeds 450 lines; include-expanded units over 450 also fail).
- Small, cohesive modules ensure any future LLM session can read a contract, an implementation, and its unit test simultaneously without truncation.

### 1.2 Hierarchy of Truth (Spec Beats Code)
Whenever documentation, schemas, tests, and code disagree, resolve conflicts strictly in this precedence order:

1. `adr/ADR-*.md` - Settled architectural decisions (immutable unless superseded by a new ADR approved by the human owner).
2. `spec/*.json` & `spec/conformance/*.json` - Machine-verifiable schemas and golden conformance vectors.
3. `docs/*.md` & `spec/css_supported_subset.md` - Detailed engineering specifications.
4. `src/` & `tools/` - Language implementation.

**Prohibited shortcut**: Never "fix" a failing conformance test by editing or weakening `spec/conformance/*.json` unless the specification itself was formally updated and approved by the human owner first.

### 1.3 Stateless Session Handoffs (`PROGRESS.md`)
At the end of every agent session, rewrite `PROGRESS.md` cleanly in **under 80 lines** containing:
1. Active Phase & Milestone.
2. Verified Nim compiler version and date.
3. Quality Gate checkbox status (`audit`, `test`, `conformance`, `release`).
4. Completed milestones.
5. Active blockers or deferred items (if any).
6. The single exact next atomic task.

---

## 2. Atomic Vertical Slicing

Break every feature or phase into vertical slices that leave the repository compiling with 0 warnings and 100% passing tests after every slice.

| Too Large (High Drift Risk) | Properly Sliced (Zero Drift) |
|---|---|
| "Build the whole CDP extractor." | Slice 1: `browser_detect.nim` + unit tests.<br>Slice 2: `sha1_pure.nim` + `ws_client.nim` + RFC 6455 frame round-trip tests.<br>Slice 3: `anchor_infer.nim` + `ir_validator.nim` + unit tests.<br>Slice 4: `cdp_session.nim` + `extractor_main.nim` + live headless Chrome integration test. |
| "Add box-shadow and gradients." | Slice 1: Bump schema to `ir_schema_v2.json` & `draw_cmd_schema_v2.json` + golden vectors.<br>Slice 2: Extract `box-shadow` in `tools/extractor/`.<br>Slice 3: Update `src/contracts/` & `src/core/draw_builder.nim` + pass conformance.<br>Slice 4: Render SDF shadow in `src/backends/render_gl.nim`. |

---

## 3. Mandatory Pre-Completion Checklist

Every milestone or agent PR MUST satisfy all gates before reporting `DONE`:

0. **Full Automated Gate (`nimble gate`)**: runs `nimble audit` (includes template locale JSON/HTML, fixture MANIFEST, and C ABI header/export/constant/enum validation), `nimble test` (43 unit test suites, per-suite watchdog), `nimble conformance` (all 19 suites, per-suite watchdog), `nimble test_watchdog` (suite watchdog self-test), `nimble test_abi_stress` (`tools/abi_stress.nim` -> `build/bin/abi_stress`), native `tests/test_wasm_api.nim`, `nimble test_so` (`nimble build_so` + `tools/so_smoke.nim` native shared-library smoke), `nim check` on both templates and `scripts/showcase.nim`, `nimble check_apps_compile` (`nim check` of all 8 demo mains), `nimble wasm_host_test` (Node mock-canvas), and `nimble test_serve` (loopback static server). CI additionally runs the `gate` matrix job (with a Linux `nimble test_install` clean-room step), the `wasm` job (hash-pin drift via `tools/wasm/hash_pins.nim --write` + `git diff --exit-code`, `wasm_spike`, `wasm_test`; apt toolchain only in this job), `cross_check` (Windows/macOS `nim check`), and a manual/weekly `live` job (`extract`, `test_live`, Xvfb GL/Vulkan smokes incl. `nimble test_vulkan`). Windows/macOS stay experimental until physical hardware sign-off (ADR-007 D2).
1. **Static Architecture Audit (`nimble audit`)**:
   - `src/contracts/`, `src/core/`, and `src/widgets/` contain zero OS, SDL2, OpenGL, `importc`, `passL`, or `passC` references and only allowed pure stdlib imports.
   - Repository contains zero Python or Node.js build/runtime files (`*.py`, `*.mjs`, `*.cjs`, `package.json`, `requirements.txt`), JS only under `tools/wasm/`, no shell scripts.
   - Zero `{.push warning[...]: off.}` outside `src/backends/`; every allowed block in `src/backends/` has a justification comment.
   - Zero bare `except:` statements anywhere in `src/` or `tools/`.
   - Zero `else:` branches on core enum `case` statements.
   - Every `.nim` file in `src/`+`tools/` (plus `scripts/`/`templates/`) is <= 450 raw LOC and <= 450 include-expanded LOC (target <= 350 LOC; `tests/` carry the hard cap only).
2. **Strict Compiler Gate**: Compiles under repository `nim.cfg` without passing `--hints:off` -> **0 warnings, 0 errors**.
3. **Headless Unit Test Gate (`nimble test`)**: Passes 100% with no GPU or display server.
4. **Universal Conformance Gate (`nimble conformance`)**: Passes 100% of all 19 suites in `spec/conformance/*.json` within float tolerance `0.01'f32`.
5. **Extractor & Schema Gate** *(when HTML/CSS or extractor changes)*: `nimble extract` succeeds cleanly and `shapeshifter validate build/main.ssir.json` exits `0`; run `nimble test_live` when a local Chrome is available.
6. **Binary Budget Gate** *(at phase milestones)*: tiny builds (`nimble check_size` / `release_tiny`) must be **<= 2,000,000 bytes (2.0 MB decimal)**; the full `nimble release` embeds all four Inter weights (~3.6 MiB) and is guarded by a **4 MiB (4,194,304-byte)** regression budget. `nimble release` and `nimble release_tiny` both pass explicit linker stripping (`--passL:-s`); `release_tiny` and `scripts/showcase.nim --tiny` pass `-d:shapeshifterTiny` + size flags with per-OS linker GC (`-Wl,--gc-sections` on GNU ld / `-Wl,-dead_strip` on macOS). `--define:strip` in `nim.cfg` is only a symbol definition.

---

## 4. Schema & Spec Evolution Protocol

When adding a new IR property, `DrawCmd` variant, or i18n feature:

1. **Additive minor change (`1.x.0`)**: Only allowed for optional fields with deterministic defaults that preserve 100% backward compatibility with existing `1.0.0` IR files and conformance suites.
2. **Breaking change (`2.0.0`)**: Create `spec/ir_schema_v2.json` (never overwrite `v1` in place while v1 targets exist), add v2 conformance vectors, and document the migration in `docs/09_WEBVIEW_PARITY_VISION.md`. ADR-015 additive DrawCmd/VisualStyle fields keep the JSON schema version at `2.0.0` (zero-default fields, appended DrawCmd kinds); the schema documents them explicitly.
3. **Always update in order**: `adr/` (if architectural) -> `spec/*.json` -> `spec/conformance/*.json` -> `docs/*.md` -> `src/contracts/` -> `src/core/` -> `tools/extractor/` -> `src/backends/`.

---

## 5. Tooling Caveat: CodeGraph Does Not Index Nim (Phase 15.4, verified 2026-12-11)

`codegraph index` on this repo reports: *"No supported source files found — 219 file(s) present, none in a language CodeGraph indexes: .nim (138), .md (36), .json (24), .html (13)"* (historical counts as of 2026-12-11; the file tallies have grown since). CodeGraph has no Nim parser, so its index here is empty and `codegraph_explore` returns nothing for Nim symbols. Do **not** rely on CodeGraph for this codebase (the `.codegraph/` directory is local-only and gitignored; re-running `codegraph init` will not help).

Fallback for code comprehension/navigation, in order:

1. `grep -rn` / file reads on the actual `.nim` sources (layer directories in `AGENTS.md` §3).
2. `tools/audit/audit.nim` output for layer-import, LOC, enum-exhaustiveness, and anti-drift violations.
3. `spec/*.json` + `spec/conformance/*.json` + `docs/*.md` as the behavioral source of truth (Hierarchy of Truth, §1.2).

Revisit only if a CodeGraph release announces Nim support; re-verify with `codegraph index` + `codegraph status` showing `.nim` files before trusting it.

## 6. Regression & Bug-Fix Discipline

1. Write a minimal failing headless test in `tests/` (or a new vector in `spec/conformance/` if it clarifies spec behavior) that reproduces the exact bug.
2. Run `nimble gate` and confirm the new test fails for the expected reason.
3. Fix the root cause cleanly without suppressing warnings or weakening constraints.
4. Re-run `nimble gate` and confirm 100% green across audit, unit tests, and conformance suites.
