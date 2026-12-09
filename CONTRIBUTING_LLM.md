# CONTRIBUTING_LLM.md - Long-Term LLM-Driven Maintenance Protocol

`shapeshifter` is engineered so that any AI coding agent - today or years from now - can enter the repository cold, verify every invariant mechanically, evolve the engine toward full WebView parity (Phases 7-12), or port the engine to a new language target (`-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) with zero architectural drift.

---

## 1. Anti-Entropy Rules

### 1.1 File Size Ceiling (Context Hygiene)
- **Target size**: 120-300 lines per `.nim` source file.
- **Soft cap**: 350 lines (triggers a warning during code review; split before adding new functionality).
- **Hard ceiling**: 450 lines (`tools/audit/audit.nim` exits non-zero if any `.nim` file exceeds 450 lines).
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

## 3. Mandatory 6-Gate Pre-Completion Checklist

Every milestone or agent PR MUST satisfy all 6 gates before reporting `DONE`:

1. **Static Architecture Audit (`nimble audit`)**:
   - `src/contracts/` and `src/core/` contain zero OS, SDL2, OpenGL, `importc`, `passL`, or `passC` references.
   - Repository contains zero Python or Node.js build/runtime files (`*.py`, `*.mjs`, `*.cjs`, `package.json`, `requirements.txt`).
   - Zero `{.push warning[...]: off.}` outside `src/backends/`; every allowed block in `src/backends/` has a justification comment.
   - Zero bare `except:` statements anywhere in `src/` or `tools/`.
   - Zero `else:` branches on core enum `case` statements.
   - Every `.nim` file is <= 450 LOC (target <= 350 LOC).
2. **Strict Compiler Gate**: Compiles under repository `nim.cfg` without passing `--hints:off` -> **0 warnings, 0 errors**.
3. **Headless Unit Test Gate (`nimble test`)**: Passes 100% with no GPU or display server.
4. **Universal Conformance Gate (`nimble conformance`)**: Passes 100% of all 5 suites in `spec/conformance/*.json` within float tolerance `0.01'f32`.
5. **Extractor & Schema Gate** *(when HTML/CSS or extractor changes)*: `nimble extract` succeeds cleanly and `shapeshifter validate build/main.ssir.json` exits `0`.
6. **Binary Budget Gate** *(at phase milestones)*: `nimble release` produces a stripped single binary **< 2.0 MB** (MVP budget).

---

## 4. Schema & Spec Evolution Protocol

When adding a new IR property, `DrawCmd` variant, or i18n feature:

1. **Additive minor change (`1.x.0`)**: Only allowed for optional fields with deterministic defaults that preserve 100% backward compatibility with existing `1.0.0` IR files and conformance suites.
2. **Breaking change (`2.0.0`)**: Create `spec/ir_schema_v2.json` (never overwrite `v1` in place while v1 targets exist), add v2 conformance vectors, and document the migration in `docs/09_WEBVIEW_PARITY_VISION.md`.
3. **Always update in order**: `adr/` (if architectural) -> `spec/*.json` -> `spec/conformance/*.json` -> `docs/*.md` -> `src/contracts/` -> `src/core/` -> `tools/extractor/` -> `src/backends/`.

---

## 5. Regression & Bug-Fix Discipline

1. Write a minimal failing headless test in `tests/` (or a new vector in `spec/conformance/` if it clarifies spec behavior) that reproduces the exact bug.
2. Run `nimble check` and confirm the new test fails for the expected reason.
3. Fix the root cause cleanly without suppressing warnings or weakening constraints.
4. Re-run `nimble check` and confirm 100% green across audit, unit tests, and conformance suites.
