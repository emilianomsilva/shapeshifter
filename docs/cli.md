# CLI reference

The only CLI command/entry point is **`shapeshifter`** (the Python distribution
is `shapeshifter-py`; imports use `shapeshifter_py`).

After `uv sync`, run commands with `uv run shapeshifter ...` or activate the
virtual environment and run `shapeshifter ...`.

## Commands

### Version

```sh
shapeshifter --version
```

Prints `shapeshifter <version>`.

### List targets

```sh
shapeshifter targets
shapeshifter targets --json
```

Text output is tab-separated (`id`, `language`, `status`, `description`).
`--json` emits:

```json
{
  "targets": [
    {
      "id": "lvgl",
      "language": "C",
      "description": "LVGL v9.6.1 C emitter",
      "status": "implemented"
    },
    {
      "id": "html",
      "language": "HTML/CSS",
      "description": "HTML5/CSS3 flexbox preview emitter",
      "status": "implemented"
    }
  ]
}
```

### Validate

```sh
shapeshifter validate input.json
shapeshifter validate examples/filebadger/app.json --theme latte
shapeshifter validate input.json --format json --profile touch
```

Resolves relative pure-JSON `imports` at the CLI edge (rejecting cycles, path
traversal, and sibling conflicts), strictly parses the merged document (applying
the active named theme, expanding components, and resolving `$token` references),
normalizes it into the canonical `UiDocument` IR, and runs catalog-driven
semantic and accessibility validation.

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

Runs import resolution -> parse -> validate -> target lookup -> capability check
-> emission and writes deterministic output files under the requested output
directory:

- `lvgl`: `ui_lvgl.h`, `ui_lvgl.c` (plus `ui_icons.{h,c}` when icons are used, `ui_assets.{h,c}` when packed `assets` are referenced, and `ui_fonts.{h,c}` when packed TTF `fonts` are referenced)
- `html`: `index.html`, `styles.css`

Refuses to write outside `-o/--output`. With `--format json`, stdout emits
`{"ok": bool, "target": str, "files": [...], "diagnostics": [...]}`.

### Preview (developer tool)

```sh
uv run python tools/preview.py examples/filebadger/app.json
uv run python tools/preview.py examples/filebadger/app.json --theme latte --build-only -o build/preview
```

Compiles the document (resolving any relative `imports` and optional `--theme`)
to LVGL v9.6.1 C, links against `vendor/lvgl` + SDL2, binds generated focus
groups to the keyboard input device (swapping automatically when navigating
between screens), and opens a live desktop window.

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success (warnings allowed) |
| `1` | Validation, parsing, target lookup, capability, or emission error |
| `2` | CLI usage error |
