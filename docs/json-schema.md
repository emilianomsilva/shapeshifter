# JSON schema plan

> Status: implemented. Strict Pydantic IR models live in
> `src/shapeshifter_py/ir/models.py`, catalog-driven validation lives in
> `src/shapeshifter_py/validation.py`, and the generated static JSON Schema
> lives at `schemas/ui_json_v1.schema.json` (regenerated via
> `tools/schema_gen.py`).

The JSON document is the authoring input. It is validated strictly and
normalized into the canonical `UiDocument` IR before any emitter runs. The old
Nim subset schema is replaced by a richer, LVGL v9.6.1 catalog-driven schema.
Because the format is greenfield, the initial full schema starts at version
`1.0.0`.

## Top-level document

```json
{
  "version": "1.0.0",
  "imports": ["themes/catppuccin.json", "screens/settings.json"],
  "icon_set": "outline",
  "theme": "mocha",
  "themes": {
    "mocha": { "bg_base": "#11111B", "fg_primary": "#CDD6F4" },
    "latte": { "bg_base": "#eff1f5", "fg_primary": "#4c4f69" }
  },
  "tokens": { "r_sm": 4 },
  "style_classes": {},
  "components": {},
  "screen": {
    "id": "main",
    "title": "Demo",
    "width": 800,
    "height": 600,
    "direction": "ltr",
    "background_color": "$bg_base",
    "root": {}
  },
  "screens": []
}
```

- `version` is required and validated exactly (`"1.0.0"`).
- `imports` (optional): relative pure-JSON modules resolved at the CLI/tool
  edge before parsing (`import-cycle`, `import-conflict`, `missing-import`,
  `invalid-import-path`). Parent keys override imported keys; sibling conflicts
  error with provenance.
- `icon_set` (optional): `"outline"` (default), `"solid"`, or `"rounded"`.
- `themes` and `theme` (optional): named pure-JSON token palettes selectable via
  `"theme"` or CLI `--theme <name>`. Explicit top-level `tokens` override the
  active theme's tokens.
- `state` (optional): typed reactive subjects (`int`, `string`, `bool`) bound
  via node `bind` (`text`, `value`, `checked`, `hidden_if`, `disabled_if`).
- `style_classes` (optional): reusable named style maps attached via node
  `classes`.
- `components` (optional): reusable pure-JSON component templates with
  `params` and `$param` substitution.
- `screen` (required inline or via import) and `screens` (optional list of
  additional screens for multi-page UIs).
- `overlays` (optional): top-layer modals/dialogs rendered on `lv_layer_top()`
  and triggered via `open_overlay` / `close_overlay`.
- `translations` and `default_language` (optional): multi-language string
  tables consumed by label `"t:<key>"` references.
- `assets` (optional): declared PNG/BMP image assets (`path` or `data_base64`,
  `format`: `"argb8888"` or `"rgb565"`) packed into `ui_assets.{h,c}` and HTML
  data URIs when referenced via `&symbol`.
- `fonts` (optional): declared TrueType (`.ttf`) fonts (`path` or
  `data_base64`, `size` in pixels, `strip_metadata`: `true` by default,
  optional `subset_chars` for pure-stdlib BMP glyph subsetting) packed into
  `ui_fonts.{h,c}` (`lv_tiny_ttf_create_data`) and HTML `@font-face` data URIs
  when referenced via `text_font: "&symbol"` (or `spangroup` span `font`).
- Unknown fields are rejected at every level.

## Every widget

Every widget node has a common envelope, including explicit coordinates:

```json
{
  "id": "volumeSlider",
  "kind": "slider",
  "position": { "x": 10, "y": 20, "z": 3 },
  "size": { "width": 160, "height": 12 },
  "properties": {
    "min": 0,
    "max": 100,
    "value": 55
  },
  "styles": {
    "main": {
      "default": { "bg_color": "#2563eb", "radius": 8 },
      "pressed": { "bg_color": "#1d4ed8" }
    },
    "indicator": {
      "default": { "bg_color": "#93c5fd" }
    }
  },
  "flags": ["clickable"],
  "states": ["focused"],
  "events": {
    "value_changed": "on_volume_changed"
  },
  "children": []
}
```

