"""Generate the checked-in LVGL v9.6.1 metadata catalog.

Usage::

    uv run python tools/lvgl_catalog_gen.py

The output is deterministic and committed as pure Python data under
``src/shapeshifter_py/catalog/_generated.py``. The scanner reads only public
headers from the pinned ``vendor/lvgl`` checkout.
"""

from __future__ import annotations

import pprint
import re
import sys
from pathlib import Path
from typing import Any

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import lvgl_scan  # noqa: E402

LVGL_VERSION = "9.6.1"
ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "src/shapeshifter_py/catalog/_generated.py"

INT_TYPES: dict[str, tuple[int, int]] = {
    "int8_t": (-128, 127),
    "uint8_t": (0, 255),
    "int16_t": (-32768, 32767),
    "uint16_t": (0, 65535),
    "int32_t": (-2147483648, 2147483647),
    "uint32_t": (0, 4294967295),
    "int64_t": (-9223372036854775808, 9223372036854775807),
    "uint64_t": (0, 18446744073709551615),
    "size_t": (0, 4294967295),
    "int": (-2147483648, 2147483647),
    "unsigned int": (0, 4294967295),
    "unsigned": (0, 4294967295),
    "short": (-32768, 32767),
    "unsigned short": (0, 65535),
    "long": (-2147483648, 2147483647),
    "unsigned long": (0, 4294967295),
}

SIZE_EXPR_STYLE_PROPS = {
    "width",
    "height",
    "min_width",
    "max_width",
    "min_height",
    "max_height",
    "length",
    "x",
    "y",
    "translate_x",
    "translate_y",
    "translate_radial",
    "transform_width",
    "transform_height",
    "transform_scale_x",
    "transform_scale_y",
    "transform_rotation",
    "transform_pivot_x",
    "transform_pivot_y",
    "transform_skew_x",
    "transform_skew_y",
    "pad_top",
    "pad_bottom",
    "pad_left",
    "pad_right",
    "pad_row",
    "pad_column",
    "pad_all",
    "pad_hor",
    "pad_ver",
    "pad_gap",
    "margin_top",
    "margin_bottom",
    "margin_left",
    "margin_right",
    "margin_all",
    "margin_hor",
    "margin_ver",
    "outline_pad",
    "shadow_width",
    "shadow_offset_x",
    "shadow_offset_y",
    "shadow_spread",
    "border_width",
    "outline_width",
    "line_width",
    "arc_width",
    "blur_radius",
    "drop_shadow_radius",
    "drop_shadow_offset_x",
    "drop_shadow_offset_y",
}

STYLE_UNSUPPORTED_REASONS = {
    "bg_grad": "gradient descriptor pointers are not representable as typed JSON values",
    "image_colorkey": "image colorkey descriptors are opaque structured resources",
    "text_font": "font resources are external C pointers, not typed JSON values",
    "color_filter_dsc": "color filter descriptors require C callback structures",
    "anim": "animation descriptors require runtime C structures",
    "transition": "transition descriptors require runtime C structures",
    "grid_column_dsc_array": (
        "grid track descriptors must be emitted from layout.grid to static storage"
    ),
    "grid_row_dsc_array": (
        "grid track descriptors must be emitted from layout.grid to static storage"
    ),
    "bitmap_mask_src": "bitmap mask resources are opaque external pointers",
    "enabled": "toggles an external lv_style_t object and is not a typed style property",
}

STYLE_SUPPORTED_ASSET_PROPS = {"bg_image_src", "arc_image_src", "bitmap_map_src"}

STYLE_HANDLED_VIA: dict[str, str] = {
    "anim": "style_extras",
    "bg_grad": "emitter",
    "bitmap_mask_src": "style_extras",
    "color_filter_dsc": "style_extras",
    "grid_column_dsc_array": "layout.grid",
    "grid_row_dsc_array": "layout.grid",
    "image_colorkey": "style_extras",
    "text_font": "emitter",
    "transition": "style_extras",
}

WIDGET_DATA_HANDLED_SETTERS: dict[str, str] = {
    "animimg.src": "widgets_data",
    "animimg.src_reverse": "widgets_data",
    "buttonmatrix.ctrl_map": "widgets_data",
    "buttonmatrix.map": "widgets_data",
    "calendar.day_names": "widgets_data",
    "calendar.highlighted_dates": "widgets_data",
    "canvas.buffer": "widgets_data",
    "canvas.draw_buf": "widgets_data",
    "canvas.palette": "widgets_data",
    "chart.all_values": "widgets_data",
    "chart.cursor_point": "widgets_data",
    "chart.cursor_pos": "widgets_data",
    "chart.cursor_pos_x": "widgets_data",
    "chart.cursor_pos_y": "widgets_data",
    "chart.next_value": "widgets_data",
    "chart.next_value2": "widgets_data",
    "chart.series_color": "widgets_data",
    "chart.series_ext_x_array": "widgets_data",
    "chart.series_ext_y_array": "widgets_data",
    "chart.series_value_by_id": "widgets_data",
    "chart.series_value_by_id2": "widgets_data",
    "chart.series_values": "widgets_data",
    "chart.series_values2": "widgets_data",
    "chart.x_start_point": "widgets_data",
    "dropdown.symbol": "widgets_data",
    "file_explorer.quick_access_path": "widgets_data",
    "file_explorer.sort": "widgets_data",
    "gltf.environment": "widgets_data",
    "ime_pinyin.dict": "widgets_data",
    "keyboard.map": "widgets_data",
    "line.points": "widgets_data",
    "line.points_mutable": "widgets_data",
    "list.button_text": "widgets_data",
    "lottie.buffer": "widgets_data",
    "lottie.draw_buf": "widgets_data",
    "lottie.src_data": "widgets_data",
    "menu.load_page_event": "widgets_data",
    "menu.mode_header": "widgets_data",
    "menu.mode_root_back_button": "widgets_data",
    "menu.page": "widgets_data",
    "menu.page_title": "widgets_data",
    "scale.section_max_value": "widgets_data",
    "scale.section_min_value": "widgets_data",
    "scale.section_range": "widgets_data",
    "scale.section_style_indicator": "widgets_data",
    "scale.section_style_items": "widgets_data",
    "scale.section_style_main": "widgets_data",
    "scale.text_src": "widgets_data",
    "spangroup.span_style": "widgets_data",
    "spangroup.span_text": "widgets_data",
    "spangroup.span_text_static": "widgets_data",
    "table.cell_user_data": "widgets_data",
}

