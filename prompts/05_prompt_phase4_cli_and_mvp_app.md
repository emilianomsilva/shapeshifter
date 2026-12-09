# Prompt 05 - Phases 4 & 5: Unified shapeshifter CLI (-nim), MVP Demo App & Release Hardening

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, PROGRESS.md, docs/02_ARCHITECTURE.md, docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md, and docs/10_MULTI_LANGUAGE_TARGET_SPEC.md completely before writing any code.

Task (Phases 4 & 5 - Unified CLI, Flagship MVP Demo App & Hardening):
1. Implement `src/cli/shapeshifter_cli.nim` (<= 350 LOC):
   - Subcommands:
     - `shapeshifter extract <input.html> [-o <out.ssir.json>] [--browser=<path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--port=0]`
     - `shapeshifter validate <file.ssir.json>`
     - `shapeshifter build [-nim | --target=<lang>] [--release]`
     - `shapeshifter check [-nim | --target=<lang>]`
     - `shapeshifter --help` / `-h` (clean, beginner-friendly usage guide)
   - Parse target flags into the exhaustive `TargetLang` enum (`tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`).
   - Execute full pipelines for `tlNim`; for unimplemented future targets print a clear pointer to `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md` and `prompts/07_prompt_port_new_language_target.md`, exiting with code `2`.
2. Implement `src/app/main.nim` (Flagship MVP Demo App, <= 350 LOC):
   - Embed `build/main.ssir.json`, `locales/en-US.json`, `locales/pt-BR.json`, and `assets/fonts/Inter-Regular.ttf` via `staticRead` so the release executable is self-contained.
   - Populate `data-viewport="itemList"` with 10,000 UTF-8 demo items (including Portuguese/European words like `"Ação"`, `"Coração"`, `"Configuração"`, `"Über"`, `"€100"`) live-filtered by `data-input="searchBox"` (case-insensitive substring match).
   - Wire sidebar tabs (`btnTabAll`, `btnTabFavorites`, `btnTabSettings`), search clear (`btnClearSearch`), export action (`btnExport`), and instant runtime language switching (`btnLangEn` <-> `btnLangPt`).
   - Update `statusLabel` dynamically using pluralized `files.selected` / visible item count via `src/core/i18n.nim`.
   - Use event-driven dirty-flag rendering (`needsRedraw`) with pre-allocated `cmds` and `events` buffers (`cmds.setLen(0)`) so idle CPU stays < 0.5%.
3. Full End-to-End Verification & Hardening:
   - Run `nimble extract` -> confirm `build/main.ssir.json` generates and validates cleanly.
   - Run `nimble check` -> confirm 0 warnings, 0 errors, `audit` pass, 100% unit tests pass, 5/5 conformance suites pass.
   - Run `nimble release` -> measure and report the EXACT stripped binary size of `build/bin/shapeshifter_app` (must be < 2.0 MB; if over 2.0 MB, diagnose font/symbol size and optimize until under budget).
   - Confirm CLI help, `shapeshifter validate build/main.ssir.json`, `shapeshifter check -nim`, and `shapeshifter build -rust` (exit 2 with helpful message) all work.
4. Update `PROGRESS.md` (< 80 lines) marking Phases 0-5 complete, and give the human operator the single command (`nimble dev` or `./build/bin/shapeshifter_app`) to launch the app.
```
