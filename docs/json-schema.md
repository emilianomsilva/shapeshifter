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
- `components` (optional): reusable pure-JSON component templates with typed
  `params`, defaults, declared `slots`, and `$param` substitution (expanded
  statically while parsing; see below).
- `templates` (optional): runtime-instantiated dynamic widget templates emitted
  as C creation/update/render APIs (see below).
- `event_dispatch` (optional): external C dispatcher symbol used to generate
  per-handler shim functions automatically.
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
  optional `#RRGGBB` tint. `icon_size` optionally selects the rendered pixel
  size for framework icon fonts (default `14`, which also sets the default
  framework font size).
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


## Components: typed APIs, defaults, and slots

Components remain pure JSON expanded while parsing. The legacy form
`"params": ["label", "handler"]` still declares required untyped parameters.
The typed form declares a map of parameters with defaults and validation:

```json
{
  "components": {
    "Panel": {
      "params": {
        "title": {"type": "string", "default": "Untitled"},
        "tone": {"type": "enum", "values": ["neutral", "accent"], "default": "neutral"},
        "compact": {"type": "bool", "default": false}
      },
      "slots": {"body": {"required": true}, "footer": {}},
      "template": {
        "kind": "obj",
        "children": [
          {"kind": "label", "properties": {"text": "$title"}},
          {"kind": "obj", "children": [{"component_slot": "body"}]},
          {"component_slot": "footer", "children": [
            {"kind": "label", "properties": {"text": "default footer"}}
          ]}
        ]
      }
    }
  }
}
```

- Param types: `json` (default), `string`, `int`, `float`, `bool`, `color`,
  and `enum` (`values` is a non-empty list of unique strings).
- Omitting `default` makes a parameter required. `$param` substitution applies
  to whole string values; values containing `$token` or `${...}` are validated
  after expansion.
- Slots are declared in `slots` with optional `required: true`. A component
  template places a slot with a node containing `"component_slot": "<name>"`.
  Its optional `children` array supplies default content. Slot nodes cannot be
  the component root and each slot may be placed only once.
- Instances pass `props` and `slots` maps:

```json
{
  "component": "Panel",
  "props": {"title": "Files", "tone": "accent"},
  "slots": {"body": [{"kind": "label", "properties": {"text": "first body"}}]}
}
```

- Unknown/missing props, incompatible literal types, unknown slots, missing
  required slots, and duplicate or root slot placeholders are parse errors.

## Declarative state actions

Nodes may attach `actions` to mutate reactive state directly on any LVGL event.
This is the Shapeshifter equivalent of LVML's `<set_subject_event>` and avoids
hand-written callbacks for common UI interactions:

```json
{
  "kind": "button",
  "actions": [
    {"trigger": "clicked", "type": "set_state", "state": "active_page", "value": 2},
    {"trigger": "clicked", "type": "adjust_state", "state": "count", "delta": 1},
    {"trigger": "clicked", "type": "toggle_state", "state": "sidebar_open"}
  ]
}
```

- `trigger` defaults to `"clicked"` and accepts any LVML/LVGL event name from
  the catalog (for example `value_changed`, `pressed`, `long_pressed`).
- `set_state`: writes a literal matching the subject type (`int`, `float`,
  `bool`, `string`, `color`; pointer subjects are rejected). LVGL clamps numeric
  writes to the subject's `min`/`max`; string values must fit `buffer_size`.
- `adjust_state`: adds `delta` to an `int` or `float` subject. Int deltas must be
  in signed 32-bit magnitude; float deltas must be finite numbers.
- `toggle_state`: toggles a `bool` or `int` subject between 0 and 1.
- Multiple actions on the same trigger run in array order. Missing subjects,
  unknown event names, and type mismatches are validation errors. Actions work in
  screens, overlays, and runtime templates (they write global subjects; template
  placeholder values are not supported in actions).

## Runtime templates (dynamic UI)

Static `components` are expanded at parse time. To build data-driven views
(file rows, tabs, breadcrumbs, sidebar nodes, search results, menu rows) while
keeping every widget definition in JSON, use top-level `templates`:

```json
{
  "version": "1.0.0",
  "templates": {
    "file_row": {
      "params": {
        "name": {"type": "string"},
        "icon": {"type": "string"},
        "selected": {"type": "bool"}
      },
      "root": {
        "id": "row",
        "kind": "button",
        "states": ["${selected:checked}"],
        "icon": "${icon}",
        "events": {"clicked": "on_file_row_click"},
        "children": [
          {"id": "row_label", "kind": "label", "properties": {"text": "${name}"}}
        ]
      }
    }
  },
  "screen": {"id": "main", "root": {"id": "root", "kind": "obj"}}
}
```

- Param types: `string`, `int`, `float`, `bool`, `color`.
- Placeholder syntax:
  - `"${param}"` is allowed as the exact value of a single-value widget
    property (for example label `text`, textarea `text`) and in `icon` to pick
    a runtime icon name from the document's `icon_set`.
  - `"${param:flag_or_state}"` is allowed in `flags` and `states` arrays, for
    example `"${selected:checked}"` or `"${hidden:hidden}"`; the generated
    create/update functions toggle the LVGL flag/state from the boolean field.
- The LVGL emitter generates for each template:
  - `ui_template_<name>_params_t` (C fields matching param types);
  - `ui_template_<name>_t` (root/child widget handles, including runtime icon
    label handles);
  - `ui_template_<name>_create(parent, params, out)`;
  - `ui_template_<name>_update(item, params)`;
  - `ui_template_<name>_render(parent, items, count, out_items)` (clears parent
    and creates each item);
  - `ui_template_<name>_clear(parent)`;
  - `ui_template_<name>_lookup(item, "id")`.
- Imported JSON files can define templates; imports merge them like
  `components`/`style_classes`.
- Template restrictions (structured diagnostic): no screen navigation,
  overlays, trigger animations, or keyboard shortcuts inside templates. Styles
  do not accept placeholders; use conditional `states`/`flags` with styled
  selector states instead.

## Event dispatchers and runtime handles

- `event_dispatch`: when set to a C identifier, the LVGL emitter still declares
  the handlers referenced by JSON, but also emits their definitions in
  `ui_lvgl.c` forwarding `(handler_name, lv_event_t *)` to the named dispatcher.
  This lets Go/C frontends provide one dispatcher instead of hand-writing one C
  callback per JSON handler.
- Screens emit `ui_<screen>_t` with a `ui_create_screen_<screen>_ex(parent,
  handles)` entry point and `ui_<screen>_lookup(handles, id)`.
- Overlays emit `ui_overlay_<id>_t`, `ui_open_overlay_<id>_ex(handles)`,
  `ui_overlay_<id>_lookup(handles, id)`, and the usual open/close wrappers.
- Reactive state emits `ui_get_subject_by_name(const char *name)` in addition to
  typed `ui_get_subject_<name>()` accessors.