WIDGET_EXPLICIT_CREATORS: dict[str, str] = {
    "calendar_header_arrow": "lv_calendar_add_header_arrow",
    "calendar_header_dropdown": "lv_calendar_add_header_dropdown",
    "ffmpeg_player": "lv_ffmpeg_player_create",
    "rlottie": "lv_rlottie_create_from_file",
}

WIDGET_HEADER_SPECIFIC_KIND: dict[str, str] = {
    "lv_calendar_chinese.h": "calendar",
}

PROPERTY_ALIASES: dict[str, tuple[str, ...]] = {
    "min_value": ("min",),
    "max_value": ("max",),
}

BASE_HEADERS = (
    "core/lv_obj.h",
    "core/lv_obj_pos.h",
    "core/lv_obj_scroll.h",
    "core/lv_obj_style.h",
    "core/lv_obj_tree.h",
    "core/lv_obj_event.h",
    "core/lv_obj_draw.h",
    "core/lv_obj_class.h",
    "core/lv_obj_property.h",
    "layouts/lv_flex.h",
    "layouts/lv_grid.h",
    "layouts/lv_layout.h",
)

BASE_UNSUPPORTED_REASONS = {
    "lv_obj_add_delete_cb": "delete callbacks require external C function pointers",
    "lv_obj_remove_delete_cb": "delete descriptors are runtime C handles",
    "lv_obj_add_screen_load_event": "screen transition events require runtime screen handles",
    "lv_obj_add_screen_create_event": (
        "screen creation callbacks require external C function pointers"
    ),
    "lv_obj_add_play_timeline_event": "animation timelines require runtime C objects",
    "lv_obj_set_user_data": "user data pointers are opaque runtime C values",
    "lv_obj_set_user_flag": "raw user flag bit indices are not typed named flags",
    "lv_obj_null_on_delete": "pointer-nulling helper requires an external pointer slot",
    "lv_obj_check_type": "type query helper operates on class pointers",
    "lv_obj_find_by_id": "deprecated id lookup helper",
    "lv_obj_assign_id": "internal id assignment helper",
    "lv_obj_free_id": "internal id cleanup helper",
    "lv_obj_id_compare": "internal id comparison helper",
    "lv_obj_stringify_id": "internal id formatting helper",
    "lv_objid_builtin_destroy": "internal id cleanup helper",
    "lv_obj_set_id": "object id pointers are opaque runtime values; use node id",
    "lv_obj_set_external_data": "external data and free callbacks require C pointers",
    "lv_obj_reset_transform": "matrix transform reset helper; transforms are unsupported",
    "lv_obj_move_children_by": "imperative geometry mutation helper",
    "lv_obj_transform_point": "point transform helper operates on C point structs",
    "lv_obj_transform_point_array": "point array transform helper requires external C storage",
    "lv_obj_invalidate_area": "draw invalidation helper acts on C area structs",
    "lv_obj_invalidate": "imperative draw invalidation helper",
    "lv_obj_hit_test": "hit-test helper requires a C point structure",
    "lv_clamp_width": "pure geometry helper function, not a widget setter",
    "lv_clamp_height": "pure geometry helper function, not a widget setter",
    "lv_obj_calc_dynamic_width": "layout calculation helper",
    "lv_obj_calc_dynamic_height": "layout calculation helper",
    "lv_obj_refr_size": "imperative layout refresh helper",
    "lv_obj_refresh_self_size": "imperative layout refresh helper",
    "lv_obj_refr_pos": "imperative layout refresh helper",
    "lv_obj_mark_layout_as_dirty": "imperative layout refresh helper",
    "lv_obj_update_layout": "imperative layout refresh helper",
    "lv_obj_scroll_by": "imperative scroll action",
    "lv_obj_scroll_by_bounded": "imperative scroll action",
    "lv_obj_scroll_to": "imperative scroll action",
    "lv_obj_scroll_to_x": "imperative scroll action",
    "lv_obj_scroll_to_y": "imperative scroll action",
    "lv_obj_scroll_to_view": "imperative scroll action",
    "lv_obj_scroll_to_view_recursive": "imperative scroll action",
    "lv_obj_stop_scroll_anim": "imperative animation control helper",
    "lv_obj_update_snap": "imperative scroll snap helper",
    "lv_obj_scrollbar_invalidate": "imperative draw invalidation helper",
    "lv_obj_readjust_scroll": "imperative scroll helper",
    "lv_obj_delete": "runtime tree mutation helper",
    "lv_obj_clean": "runtime tree mutation helper",
    "lv_obj_delete_delayed": "runtime tree mutation helper",
    "lv_obj_delete_anim_completed_cb": "internal animation callback helper",
    "lv_obj_delete_async": "runtime tree mutation helper",
    "lv_obj_set_parent": "runtime tree reparenting helper",
    "lv_obj_swap": "runtime tree mutation helper",
    "lv_obj_move_to_index": "sibling reorder is emitted automatically from position.z",
    "lv_obj_set_name_static": "runtime object name pointer storage is not part of the IR",
    "lv_obj_find_by_name": "runtime lookup helper",
    "lv_obj_tree_walk": "tree traversal callback helper requires C function pointer",
    "lv_obj_dump_tree": "debug logging helper",
    "lv_obj_send_event": "runtime event dispatch helper",
    "lv_obj_event_base": "event bubbling helper for custom classes",
    "lv_obj_remove_event": "runtime event callback management helper",
    "lv_obj_remove_event_dsc": "runtime event callback management helper",
    "lv_obj_remove_event_cb": "runtime event callback management helper",
    "lv_obj_remove_event_cb_with_user_data": "runtime event callback management helper",
    "lv_event_set_ext_draw_size": "draw-event callback helper",
    "lv_event_set_cover_res": "draw-event callback helper",
    "lv_obj_init_draw_rect_dsc": "custom draw descriptor helper",
    "lv_obj_init_draw_label_dsc": "custom draw descriptor helper",
    "lv_obj_init_draw_image_dsc": "custom draw descriptor helper",
    "lv_obj_init_draw_line_dsc": "custom draw descriptor helper",
    "lv_obj_init_draw_arc_dsc": "custom draw descriptor helper",
    "lv_obj_init_draw_blur_dsc": "custom draw descriptor helper",
    "lv_obj_calculate_ext_draw_size": "draw-size query helper",
    "lv_obj_refresh_ext_draw_size": "imperative draw-size refresh helper",
    "lv_obj_class_create_obj": "custom class construction helper",
    "lv_obj_class_init_obj": "custom class construction helper",
    "lv_obj_add_style": "external lv_style_t stack APIs are unsupported; use typed styles",
    "lv_obj_replace_style": "external lv_style_t stack APIs are unsupported; use typed styles",
    "lv_obj_remove_style": "external lv_style_t stack APIs are unsupported; use typed styles",
    "lv_obj_remove_theme": "theme stack mutation helper is not represented in the IR",
    "lv_obj_remove_style_all": "theme stack mutation helper is not represented in the IR",
    "lv_obj_report_style_change": "external style notification helper",
    "lv_obj_refresh_style": "imperative style refresh helper",
    "lv_obj_enable_style_refresh": "global style refresh toggle",
    "lv_obj_set_local_style_prop": "untyped lv_style_prop_t API; use typed styles map",
    "lv_obj_remove_local_style_prop": "untyped lv_style_prop_t API; use typed styles map",
    "lv_obj_style_apply_color_filter": "computed style query helper",
    "lv_obj_fade_in": "imperative animation action",
    "lv_obj_fade_out": "imperative animation action",
    "lv_obj_calculate_style_text_align": "computed style query helper",
    "lv_obj_style_apply_recolor": "computed style query helper",
    "lv_obj_set_property": "untyped lv_property_t descriptor API; use typed fields",
    "lv_obj_set_properties": "untyped lv_property_t descriptor API; use typed fields",
    "lv_flex_init": "layout initialization helper; LVGL initialization handles it",
    "lv_grid_init": "layout initialization helper; LVGL initialization handles it",
    "lv_layout_create": "custom runtime layout registration requires C callbacks",
    "lv_layout_register": "deprecated custom runtime layout registration requires C callbacks",
    "lv_grid_fr": "pure grid track helper; use layout.grid fr tracks",
}

