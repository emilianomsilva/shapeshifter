# CLI reference

The only CLI command/entry point is **`shapeshifter`** (the Python distribution
is `shapeshifter-py`; imports use `shapeshifter_py`).

After `uv sync`, run commands with `uv run shapeshifter ...` or link
`.venv/bin/shapeshifter` onto `PATH` (for example `~/.local/bin/shapeshifter`).

## Commands

### Version & help

```sh
shapeshifter --version
shapeshifter --help
```

Every subcommand includes concrete usage examples in `--help`.

### Self-discovery (agent-friendly from any directory)

```sh
shapeshifter guide [--path]                    # bundled llms.txt authoring guide
shapeshifter schema [--path]                   # bundled Draft 2020-12 JSON Schema
shapeshifter targets [--json]                  # registered emitters (lvgl, html)
shapeshifter widgets [--kind chart] [--json]   # 46 LVGL v9.6.1 widgets & properties
shapeshifter styles [--prop transition] [--json] # supported style props, parts, states
shapeshifter icons [--set lucide] [--json]     # 6 icon sets (3 built-in + lucide/tabler/material)
```

### Scaffold a starter project

```sh
shapeshifter init app.json
shapeshifter init ui/dashboard.json --screen-id dashboard --title "Dashboard" --force
```

Writes a minimal, immediately-valid v1.0.0 UI document (with `themes`, `state`,
`style_classes`, `transition`, `slider`, `button`, icon, and shortcut). Refuses
to overwrite an existing file unless `--force` is passed.

### Validate

```sh
shapeshifter validate input.json
shapeshifter validate examples/filebadger/app.json --theme latte
shapeshifter validate input.json --format json --profile touch
```

Resolves relative pure-JSON `imports` at the CLI edge (rejecting cycles, path
traversal, and sibling conflicts), strictly parses the merged document (applying
the active named theme, expanding `components` across `screen`, `screens`, and
`overlays`, and resolving `$token` references), normalizes it into the
canonical `UiDocument` IR, and runs catalog-driven semantic and accessibility
validation.

- `--format text` (default): prints diagnostics to stderr.
- `--format json`: prints `{"ok": bool, "diagnostics": [...]}` to stdout.
- `--profile desktop | touch | embedded` (default `desktop`): controls target
  ergonomics checks (e.g., `small-touch-target` warnings under `touch`).
- `--theme <name>`: overrides the document's active named theme from `themes`.

Warnings (`missing-accessible-label`, `low-contrast`, `small-touch-target`) are
reported without failing the command; any error exits with code `1`.

### Convert

```sh
shapeshifter convert input.json --to lvgl -o out/
shapeshifter convert examples/filebadger/app.json --to html --theme latte -o out_html/
shapeshifter convert input.json --to lvgl -o out/ --format json --profile touch
```

Runs import resolution -> asset/font packing -> parse -> validate -> target
lookup -> capability check -> emission and writes deterministic output files
under the requested output directory:

- `lvgl`: `ui_lvgl.h`, `ui_lvgl.c` (plus `ui_icons.{h,c}` when icons are used,
  `ui_assets.{h,c}` when packed `assets` are referenced, and `ui_fonts.{h,c}`
  when packed TTF `fonts` are referenced)
- `html`: `index.html`, `styles.css`

Refuses to write outside `-o/--output`. With `--format json`, stdout emits
`{"ok": bool, "target": str, "files": [...], "diagnostics": [...]}`.

### Preview (native live C)

```sh
shapeshifter preview frontend/app.json --handlers frontend/handlers.c
shapeshifter preview examples/filebadger/app.json --theme latte
shapeshifter preview frontend/app.json --handlers frontend/handlers.c --build-only -o build/preview
```

Runs import resolution -> asset/font packing -> parse -> validate -> LVGL C
emission -> `gcc` compile/link against `vendor/lvgl` + SDL2, then launches the
native window. By default it watches the document's directory for JSON,
asset, font, and handler C changes with debounce, rebuilds incrementally, and
relaunches only after a successful build. Failed builds print diagnostics and
keep the last successful preview process running. `--handlers` may be repeated
and compiles user C callbacks as strong symbols over weak preview stubs.
`--build-only` compiles without launching or watching; `--no-watch` launches
once; `--size WxH` and `--theme <name>` override preview defaults.

`tools/preview.py` remains as a compatibility wrapper around the same builder.

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success (warnings allowed) |
| `1` | Validation, parsing, target lookup, capability, resource, or emission error |
| `2` | CLI usage error |
