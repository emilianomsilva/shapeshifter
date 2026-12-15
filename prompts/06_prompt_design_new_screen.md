# Prompt 06 - For Non-Coders: Design & Wire a New Screen or Feature

Whenever you want to update your app's layout, add buttons, add text fields, add a scrollable list, or add a new language, copy-paste the block below and replace the text inside `[BRACKETS]`:

```text
Read AGENTS.md, PROGRESS.md, spec/css_supported_subset.md, ui/main.html, locales/en-US.json, locales/pt-BR.json, and locales/ar-SA.json first.

Please update my app interface with the following design:
[DESCRIBE YOUR SCREEN OR CHANGE IN PLAIN ENGLISH HERE - e.g.:
"Add a top toolbar with a 'New Project' button and 'Export' button on the right, a dark left sidebar (220px wide) with 3 navigation tabs, a UTF-8 search box above a scrollable list of items, and a bottom status bar."]

When the user interacts with these elements, do the following:
[DESCRIBE WHAT EACH BUTTON, INPUT, OR LIST CLICK SHOULD DO]

Strict requirements:
1. Use ONLY HTML tags and CSS properties listed in `spec/css_supported_subset.md` so native rendering matches Chrome 1:1.
2. Tag every visible static panel (`data-panel`), button (`data-id`), text field (`data-input`), and dynamic list/canvas (`data-viewport`) with clear, unique IDs matching `^[A-Za-z_][A-Za-z0-9_.-]*$`.
3. Add `data-i18n` (and `data-i18n-placeholder` for inputs) to every visible text element, and update ALL active locale catalogs (`locales/en-US.json`, `locales/pt-BR.json`, and `locales/ar-SA.json` with RTL-appropriate natural Arabic translations) validated against `spec/i18n_catalog_schema_v1.json`.
4. Give buttons generous horizontal padding (`padding: 0 16px; min-width: 110px;`) so Portuguese labels fit comfortably, and set `data-overflow="ellipsis"` as safety fallback.
5. Wire the new buttons, inputs, and list events cleanly inside `src/app/main.nim` (keeping every `.nim` file under 350 LOC).
6. Run `nimble extract` and `nimble gate` until there are 0 warnings, 0 errors, and 100% passing audit, unit tests, and conformance suites.
7. Update `PROGRESS.md`, summarize what changed in 2 plain-English sentences, and confirm I can run `nimble dev` to see it.
```