BASE_SUPPORTED_PROPERTIES = {
    "lv_obj_set_pos": "position.x/position.y",
    "lv_obj_set_x": "position.x",
    "lv_obj_set_y": "position.y",
    "lv_obj_set_size": "size.width/size.height",
    "lv_obj_set_width": "size.width",
    "lv_obj_set_height": "size.height",
    "lv_obj_set_content_width": "size.width",
    "lv_obj_set_content_height": "size.height",
    "lv_obj_set_align": "layout.align",
    "lv_obj_align": "layout.align",
    "lv_obj_align_to": "layout.align",
    "lv_obj_center": "layout.align",
    "lv_obj_set_layout": "layout.type",
    "lv_obj_set_scrollbar_mode": "layout.scroll.scrollbar_mode",
    "lv_obj_set_scroll_dir": "layout.scroll.direction",
    "lv_obj_set_scroll_snap_x": "layout.scroll.snap_x",
    "lv_obj_set_scroll_snap_y": "layout.scroll.snap_y",
    "lv_obj_set_flex_flow": "layout.flex.flow",
    "lv_obj_set_flex_align": "layout.flex",
    "lv_obj_set_flex_grow": "layout.item.flex_grow",
    "lv_obj_set_flex_in_new_track": "layout.item.flex_in_new_track",
    "lv_obj_set_grid_dsc_array": "layout.grid",
    "lv_obj_set_grid_align": "layout.grid",
    "lv_obj_set_grid_cell": "layout.item.grid_cell",
    "lv_obj_set_ext_click_area": "ext_click_area",
    "lv_obj_set_ext_draw_size": "ext_draw_size",
    "lv_obj_bind_style": "bind.style_class",
    "lv_obj_bind_style_prop": "bind.style_prop",
    "lv_obj_set_transform": "transform",
    "lv_obj_set_name": "name / screen.title",
    "lv_obj_set_name_static": "name",
    "lv_obj_set_id": "obj_id",
    "lv_obj_set_user_data": "user_data",
    "lv_obj_set_user_flag": "user_flags",
    "lv_obj_remove_style_all": "remove_style_all",
    "lv_obj_remove_theme": "remove_theme",
    "lv_obj_scroll_to": "initial_scroll",
    "lv_obj_scroll_to_x": "initial_scroll.x",
    "lv_obj_scroll_to_y": "initial_scroll.y",
    "lv_obj_scroll_to_view": "scroll_to_view",
    "lv_obj_add_delete_cb": "delete_cb",
    "lv_obj_set_external_data": "external_data",
    "lv_obj_fade_in": "fade_in",
    "lv_obj_fade_out": "fade_out",
}

