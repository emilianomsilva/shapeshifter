# Contributor and Agent Guide

This repository is the Python rewrite of Shapeshifter: a catalog-driven UI
compiler whose first target is LVGL v9.6.1 C.

## User decisions and constraints

1. **Use `uv` for package management.** `pyproject.toml` and `uv.lock` are the
   source of truth. Use `uv add`, `uv add --dev`, `uv lock`, `uv sync`, and
   `uv run ...`. Do not add `requirements.txt` or parallel package-manager
   files.
2. **CLI name is `shapeshifter` only.** The Python distribution is
   `shapeshifter-py`; the import package is `shapeshifter_py`.
3. **LVGL v9.6.1 stays pinned at `vendor/lvgl/`.** It is a read-only reference
   checkout/submodule used for API consultation, catalog coverage checks, and
   compile smoke tests. Never edit files inside `vendor/lvgl/`.
4. **No git commits unless the owner explicitly requests one.** Do not create
   commits or rewrite history on your own initiative.
5. Do not reintroduce the removed Nim code, old prototype archive, or separate
   UI application.

## Architecture rules

1. **Canonical IR is the hub.** Parsers normalize input into `UiDocument` under
   `src/shapeshifter_py/ir/`. Emitters consume only canonical IR. A parser must
   never know about LVGL or another output target.
2. **The LVGL catalog is the emitter/schema source of truth.** Widgets,
   creation functions, properties, setter mappings, style parts/states, flags,
   states, events, and optional `LV_USE_*` requirements belong in the catalog.
   The JSON schema, validation, and emitter derive from or are tested against
   it.
3. **Full LVGL v9.6.1 scope.** The target includes the complete public LVGL
   v9.6.1 widget set (plus base object APIs), with coverage tests compared
   against vendored headers. Do not shrink back to the old 19-kind subset.
4. **Coordinates include `x`, `y`, `z` on every node.** `z` is sibling stacking
   order (higher draws later/on top; ties preserve input order), mapped to
   LVGL sibling-order APIs in the emitter.
5. **No silent drops.** Reject unknown fields, invalid values, unsupported
   kinds/features, and emitter capability gaps with structured diagnostics.
   Frontends are strict.
6. **Deterministic output.** Same input + emitter version => byte-identical
   files. Use stable traversal/order and golden tests.
7. **Static target registry.** Register emitters statically in
   `src/shapeshifter_py/emitters/registry.py`; no runtime plugin discovery.
8. **Keep compilation layers pure.** Parser, validator, catalog, and emitters
   work on in-memory values. Filesystem and process I/O belongs at the
   CLI/pipeline edge.
9. **Events are handler references, not embedded C.** JSON event attributes
   name external C handler symbols; do not add arbitrary C injection to the
   schema.
10. **Update docs, schemas, catalog, tests, and goldens together.** Do not let
    docs claim implemented status for scaffold placeholders.

## Current stage

The full initial compiler pipeline targeting LVGL v9.6.1 C is implemented:

- Canonical strict/frozen IR models under `src/shapeshifter_py/ir/`.
- Generated LVGL v9.6.1 catalog (`src/shapeshifter_py/catalog/`) produced by
  `tools/lvgl_catalog_gen.py`, covering all 46 public widgets (plus base
  object APIs) and 139 style properties, checked against `vendor/lvgl/`.
- Generated static JSON Schema at `schemas/ui_json_v1.schema.json` (produced by
  `tools/schema_gen.py`).
- Strict JSON parser (`src/shapeshifter_py/parser/`), catalog-driven semantic
  validator (`src/shapeshifter_py/validation.py`), LVGL capability checker
  (`src/shapeshifter_py/emitters/lvgl/capabilities.py`), and deterministic LVGL
  C emitter (`src/shapeshifter_py/emitters/lvgl/emitter.py`).
- Pure in-memory pipeline (`src/shapeshifter_py/pipeline.py`) wired to the
  static registry (`src/shapeshifter_py/emitters/registry.py`) and the
  `shapeshifter targets`, `shapeshifter validate`, `shapeshifter convert`, and
  `shapeshifter preview` CLI commands.
- Native LVGL/SDL2 live preview (`src/shapeshifter_py/preview.py`): incremental
  C rebuild/relink, weak handler stubs overridden by `--handlers`, file watcher
  (`watchfiles`), last-good window on failed builds, and graceful shutdown.
- Self-hosted renderer UI in `frontend/` authored in Shapeshifter JSON and
  compiled by the LVGL emitter; its styles, eight palettes, DejaVu fonts, exact
  Qt/Lucide icon masks, and `handlers.c` theme dispatcher match the reference
  Qt frontend.
- Golden tests (`tests/goldens/`), `gcc -fsyntax-only` compile smoke tests
  against `vendor/lvgl/` headers, preview controller tests, and frontend
  validation/compile tests.

## Required checks before reporting done

```sh
uv run ruff check .
uv run ruff format --check .
uv run mypy
uv run pytest
```

Keep the working tree free of generated caches and temporary build output
(`.venv/`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `build/`, `dist/`
are ignored).