### Coordinates (`x`, `y`, `z`)

- `position.x`, `position.y`, and `position.z` are present in the schema for
  every widget node. Defaults are `0`.
- `x` and `y` are pixel offsets applied through the target emitter's position
  API.
- `z` is sibling stacking order:
  - higher values draw later/on top of lower values;
  - equal values preserve input child order;
  - the LVGL emitter translates `z` to sibling order API calls.
- Typed LVGL value expressions (for example percentages or `content`) are
  represented in the schema wherever LVGL accepts them for size/layout/style
  properties.

### Common fields

- `id`: optional in input; normalized to a strict identifier. Missing IDs use
  deterministic auto IDs (`node_0`, `node_1`, ...) that avoid explicit IDs.
- `kind`: discriminator matching an LVGL v9.6.1 widget catalog entry.
- `position`: `x`, `y`, `z`.
- `size` and constraints: width, height, min/max dimensions.
- `layout`: flex/grid/general layout, item placement, and scroll attributes.
- `classes`: list of `style_classes` names attached before inline styles.
- `icon` and `icon_color`: built-in icon glyph (`"name"` or `"set:name"`) and
  optional `#RRGGBB` tint.
- `input`: unified keyboard/mouse/touch/accessibility metadata (`focusable`,
  `tab_index`, `shortcut`, `accessible_label`, `role`).
- `navigate_to`: target screen ID for multi-page navigation.
- `screen_transition` (optional, requires `navigate_to`):
  `{"type": "<lv_screen_load_anim_t>", "duration_ms": 200, "delay_ms": 0, "auto_delete": true}`.
- `data` (optional): structured composite widget payloads for `animimg`,
  `buttonmatrix`, `calendar`, `canvas`, `chart` (including `x_start_point` and
  `cursors`), `dropdown` (`symbol`), `file_explorer`, `keyboard`, `line`,
  `list`, `menu`, `scale`, and `spangroup`.
- `properties`: typed per-widget attributes, validated against the catalog for
  that `kind`.
- `styles`: LVGL selectors grouped by part and state. Each style property is
  typed and validated against the LVGL style catalog, plus `text_font`
  (`xs..3xl` or `&extern_font`) and `transition`:
  `{"props": [...], "duration_ms": 150, "delay_ms": 0, "easing": "ease_out"}`.
- `flags`, `states`: LVGL base-object flags and states.
- `events`: event name -> C handler symbol name. The generated code references
  the handler; the JSON schema does not embed arbitrary C code.
- `children`: inline widget nodes only. String references are rejected.

### Widget scope

The catalog covers the full public LVGL v9.6.1 widget set, including optional
modules such as FFmpeg, GStreamer, Lottie, and 3D texture. Optional modules are
annotated with their required `LV_USE_*` capability and compile-time
requirement.

## Catalog-driven generation

A checked-in metadata catalog provides, per LVGL widget:

- creation function and valid parent context;
- public property names and setter call mapping;
- supported style parts and selectors;
- flags, states, and events;
- optional `LV_USE_*` module requirements.

From the catalog we generate:

1. Pydantic validation models or validators for widget properties.
2. The static JSON Schema file `schemas/ui_json_v1.schema.json`.
3. Emitter metadata used for capability checks and C calls.

A coverage test compares the catalog against public declarations in
`vendor/lvgl/` so missing widgets or setters fail the build.

## Validation and diagnostics

Strict Pydantic models reject unknown fields and invalid types. Semantic
validation additionally checks:

- unique identifiers across the tree;
- positive dimensions where required and valid LVGL ranges;
- kind-specific property applicability;
- tab/index/range constraints;
- tree depth limits;
- emitter capability gaps (for example, a future non-LVGL target that does not
  support an LVGL-specific property).

Diagnostics are structured as `severity[code] path: message`; any error stops
emission.