BASE_EMITTER_HANDLED: dict[str, str] = {
    "lv_obj_create": "emitter:creator",
    "lv_obj_move_to_index": "emitter:position.z",
    "lv_obj_add_style": "emitter:style_classes",
    "lv_obj_report_style_change": "emitter:ui_set_theme",
    "lv_grid_fr": "emitter:layout.grid",
    "lv_obj_add_screen_load_event": "emitter:navigate_to",
    "lv_obj_add_play_timeline_event": "emitter:on_load_timeline",
    "lv_obj_null_on_delete": "emitter:overlays",
    "lv_obj_set_local_style_prop": "emitter:styles",
    "lv_obj_set_property": "emitter:properties",
    "lv_obj_set_properties": "emitter:properties",
    "lv_obj_reset_transform": "emitter:transform",
}

BASE_ALIAS_FUNCTIONS = {
    "lv_obj_add_flag": "flags",
    "lv_obj_remove_flag": "flags",
    "lv_obj_set_flag": "flags",
    "lv_obj_add_state": "states",
    "lv_obj_remove_state": "states",
    "lv_obj_set_state": "states",
    "lv_obj_add_event_cb": "events",
}


def _normalize_enum_prefix(constants: list[str]) -> str:
    if not constants:
        return ""
    common = constants[0]
    for item in constants[1:]:
        while common and not item.startswith(common):
            common = common[:-1]
    if not common:
        return ""
    # Keep the common prefix ending at an underscore boundary.
    idx = common.rfind("_")
    if idx <= 0:
        return ""
    return common[: idx + 1]


def normalize_enum_values(constants: list[str]) -> dict[str, str]:
    """Map snake_case input keys to C enum constants."""
    prefix = _normalize_enum_prefix(constants)
    values: dict[str, str] = {}
    for constant in constants:
        suffix = constant[len(prefix) :] if prefix and constant.startswith(prefix) else constant
        key = suffix.lower()
        if not key:
            continue
        values[key] = constant
    return values


# LVGL bitmask enums defined with hex literals rather than shifts/ORs.
EXPLICIT_BITMASK_ENUMS: frozenset[str] = frozenset(
    {
        "lv_border_side_t",
        "lv_buttonmatrix_ctrl_t",
        "lv_text_decor_t",
    }
)


def _enum_catalog(root: Path) -> dict[str, dict[str, Any]]:
    include = root / "vendor/lvgl/include/lvgl"
    catalog: dict[str, dict[str, Any]] = {}
    for path in sorted(include.rglob("*.h")):
        scan = lvgl_scan.scan_header(path, root=root)
        for enum in scan.enums:
            if enum.name in catalog:
                continue
            values = normalize_enum_values(list(enum.constants))
            catalog[enum.name] = {
                "name": enum.name,
                "header": enum.header,
                "constants": list(enum.constants),
                "values": values,
                "bitmask": enum.bitmask or enum.name in EXPLICIT_BITMASK_ENUMS,
            }
    # Pseudo-enum for LV_ANIM_OFF / LV_ANIM_ON (typedef bool in LVGL).
    catalog["lv_anim_enable_t"] = {
        "name": "lv_anim_enable_t",
        "header": "vendor/lvgl/include/lvgl/core/lv_anim.h",
        "constants": ["LV_ANIM_OFF", "LV_ANIM_ON"],
        "values": {"off": "LV_ANIM_OFF", "on": "LV_ANIM_ON"},
        "bitmask": False,
    }
    return dict(sorted(catalog.items()))


def _clean_type(type_str: str) -> str:
    return " ".join(type_str.replace("*", " * ").split())


def _pointer_kind(type_str: str) -> bool:
    return "*" in type_str


def _asset_function(function_name: str, param_name: str) -> bool:
    if not function_name.startswith(("lv_",)):
        return False
    if "_set_style_" in function_name:
        suffix = function_name.split("_set_style_", 1)[1]
    elif "_set_" in function_name:
        suffix = function_name.split("_set_", 1)[1]
    else:
        return False
    if suffix in STYLE_SUPPORTED_ASSET_PROPS:
        return True
    return suffix in {"src", "src_left", "src_mid", "src_right", "bitmap_map_src"}


def classify_param(
    raw_type: str,
    param_name: str,
    function_name: str,
    is_array: bool,
    enums: dict[str, dict[str, Any]],
) -> tuple[dict[str, Any] | None, str | None]:
    """Classify a C parameter into a typed JSON value descriptor."""
    if is_array:
        return None, "array/buffer parameter requires external C storage"
    type_text = _clean_type(raw_type)
    stripped = re.sub(r"\b(const|volatile)\b", " ", type_text)
    stripped = " ".join(stripped.split())
    if "*" in stripped:
        if re.fullmatch(r"char \*", stripped):
            return {"kind": "string"}, None
        if re.fullmatch(r"lv_obj_t \*", stripped):
            return {"kind": "node_ref"}, None
        if re.fullmatch(r"lv_image_dsc_t \*", stripped) and _asset_function(
            function_name, param_name
        ):
            return {"kind": "asset"}, None
        if re.fullmatch(r"void \*", stripped):
            if _asset_function(function_name, param_name):
                return {"kind": "asset"}, None
            return None, "opaque void pointer parameter requires external C storage"
        return None, f"opaque pointer type '{type_text}' requires external C storage"
    if stripped == "bool":
        return {"kind": "bool"}, None
    if stripped in INT_TYPES:
        lo, hi = INT_TYPES[stripped]
        return {"kind": "int", "min": lo, "max": hi}, None
    if stripped == "lv_3dtexture_id_t":
        return {"kind": "int", "min": 0, "max": 4294967295}, None
    if stripped == "lv_opa_t":
        return {"kind": "int", "min": 0, "max": 255}, None
    if stripped == "lv_value_precise_t":
        return {"kind": "precise"}, None
    if stripped == "lv_color_t":
        return {"kind": "color"}, None
    if stripped in {"float", "double"}:
        return {"kind": "float"}, None
    if stripped in enums:
        return {"kind": "enum", "enum": stripped}, None
    return None, f"structured/opaque type '{type_text}' is not representable as a typed JSON value"


