# LVGL emitter plan

> Status: implemented (`src/shapeshifter_py/emitters/lvgl/`). The static target
> registry reports `lvgl` as `implemented` and dispatches to `emit_lvgl`.

## Target version

- **LVGL v9.6.1**, pinned in `vendor/lvgl/` (see `.gitmodules`).
- Generated C targets LVGL 9.6.1 public APIs.
- The vendored source is used for API inspection, catalog coverage tests, and
  compile smoke checks. It is not imported by the Python package at runtime.

## Catalog

The LVGL metadata catalog is the source of truth for the emitter. Each widget
entry describes:

- widget creation function (for example `lv_slider_create`);
- widget-specific properties and their setter calls;
- valid style parts and selector states;
- base-object properties shared by all widgets;
- flags, states, and event callbacks;
- optional `LV_USE_*` module requirements.

The catalog is checked against the vendored headers. Missing public widgets or
setters are coverage failures, not silently omitted functionality.

## Emission flow

1. Pipeline parses input into `UiDocument`.
2. Shared semantic validator checks the IR.
3. Emitter capabilities are checked against every widget kind and attribute
   used by the document.
4. Any unsupported construct produces an error diagnostic; emission stops.
5. The LVGL emitter renders deterministic files:
   - `ui_lvgl.h`
   - `ui_lvgl.c`
   - `ui_icons.h` and `ui_icons.c` (only when icons are used)
   - `ui_assets.h` and `ui_assets.c` (only when packed `assets` are referenced)
   - `ui_fonts.h` and `ui_fonts.c` (only when packed TTF `fonts` are referenced)

Each screen emits a typed widget-handle struct `ui_<screen_id>_t`,
`void ui_create_screen_<screen_id>_ex(lv_obj_t *parent, ui_<screen_id>_t *handles)`,
a backwards-compatible `void ui_create_screen_<screen_id>(lv_obj_t *parent)`
wrapper, and (when focusable widgets are present)
`lv_group_t *ui_get_focus_group_<screen_id>(void)`.

When `state` is defined, LVGL emits `ui_init_subjects(void)` and
`lv_subject_t *ui_get_subject_<name>(void)` using non-deprecated LVGL v9.6.1
`lv_subject_create` (`int`, `float`, `string`, `bool`, `color`, `pointer`),
all 13/13 widget `*_bind_*` APIs (`label`, `arc`, `bar`, `dropdown`, `roller`,
`slider`, `spinbox`, `image`, `scale` needles & sections, `spangroup` spans),
`lv_obj_bind_bool` / `lv_obj_bind_checked`, and `lv_obj_bind_style` /
`lv_obj_bind_style_prop` guarded by `LV_USE_OBSERVER` (and `LV_USE_FLOAT` for
float subjects). When 2+ named `themes` are bound in `style_classes` or
screen backgrounds, LVGL emits `ui_theme_id_t`, `ui_get_theme(void)`, and
`ui_set_theme(ui_theme_id_t)` updating static `lv_style_t` colors and calling
`lv_obj_report_style_change(NULL)`. Multi-stop `bg_grad` descriptors emit
static `lv_grad_dsc_t` objects initialized in `ui_init_styles()` with
`LV_GRADIENT_MAX_STOPS` and `LV_USE_DRAW_SW_COMPLEX_GRADIENTS` guards where
required.

## Mapping rules

### Viewport, layout, and button centering

- Screen wrappers always render at `lv_pct(100) x lv_pct(100)` with zero
  padding, border, radius, and scrollbars off. `shapeshifter preview`
  (`src/shapeshifter_py/preview.py`) dynamically detects the top usable display
  resolution (`SDL_GetDisplayUsableBounds` with `SDL_GetDesktopDisplayMode`
  fallback), starts maximized and resizable, and live-reloads on saves.
- Structural `obj` containers auto-reset box defaults (`bg_opa: 0`,
  `border_width: 0`, `radius: 0`, `pad_all: 0`, scrollbar off unless
  `layout.scroll` is set); explicit class styling of granular padding/border/
  radius/bg properties is preserved instead of being erased by the default
  reset. Semantic interactive widgets keep LVGL theme defaults.
- `button` widgets with children or icons default to horizontal flex with
  vertical and horizontal centering (`LV_FLEX_ALIGN_CENTER`, plus
  `pad_column: 6` when both icon and children are present unless styled
  otherwise). Explicit button `layout.flex` defaults omitted `cross_place` /
  `track_cross_place` to `"center"`.
