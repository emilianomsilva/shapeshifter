# Development guide

## Prerequisites

- Python 3.12+
- [`uv`](https://docs.astral.sh/uv/)
- Git (for the pinned `vendor/lvgl` submodule)
- For native live preview: `gcc`, `pkg-config`, and SDL2 development headers
  (`libsdl2-dev`); `watchfiles` is installed by `uv sync`

## Setup

```sh
git submodule update --init --recursive
uv sync
```

`uv sync` creates `.venv/`, installs the package in editable mode, and installs
the development dependency group. Use `uv run ...` for all commands so the
locked environment is always used.

## Quality checks

```sh
uv run ruff check .
uv run ruff format --check .
uv run mypy
uv run pytest
```

A full local gate:

```sh
uv run ruff check . && \
  uv run ruff format --check . && \
  uv run mypy && \
  uv run pytest
```

## Native preview development

Use the CLI while editing a UI or the self-hosted renderer under `frontend/`:

```sh
uv run shapeshifter preview frontend/app.json \
  --handlers frontend/handlers.c
```

- The command watches the input document's directory for JSON, assets, fonts,
  and C/H changes; it debounces saves, rebuilds incrementally, and relaunches
  only after a successful build.
- Preview output/cache lives under `build/` (ignored). `--build-only` compiles
  without launching; `--no-watch` launches once; `--handlers` is repeatable.
- Custom handler sources are compiled as strong symbols over generated weak
  stubs, so partial handler implementations still compile and log.
- `tools/preview.py` remains as a compatibility wrapper around the same builder.
  `frontend/README.md` documents the renderer UI layout and its Qt-matched
  palette, spacing, and icon assets.

## Package management with uv

- Add a runtime dependency: `uv add <package>`
- Add a development dependency: `uv add --dev <package>`
- Update the lockfile: `uv lock`
- Sync the environment: `uv sync`
- Run the CLI: `uv run shapeshifter ...`

`uv.lock` is part of the repository. Do not create `requirements.txt` or
parallel package-manager files. Do not install project dependencies with
`pip` directly.

## Vendored LVGL

- Location: `vendor/lvgl/`
- Pinned version: **v9.6.1**
- Registration: `.gitmodules` (path `vendor/lvgl`, URL
  `https://github.com/lvgl/lvgl.git`)
- License: MIT; see `vendor/lvgl/LICENCE.txt`

Treat `vendor/lvgl/` as read-only reference source. The LVGL catalog and
coverage tests read it; the Python package does not import or require it at
runtime. Updating LVGL requires a deliberate version bump, catalog/schema
updates, regenerated goldens, and doc updates.

If the submodule directory is absent after cloning:

```sh
git submodule update --init --recursive
```

To verify the local pin:

```sh
git -C vendor/lvgl describe --tags --exact-match
# v9.6.1
```

## Code conventions

- Python 3.12+ syntax with full type annotations in `src/`.
- Pydantic v2 strict models for contracts; unknown fields are errors.
- Parser, validator, catalog, and emitters stay pure/in-memory; file I/O lives
  at the CLI/pipeline edge.
- Keep deterministic output ordering; never summarize or drop unsupported
  constructs silently.
- Add or update tests, docs, and schemas together with behavior changes.
- Keep the public CLI name `shapeshifter` only.
