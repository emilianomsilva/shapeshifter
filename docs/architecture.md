# Architecture

## Purpose

Shapeshifter compiles a strict JSON UI document into native UI code through a
canonical, framework-neutral intermediate representation (IR). The first
emitter targets LVGL v9.6.1 C; future emitters can target other frameworks or
languages while consuming the same IR.

```text
JSON input
    |
    v
strict parser + normalizer
    |
    v
UiDocument (canonical IR)
    |
    v
semantic validator
    |
    v
emitter capability check
    |
    v
target emitter  [lvgl -> C, html -> HTML5/CSS3]
```

Parsers never know about LVGL. Emitters never parse JSON. The CLI is the only
layer that touches the filesystem.

## Native preview edge

The compiler layers stay pure. `src/shapeshifter_py/preview.py` is the CLI/tool
edge for native live preview: it resolves imports, packs assets/fonts, calls
the compiler pipeline, generates the SDL2 bootstrap plus weak handler stubs,
compiles/links with `gcc` against `vendor/lvgl` and SDL2, and watches the
project directory with `watchfiles`. Successful rebuilds relaunch the window;
failed builds keep the last good process alive and print diagnostics.
`shapeshifter preview` is the first-class CLI command; `tools/preview.py` is a
compatibility wrapper.

`frontend/` is the self-hosted renderer UI authored entirely in Shapeshifter
JSON (plus `handlers.c` for its dispatch boundary). It is compiled through the
LVGL emitter like any other document and is the repository's visual regression
target for the reference Qt frontend's themes, spacing, and icons.

## Layers and modules

| Area | Location | Responsibility |
| --- | --- | --- |
| Canonical IR | `src/shapeshifter_py/ir/` | Strict framework-neutral document, screen, node, style, and position models |
| Diagnostics | `src/shapeshifter_py/diagnostics.py` | Structured errors/warnings with code, path, and message |
| LVGL catalog | `src/shapeshifter_py/catalog/` | One metadata source for LVGL v9.6.1 widgets, properties, styles, flags, states, events, and optional-module requirements |
| Parser | `src/shapeshifter_py/parser/` | Strict JSON decoding, normalization, defaulting, auto IDs, and validation |
| Emitters | `src/shapeshifter_py/emitters/` | Output target metadata, static registry, capability declarations, and code renderers |
| Pipeline | `src/shapeshifter_py/pipeline.py` | Parse -> validate -> capability check -> emit orchestration |
| CLI | `src/shapeshifter_py/cli.py` | Argument parsing, file I/O, diagnostic display, exit codes |
| Native preview | `src/shapeshifter_py/preview.py` | Build/link/relaunch SDL2 preview process, watcher, handler override stubs |
| Renderer UI | `frontend/` | Self-hosted Shapeshifter JSON UI, themes, Qt/Lucide icon masks, fonts, and C dispatch |

## Design invariants

1. **One canonical IR hub.** Frontends normalize input into `UiDocument`.
   Emitters consume only `UiDocument` and shared IR types.
2. **Catalog-driven LVGL support.** The LVGL v9.6.1 metadata catalog is the
   single source of truth for widget creation, properties, setters, style
   parts/states, flags, events, and optional module requirements. The JSON
   schema, Pydantic validation, emitter calls, and docs are derived from or
   checked against that catalog.
3. **Full LVGL scope.** The target is the complete public LVGL v9.6.1 widget
   set, including optional modules, plus the base object API. Coverage tests
   compare the catalog against the vendored LVGL headers so gaps fail CI.
4. **No silent drops.** Unknown fields, invalid values, unsupported widget
   kinds, and emitter capability gaps produce structured error diagnostics.
5. **Target-independent parsing.** Positioning, geometry, widget properties,
   and styles are normalized into the canonical IR. Target-specific mappings
   live only in emitters.
6. **Deterministic output.** The same input and emitter version produce
   byte-identical generated files.
7. **Static composition.** Output targets are registered statically in
   `emitters/registry.py`; there is no runtime plugin discovery.
8. **Pure compilation layers.** Parser, validator, catalog, and emitters operate
   on in-memory data. Filesystem access belongs to the CLI/pipeline boundary.

## Coordinates and stacking

Every widget node exposes `x`, `y`, and `z` coordinates through `UiPosition`.
`x` and `y` are pixel offsets; LVGL alignment and layout properties remain
available through the layout/widget attributes. `z` is the sibling stacking
order: larger values draw later/on top, and ties preserve input order. LVGL has
no CSS-style `z-index`, so the LVGL emitter translates `z` into sibling order
API calls.

## Adding a target emitter

1. Implement an emitter package under `src/shapeshifter_py/emitters/<id>/`.
2. Declare accurate capabilities: supported widget kinds, properties, styles,
   and features.
3. Register the target statically in `emitters/registry.py`.
4. Add fixtures, golden outputs, capability-failure tests, and docs.
5. Update the CLI target listing if needed.

No parser or input-schema changes should be required for a new output target.