def _params_metadata(
    params: tuple[lvgl_scan.Param, ...],
    function_name: str,
    enums: dict[str, dict[str, Any]],
) -> tuple[list[dict[str, Any]] | None, list[str], str | None]:
    result: list[dict[str, Any]] = []
    for param in params:
        if param.is_variadic:
            return None, [], "variadic printf-like API cannot be represented as a typed property"
        value_type, reason = classify_param(
            param.type, param.name, function_name, param.is_array, enums
        )
        if value_type is None:
            return None, [], reason
        result.append(
            {
                "name": param.name,
                "type": param.type,
                "value_type": value_type,
            }
        )
    return result, [], None


def _initial_guard(guards: tuple[str, ...]) -> list[str]:
    return list(guards)


def _discover_widget_headers(root: Path) -> list[tuple[Path, lvgl_scan.HeaderScan]]:
    result: list[tuple[Path, lvgl_scan.HeaderScan]] = []
    for path in lvgl_scan.widget_header_paths(root):
        scan = lvgl_scan.scan_header(path, root=root)
        result.append((path, scan))
    return result


def _kind_for_header(path: Path, scan: lvgl_scan.HeaderScan) -> str:
    if path.name in WIDGET_HEADER_SPECIFIC_KIND:
        return WIDGET_HEADER_SPECIFIC_KIND[path.name]
    for func in scan.functions:
        if func.return_type.replace(" ", "") == "lv_obj_t*" and func.name.endswith("_create"):
            return func.name[len("lv_") : -len("_create")]
    for class_name, _ in scan.classes:
        if class_name.startswith("lv_") and class_name.endswith("_class"):
            kind = class_name[len("lv_") : -len("_class")]
            if kind in WIDGET_EXPLICIT_CREATORS:
                return kind
            # Headers that expose only a special creator and a class.
            return kind
    return path.stem[len("lv_") :]


def _choose_creator(kind: str, scan: lvgl_scan.HeaderScan) -> lvgl_scan.Function | None:
    if kind in WIDGET_EXPLICIT_CREATORS:
        target = WIDGET_EXPLICIT_CREATORS[kind]
        for func in scan.functions:
            if func.name == target:
                return func
    target = f"lv_{kind}_create"
    for func in scan.functions:
        if func.name == target:
            return func
    # Fallback: any public function returning lv_obj_t * with a parent param.
    candidates = [
        func
        for func in scan.functions
        if func.return_type.replace(" ", "") == "lv_obj_t*"
        and func.params
        and "lv_obj_t" in func.params[0].type
    ]
    return candidates[0] if candidates else None


def _belongs_to_kind(name: str, kind: str) -> bool:
    if kind == "calendar":
        return name.startswith("lv_calendar_")
    return name.startswith(f"lv_{kind}_")


def _classify_widget_setter(
    func: lvgl_scan.Function,
    kind: str,
    enums: dict[str, dict[str, Any]],
) -> dict[str, Any]:
    prefix = f"lv_{kind}_"
    if not func.name.startswith(prefix + "set_"):
        raise AssertionError(func.name)
    suffix = func.name[len(prefix + "set_") :]
    base = {
        "role": "setter",
        "function": func.name,
        "guards": list(func.guards),
        "deprecated": func.deprecated,
        "signature": func.raw,
    }
    if func.deprecated:
        return {
            **base,
            "classification": "unsupported",
            "reason": "deprecated in LVGL v9.6.1",
        }
    if func.variadic:
        return {
            **base,
            "classification": "unsupported",
            "reason": "variadic printf-like API cannot be represented as a typed property",
        }
    params = list(func.params)
    if not params or not re.fullmatch(r"(?:const\s+)?lv_obj_t\s*\*", _clean_type(params[0].type)):
        return {
            **base,
            "classification": "unsupported",
            "reason": "setter operates on a non-widget handle or has no widget receiver",
        }
    value_params = params[1:]
    # Trailing animation flags are boolean conveniences; default them to off.
    tail_args: list[str] = []
    while value_params and _clean_type(value_params[-1].type) == "lv_anim_enable_t":
        value_params.pop()
        tail_args.insert(0, "LV_ANIM_OFF")
    if not value_params:
        return {
            **base,
            "classification": "unsupported",
            "reason": "setter has no typed value parameter after the widget receiver",
        }
    metadata, _, reason = _params_metadata(tuple(value_params), func.name, enums)
    if metadata is None:
        return {
            **base,
            "classification": "unsupported",
            "reason": reason or "unsupported parameter type",
        }
    # A single node reference is still a scalar string value.
    classification = "property" if len(metadata) == 1 else "composite"
    return {
        **base,
        "classification": classification,
        "property": suffix,
        "params": metadata,
        "tail_args": tail_args,
    }


def _classify_widget_function(
    func: lvgl_scan.Function,
    kind: str,
    creator_name: str | None,
    enums: dict[str, dict[str, Any]],
) -> dict[str, Any]:
    base = {
        "function": func.name,
        "guards": list(func.guards),
        "deprecated": func.deprecated,
        "signature": func.raw,
    }
    returns_widget = func.return_type.replace(" ", "") == "lv_obj_t*"
    if func.name == creator_name:
        return {
            **base,
            "role": "creator",
            "classification": "creator",
        }
    is_getter = (
        "_get_" in func.name
        or "_is_" in func.name
        or "_has_" in func.name
        or func.name.endswith(("_get", "_is", "_has"))
    )
    if is_getter:
        return {
            **base,
            "role": "getter",
            "classification": "getter",
            "reason": "read-only query API is not an input property",
        }
    if returns_widget:
        return {
            **base,
            "role": "helper",
            "classification": "unsupported",
            "reason": "dynamic child/factory helper; declare child nodes inline instead",
        }
    if "_set_" in func.name and func.name.startswith(f"lv_{kind}_set_"):
        try:
            return _classify_widget_setter(func, kind, enums)
        except AssertionError:
            pass
    if "_bind_" in func.name or "_bind" in func.name:
        reason = "observer data-binding helper requires a runtime lv_subject_t handle"
    elif func.name.startswith(("lv_span_", "lv_span_stack_")):
        reason = "operates on non-widget lv_span_t handles or span runtime stack"
    elif any(
        token in func.name
        for token in (
            "_add_",
            "_remove_",
            "_delete_",
            "_clear_",
            "_open",
            "_close",
            "_start",
            "_restart",
            "_resume",
            "_pause",
            "_stop",
            "_play",
            "_step_",
            "_increment",
            "_decrement",
            "_refresh",
            "_render",
            "_update",
        )
    ):
        reason = "imperative runtime action/helper; not representable as a static typed property"
    elif func.return_type.replace(" ", "") in {"void", "bool", "lv_result_t"} and func.params:
        if "lv_obj_t" in func.params[0].type:
            if func.params[0].name in {"obj", "parent"}:
                reason = "imperative widget helper; not a typed property setter"
            else:
                reason = "helper operates on runtime C handles or callbacks"
        else:
            reason = "standalone helper operates on non-widget C values"
    else:
        reason = "standalone helper is not representable as a static typed widget property"
    return {
        **base,
        "role": "helper",
        "classification": "unsupported",
        "reason": reason,
    }