- `position.x`, `position.y` map to LVGL position APIs.
- `position.z` maps to sibling stacking order (higher draws on top; ties
  preserve input order).
- Size, min/max constraints, alignments, flex/grid layout, padding, margin,
  and scroll behavior map through catalogued LVGL base/layout/style APIs.

### Styles, themes, fonts, and transitions

- Active named `themes` (and `--theme` overrides) resolve statically at compile
  time; `ui_lvgl.c` records `/* Theme: <name> */`.
- Shared `style_classes` emit static `lv_style_t` descriptors initialized lazily
  in `ui_init_styles()` and attached via `lv_obj_add_style`.
- Inline styles emit per LVGL part and selector state using style setters
  (for example `lv_obj_set_style_bg_color`, `lv_obj_set_style_radius`).
- `text_font` maps `xs..3xl` to `lv_font_montserrat_12..28` with `#error`
  guards, `ui_get_font_<sym>()` when `<sym>` is declared in top-level `fonts`
  (packed into `ui_fonts.{h,c}` using `lv_tiny_ttf_create_data` guarded by
  `LV_USE_TINY_TTF`), or `&<extern_symbol>`.
- Style `transition` descriptors emit deduplicated file-scope
  `static const lv_style_prop_t[]` and `static lv_style_transition_dsc_t`
  objects initialized in `ui_init_styles()` using `lv_anim_path_*` curves,
  expanding shorthands (`pad_all`, `transform_scale`, etc.) cleanly.
- The remaining 4 LVGL v9.6.1 style properties are handled via
  `src/shapeshifter_py/style_extras.py`: `image_colorkey` (`{low, high}` ->
  `static lv_image_colorkey_t`), `color_filter_dsc` (extern C
  `lv_color_filter_cb_t` symbol -> `static lv_color_filter_dsc_t`),
  `bitmap_mask_src` (`&asset_sym`), and `anim` (`static lv_anim_t`).
  `lv_obj_set_style_enabled` is an object-level toggle on an attached
  `lv_style_t *` rather than a style property (`lv_obj_style.h:185`).

### Navigation, widget properties, and state

- `navigate_to` wires `LV_EVENT_CLICKED` to a generated
  `ui_nav_to_<target>[_<anim>_<dur>_<delay>_<auto>]` callback. With
  `screen_transition`, it calls non-deprecated
  `lv_screen_load_anim(next, LV_SCREEN_LOAD_ANIM_*, duration_ms, delay_ms, auto_delete)`;
  without it, it calls `lv_screen_load(next)`.
- Structured widget `data` payloads emit static C arrays/styles and
  LVGL v9.6.1 builders for `animimg`, `buttonmatrix` (`map`/`ctrl_map`),
  `calendar` (`day_names`/`highlighted_dates`), `canvas` (`fill`/`palette`/vector
  `ops`), `chart` (`series` with optional `x_values`/`x_start_point`,
  `cursors`), `dropdown` (`symbol`), `file_explorer`, `ime_pinyin` (`dict`),
  `keyboard` (`map`/`ctrl_map`), `line` (`points`), `list` (`items`),
  `lottie` (`src_data`/`src_file`), `menu`
  (`pages`/`mode_header`/`mode_root_back_button`), `msgbox`
  (`title`/`text`/`close_button`/`header_buttons`/`footer_buttons`), `scale`
  (`sections`/`text_src` using non-deprecated `lv_scale_set_section_style_*`),
  `spangroup` (`spans`), `tabview` (`tabs`/`active`, including
  `translation_tag`), `tileview` (`tiles`/`active`), and `win`
  (`title`/`buttons`). Note: LVGL v9.6.1 itself marks `lv_list`, `lv_menu`, and
  `lv_win` as deprecated in favor of flex columns and base-widget navigation;
  all non-deprecated builders compile cleanly under `-Werror`.
- Per-widget properties use dependency-ordered catalog setter mappings, with
  simultaneous `(min_value, max_value)` merged into `set_range(...)` and
  `node_ref` setters deferred to pass 2.
- Flags and states prefer LVGL v9.6.1 dedicated setters
  (`lv_obj_set_<flag>(obj, true)` / `lv_obj_set_<state>(obj, true)`) to avoid
  deprecated `lv_obj_add_flag` / `lv_obj_add_state` warnings.
- Node `animations` and style `anim` support all 8/8 LVGL v9.6.1
  `lv_anim_path_*` curves (including `cubic-bezier(x1, y1, x2, y2)` via
  `lv_anim_path_custom_bezier3` / `lv_anim_set_bezier3_param`), strict C11
  `ui_anim_exec_<prop>` helpers, `lv_anim_timeline_t` playback for `on_load`,
  and event callbacks for `on_hover`/`on_click`/`on_focus` (using
  non-deprecated `lv_anim_set_reverse_duration`).
