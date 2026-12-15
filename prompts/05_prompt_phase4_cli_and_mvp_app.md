# Prompt 05 - Phases 4 & 5: Unified shapeshifter CLI (-nim), MVP Demo App & Release Hardening

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, PROGRESS.md, docs/02_ARCHITECTURE.md, docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md, and docs/10_MULTI_LANGUAGE_TARGET_SPEC.md completely before writing any code.

Task (Phases 4 & 5 - Unified CLI, Flagship MVP Demo App & Hardening):
1. Implement `src/cli/shapeshifter_cli.nim` (<= 350 LOC):
   - Subcommands:
     - `shapeshifter extract <input.html> [-o <out.ssir.json>] [--theme-out=<file>] [--browser=<path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--port=0] [--timeout=<ms>]`
     - `shapeshifter validate <file.ssir.json>`
     - `shapeshifter build [-nim | --target=<lang>] [--release] [--tiny]`
     - `shapeshifter check [-nim | --target=<lang>]`
     - `shapeshifter widgets [--json]`
     - `shapeshifter --help` / `-h` (clean, beginner-friendly usage guide)
   - Parse target flags into the exhaustive `TargetLang` enum (`tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`).
   - Execute full pipelines for `tlNim`; unsupported targets exit with code `2` citing ADR-007 (Nim-only); `docs/10_MULTI_LANGUAGE_TARGET_SPEC.md` is retained only as frozen contract reference and `prompts/07` is retired/redirects to ADR-007.
2. Implement `src/app/main.nim` (Flagship MVP Demo App, <= 350 LOC):
   - Embed `build/main.ssir.json`, `locales/en-US.json`, `locales/pt-BR.json` (the current repo also ships `locales/ar-SA.json`), and `src/vendor/fonts/Inter-Regular.ttf` via `staticRead` so the release executable is self-contained.
   - Populate `data-viewport="itemList"` with 10,000 UTF-8 demo items (including Portuguese/European words like `"Ação"`, `"Coração"`, `"Configuração"`, `"Über"`, `"€100"`) live-filtered by `data-input="searchBox"` (case-insensitive substring match).
   - Wire sidebar tabs (`btnTabAll`, `btnTabFavorites`, `btnTabSettings`), search clear (`btnClearSearch`), export action (`btnExport`), and instant runtime language switching (`btnLangEn` <-> `btnLangPt`).
   - Update `statusLabel` dynamically using pluralized `files.selected` / visible item count via `src/core/i18n.nim`.
   - Use event-driven dirty-flag rendering (`needsRedraw`) with pre-allocated `cmds` and `events` buffers (`cmds.setLen(0)`) so idle CPU stays < 0.5%.
3. Full End-to-End Verification & Hardening:
   - Run `nimble extract` -> confirm `build/main.ssir.json` generates and validates cleanly.
   - Run `nimble gate` -> confirm 0 warnings, 0 errors, `audit` pass, 100% unit tests pass, all conformance suites (18/18 in the current tree) pass.
   - Run `nimble release` and `nimble check_size` -> measure and report the EXACT binary sizes of `build/bin/shapeshifter_app` (full four-weight release guarded at `<= 4 MiB`, ~3.6 MiB; diagnose size regressions if over) and `build/bin/shapeshifter_app_tiny` (must be `<= 2,000,000 B` / 2.0 MB decimal; `nimble release_tiny` / `--tiny` adds explicit linker strip `--passL:-s` and per-OS section GC).
   - Confirm CLI help, `shapeshifter widgets --json`, `shapeshifter validate build/main.ssir.json`, `shapeshifter check -nim`, and `shapeshifter build -rust` (exit 2 citing ADR-007) all work.
4. Update `PROGRESS.md` (< 80 lines) marking Phases 0-5 complete, and give the human operator the single command (`nimble dev` or `./build/bin/shapeshifter_app`) to launch the app.
```