def build_widgets(root: Path, enums: dict[str, dict[str, Any]]) -> dict[str, dict[str, Any]]:
    widgets: dict[str, dict[str, Any]] = {
        "obj": {
            "kind": "obj",
            "header": "vendor/lvgl/include/lvgl/core/lv_obj.h",
            "classes": [],
            "creator": {
                "function": "lv_obj_create",
                "classification": "creator",
                "role": "creator",
                "guards": [],
                "deprecated": False,
                "params": [
                    {
                        "name": "parent",
                        "type": "lv_obj_t *",
                        "value_type": {"kind": "node_ref"},
                    }
                ],
                "signature": "lv_obj_t * lv_obj_create(lv_obj_t * parent);",
            },
            "guards": [],
            "functions": {
                "lv_obj_create": {
                    "function": "lv_obj_create",
                    "role": "creator",
                    "classification": "creator",
                    "guards": [],
                    "deprecated": False,
                    "signature": "lv_obj_t * lv_obj_create(lv_obj_t * parent);",
                }
            },
            "properties": {},
            "aliases": {},
            "unsupported_properties": {},
            "creation_params": [],
        }
    }
    for path, scan in _discover_widget_headers(root):
        kind = _kind_for_header(path, scan)
        creator = _choose_creator(kind, scan)
        if creator is None:
            # Headers without any widget creator are grouped onto their primary
            # kind (for example calendar_chinese.h onto calendar).
            kind = WIDGET_HEADER_SPECIFIC_KIND.get(path.name, kind)
            creator_name = None
        else:
            creator_name = creator.name
        widget = widgets.setdefault(
            kind,
            {
                "kind": kind,
                "header": path.relative_to(root).as_posix(),
                "classes": [],
                "creator": None,
                "guards": [],
                "functions": {},
                "properties": {},
                "aliases": {},
                "unsupported_properties": {},
                "creation_params": [],
            },
        )
        for class_name, guards in scan.classes:
            widget["classes"].append({"name": class_name, "guards": list(guards)})
        if creator is not None and widget["creator"] is None:
            extra_params = list(creator.params[1:]) if creator.params else []
            extra_meta, _, reason = _params_metadata(tuple(extra_params), creator.name, enums)
            if extra_meta is None:
                # Keep creator callable but record no JSON creation params.
                extra_meta = []
            widget["creator"] = {
                "function": creator.name,
                "classification": "creator",
                "role": "creator",
                "guards": list(creator.guards),
                "deprecated": creator.deprecated,
                "params": extra_meta,
                "signature": creator.raw,
            }
            widget["guards"] = list(creator.guards)
            widget["creation_params"] = extra_meta
        for func in scan.functions:
            if not func.name.startswith("lv_"):
                continue
            # Only keep functions owned by this widget kind; attach other
            # header helpers to the same widget as explicit unsupported entries.
            entry = _classify_widget_function(func, kind, creator_name, enums)
            if entry["classification"] in {"property", "composite"} and not _belongs_to_kind(
                func.name, kind
            ):
                entry = {
                    **entry,
                    "classification": "unsupported",
                    "reason": "helper function does not operate on this widget kind",
                }
                entry.pop("property", None)
            widget["functions"][func.name] = entry
            if entry["classification"] == "unsupported" and entry.get("role") == "setter":
                expected_prefix = f"lv_{kind}_set_"
                if func.name.startswith(expected_prefix):
                    attempted = func.name[len(expected_prefix) :]
                    handled_via = WIDGET_DATA_HANDLED_SETTERS.get(f"{kind}.{attempted}")
                    if handled_via is not None:
                        entry["handled_via"] = handled_via
                        widget["functions"][func.name] = entry
                    widget["unsupported_properties"][attempted] = entry.get(
                        "reason", "unsupported property"
                    )
            if entry["classification"] in {"property", "composite"}:
                prop_name = entry["property"]
                if prop_name in widget["properties"]:
                    existing = widget["properties"][prop_name]
                    if existing["setter"] == func.name:
                        continue
                    # Duplicate property names are resolved as aliases only
                    # when explicit; otherwise retain the first and flag the
                    # second as unsupported so nothing is silently dropped.
                    entry["classification"] = "unsupported"
                    entry["reason"] = (
                        f"property name '{prop_name}' collides with {existing['setter']}"
                    )
                    entry.pop("property", None)
                    widget["functions"][func.name] = entry
                    widget["unsupported_properties"][prop_name] = entry["reason"]
                    continue
                prop_spec: dict[str, Any] = {
                    "name": prop_name,
                    "classification": entry["classification"],
                    "setter": func.name,
                    "params": entry["params"],
                    "tail_args": entry.get("tail_args", []),
                    "guards": list(func.guards),
                    "deprecated": func.deprecated,
                    "signature": func.raw,
                }
                widget["properties"][prop_name] = prop_spec
                for alias in PROPERTY_ALIASES.get(prop_name, ()):
                    widget["aliases"][alias] = prop_name
        # Creation-only params for specialized creators (for example rlottie).
        for param in widget.get("creation_params", []):
            prop_name = param["name"]
            if prop_name in widget["properties"]:
                continue
            widget["properties"][prop_name] = {
                "name": prop_name,
                "classification": "property",
                "setter": None,
                "creation_only": True,
                "params": [param],
                "tail_args": [],
                "guards": list(widget.get("guards", [])),
                "deprecated": False,
                "signature": "",
            }
    # Sort functions/properties/aliases deterministically; keep classes/header order.
    for widget in widgets.values():
        widget["functions"] = dict(sorted(widget["functions"].items()))
        widget["properties"] = dict(sorted(widget["properties"].items()))
        widget["aliases"] = dict(sorted(widget["aliases"].items()))
        widget["unsupported_properties"] = dict(sorted(widget["unsupported_properties"].items()))
        widget["classes"] = sorted(widget["classes"], key=lambda item: item["name"])
    return dict(sorted(widgets.items()))


