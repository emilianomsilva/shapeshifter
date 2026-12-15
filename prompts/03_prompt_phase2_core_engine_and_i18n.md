# Prompt 03 - Phase 2: Pure Headless Core Engine, UTF-8 Text, i18n & Universal Conformance

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, PROGRESS.md, docs/05_INTERACTION_AND_TEXT_ENGINE.md, docs/07_I18N_AND_L10N_SPEC.md, docs/11_TESTING_AND_CONFORMANCE.md, and all JSON suites inside `spec/conformance/` (18 suites in the current tree; the foundation set is the 5 `*_v1.json` suites listed below) completely before writing any code.

Task (Phase 2 - Pure Headless Core Engine & Universal Conformance):
Implement the pure, deterministic, zero-OS, zero-C-FFI core engine inside `src/core/` (each file <= 350 LOC):

1. `src/core/ir_loader.nim` - Parse `*.ssir.json` into `ScreenIR` (defaulting omitted `styleHover`/`styleActive`/`styleFocus` to `styleNormal`, initializing runtime fields cleanly).
2. `src/core/anchor_solver.nim` - O(N) runtime resize evaluation clamped to `minWindowW`/`minWindowH` and per-node `minW`/`minH`.
3. `src/core/i18n.nim` - Load `locales/*.json` into `LocaleCatalog`, 5-step fallback chain (`active -> baseLang -> fallback -> htmlFallback -> rawKey`), single-pass `{param}` interpolation with `{{` / `}}` escaping, `zero`/`one`/`other` pluralization, `applyLocale`, and UTF-8-safe `fitTextToWidth` (`opEllipsis`, `opClip`, `opShrinkToFit`).
4. `src/core/interaction.nim` - Reverse Z-order `hitTest` (skipping panels/disabled/hidden, honoring chained `parentClipId`), `updateInteraction` state machine (`evMouseEnter`, `evMouseLeave`, `evFocus`, `evBlur`, `evClick`, drag-outside cancellation), and `resolveStyle`.
5. `src/core/text_utf8.nim` & `src/core/text_input.nim` - Rune-indexed UTF-8 helpers (`runeByteOffset`, word boundaries), `caretRuneIdx` + `selectionAnchor`, `Shift+Arrows`/`Home`/`End`, `Ctrl+A`/`C`/`X`/`V` (sanitizing `\r\n`, `\n`, `\r` to `" "`), Backspace/Delete, `Tab` focus cycling, `Enter` -> `evSubmit`, `0.53s` caret blink, `runeIndexAtX` midpoint click-to-caret, and mouse drag selection.
6. `src/core/virtual_list.nim` - O(visible) row index range (`firstIdx..lastIdx`), mouse wheel scroll clamping (`WheelLinesPerNotch = 3.0`), proportional scrollbar thumb rect (`6px` wide, `24px` min height), row hover, and row click `evListSelect`.
7. `src/core/draw_builder.nim` - Emit painter's-order commands into reusable `var cmds: seq[DrawCmd]` matching `docs/05_INTERACTION_AND_TEXT_ENGINE.md` Section 4 and `spec/draw_cmd_schema_v1.json` verbatim.
8. `tests/mocks/mock_backends.nim` - Deterministic `TextMeasurer` (`float32(text.runeLen) * (fontSize * 0.5'f32)`) and in-memory `ClipboardOps`.
9. `tests/test_conformance.nim` & `tests/test_all.nim`:
   - `test_conformance.nim` MUST load and assert 100% of vectors in ALL JSON files under `spec/conformance/` (start with the 5 foundation v1 suites; the current tree has 18 suites and the runner must register everyone):
     - `test_anchor_solver_v1.json`
     - `test_interaction_v1.json`
     - `test_utf8_text_editing_v1.json`
     - `test_i18n_v1.json`
     - `test_virtual_list_and_draw_v1.json`
   - `test_all.nim` MUST run all core and extractor unit tests headlessly.

Verification Gate:
- Run `nimble gate` (`nimble audit` + `nimble test` + `nimble conformance` + WASM ABI test + template checks + app compile checks).
- Confirm ZERO OS/SDL2/OpenGL/`importc` references inside `src/contracts/` and `src/core/`.
- Confirm 0 warnings, 0 errors, every `.nim` file under 350 LOC (450 hard), and 100% pass across all unit tests and all conformance suites (18/18 in the current tree).
- Update `PROGRESS.md` (< 80 lines) and report results in plain English.
```
