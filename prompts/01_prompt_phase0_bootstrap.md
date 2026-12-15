# Prompt 01 - Phase 0: Repository Bootstrap, Static Audit & Pure Contracts

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, CONTRIBUTING_LLM.md, nim.cfg, docs/02_ARCHITECTURE.md, docs/03_STRICT_COMPILATION_AND_QUALITY.md, spec/ir_schema_v1.json, spec/draw_cmd_schema_v1.json, spec/i18n_catalog_schema_v1.json, and templates/contracts_reference.nim completely before writing any code.

Task (Phase 0 - Strict Foundation, Static Audit Gate & Pure Contracts):
1. Initialize the standard repository folder structure defined in AGENTS.md Section 3 (`src/contracts/`, `src/core/`, `src/widgets/`, `src/backends/`, `src/cli/`, `src/app/`, `tools/audit/`, `tools/extractor/`, `tests/mocks/`, `ui/`, `locales/`, `src/vendor/fonts/`, `build/bin/`).
2. Copy starter templates into their active paths:
   - create `shapeshifter.nimble` and `PROGRESS.md` from the repository's package/handoff conventions (no `.template` files exist in the current repo)
   - `templates/ui_starter_main.html` -> `ui/main.html`
   - `templates/locales_en_US.json` -> `locales/en-US.json`
   - `templates/locales_pt_BR.json` -> `locales/pt-BR.json` (the current repo also ships `locales/ar-SA.json` for RTL/i18n coverage)
3. Split `templates/contracts_reference.nim` (the v1 reference) faithfully (exact field names, fixed-width types, and enums matching `spec/*.json`) into the pure modules inside `src/contracts/` (the current tree has 15 modules; the initial Phase 0 set is):
   - `geometry.nim` (`Rect`, `Color`, `EdgeInsets`, `AnchorSpec`)
   - `style.nim` (`TextAlign`, `TextVAlign`, `OverflowPolicy`, `CursorKind`, `VisualStyle`)
   - `nodes.nim` (`NodeKind`, `LayoutDirection`, `ViewportSpec`, `VirtualListState`, `InteractiveNode`, `ScreenIR`)
   - `events.nim` (`UiEventKind`, `UiEvent`, `KeyAction`, `TextInputEvent`, `UiInputState`)
   - `draw_cmd.nim` (`DrawCmdKind`, `DrawCmd`)
   - `i18n_types.nim` (`MessageKind`, `Message`, `LocaleCatalog`, `TextMeasurer` with `mono` default, `ClipboardOps`)
   - `target_types.nim` (`TargetLang`: `tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC` — retained for explicit exit-2 rejection per ADR-007)
4. Implement `tools/audit/audit.nim` (pure Nim stdlib) enforcing the static architecture rules in `docs/03_STRICT_COMPILATION_AND_QUALITY.md` Section 3:
   - Layer isolation allowlists for `src/contracts/`, `src/core/`, `src/widgets/`, `src/backends/`, `tools/extractor/`, `src/cli/`, and the umbrella module.
   - Zero Node.js, Python, or shell files (`package.json`, `*.mjs`, `*.cjs`, `*.py`, `*.sh`, `requirements.txt`); JS only under `tools/wasm/`.
   - Warning/hint suppression containment (forbidden outside `src/backends/`; requires preceding `#` justification comment inside `src/backends/`).
   - Zero bare `except:` statements.
   - Zero `else:` branches on core enum `case` statements.
   - Hard 450-LOC file ceiling (advisory note at > 350 LOC; tests hard cap only).
   - Zero `--hints:off` in `nim.cfg` or `shapeshifter.nimble`; strict-flag token checks.
5. Create `tests/test_contracts.nim` verifying named-field construction, fixed-width sizes (`sizeof(float32) == 4`, `sizeof(int32) == 4`, `sizeof(uint8) == 1`), and exhaustive enum coverage across every contract enum. Add a unit test verifying `tools/audit/audit.nim` rejects a synthetic bad fixture (in a temp dir, cleaned up in `defer:`).

Verification Gate:
- Run `nimble audit` and `nim c -r tests/test_contracts.nim` under the repo `nim.cfg` (NEVER pass `--hints:off`).
- Confirm 0 warnings, 0 errors, every `.nim` file under 350 lines, and 100% pass.
- Update `PROGRESS.md` (< 80 lines) marking Phase 0 complete.
- Summarize what was built in plain, jargon-free English and name the exact next step.
```