def build_style_catalog(
    root: Path, enums: dict[str, dict[str, Any]]
) -> tuple[dict[str, Any], dict[str, Any]]:
    include = root / "vendor/lvgl/include/lvgl"
    style_properties: dict[str, dict[str, Any]] = {}
    style_api: dict[str, dict[str, Any]] = {}
    for rel in ("core/lv_obj_style_gen.h", "core/lv_obj_style.h"):
        path = include / rel
        scan = lvgl_scan.scan_header(path, root=root)
        for func in scan.functions:
            if not func.name.startswith("lv_"):
                continue
            is_style_setter = "_set_style_" in func.name or func.name.startswith(
                "lv_obj_set_style_"
            )
            is_manual_style_api = func.name in {
                "lv_obj_set_style_enabled",
                "lv_obj_style_set_disabled",
            }
            if not (is_style_setter or is_manual_style_api):
                continue
            base = {
                "function": func.name,
                "guards": list(func.guards),
                "deprecated": func.deprecated,
                "signature": func.raw,
                "header": rel,
            }
            if func.name == "lv_obj_style_set_disabled":
                style_api[func.name] = {
                    **base,
                    "classification": "unsupported",
                    "reason": "deprecated style-stack toggle; external lv_style_t is unsupported",
                }
                continue
            suffix = func.name.split("_set_style_", 1)[1]
            if func.deprecated:
                style_api[func.name] = {
                    **base,
                    "classification": "unsupported",
                    "reason": "deprecated in LVGL v9.6.1",
                }
                continue
            if suffix in STYLE_UNSUPPORTED_REASONS:
                handled_via = STYLE_HANDLED_VIA.get(suffix)
                api_entry: dict[str, Any] = {
                    **base,
                    "classification": "unsupported",
                    "reason": STYLE_UNSUPPORTED_REASONS[suffix],
                }
                prop_entry: dict[str, Any] = {
                    "name": suffix,
                    "classification": "unsupported",
                    "setter": func.name,
                    "reason": STYLE_UNSUPPORTED_REASONS[suffix],
                    "guards": list(func.guards),
                    "deprecated": func.deprecated,
                    "signature": func.raw,
                    "params": [],
                }
                if handled_via is not None:
                    api_entry["handled_via"] = handled_via
                    prop_entry["handled_via"] = handled_via
                style_api[func.name] = api_entry
                style_properties[suffix] = prop_entry
                continue
            params = list(func.params)
            # Expected: (obj, value..., selector). lv_obj_set_style_enabled has
            # a style pointer and extra bool and was handled above.
            if len(params) < 3 or _clean_type(params[-1].type) != "lv_style_selector_t":
                style_api[func.name] = {
                    **base,
                    "classification": "unsupported",
                    "reason": "unexpected LVGL style setter signature",
                }
                continue
            value_params = params[1:-1]
            metadata, _, reason = _params_metadata(tuple(value_params), func.name, enums)
            if metadata is None:
                style_api[func.name] = {
                    **base,
                    "classification": "unsupported",
                    "reason": reason or "unsupported style value type",
                }
                style_properties[suffix] = {
                    "name": suffix,
                    "classification": "unsupported",
                    "setter": func.name,
                    "reason": reason or "unsupported style value type",
                    "guards": list(func.guards),
                    "deprecated": func.deprecated,
                    "signature": func.raw,
                    "params": [],
                }
                continue
            classification = "property" if len(metadata) == 1 else "composite"
            spec: dict[str, Any] = {
                "name": suffix,
                "classification": classification,
                "setter": func.name,
                "params": metadata,
                "guards": list(func.guards),
                "deprecated": func.deprecated,
                "signature": func.raw,
                "accepts_size_expr": suffix in SIZE_EXPR_STYLE_PROPS,
            }
            if suffix == "layout":
                # The C API uses uint16_t; expose the lv_layout_t enum names.
                spec["params"][0]["value_type"] = {"kind": "enum", "enum": "lv_layout_t"}
            style_properties[suffix] = spec
            style_api[func.name] = {
                **base,
                "classification": classification,
                "property": suffix,
            }
    return (
        dict(sorted(style_properties.items())),
        dict(sorted(style_api.items())),
    )