- Child nodes with `slot` attach directly to declared `tabview.data.tabs[].id`
  or `tileview.data.tiles[].id` sub-containers.
- `ext_click_area` and `ext_draw_size` map to `lv_obj_set_ext_click_area` and
  `lv_obj_set_ext_draw_size`.
- `transform` emits `lv_matrix_t` (`identity`/`translate`/`rotate`/`skew`/
  `scale`) and `lv_obj_set_transform`, guarded by `LV_USE_MATRIX` and
  `LV_USE_FLOAT`.
- Base `lv_obj_*` configuration fields (`name`, `obj_id`, `user_data`,
  `user_flags`, `remove_style_all`, `remove_theme`, `initial_scroll`,
  `scroll_to_view`, `fade_in`, `fade_out`, `delete_cb`, `external_data`) map
  to their direct LVGL v9.6.1 APIs with `LV_USE_OBJ_NAME`, `LV_USE_OBJ_ID`, and
  `LV_USE_EXT_DATA` compile-time guards.
- Built-in icon sets (`outline`, `solid`, `rounded`) emit static 1-bpp
  `lv_font_t` descriptors at 14 px by default, with additional per-size getters
  generated for `icon_size`; framework icon font sets (`lucide` 112 glyphs,
  `tabler` and `material` 70 glyphs each) embed subsetted TTFs via
  `lv_tiny_ttf_create_data`
  guarded by `LV_USE_TINY_TTF`.
- Overlay grid/data descriptors are emitted before the open functions that
  reference them (allowing grid layouts inside JSON overlays).
- Top-level `overlays` emit `ui_overlay_<id>_t`, `ui_open_overlay_<id>_ex(handles)`,
  `ui_open_overlay_<id>()`, `ui_close_overlay_<id>()`, and
  `ui_overlay_<id>_lookup(handles, id)` on `lv_layer_top()` with
  `LV_EVENT_DELETE` pointer safety.
- Runtime `templates` emit typed param/handle structs and
  `ui_template_<name>_create` / `_update` / `_render` / `_clear` / `_lookup`
  functions from JSON node trees. Placeholder properties are re-applied by the
  generated update function, runtime icons use a generated name→glyph lookup,
  and conditional `${param:flag_or_state}` entries toggle flags/states.
- Top-level `event_dispatch` emits handler definitions that forward to the
  named C dispatcher (`void fn(char *handler, lv_event_t *e)`) instead of
  requiring one hand-written C function per handler.
- Nodes with declarative `actions` emit static event callbacks that write state
  subjects (`lv_subject_set_int` / `set_float` / `set_string` / `set_color` or
  read-modify-write toggle/adjust). Actions are grouped per trigger and
  registered alongside explicit event handlers; a `clicked` action also supplies
  the node's keyboard-shortcut target when no handler/navigation action does.
- Screens emit `ui_<screen>_lookup(handles, id)`; reactive `state` emits
  `ui_get_subject_by_name(const char *name)`.
- Top-level `translations` emit `ui_init_translations()`, `ui_set_language()`,
  and `lv_label_set_translation_tag()` guarded by `LV_USE_TRANSLATION`; the
  static table is emitted tag-major to match LVGL's lookup indexing.
- Nodes with parseable `input.shortcut` and a wired action emit `ui_mod_t` and
  `bool ui_handle_shortcut(uint32_t key, uint8_t mods)`.
- Event mappings reference external C handler symbols by name; arbitrary C code
  is not embedded in JSON.
- Required `LV_USE_*` and `LV_FONT_MONTSERRAT_*` flags are guarded with
  `#if !defined(...) || !(...)` `#error` checks.

## Determinism and verification

- Stable child traversal and field ordering; fixed newline handling.
- Golden tests compare generated `.h`/`.c` files byte-for-byte.
- Compile smoke tests build representative generated C against the vendored
  LVGL v9.6.1 headers where practical.
- Capability tests construct documents using unsupported attributes and verify
  explicit diagnostics instead of dropped output.

## Adding another target later

Other frameworks/languages get their own package under
`src/shapeshifter_py/emitters/<id>/` and static registry entry. They consume the
same canonical `UiDocument`; parser and JSON schema remain unchanged. Each
emitter declares its supported subset and reports capability errors for
anything it cannot represent.
