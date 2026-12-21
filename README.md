# Shapeshifter

Shapeshifter is a catalog-driven UI compiler. It parses a strict JSON UI
document into a framework-neutral canonical IR, validates it, and generates
code through pluggable output emitters.

The first and current target is **LVGL v9.6.1 C**. The parser and canonical IR
are target-independent so additional framework and language emitters can be
added without changing the input format.

```text
JSON document (+ optional imports / themes)
    -> strict parser + normalizer
    -> canonical UI IR
    -> semantic validation (+ accessibility warnings)
    -> emitter capability check
    -> target emitter  [implemented: lvgl -> C, html -> HTML5/CSS3]
```

## Project status (v0.1.1)

The **v0.1.1** compiler pipeline is implemented for both **LVGL v9.6.1 C** and
**HTML5/CSS3 flexbox previews**:

- Canonical strict/frozen IR models (`src/shapeshifter_py/ir/`), pure-JSON
  multi-file `imports`, named `themes` (`--theme`), reusable `components`,
  `$token` resolution, strict JSON parser (`src/shapeshifter_py/parser/`), and
  catalog-driven semantic/accessibility validator
  (`src/shapeshifter_py/validation.py`).
- LVGL v9.6.1 metadata catalog (`src/shapeshifter_py/catalog/`) covering all
  **46/46** public widgets, **274/274** non-deprecated declarative setters
  (**222** scalar/composite + **52** `widgets_data`-covered), **138/138** real
  style properties (plus `enabled` toggle), and **101/173** `BASE_FUNCTIONS`
  (`44` property + `45` alias + `12` emitter).
- Reactive `state`/`bind` (`lv_subject_t` supporting `int`, `float`, `string`,
  `bool`, `color`, `pointer` + HTML `window.uiState`), all **13/13** widget
  `*_bind_*` APIs, `lv_obj_bind_style` / `lv_obj_bind_style_prop`, runtime
  theme switching (`ui_set_theme` + `window.uiSetTheme`), typed per-screen
  handle structs (`ui_<screen>_t`), `on_load`/event animations with all **8/8**
  `lv_anim_path_*` curves (including `cubic-bezier(...)`), `lv_layer_top()`
  `overlays`, `translations` (`LV_USE_TRANSLATION`), `ext_click_area` /
  `ext_draw_size`, and keyboard shortcuts.
- **6 icon font sets** (`src/shapeshifter_py/icons/`): 3 built-in zero-config
  1-bpp sets (`outline`, `solid`, `rounded` — 24 glyphs) plus **3 proper
  framework TrueType icon font sets** (`lucide` ISC, `tabler` MIT, `material`
  Apache-2.0 — 70 glyphs each, subsetted TTFs under `icons/fonts/`, rendered
  via `lv_tiny_ttf` in LVGL C and `@font-face` in HTML5/CSS3).
- Structured `node.data` builders for **21** composite widgets: `animimg`,
  `buttonmatrix`, `calendar`, `canvas` (declarative vector ops + `palette`),
  `chart` (series, `x_values`, `x_start_point`, `cursors`), `dropdown`
  (`symbol`), `file_explorer`, `gltf` (`environment`), `ime_pinyin` (`dict`),
  `keyboard`, `line`, `list`, `lottie` (`src_data`/`src_file`), `menu`,
  `msgbox`, `scale`, `spangroup`, `table` (`cell_user_data`), `tabview` (with
  `translation_tag` + `slot` children), `tileview` (with `slot` children), and
  `win`.
- 2D affine matrix `transform` (`lv_obj_set_transform` + `LV_USE_MATRIX` / CSS
  `transform`).
- Pure-stdlib PNG/BMP asset packing (`ui_assets.{h,c}` + HTML data URIs) and
  TrueType (`.ttf`) font embedding (`ui_fonts.{h,c}` via `lv_tiny_ttf` + CSS
  `@font-face`) with metadata stripping and BMP glyph subsetting
  (`subset_chars`).
- Generated static JSON Schema (`schemas/ui_json_v1.schema.json`, produced by
  `tools/schema_gen.py`), SDL2 live preview runner (`tools/preview.py`,
  auto-detecting usable display resolution and starting maximized with flex
  scaling), golden tests, and `gcc -std=c11 -Wall -Wextra -Werror` smoke checks
  against `vendor/lvgl/`.

## Quick start

Prerequisites:

- Python 3.12+
- [`uv`](https://docs.astral.sh/uv/)
- Git (to initialize the LVGL submodule after cloning)

```sh
git submodule update --init --recursive
uv sync
uv run shapeshifter --version
uv run shapeshifter targets
uv run shapeshifter validate examples/thermostat.json
uv run shapeshifter convert examples/thermostat.json --to lvgl -o build/thermostat
```

### Integrating generated C output

Each `convert --to lvgl` run writes deterministic C/H files:

- `ui_lvgl.h`: declares `ui_<screen_id>_t` handle structs,
  `ui_create_screen_<screen_id>[_ex]`, focus group getters, optional theme
  switching (`ui_theme_id_t`, `ui_set_theme`), reactive subject accessors
  (`ui_get_subject_*`), overlay/translation/shortcut helpers, and `extern`
  declarations for event handlers, unlisted image assets, unlisted fonts, and
  color-filter callbacks.
- `ui_lvgl.c`: emits `#if !defined(LV_USE_*) || !(LV_USE_*)` compile-time
  checks, static grid/transition/gradient/style/data descriptors, widget
  creation, dependency-ordered setters, styles, flags/states, observer bindings,
  event/navigation wiring, animations, and stable `z` sibling reordering.
- `ui_icons.{h,c}` (when built-in icons are used), `ui_assets.{h,c}` (when
  packed PNG/BMP `assets` are referenced), and `ui_fonts.{h,c}` (when packed
  `.ttf` `fonts` are referenced).

Use `--to html` to emit deterministic `index.html` and `styles.css` previews.

Development checks:

```sh
uv run ruff check .
uv run ruff format --check .
uv run mypy
uv run pytest
```

## Vendored LVGL

`vendor/lvgl/` is pinned to **LVGL v9.6.1** and kept as a reference for the
widget catalog, API coverage, schema generation, and compile smoke tests. It is
not a runtime dependency of the Python package. Do not edit files under
`vendor/lvgl/`; see `vendor/lvgl/LICENCE.txt` for its MIT license.

## Repository layout

```text
docs/                         Architecture, schema, emitter, CLI, and dev docs
examples/                     Sample UI JSON screens (dashboard, filebadger, settings, showcase, thermostat)
schemas/                      Generated static JSON Schema (ui_json_v1.schema.json)
src/shapeshifter_py/          Python package (import name shapeshifter_py)
  assets.py                   Pure-stdlib PNG/BMP packer (ui_assets.{h,c})
  catalog/                    Generated LVGL v9.6.1 catalog and accessors
  cli.py                      `shapeshifter` CLI entry point
  diagnostics.py              Structured diagnostics
  emitters/                   Static target registry, LVGL C & HTML/CSS emitters
  font_assets.py              Pure-stdlib TTF validator, stripper, BMP subsetter (ui_fonts.{h,c})
  fonts.py                    Semantic typography scale (xs..3xl + extern symbols)
  gradients.py                Multi-stop bg_grad validator & CSS formatter
  icons/                      Three built-in icon font sets (outline, solid, rounded)
  imports.py                  Pure-JSON multi-file import resolver (CLI edge loader)
  ir/                         Canonical UI IR and strict Pydantic models
  motion.py                   Animation descriptors, shortcut parser, i18n helper
  parser/                     Strict JSON parser, theme selector, component/token resolver
  pipeline.py                 Pure in-memory compilation pipeline
  style_extras.py             image_colorkey, color_filter_dsc, bitmap_mask_src, anim validators
  transitions.py              Shared easing curves & style transition descriptors
  validation.py               Catalog-driven semantic & accessibility validator
  widgets_data.py             Composite widget data validators (Waves B & E)
tests/                        pytest suite, goldens, schema and gcc smoke tests
tools/                        Catalog, icon, schema generators & SDL2 preview runner
vendor/lvgl/                  Pinned LVGL v9.6.1 reference checkout
```

## Documentation

- [Architecture](docs/architecture.md)
- [JSON schema plan](docs/json-schema.md)
- [LVGL emitter plan](docs/lvgl-emitter.md)
- [CLI reference](docs/cli.md)
- [Development guide](docs/development.md)
- [llms.txt](llms.txt) — concise agent-friendly index and authoring reference

## License

Shapeshifter is MIT-licensed. LVGL is distributed under its own MIT license in
`vendor/lvgl/LICENCE.txt`.