def build_base_functions(root: Path) -> dict[str, dict[str, Any]]:
    include = root / "vendor/lvgl/include/lvgl"
    result: dict[str, dict[str, Any]] = {}
    for rel in BASE_HEADERS:
        path = include / rel
        scan = lvgl_scan.scan_header(path, root=root)
        for func in scan.functions:
            if not func.name.startswith("lv_"):
                continue
            if "_set_style_" in func.name or func.name in {
                "lv_obj_set_style_enabled",
                "lv_obj_style_set_disabled",
            }:
                continue
            is_getter = (
                "_get_" in func.name
                or "_is_" in func.name
                or "_has_" in func.name
                or func.name.endswith(("_get", "_is", "_has"))
            )
            if is_getter:
                continue
            entry: dict[str, Any] = {
                "function": func.name,
                "header": rel,
                "guards": list(func.guards),
                "deprecated": func.deprecated,
                "signature": func.raw,
            }
            if func.name in BASE_SUPPORTED_PROPERTIES:
                result[func.name] = {
                    **entry,
                    "classification": "property",
                    "target": BASE_SUPPORTED_PROPERTIES[func.name],
                }
            elif func.name in BASE_EMITTER_HANDLED:
                result[func.name] = {
                    **entry,
                    "classification": "emitter",
                    "handled_via": BASE_EMITTER_HANDLED[func.name],
                }
            elif func.name in BASE_ALIAS_FUNCTIONS:
                result[func.name] = {
                    **entry,
                    "classification": "alias",
                    "target": BASE_ALIAS_FUNCTIONS[func.name],
                }
            elif func.name.startswith("lv_obj_set_") and func.name not in BASE_UNSUPPORTED_REASONS:
                # Dedicated flag/state boolean setters and simple geometry
                # setters are boolean/member aliases of the common envelope.
                if re.fullmatch(r"lv_obj_set_[a-z0-9_]+", func.name) and len(func.params) == 2:
                    second = func.params[1]
                    if _clean_type(second.type) == "bool":
                        target = (
                            "states"
                            if func.name
                            not in {
                                "lv_obj_set_hidden",
                                "lv_obj_set_clickable",
                                "lv_obj_set_click_focusable",
                                "lv_obj_set_checkable",
                                "lv_obj_set_scrollable",
                                "lv_obj_set_scroll_elastic",
                                "lv_obj_set_scroll_momentum",
                                "lv_obj_set_scroll_one",
                                "lv_obj_set_scroll_chain",
                                "lv_obj_set_scroll_chain_hor",
                                "lv_obj_set_scroll_chain_ver",
                                "lv_obj_set_scroll_on_focus",
                                "lv_obj_set_scroll_with_arrow",
                                "lv_obj_set_snappable",
                                "lv_obj_set_press_lock",
                                "lv_obj_set_event_bubble",
                                "lv_obj_set_gesture_bubble",
                                "lv_obj_set_adv_hittest",
                                "lv_obj_set_ignore_layout",
                                "lv_obj_set_floating",
                                "lv_obj_set_send_draw_task_events",
                                "lv_obj_set_overflow_visible",
                                "lv_obj_set_event_trickle",
                                "lv_obj_set_state_trickle",
                                "lv_obj_set_flex_in_new_track",
                                "lv_obj_set_radio_button",
                            }
                            else "flags"
                        )
                        result[func.name] = {
                            **entry,
                            "classification": "alias",
                            "target": target,
                        }
                    else:
                        result[func.name] = {
                            **entry,
                            "classification": "unsupported",
                            "reason": "imperative or low-level setter without a typed IR mapping",
                        }
                else:
                    reason = BASE_UNSUPPORTED_REASONS.get(
                        func.name,
                        "runtime/base API helper is not representable as a "
                        "static typed widget field",
                    )
                    result[func.name] = {
                        **entry,
                        "classification": "unsupported",
                        "reason": reason,
                    }
            else:
                reason = BASE_UNSUPPORTED_REASONS.get(
                    func.name,
                    "runtime/base API helper is not representable as a static typed widget field",
                )
                result[func.name] = {
                    **entry,
                    "classification": "unsupported",
                    "reason": reason,
                }
    return dict(sorted(result.items()))


def generate_catalog(root: Path = ROOT) -> dict[str, Any]:
    enums = _enum_catalog(root)
    widgets = build_widgets(root, enums)
    style_properties, style_api = build_style_catalog(root, enums)
    base_functions = build_base_functions(root)
    flags_enum = enums["lv_obj_flag_t"]
    states_enum = enums["lv_state_t"]
    parts_enum = enums["lv_part_t"]
    events_enum = enums["lv_event_code_t"]
    flag_guards: dict[str, list[str]] = {}
    if "flex_in_new_track" in flags_enum["values"]:
        flag_guards["flex_in_new_track"] = ["LV_USE_FLEX"]
    return {
        "lvgl_version": LVGL_VERSION,
        "schema_version": "1.0.0",
        "enums": enums,
        "flags": {
            "enum": "lv_obj_flag_t",
            "values": flags_enum["values"],
            "guards": flag_guards,
        },
        "states": {
            "enum": "lv_state_t",
            "values": {
                k: v for k, v in states_enum["values"].items() if k not in {"default", "any"}
            },
        },
        "parts": {
            "enum": "lv_part_t",
            "values": {
                k: v for k, v in parts_enum["values"].items() if k not in {"any", "custom_first"}
            },
        },
        "events": {
            "enum": "lv_event_code_t",
            "values": events_enum["values"],
        },
        "widgets": widgets,
        "style_properties": style_properties,
        "style_api": style_api,
        "base_functions": base_functions,
    }


def render_catalog(data: dict[str, Any]) -> str:
    lines = [
        '"""Generated LVGL v9.6.1 metadata catalog. Do not edit manually.',
        "",
        "Regenerate with: uv run python tools/lvgl_catalog_gen.py",
        '"""',
        "",
        "# ruff: noqa: E501",
        "# fmt: off",
        "from __future__ import annotations",
        "",
        "from typing import Any",
        "",
    ]
    formatted = pprint.pformat(data, width=100, sort_dicts=False, compact=False)
    lines.append("CATALOG_DATA: dict[str, Any] = " + formatted)
    lines.append("")
    lines.append("# fmt: on")
    lines.append("")
    return "\n".join(lines)


def main() -> None:
    data = generate_catalog(ROOT)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(render_catalog(data), encoding="utf-8")
    print(f"wrote {OUTPUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
