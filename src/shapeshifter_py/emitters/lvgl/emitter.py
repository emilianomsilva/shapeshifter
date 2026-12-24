"""Deterministic LVGL v9.6.1 C emitter driven by the LVGL metadata catalog."""

from __future__ import annotations

import base64
import math
import re
from dataclasses import dataclass
from typing import Any

from shapeshifter_py.assets import (
    PackedAsset,
    pack_image_bytes,
    render_lvgl_assets_c,
    render_lvgl_assets_h,
)
from shapeshifter_py.catalog import (
    ENUMS,
    EVENTS,
    FLAGS,
    LVGL_VERSION,
    PARTS,
    STATES,
    STYLE_PROPERTIES,
    get_widget,
    resolve_widget_property,
)
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.emitters.base import EmitResult, EmittedFile
from shapeshifter_py.emitters.lvgl.capabilities import _wrapper_name, check_lvgl_capabilities
from shapeshifter_py.emitters.lvgl.data_emit import emit_lvgl_widget_data
from shapeshifter_py.font_assets import (
    PackedFont,
    pack_font_bytes,
    render_lvgl_fonts_c,
    render_lvgl_fonts_h,
)
from shapeshifter_py.fonts import FontSpec, resolve_font
from shapeshifter_py.gradients import (
    COMPLEX_GRAD_DIRS,
    GRAD_EXTENDS,
    GradSpec,
    parse_grad_spec,
)
from shapeshifter_py.icons import (
    icon_c_utf8_literal,
    icon_font_expr,
    icon_names_for_set,
    is_framework_icon_set,
    render_lvgl_icon_fonts_c,
    render_lvgl_icon_fonts_h,
    resolve_icon,
)
from shapeshifter_py.ir.models import (
    UiAdjustStateAction,
    UiAnimation,
    UiBindCondition,
    UiDocument,
    UiNode,
    UiScreenTransition,
    UiSetStateAction,
    UiTextBind,
    UiToggleStateAction,
)
from shapeshifter_py.motion import (
    ANIM_PROP_LVGL_EXEC,
    ANIM_TRIGGER_LVGL_EVENT,
    is_translation_ref,
    parse_shortcut,
)
from shapeshifter_py.style_extras import (
    ColorKeySpec,
    StyleAnimSpec,
    parse_bitmap_mask_ref,
    parse_color_filter_ref,
    parse_colorkey_spec,
    parse_style_anim_spec,
)
from shapeshifter_py.templates import (
    PARAM_C_TYPES,
    parse_conditional_placeholder,
    parse_placeholder,
)
from shapeshifter_py.transitions import (
    EASINGS,
    TransitionSpec,
    lvgl_style_prop_consts,
    parse_easing,
    parse_transition_spec,
)

_SIZE_PERCENT_RE = re.compile(r"^(0|[1-9][0-9]?|100)%$")
_GRID_FR_RE = re.compile(r"^(?:fr:([0-9]+)|([0-9]+)fr)$")
_STATE_SPLIT_RE = re.compile(r"[|+]")
_INT32_MIN = -(2**31)
_HEADER_GUARD = "SHAPESHIFTER_UI_LVGL_H"

_PROPERTY_ORDER_TIERS: dict[str, int] = {
    # Tier 0: structure, counts, options, and modes before values/ranges.
    "row_count": 0,
    "column_count": 0,
    "point_count": 0,
    "options": 0,
    "options_translation_tag": 0,
    "tab_text": 0,
    "bg_angles": 0,
    "bg_start_angle": 0,
    "bg_end_angle": 0,
    "mode": 0,
    "type": 0,
    # Tier 1: ranges and formatting before values.
    "range": 1,
    "min_value": 1,
    "max_value": 1,
    "axis_range": 1,
    "axis_min_value": 1,
    "axis_max_value": 1,
    "digit_format": 1,
    # Tier 3: dependent values, selections, and cell mutations last.
    "angles": 3,
    "start_angle": 3,
    "end_angle": 3,
    "start_value": 3,
    "value": 3,
    "selected": 3,
    "selected_str": 3,
    "active": 3,
    "cell_value": 3,
    "cell_ctrl": 3,
    "selected_cell": 3,
    "column_width": 3,
}

# LVGL v9.6.1 dedicated flag setters (avoids deprecated lv_obj_add_flag).
_DEDICATED_FLAG_SETTERS: dict[str, str] = {
    "adv_hittest": "lv_obj_set_adv_hittest",
    "checkable": "lv_obj_set_checkable",
    "click_focusable": "lv_obj_set_click_focusable",
    "clickable": "lv_obj_set_clickable",
    "event_bubble": "lv_obj_set_event_bubble",
    "event_trickle": "lv_obj_set_event_trickle",
    "flex_in_new_track": "lv_obj_set_flex_in_new_track",
    "floating": "lv_obj_set_floating",
    "gesture_bubble": "lv_obj_set_gesture_bubble",
    "hidden": "lv_obj_set_hidden",
    "ignore_layout": "lv_obj_set_ignore_layout",
    "overflow_visible": "lv_obj_set_overflow_visible",
    "press_lock": "lv_obj_set_press_lock",
    "scroll_chain": "lv_obj_set_scroll_chain",
    "scroll_chain_hor": "lv_obj_set_scroll_chain_hor",
    "scroll_chain_ver": "lv_obj_set_scroll_chain_ver",
    "scroll_elastic": "lv_obj_set_scroll_elastic",
    "scroll_momentum": "lv_obj_set_scroll_momentum",
    "scroll_on_focus": "lv_obj_set_scroll_on_focus",
    "scroll_one": "lv_obj_set_scroll_one",
    "scroll_with_arrow": "lv_obj_set_scroll_with_arrow",
    "scrollable": "lv_obj_set_scrollable",
    "send_draw_task_events": "lv_obj_set_send_draw_task_events",
    "snappable": "lv_obj_set_snappable",
    "state_trickle": "lv_obj_set_state_trickle",
}

_DEDICATED_STATE_SETTERS: dict[str, str] = {
    "alt": "lv_obj_set_alt",
    "checked": "lv_obj_set_checked",
    "disabled": "lv_obj_set_disabled",
    "edited": "lv_obj_set_edited",
    "focus_key": "lv_obj_set_focus_key",
    "focused": "lv_obj_set_focused",
    "hovered": "lv_obj_set_hovered",
    "pressed": "lv_obj_set_pressed",
    "scrolled": "lv_obj_set_scrolled",
}


def _emit_flag_call(var: str, flag: str) -> str:
    setter = _DEDICATED_FLAG_SETTERS.get(flag)
    if setter is not None:
        return f"    {setter}({var}, true);"
    return f"    lv_obj_add_flag({var}, {FLAGS['values'][flag]});"


def _emit_state_call(var: str, state: str) -> str:
    setter = _DEDICATED_STATE_SETTERS.get(state)
    if setter is not None:
        return f"    {setter}({var}, true);"
    return f"    lv_obj_add_state({var}, {STATES['values'][state]});"


def _emit_state_set_call(var: str, state: str, expr: str) -> str:
    setter = _DEDICATED_STATE_SETTERS.get(state)
    if setter is not None:
        return f"    {setter}({var}, {expr});"
    return (
        f"    if ({expr}) lv_obj_add_state({var}, {STATES['values'][state]});\n"
        f"    else lv_obj_remove_state({var}, {STATES['values'][state]});"
    )


def _emit_flag_set_call(var: str, flag: str, expr: str) -> str:
    setter = _DEDICATED_FLAG_SETTERS.get(flag)
    if setter is not None:
        # Dedicated setters exist for a subset of flags; hidden is the common one.
        return f"    {setter}({var}, {expr});"
    return (
        f"    if ({expr}) lv_obj_add_flag({var}, {FLAGS['values'][flag]});\n"
        f"    else lv_obj_remove_flag({var}, {FLAGS['values'][flag]});"
    )


def _property_sort_key(canonical: str) -> tuple[int, str]:
    return (_PROPERTY_ORDER_TIERS.get(canonical, 2), canonical)


@dataclass(frozen=True, slots=True)
class _DeferredCall:
    path: str
    widget_id: str
    prop_name: str
    spec: dict[str, Any]
    value: Any


def _escape_c_string(text: str) -> str:
    out: list[str] = ['"']
    for ch in text:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif ord(ch) < 32 or ord(ch) == 127:
            out.append(f"\\{ord(ch):03o}")
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def _sanitize_c_comment(text: str) -> str:
    return text.replace("\r", " ").replace("\n", " ").replace("*/", "* /")


def _format_int(value: int) -> str:
    if value == _INT32_MIN:
        return "(-2147483647 - 1)"
    return str(value)


def _format_float(value: int | float) -> str:
    num = float(value)
    if not math.isfinite(num):
        raise ValueError(f"non-finite float literal: {value!r}")
    if num == 0.0:
        return "0.0f"
    text = repr(num)
    if "." not in text and "e" not in text and "E" not in text:
        text += ".0"
    return f"{text}f"


def _format_color(value: str) -> str:
    return f"lv_color_hex(0x{value[1:].upper()})"


def _format_size_expr(value: int | str) -> str:
    if not isinstance(value, str):
        return _format_int(value)
    if value == "content":
        return "LV_SIZE_CONTENT"
    match = _SIZE_PERCENT_RE.fullmatch(value)
    if match:
        return f"lv_pct({int(match.group(1))})"
    raise ValueError(f"unsupported size expression: {value!r}")


def _format_grid_track(track: int | str) -> str:
    if not isinstance(track, str):
        return _format_int(track)
    if track == "content":
        return "LV_GRID_CONTENT"
    match = _GRID_FR_RE.fullmatch(track)
    if match:
        amount = int(match.group(1) or match.group(2))
        return f"LV_GRID_FR({amount})"
    raise ValueError(f"unsupported grid track: {track!r}")


def _format_enum(value: Any, enum_name: str) -> str:
    mapping = ENUMS[enum_name]["values"]
    if isinstance(value, str):
        return str(mapping[value])
    if isinstance(value, list) and value:
        parts = [str(mapping[item]) for item in value]
        if len(parts) == 1:
            return parts[0]
        return "(" + " | ".join(parts) + ")"
    raise ValueError(f"unsupported enum value {value!r} for {enum_name}")


def _format_selector(part: str, state_key: str) -> str:
    part_const = PARTS["values"][part]
    state_enum = ENUMS["lv_state_t"]["values"]
    state_consts = [state_enum[token] for token in _STATE_SPLIT_RE.split(state_key)]
    return " | ".join([part_const, *state_consts])


def _state_c_ident(state_key: str) -> str:
    return re.sub(r"[^A-Za-z0-9_]", "_", state_key)


def _style_var_name(cls_name: str, part: str, state_key: str) -> str:
    return f"ui_style_{cls_name}_{part}_{_state_c_ident(state_key)}"


def _has_node_ref(spec: dict[str, Any]) -> bool:
    return any(
        isinstance(param.get("value_type"), dict) and param["value_type"].get("kind") == "node_ref"
        for param in spec.get("params", [])
    )


def _format_value(
    value: Any,
    value_type: dict[str, Any],
    *,
    allow_size_expr: bool,
    asset_symbols: set[str],
) -> str:
    kind = value_type["kind"]
    if kind == "int":
        if allow_size_expr and isinstance(value, str):
            return _format_size_expr(value)
        return _format_int(int(value))
    if kind == "precise":
        if type(value) is int:
            return _format_int(value)
        return _format_float(value)
    if kind == "float":
        return _format_float(value)
    if kind == "bool":
        return "true" if value else "false"
    if kind == "string":
        return _escape_c_string(str(value))
    if kind == "asset":
        text = str(value)
        if text.startswith("&"):
            symbol = text[1:]
            asset_symbols.add(symbol)
            return f"&{symbol}"
        return _escape_c_string(text)
    if kind == "color":
        return _format_color(str(value))
    if kind == "node_ref":
        target = str(value)
        if target.startswith("@"):
            target = target[1:]
        return f"ui_{target}"
    if kind == "enum":
        return _format_enum(value, str(value_type["enum"]))
    raise ValueError(f"unsupported value type kind: {kind!r}")


def _format_spec_args(
    value: Any,
    spec: dict[str, Any],
    *,
    allow_size_expr: bool,
    asset_symbols: set[str],
) -> list[str]:
    classification = spec["classification"]
    params = spec["params"]
    if classification == "property":
        return [
            _format_value(
                value,
                params[0]["value_type"],
                allow_size_expr=allow_size_expr,
                asset_symbols=asset_symbols,
            )
        ]
    if classification == "composite":
        args: list[str] = []
        for param in params:
            name = param["name"]
            param_allow_size = allow_size_expr and name in {
                "width",
                "height",
                "min_width",
                "max_width",
                "min_height",
                "max_height",
            }
            args.append(
                _format_value(
                    value[name],
                    param["value_type"],
                    allow_size_expr=param_allow_size,
                    asset_symbols=asset_symbols,
                )
            )
        return args
    raise ValueError(f"cannot emit classification {classification!r}")


def _collect_nodes(node: UiNode, path: str, out: list[tuple[UiNode, str]]) -> None:
    out.append((node, path))
    for index, child in enumerate(node.children):
        _collect_nodes(child, f"{path}.children[{index}]", out)


def _collect_all_nodes(node: UiNode) -> list[tuple[UiNode, str]]:
    out: list[tuple[UiNode, str]] = []
    _collect_nodes(node, "", out)
    return out


def _collect_guards(
    entries: list[tuple[UiNode, str]],
    document: UiDocument,
    guards: dict[str, str],
) -> None:
    for node, _path in entries:
        widget = get_widget(node.kind)
        assert widget is not None
        for guard in widget.get("guards", []):
            guards.setdefault(str(guard), f"widget kind '{node.kind}' requires {guard}")
        creator = widget.get("creator", {})
        if isinstance(creator, dict):
            for guard in creator.get("guards", []):
                guards.setdefault(str(guard), f"widget kind '{node.kind}' requires {guard}")
        if node.icon is not None:
            guards.setdefault("LV_USE_LABEL", "icons require LV_USE_LABEL")
        for prop_name in sorted(node.properties):
            canonical, spec = resolve_widget_property(node.kind, prop_name)
            if spec is None:
                continue
            for guard in spec.get("guards", []):
                guards.setdefault(
                    str(guard),
                    f"property '{node.kind}.{canonical}' requires {guard}",
                )
        for _part, states in sorted(node.styles.items()):
            for _state_key, props in sorted(states.items()):
                _collect_style_guards(props, guards)
        layout = node.layout
        if layout.type == "flex" or layout.flex is not None:
            guards.setdefault("LV_USE_FLEX", "flex layout requires LV_USE_FLEX")
        elif (
            node.kind == "button"
            and (node.children or node.icon is not None)
            and layout.type not in {"none", "grid"}
            and layout.grid is None
        ):
            guards.setdefault("LV_USE_FLEX", "button centering requires LV_USE_FLEX")
        if layout.type == "grid" or layout.grid is not None:
            guards.setdefault("LV_USE_GRID", "grid layout requires LV_USE_GRID")
        if layout.item is not None:
            if layout.item.flex_grow is not None or layout.item.flex_in_new_track is not None:
                guards.setdefault("LV_USE_FLEX", "flex item layout requires LV_USE_FLEX")
            if layout.item.grid_cell is not None:
                guards.setdefault("LV_USE_GRID", "grid cell placement requires LV_USE_GRID")
    for cls_styles in document.style_classes.values():
        for states in cls_styles.values():
            for props in states.values():
                _collect_style_guards(props, guards)


def _collect_style_guards(props: dict[str, Any], guards: dict[str, str]) -> None:
    for prop_name in sorted(props):
        if prop_name == "text_font":
            resolved = resolve_font(props[prop_name])
            if resolved is not None and resolved[0] == "builtin":
                font_spec = resolved[1]
                assert isinstance(font_spec, FontSpec)
                guards.setdefault(
                    font_spec.lvgl_guard,
                    f"font '{font_spec.name}' requires {font_spec.lvgl_guard}",
                )
            continue
        if prop_name == "transition":
            continue
        if prop_name == "bg_grad":
            gspec, _gerr = parse_grad_spec(props[prop_name])
            if gspec is not None and gspec.dir in COMPLEX_GRAD_DIRS:
                guards.setdefault(
                    "LV_USE_DRAW_SW_COMPLEX_GRADIENTS",
                    f"bg_grad dir '{gspec.dir}' requires LV_USE_DRAW_SW_COMPLEX_GRADIENTS",
                )
            continue
        spec = STYLE_PROPERTIES.get(prop_name)
        if spec is None:
            continue
        for guard in spec.get("guards", []):
            guards.setdefault(
                str(guard),
                f"style property '{prop_name}' requires {guard}",
            )


def _emit_grid_arrays(
    entries: list[tuple[UiNode, str]],
    prefix: str,
) -> tuple[list[str], dict[str, tuple[str | None, str | None]]]:
    lines: list[str] = []
    refs: dict[str, tuple[str | None, str | None]] = {}
    for node, _path in entries:
        grid = node.layout.grid
        if grid is None:
            continue
        col_name: str | None = None
        row_name: str | None = None
        if grid.columns is not None:
            col_name = f"ui_{prefix}{node.id}_col_dsc"
            values = ", ".join(
                [*(_format_grid_track(t) for t in grid.columns), "LV_GRID_TEMPLATE_LAST"]
            )
            lines.append(f"static const int32_t {col_name}[] = {{{values}}};")
        if grid.rows is not None:
            row_name = f"ui_{prefix}{node.id}_row_dsc"
            values = ", ".join(
                [*(_format_grid_track(t) for t in grid.rows), "LV_GRID_TEMPLATE_LAST"]
            )
            lines.append(f"static const int32_t {row_name}[] = {{{values}}};")
        refs[node.id] = (col_name, row_name)
    return lines, refs


def _emit_header(
    screen_fns: list[str],
    screen_ex_decls: list[str],
    handle_structs: list[str],
    theme_header_lines: list[str],
    subject_decls: list[str],
    extra_header_decls: list[str],
    group_fns: list[str],
    handlers: list[str],
    asset_symbols: list[str],
    font_symbols: list[str],
    has_icons: bool,
    has_assets: bool,
    has_fonts: bool = False,
) -> str:
    lines = [
        "/* Generated by shapeshifter (LVGL v" + LVGL_VERSION + "). Do not edit. */",
        f"#ifndef {_HEADER_GUARD}",
        f"#define {_HEADER_GUARD}",
        "",
        '#include "lvgl.h"',
    ]
    if has_icons:
        lines.append('#include "ui_icons.h"')
    if has_assets:
        lines.append('#include "ui_assets.h"')
    if has_fonts:
        lines.append('#include "ui_fonts.h"')
    lines.extend(
        [
            "",
            "#ifdef __cplusplus",
            'extern "C" {',
            "#endif",
            "",
        ]
    )
    if theme_header_lines:
        lines.extend(theme_header_lines)
        lines.append("")
    if handle_structs:
        lines.extend(handle_structs)
    if asset_symbols:
        for symbol in asset_symbols:
            lines.append(f"extern const lv_image_dsc_t {symbol};")
        lines.append("")
    if font_symbols:
        for symbol in font_symbols:
            lines.append(f"extern const lv_font_t {symbol};")
        lines.append("")
    if handlers:
        for handler in handlers:
            lines.append(f"extern void {handler}(lv_event_t *e);")
        lines.append("")
    if subject_decls:
        lines.extend(subject_decls)
        lines.append("")
    if extra_header_decls:
        lines.extend(extra_header_decls)
        lines.append("")
    for fn in screen_fns:
        lines.append(f"void {fn}(lv_obj_t *parent);")
    for decl in screen_ex_decls:
        lines.append(decl)
    for fn in group_fns:
        lines.append(f"lv_group_t *{fn}(void);")
    lines.extend(
        [
            "",
            "#ifdef __cplusplus",
            '} /* extern "C" */',
            "#endif",
            "",
            f"#endif /* {_HEADER_GUARD} */",
            "",
        ]
    )
    return "\n".join(lines)


class _LvglEmitter:
    def __init__(self, document: UiDocument) -> None:
        self.document = document
        self.asset_symbols: set[str] = set()
        self.font_symbols: set[str] = set()
        self.packed_font_symbols: set[str] = set()
        self.used_icon_sets: set[str] = set()
        self.used_icon_sizes: dict[str, set[int]] = {}
        self.nav_actions: dict[str, tuple[str, UiScreenTransition | None]] = {}
        self.transitions: dict[TransitionSpec, str] = {}
        self.transition_decls: list[str] = []
        self.transition_init_lines: list[str] = []
        self.gradients: dict[GradSpec, str] = {}
        self.gradient_decls: list[str] = []
        self.gradient_init_lines: list[str] = []
        self.max_grad_stops: int = 0
        self.colorkeys: dict[ColorKeySpec, str] = {}
        self.color_filters: dict[str, str] = {}
        self.color_filter_callbacks: set[str] = set()
        self.style_anims: dict[StyleAnimSpec, str] = {}
        self.extra_style_decls: list[str] = []
        self.extra_style_init_lines: list[str] = []
        self.screen_bg_style_vars: dict[int, str] = {}
        self.theme_header_lines: list[str] = []
        self.theme_c_lines: list[str] = []
        self.subject_decls: list[str] = []
        self.subject_c_lines: list[str] = []
        self.bind_helpers: dict[str, str] = {}
        self.action_helpers: dict[str, str] = {}
        self.extra_header_decls: list[str] = []
        self.extra_externs: set[str] = set()
        self.i18n_c_lines: list[str] = []
        self.anim_exec_props: set[str] = set()
        self.anim_trigger_cbs: list[str] = []
        self.overlay_c_blocks: list[str] = []
        self.overlay_cbs: dict[str, str] = {}
        self.shortcut_entries: list[tuple[int, str, str]] = []
        self.current_overlay_id: str | None = None
        self.current_load_anims: list[tuple[str, UiAnimation]] = []
        self.current_screen_prefix: str = ""
        self.handle_structs: list[str] = []
        self.screen_ex_decls: list[str] = []
        self.handlers: set[str] = set()
        self.guards: dict[str, str] = {}
        self.all_grid_lines: list[str] = []
        self.data_decls: list[str] = []
        self.data_style_decls: list[str] = []
        self.data_style_inits: list[str] = []
        self.current_data_prefix: str = ""
        self.group_decls: list[str] = []
        self.group_fns: list[str] = []
        self.screen_fns: list[str] = []
        self.function_blocks: list[str] = []
        self.class_style_index: dict[str, list[tuple[str, str]]] = {}
        self.current_handles_expr: str | None = None
        self.current_handle_root_id: str | None = None
        self.template_icon_sets: set[str] = set()
        self.icon_lookup_blocks: list[str] = []
        self.need_string_h = False
        self._template_names: set[str] = set()
        self._current_template_params: dict[str, str] | None = None
        self._has_styles_init = False

    def _handle_field(self, node_id: str) -> str:
        if self.current_handle_root_id is not None and node_id == self.current_handle_root_id:
            return "root"
        return node_id

    def _emit_handle_assign(
        self, body_lines: list[str], node_id: str, var: str, icon: bool = False
    ) -> None:
        if self.current_handles_expr is None:
            return
        field = self._handle_field(node_id) + ("_icon" if icon else "")
        body_lines.append(
            f"    if ({self.current_handles_expr}) {self.current_handles_expr}->{field} = {var};"
        )

    def _runtime_param_expr(
        self, params_expr: str, field: str, param_type: str, value_kind: str
    ) -> str:
        base = f"{params_expr}->{field}"
        if value_kind == "color" and param_type == "color":
            return f"lv_color_hex({base})"
        return base

    def _emit_runtime_property_call(
        self,
        body_lines: list[str],
        var_expr: str,
        kind: str,
        spec: dict[str, Any],
        field: str,
        param_type: str,
        params_expr: str = "params",
    ) -> None:
        params = spec.get("params", [])
        if not params:
            raise ValueError("runtime placeholder on a property without parameters")
        value_kind = str(params[0].get("value_type", {}).get("kind", ""))
        value_expr = self._runtime_param_expr(params_expr, field, param_type, value_kind)
        if kind == "label" and str(spec.get("setter")) == "lv_label_set_text":
            value_expr = self._runtime_param_expr(params_expr, field, param_type, "string")
        tail_args = [str(arg) for arg in spec.get("tail_args", [])]
        call_args = ", ".join([var_expr, value_expr, *tail_args])
        body_lines.append(f"    {spec['setter']}({call_args});")

    def _icon_lookup_fn(self, icon_set: str) -> str:
        self.used_icon_sets.add(icon_set)
        self.template_icon_sets.add(icon_set)
        if is_framework_icon_set(icon_set):
            self.guards.setdefault(
                "LV_USE_TINY_TTF",
                f"framework icon set '{icon_set}' requires LV_USE_TINY_TTF",
            )
        self.need_string_h = True
        fn = f"ui_icon_glyph_{icon_set}"
        if any(block.startswith(f"static const char *{fn}(") for block in self.icon_lookup_blocks):
            return fn
        lines = [
            f"static const char *{fn}(const char *name)",
            "{",
            '    if (name == NULL) return "";',
        ]
        for icon_name in icon_names_for_set(icon_set):
            lines.append(
                f'    if (strcmp(name, "{icon_name}") == 0) '
                f"return {icon_c_utf8_literal(icon_name, icon_set)};"
            )
        lines.extend(['    return "";', "}"])
        self.icon_lookup_blocks.append("\n".join(lines))
        return fn

    def _register_transition(self, raw_value: Any) -> str:
        spec, err = parse_transition_spec(raw_value)
        if spec is None:
            raise ValueError(err or "invalid transition descriptor")
        existing = self.transitions.get(spec)
        if existing is not None:
            return existing
        idx = len(self.transitions)
        var_name = f"ui_trans_{idx}"
        props_name = f"ui_trans_props_{idx}"
        props_init = ", ".join([*lvgl_style_prop_consts(spec.props), "0"])
        lvgl_path_cb, _css_easing = EASINGS[spec.easing]
        self.transition_decls.append(
            f"static const lv_style_prop_t {props_name}[] = {{{props_init}}};"
        )
        self.transition_decls.append(f"static lv_style_transition_dsc_t {var_name};")
        self.transition_init_lines.append(
            f"    lv_style_transition_dsc_init(&{var_name}, {props_name}, "
            f"{lvgl_path_cb}, {spec.duration_ms}, {spec.delay_ms}, NULL);"
        )
        self.transitions[spec] = var_name
        return var_name

    def _register_gradient(self, raw_value: Any) -> str:
        spec, err = parse_grad_spec(raw_value)
        if spec is None:
            raise ValueError(err or "invalid bg_grad descriptor")
        existing = self.gradients.get(spec)
        if existing is not None:
            return existing
        idx = len(self.gradients)
        var_name = f"ui_grad_{idx}"
        if len(spec.stops) > self.max_grad_stops:
            self.max_grad_stops = len(spec.stops)
        if spec.dir in COMPLEX_GRAD_DIRS:
            self.guards.setdefault(
                "LV_USE_DRAW_SW_COMPLEX_GRADIENTS",
                f"bg_grad dir '{spec.dir}' requires LV_USE_DRAW_SW_COMPLEX_GRADIENTS",
            )
        self.gradient_decls.append(f"static lv_grad_dsc_t {var_name};")
        ext_const = GRAD_EXTENDS[spec.extend]
        if spec.dir == "ver":
            self.gradient_init_lines.append(f"    lv_grad_vertical_init(&{var_name});")
        elif spec.dir == "hor":
            self.gradient_init_lines.append(f"    lv_grad_horizontal_init(&{var_name});")
        elif spec.dir == "linear":
            self.gradient_init_lines.append(
                f"    lv_grad_linear_init(&{var_name}, {spec.from_x}, {spec.from_y}, "
                f"{spec.to_x}, {spec.to_y}, {ext_const});"
            )
        elif spec.dir == "radial":
            self.gradient_init_lines.append(
                f"    lv_grad_radial_init(&{var_name}, {spec.from_x}, {spec.from_y}, "
                f"{spec.to_x}, {spec.to_y}, {ext_const});"
            )
        else:
            self.gradient_init_lines.append(
                f"    lv_grad_conical_init(&{var_name}, {spec.from_x}, {spec.from_y}, "
                f"{spec.start_angle}, {spec.end_angle}, {ext_const});"
            )
        colors_init = ", ".join(_format_color(s.color) for s in spec.stops)
        opas_init = ", ".join(str(s.opa) for s in spec.stops)
        fracs_init = ", ".join(str(s.frac) for s in spec.stops)
        self.gradient_init_lines.extend(
            [
                f"    {{ const lv_color_t {var_name}_c[] = {{{colors_init}}};",
                f"      const lv_opa_t {var_name}_o[] = {{{opas_init}}};",
                f"      const uint8_t {var_name}_f[] = {{{fracs_init}}};",
                f"      lv_grad_init_stops(&{var_name}, {var_name}_c, "
                f"{var_name}_o, {var_name}_f, {len(spec.stops)}); }}",
            ]
        )
        self.gradients[spec] = var_name
        return var_name

    def _register_colorkey(self, raw_value: Any) -> str:
        spec, err = parse_colorkey_spec(raw_value)
        if spec is None:
            raise ValueError(err or "invalid image_colorkey")
        existing = self.colorkeys.get(spec)
        if existing is not None:
            return existing
        var_name = f"ui_colorkey_{len(self.colorkeys)}"
        self.extra_style_decls.append(f"static lv_image_colorkey_t {var_name};")
        self.extra_style_init_lines.append(f"    {var_name}.low = {_format_color(spec.low)};")
        self.extra_style_init_lines.append(f"    {var_name}.high = {_format_color(spec.high)};")
        self.colorkeys[spec] = var_name
        return var_name

    def _register_color_filter(self, raw_value: Any) -> str:
        sym, err = parse_color_filter_ref(raw_value)
        if sym is None:
            raise ValueError(err or "invalid color_filter_dsc")
        existing = self.color_filters.get(sym)
        if existing is not None:
            return existing
        var_name = f"ui_cfilter_{len(self.color_filters)}"
        self.color_filter_callbacks.add(sym)
        self.extra_style_decls.append(f"static lv_color_filter_dsc_t {var_name};")
        self.extra_style_init_lines.append(f"    lv_color_filter_dsc_init(&{var_name}, {sym});")
        self.color_filters[sym] = var_name
        return var_name

    def _register_style_anim(self, raw_value: Any) -> str:
        spec, err = parse_style_anim_spec(raw_value)
        if spec is None:
            raise ValueError(err or "invalid style anim")
        existing = self.style_anims.get(spec)
        if existing is not None:
            return existing
        var_name = f"ui_style_anim_{len(self.style_anims)}"
        parsed_ease = parse_easing(spec.easing, allow_cubic_bezier=True)
        assert parsed_ease is not None
        lvgl_cb, bezier, _css = parsed_ease
        rep = "LV_ANIM_REPEAT_INFINITE" if spec.repeat_count == 0 else str(spec.repeat_count)
        self.extra_style_decls.append(f"static lv_anim_t {var_name};")
        self.extra_style_init_lines.extend(
            [
                f"    lv_anim_init(&{var_name});",
                f"    lv_anim_set_duration(&{var_name}, {spec.duration_ms});",
                f"    lv_anim_set_delay(&{var_name}, {spec.delay_ms});",
                f"    lv_anim_set_repeat_count(&{var_name}, {rep});",
                f"    lv_anim_set_path_cb(&{var_name}, {lvgl_cb});",
            ]
        )
        if bezier is not None:
            bx1, by1, bx2, by2 = bezier
            self.extra_style_init_lines.append(
                f"    lv_anim_set_bezier3_param(&{var_name}, "
                f"LV_BEZIER_VAL_FLOAT({bx1:g}), LV_BEZIER_VAL_FLOAT({by1:g}), "
                f"LV_BEZIER_VAL_FLOAT({bx2:g}), LV_BEZIER_VAL_FLOAT({by2:g}));"
            )
        if spec.reverse_duration_ms > 0:
            self.extra_style_init_lines.append(
                f"    lv_anim_set_reverse_duration(&{var_name}, {spec.reverse_duration_ms});"
            )
        self.style_anims[spec] = var_name
        return var_name

    def _register_bitmap_mask(self, raw_value: Any) -> str:
        sym, err = parse_bitmap_mask_ref(raw_value)
        if sym is None:
            raise ValueError(err or "invalid bitmap_mask_src")
        self.asset_symbols.add(sym)
        return f"&{sym}"

    def _emit_subjects(self) -> None:
        if not self.document.state:
            return
        self.guards.setdefault("LV_USE_OBSERVER", "reactive state bindings require LV_USE_OBSERVER")
        self.subject_decls.append("void ui_init_subjects(void);")
        decls: list[str] = []
        init_lines: list[str] = [
            "static bool ui_subjects_initialized = false;",
            "void ui_init_subjects(void)",
            "{",
            "    if (ui_subjects_initialized) return;",
            "    ui_subjects_initialized = true;",
        ]
        getters: list[str] = []
        for name in sorted(self.document.state):
            var = self.document.state[name]
            subj_var = f"ui_subj_{name}"
            getter_name = f"ui_get_subject_{name}"
            self.subject_decls.append(f"lv_subject_t *{getter_name}(void);")
            decls.append(f"static lv_subject_t *{subj_var} = NULL;")
            if var.type == "string":
                buf_var = f"{subj_var}_buf"
                prev_var = f"{subj_var}_prev"
                decls.append(f"static char {buf_var}[{var.buffer_size}];")
                decls.append(f"static char {prev_var}[{var.buffer_size}];")
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_STRING);")
                init_lines.append(
                    f"    lv_subject_set_string_buffer_static({subj_var}, "
                    f"{buf_var}, {prev_var}, {var.buffer_size});"
                )
                init_lines.append(
                    f"    lv_subject_set_string({subj_var}, {_escape_c_string(str(var.default))});"
                )
            elif var.type == "bool":
                val = 1 if var.default else 0
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_INT);")
                init_lines.append(f"    lv_subject_set_int({subj_var}, {val});")
            elif var.type == "float":
                self.guards.setdefault("LV_USE_FLOAT", "float state subjects require LV_USE_FLOAT")
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_FLOAT);")
                if var.min is not None:
                    init_lines.append(
                        f"    lv_subject_set_min_value_float({subj_var}, {_format_float(var.min)});"
                    )
                if var.max is not None:
                    init_lines.append(
                        f"    lv_subject_set_max_value_float({subj_var}, {_format_float(var.max)});"
                    )
                assert isinstance(var.default, (int, float)) and not isinstance(var.default, bool)
                init_lines.append(
                    f"    lv_subject_set_float({subj_var}, {_format_float(float(var.default))});"
                )
            elif var.type == "color":
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_COLOR);")
                init_lines.append(
                    f"    lv_subject_set_color({subj_var}, {_format_color(str(var.default))});"
                )
            elif var.type == "pointer":
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_POINTER);")
                if isinstance(var.default, str) and var.default.startswith("&"):
                    sym = var.default[1:]
                    self.asset_symbols.add(sym)
                    ptr_expr = f"(void *)&{sym}"
                else:
                    ptr_expr = "NULL"
                init_lines.append(f"    lv_subject_set_pointer({subj_var}, {ptr_expr});")
            else:
                init_lines.append(f"    {subj_var} = lv_subject_create(LV_SUBJECT_TYPE_INT);")
                if var.min is not None:
                    min_i = _format_int(int(var.min))
                    init_lines.append(f"    lv_subject_set_min_value_int({subj_var}, {min_i});")
                if var.max is not None:
                    max_i = _format_int(int(var.max))
                    init_lines.append(f"    lv_subject_set_max_value_int({subj_var}, {max_i});")
                assert isinstance(var.default, int) and not isinstance(var.default, bool)
                init_lines.append(
                    f"    lv_subject_set_int({subj_var}, {_format_int(var.default)});"
                )
            getters.append(
                f"lv_subject_t *{getter_name}(void)\n{{\n    ui_init_subjects();\n"
                f"    return {subj_var};\n}}"
            )
        init_lines.append("}")
        self.need_string_h = True
        self.subject_decls.append("lv_subject_t *ui_get_subject_by_name(const char *name);")
        lookup_lines = [
            "lv_subject_t *ui_get_subject_by_name(const char *name)",
            "{",
            "    ui_init_subjects();",
            "    if (name == NULL) return NULL;",
        ]
        for name in sorted(self.document.state):
            lookup_lines.append(
                f'    if (strcmp(name, "{name}") == 0) return ui_get_subject_{name}();'
            )
        lookup_lines.extend(["    return NULL;", "}"])
        getters.append("\n".join(lookup_lines))
        self.subject_c_lines = [*decls, "", *init_lines, "", *getters]

    def _emit_translations(self) -> None:
        trans = self.document.translations
        if not trans:
            return
        self.guards.setdefault("LV_USE_TRANSLATION", "translations require LV_USE_TRANSLATION")
        langs = sorted(trans)
        all_tags = sorted({tag for entries in trans.values() for tag in entries})
        default_lang = self.document.default_language or langs[0]
        langs_init = ", ".join([*(_escape_c_string(lg) for lg in langs), "NULL"])
        tags_init = ", ".join([*(_escape_c_string(tg) for tg in all_tags), "NULL"])
        # LVGL's static pack is indexed tag-major (see lv_translation.c:
        # translation_p + language_cnt * tag_index), so emit row-per-tag.
        flat_vals: list[str] = []
        for tg in all_tags:
            for lg in langs:
                entries = trans[lg]
                fallback = trans.get(default_lang, {})
                flat_vals.append(_escape_c_string(entries.get(tg, fallback.get(tg, tg))))
        vals_init = ", ".join(flat_vals)
        self.extra_header_decls.extend(
            [
                "void ui_init_translations(void);",
                "void ui_set_language(const char *lang);",
            ]
        )
        self.i18n_c_lines = [
            f"static const char * const ui_i18n_langs[] = {{{langs_init}}};",
            f"static const char * const ui_i18n_tags[] = {{{tags_init}}};",
            f"static const char * const ui_i18n_strings[] = {{{vals_init}}};",
            "static bool ui_i18n_initialized = false;",
            "void ui_init_translations(void)",
            "{",
            "    if (ui_i18n_initialized) return;",
            "    ui_i18n_initialized = true;",
            "    lv_translation_add_static(ui_i18n_langs, ui_i18n_tags, ui_i18n_strings);",
            f"    lv_translation_set_language({_escape_c_string(default_lang)});",
            "}",
            "void ui_set_language(const char *lang)",
            "{",
            "    ui_init_translations();",
            "    lv_translation_set_language(lang);",
            "}",
        ]

    def _emit_template_update_node(
        self,
        node: UiNode,
        body_lines: list[str],
        params: dict[str, str],
    ) -> None:
        var = f"item->{self._handle_field(node.id)}"
        for prop_name in sorted(node.properties):
            value = node.properties[prop_name]
            ph_field = parse_placeholder(value)
            if ph_field is None:
                continue
            canonical, spec = resolve_widget_property(node.kind, prop_name)
            if spec is None or spec.get("creation_only"):
                continue
            assert canonical is not None
            self._emit_runtime_property_call(
                body_lines,
                var,
                node.kind,
                spec,
                ph_field,
                params[ph_field],
            )
        if node.icon is not None:
            icon_field = parse_placeholder(node.icon)
            if icon_field is not None:
                icon_set = self.document.icon_set
                lookup = self._icon_lookup_fn(icon_set)
                icon_handle = f"item->{self._handle_field(node.id)}_icon"
                body_lines.append(
                    f"    lv_label_set_text({icon_handle}, {lookup}(params->{icon_field}));"
                )
        for flag in node.flags:
            cond = parse_conditional_placeholder(flag)
            if cond is not None:
                body_lines.append(_emit_flag_set_call(var, cond[1], f"params->{cond[0]}"))
        for state in node.states:
            cond = parse_conditional_placeholder(state)
            if cond is not None:
                body_lines.append(_emit_state_set_call(var, cond[1], f"params->{cond[0]}"))
        for child in node.children:
            self._emit_template_update_node(child, body_lines, params)

    def _emit_templates(self) -> None:
        for name in sorted(self.document.templates):
            template = self.document.templates[name]
            params = {k: v.type for k, v in template.params.items()}
            prefix = f"ui_template_{name}"
            params_type = f"{prefix}_params_t"
            handle_type = f"{prefix}_t"
            entries: list[tuple[UiNode, str]] = []
            _collect_nodes(template.root, f"$.templates.{name}.root", entries)
            _collect_guards(entries, self.document, self.guards)
            for node, _p in entries:
                self.handlers.update(node.events.values())

            grid_lines, grid_refs = _emit_grid_arrays(entries, f"tpl_{name}_")
            self.all_grid_lines.extend(grid_lines)

            # Parameter and handle structs.
            params_fields: list[str] = []
            for pname in sorted(template.params):
                ptype = template.params[pname].type
                params_fields.append(f"    {PARAM_C_TYPES[ptype]} {pname};")
            if not params_fields:
                params_fields.append("    uint8_t _unused;")
            handle_fields = ["    lv_obj_t *root;"]
            icon_fields: set[str] = set()
            for node, _p in entries:
                if node.id != template.root.id:
                    handle_fields.append(f"    lv_obj_t *{node.id};")
                if node.icon is not None and parse_placeholder(node.icon) is not None:
                    base_field = "root" if node.id == template.root.id else node.id
                    icon_field = f"{base_field}_icon"
                    if icon_field not in icon_fields:
                        icon_fields.add(icon_field)
                        handle_fields.append(f"    lv_obj_t *{icon_field};")
            struct_decls = [
                "typedef struct {",
                *params_fields,
                f"}} {params_type};",
                "",
                "typedef struct {",
                *handle_fields,
                f"}} {handle_type};",
                "",
                f"void {prefix}_create(lv_obj_t *parent, const {params_type} *params, "
                f"{handle_type} *out);",
                f"void {prefix}_update({handle_type} *item, const {params_type} *params);",
                f"void {prefix}_render(lv_obj_t *parent, const {params_type} *items, "
                f"uint32_t count, {handle_type} *out_items);",
                f"void {prefix}_clear(lv_obj_t *parent);",
                f"lv_obj_t *{prefix}_lookup({handle_type} *item, const char *id);",
            ]
            self.extra_header_decls.extend(struct_decls)
            self.extra_header_decls.append("")

            # Create function body reuses the normal node emitter.
            old_handles = self.current_handles_expr
            old_root = self.current_handle_root_id
            old_params = self._current_template_params
            old_overlay = self.current_overlay_id
            old_prefix = self.current_screen_prefix
            old_load = self.current_load_anims
            old_data_prefix = self.current_data_prefix
            self.current_overlay_id = None
            self.current_screen_prefix = f"tpl_{name}_"
            self.current_load_anims = []
            self.current_handles_expr = "out"
            self.current_handle_root_id = template.root.id
            self._current_template_params = params
            self.current_data_prefix = f"tpl_{name}_"
            root_var = f"ui_{template.root.id}"
            create_body: list[str] = [
                "    if (params == NULL) return;",
            ]
            if self._has_styles_init:
                create_body.append("    ui_init_styles();")
            if self.subject_c_lines:
                create_body.append("    ui_init_subjects();")
            if self.i18n_c_lines:
                create_body.append("    ui_init_translations();")
            deferred: list[_DeferredCall] = []
            focus_items: list[tuple[int, int, str]] = []
            self._emit_node(
                template.root,
                "parent",
                f"$.templates.{name}.root",
                create_body,
                grid_refs,
                deferred,
                focus_items,
            )
            for call in deferred:
                self._emit_property_call(create_body, f"ui_{call.widget_id}", call.spec, call.value)
            create_body = _mark_unused_locals(create_body, root_var)

            update_body: list[str] = [
                "    if (item == NULL || params == NULL) return;",
            ]
            self._emit_template_update_node(template.root, update_body, params)
            if len(update_body) == 1:
                update_body.append("    (void)item;")

            create_block = "\n".join(
                [
                    f"void {prefix}_create(lv_obj_t *parent, const {params_type} *params, "
                    f"{handle_type} *out)",
                    "{",
                    *create_body,
                    "}",
                ]
            )
            update_block = "\n".join(
                [
                    f"void {prefix}_update({handle_type} *item, const {params_type} *params)",
                    "{",
                    *update_body,
                    "}",
                ]
            )
            render_block = "\n".join(
                [
                    f"void {prefix}_render(lv_obj_t *parent, const {params_type} *items, "
                    f"uint32_t count, {handle_type} *out_items)",
                    "{",
                    "    if (parent == NULL) return;",
                    "    lv_obj_clean(parent);",
                    "    if (items == NULL) return;",
                    "    for (uint32_t i = 0; i < count; ++i) {",
                    f"        {prefix}_create(parent, &items[i], "
                    "out_items != NULL ? &out_items[i] : NULL);",
                    "    }",
                    "}",
                ]
            )
            clear_block = "\n".join(
                [
                    f"void {prefix}_clear(lv_obj_t *parent)",
                    "{",
                    "    if (parent != NULL) lv_obj_clean(parent);",
                    "}",
                ]
            )
            self.need_string_h = True
            lookup_lines = [
                f"lv_obj_t *{prefix}_lookup({handle_type} *item, const char *id)",
                "{",
                "    if (item == NULL || id == NULL) return NULL;",
                '    if (strcmp(id, "root") == 0) return item->root;',
            ]
            for field in sorted(icon_fields):
                lookup_lines.append(
                    f"    if (strcmp(id, {_escape_c_string(field)}) == 0) return item->{field};"
                )
            for node, _p in entries:
                if node.id == template.root.id:
                    continue
                lookup_lines.append(
                    f"    if (strcmp(id, {_escape_c_string(node.id)}) == 0) return item->{node.id};"
                )
            lookup_lines.extend(["    return NULL;", "}"])
            lookup_block = "\n".join(lookup_lines)
            self.function_blocks.append(
                "\n\n".join([create_block, update_block, render_block, clear_block, lookup_block])
            )
            self.current_handles_expr = old_handles
            self.current_handle_root_id = old_root
            self._current_template_params = old_params
            self.current_overlay_id = old_overlay
            self.current_screen_prefix = old_prefix
            self.current_load_anims = old_load
            self.current_data_prefix = old_data_prefix

    def _emit_overlays(self, has_styles: bool) -> None:
        for overlay in self.document.overlays:
            oid = overlay.id
            ovar = f"ui_overlay_{oid}"
            open_fn = f"ui_open_overlay_{oid}"
            close_fn = f"ui_close_overlay_{oid}"
            del_cb = f"ui_overlay_deleted_{oid}"
            self.extra_header_decls.append(f"lv_obj_t *{open_fn}(void);")
            self.extra_header_decls.append(f"void {close_fn}(void);")

            entries: list[tuple[UiNode, str]] = []
            _collect_nodes(overlay.root, f"$.overlays.{oid}.root", entries)
            _collect_guards(entries, self.document, self.guards)
            for node, _p in entries:
                self.handlers.update(node.events.values())

            grid_lines, grid_refs = _emit_grid_arrays(entries, f"ov_{oid}_")
            self.all_grid_lines.extend(grid_lines)

            overlay_handle_type = f"ui_overlay_{oid}_t"
            overlay_fields = ["    lv_obj_t *root;"]
            for node, _p in entries:
                if node.id != "root":
                    overlay_fields.append(f"    lv_obj_t *{node.id};")
            self.handle_structs.extend(
                [
                    "typedef struct {",
                    *overlay_fields,
                    f"}} {overlay_handle_type};",
                    "",
                ]
            )
            self.extra_header_decls.append(
                f"lv_obj_t *ui_open_overlay_{oid}_ex({overlay_handle_type} *handles);"
            )
            overlay_lookup_fn = f"ui_overlay_{oid}_lookup"
            self.extra_header_decls.append(
                f"lv_obj_t *{overlay_lookup_fn}({overlay_handle_type} *handles, const char *id);"
            )

            self.current_overlay_id = oid
            self.current_handles_expr = "handles"
            self.current_handle_root_id = None
            self._current_template_params = None
            self.current_load_anims = []
            self.current_screen_prefix = f"ov_{oid}_"
            body_lines: list[str] = [
                f"    if ({ovar} != NULL) return {ovar};",
            ]
            if has_styles:
                body_lines.append("    ui_init_styles();")
            if self.subject_c_lines:
                body_lines.append("    ui_init_subjects();")
            if self.i18n_c_lines:
                body_lines.append("    ui_init_translations();")
            body_lines.extend(
                [
                    f"    {ovar} = lv_obj_create(lv_layer_top());",
                    f"    lv_obj_set_size({ovar}, lv_pct(100), lv_pct(100));",
                    f"    lv_obj_set_style_pad_all({ovar}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);",
                    f"    lv_obj_set_style_border_width({ovar}, 0, "
                    "LV_PART_MAIN | LV_STATE_DEFAULT);",
                    f"    lv_obj_set_style_radius({ovar}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);",
                    f"    lv_obj_set_scrollbar_mode({ovar}, LV_SCROLLBAR_MODE_OFF);",
                ]
            )
            body_lines.append(f"    if (handles) handles->root = {ovar};")
            if overlay.modal:
                body_lines.append(
                    f"    lv_obj_set_style_bg_color({ovar}, "
                    f"{_format_color(overlay.scrim_color)}, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
                body_lines.append(
                    f"    lv_obj_set_style_bg_opa({ovar}, {overlay.scrim_opa}, "
                    "LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            else:
                body_lines.append(
                    f"    lv_obj_set_style_bg_opa({ovar}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
                body_lines.append(f"    lv_obj_set_clickable({ovar}, false);")
                body_lines.append(f"    lv_obj_set_scrollable({ovar}, false);")
            body_lines.append(f"    lv_obj_add_event_cb({ovar}, {del_cb}, LV_EVENT_DELETE, NULL);")
            deferred: list[_DeferredCall] = []
            focus_items: list[tuple[int, int, str]] = []
            self._emit_node(
                overlay.root,
                ovar,
                f"$.overlays.{oid}.root",
                body_lines,
                grid_refs,
                deferred,
                focus_items,
            )
            for call in deferred:
                self._emit_property_call(body_lines, f"ui_{call.widget_id}", call.spec, call.value)
            body_lines.append(f"    return {ovar};")
            body_lines = _mark_unused_locals(body_lines, ovar)
            self.current_overlay_id = None
            self.current_handles_expr = None

            uses_close_cb = any(n.close_overlay for n, _p in entries)
            close_cb = f"ui_close_overlay_cb_{oid}"
            block_lines = [
                f"static lv_obj_t *{ovar} = NULL;",
                f"static void {del_cb}(lv_event_t *e)",
                "{",
                "    (void)e;",
                f"    {ovar} = NULL;",
                "}",
                f"void {close_fn}(void)",
                "{",
                f"    if ({ovar} != NULL) {{",
                f"        lv_obj_delete({ovar});",
                f"        {ovar} = NULL;",
                "    }",
                "}",
            ]
            if uses_close_cb:
                block_lines.extend(
                    [
                        f"static void {close_cb}(lv_event_t *e)",
                        "{",
                        "    (void)e;",
                        f"    {close_fn}();",
                        "}",
                    ]
                )
            block_lines.extend(
                [
                    f"lv_obj_t *ui_open_overlay_{oid}_ex({overlay_handle_type} *handles)",
                    "{",
                    *body_lines,
                    "}",
                    f"lv_obj_t *ui_open_overlay_{oid}(void)",
                    "{",
                    f"    return ui_open_overlay_{oid}_ex(NULL);",
                    "}",
                ]
            )
            self.need_string_h = True
            lookup_lines = [
                f"lv_obj_t *{overlay_lookup_fn}({overlay_handle_type} *handles, const char *id)",
                "{",
                "    if (handles == NULL || id == NULL) return NULL;",
                '    if (strcmp(id, "root") == 0) return handles->root;',
            ]
            for node, _p in entries:
                if node.id != "root":
                    lookup_lines.append(
                        f"    if (strcmp(id, {_escape_c_string(node.id)}) == 0) "
                        f"return handles->{node.id};"
                    )
            lookup_lines.extend(["    return NULL;", "}"])
            block_lines.extend(["", *lookup_lines])
            self.overlay_c_blocks.append("\n".join(block_lines))
            uses_open_cb = any(
                n.open_overlay == oid
                for s in self.document.all_screens()
                for n, _p in _collect_all_nodes(s.root)
            )
            if uses_open_cb:
                open_cb = f"ui_open_overlay_cb_{oid}"
                self.overlay_cbs[open_cb] = (
                    f"static void {open_cb}(lv_event_t *e)\n{{\n    (void)e;\n    {open_fn}();\n}}"
                )

    def _emit_shortcut_lines(self) -> list[str]:
        if not self.shortcut_entries:
            return []
        self.extra_header_decls.extend(
            [
                "typedef enum {",
                "    UI_MOD_NONE = 0,",
                "    UI_MOD_CTRL = 1,",
                "    UI_MOD_SHIFT = 2,",
                "    UI_MOD_ALT = 4",
                "} ui_mod_t;",
                "bool ui_handle_shortcut(uint32_t key, uint8_t mods);",
            ]
        )
        seen: set[tuple[int, str]] = set()
        lines = [
            "bool ui_handle_shortcut(uint32_t key, uint8_t mods)",
            "{",
        ]
        for mods, key_expr, action_call in self.shortcut_entries:
            if (mods, key_expr) in seen:
                continue
            seen.add((mods, key_expr))
            lines.append(
                f"    if (mods == {mods}U && key == (uint32_t){key_expr}) "
                f"{{ {action_call}; return true; }}"
            )
        lines.extend(["    return false;", "}"])
        return lines

    def _collect_theme_color_bindings(
        self, theme_names: list[str], screens: tuple[Any, ...]
    ) -> tuple[list[str], list[tuple[str, str, str]], list[tuple[int, str]]]:
        color_re = re.compile(r"^#[0-9A-Fa-f]{6}$")
        style_updates: list[tuple[str, str, str]] = []
        screen_updates: list[tuple[int, str]] = []
        used_tokens: set[str] = set()

        def _is_shared_color_token(tok: str) -> bool:
            return all(
                isinstance(self.document.themes[t].get(tok), str)
                and bool(color_re.fullmatch(str(self.document.themes[t][tok])))
                for t in theme_names
            )

        for path, tok in sorted(self.document.theme_bindings.items()):
            if not _is_shared_color_token(tok):
                continue
            if path.startswith("$.style_classes."):
                parts = path.removeprefix("$.style_classes.").split(".")
                if len(parts) != 4:
                    continue
                cls_name, part, state_key, prop_name = parts
                spec = STYLE_PROPERTIES.get(prop_name)
                if not spec or spec.get("classification") != "property":
                    continue
                params = spec.get("params", [])
                if len(params) != 1 or params[0].get("value_type", {}).get("kind") != "color":
                    continue
                if prop_name in self.document.style_classes.get(cls_name, {}).get(part, {}).get(
                    state_key, {}
                ):
                    style_var = _style_var_name(cls_name, part, state_key)
                    setter = str(spec["setter"]).replace("lv_obj_set_style_", "lv_style_set_")
                    style_updates.append((style_var, setter, tok))
                    used_tokens.add(tok)
            elif path == "$.screen.background_color" and len(screens) >= 1:
                screen_updates.append((0, tok))
                used_tokens.add(tok)
            elif path.startswith("$.screens[") and path.endswith("].background_color"):
                match = re.fullmatch(r"\$\.screens\[(\d+)\]\.background_color", path)
                if match:
                    s_idx = int(match.group(1)) + 1
                    if s_idx < len(screens):
                        screen_updates.append((s_idx, tok))
                        used_tokens.add(tok)
        return sorted(used_tokens), style_updates, screen_updates

    def _emit_runtime_themes(self, screens: tuple[Any, ...]) -> None:
        theme_names = sorted(self.document.themes)
        if len(theme_names) < 2 or not self.document.theme_bindings:
            return
        tokens, style_updates, screen_updates = self._collect_theme_color_bindings(
            theme_names, screens
        )
        if not tokens:
            return
        enum_items = [
            f"    UI_THEME_{t.upper()} = {idx}" + ("," if idx < len(theme_names) - 1 else "")
            for idx, t in enumerate(theme_names)
        ]
        self.theme_header_lines = [
            "typedef enum {",
            *enum_items,
            "} ui_theme_id_t;",
            "void ui_set_theme(ui_theme_id_t theme);",
            "ui_theme_id_t ui_get_theme(void);",
        ]
        active_name = self.document.theme or theme_names[0]
        active_idx = theme_names.index(active_name) if active_name in theme_names else 0
        struct_fields = [f"    uint32_t {tok};" for tok in tokens]
        palette_rows: list[str] = []
        for t in theme_names:
            vals = ", ".join(f"0x{str(self.document.themes[t][tok])[1:].upper()}" for tok in tokens)
            palette_rows.append(f"    {{{vals}}}, /* {t} */")
        for s_idx, _tok in screen_updates:
            self.screen_bg_style_vars[s_idx] = f"ui_style_screen_bg_{screens[s_idx].id}"
        apply_lines: list[str] = []
        for style_var, setter, tok in style_updates:
            apply_lines.append(f"    {setter}(&{style_var}, lv_color_hex(p->{tok}));")
        for s_idx, tok in screen_updates:
            svar = self.screen_bg_style_vars[s_idx]
            apply_lines.append(f"    lv_style_set_bg_color(&{svar}, lv_color_hex(p->{tok}));")
        self.theme_c_lines = [
            "typedef struct {",
            *struct_fields,
            "} ui_theme_palette_t;",
            f"static const ui_theme_palette_t ui_theme_palettes[{len(theme_names)}] = {{",
            *palette_rows,
            "};",
            f"static ui_theme_id_t ui_current_theme = (ui_theme_id_t){active_idx};",
            "ui_theme_id_t ui_get_theme(void)",
            "{",
            "    return ui_current_theme;",
            "}",
            "void ui_set_theme(ui_theme_id_t theme)",
            "{",
            f"    if ((int)theme < 0 || (int)theme >= {len(theme_names)}) return;",
            "    ui_current_theme = theme;",
            "    ui_init_styles();",
            "    const ui_theme_palette_t *p = &ui_theme_palettes[(int)theme];",
            *apply_lines,
            "    lv_obj_report_style_change(NULL);",
            "}",
        ]

    def _nav_fn_name(self, target_id: str, st: UiScreenTransition | None) -> str:
        if st is None or st.type == "none":
            return f"ui_nav_to_{target_id}"
        auto_flag = 1 if st.auto_delete else 0
        return f"ui_nav_to_{target_id}_{st.type}_{st.duration_ms}_{st.delay_ms}_{auto_flag}"

    def _format_font_expr(self, value: Any) -> str:
        resolved = resolve_font(value)
        if resolved is None:
            raise ValueError(f"invalid font reference: {value!r}")
        kind, payload = resolved
        if kind == "builtin":
            assert isinstance(payload, FontSpec)
            self.guards.setdefault(
                payload.lvgl_guard,
                f"font '{payload.name}' requires {payload.lvgl_guard}",
            )
            return f"&{payload.lvgl_symbol}"
        symbol = str(payload)
        font_def = self.document.fonts.get(symbol)
        if font_def is not None and font_def.data_base64 is not None:
            self.packed_font_symbols.add(symbol)
            return f"ui_get_font_{symbol}()"
        self.font_symbols.add(symbol)
        return f"&{symbol}"

    def _emit_style_classes(self, screens: tuple[Any, ...]) -> list[str]:
        # Pre-collect inline transitions, gradients, and Wave B widget data styles
        # so ui_init_styles initializes every static descriptor before binding.
        multi_screen = len(screens) > 1
        precollect_entries: list[tuple[list[tuple[UiNode, str]], str]] = []
        for screen in screens:
            entries: list[tuple[UiNode, str]] = []
            _collect_nodes(screen.root, "", entries)
            precollect_entries.append((entries, f"{screen.id}_" if multi_screen else ""))
        for tname, template in sorted(self.document.templates.items()):
            entries = []
            _collect_nodes(template.root, "", entries)
            precollect_entries.append((entries, f"tpl_{tname}_"))
        for entries, prefix in precollect_entries:
            for node, _p in entries:
                for _part, states in sorted(node.styles.items()):
                    for _state_key, props in sorted(states.items()):
                        if "transition" in props:
                            self._register_transition(props["transition"])
                        if "bg_grad" in props:
                            self._register_gradient(props["bg_grad"])
                        if "image_colorkey" in props:
                            self._register_colorkey(props["image_colorkey"])
                        if "color_filter_dsc" in props:
                            self._register_color_filter(props["color_filter_dsc"])
                        if "anim" in props:
                            self._register_style_anim(props["anim"])
                        if "bitmap_mask_src" in props:
                            self._register_bitmap_mask(props["bitmap_mask_src"])
                if node.kind == "spangroup" and node.data:
                    for span in node.data.get("spans", []):  # type: ignore[union-attr]
                        if isinstance(span, dict) and "font" in span:
                            self._format_font_expr(span["font"])
                if node.kind == "scale" and node.data:
                    sections_list = node.data.get("sections", [])
                    assert isinstance(sections_list, list)
                    for idx, sec in enumerate(sections_list):
                        if isinstance(sec, dict) and ("color" in sec or "width" in sec):
                            svar = f"ui_{prefix}{node.id}_sec_{idx}_style"
                            self.data_style_decls.append(f"static lv_style_t {svar};")
                            self.data_style_inits.append(f"    lv_style_init(&{svar});")
                            if "color" in sec:
                                c = _format_color(str(sec["color"]))
                                self.data_style_inits.append(
                                    f"    lv_style_set_arc_color(&{svar}, {c});"
                                )
                                self.data_style_inits.append(
                                    f"    lv_style_set_line_color(&{svar}, {c});"
                                )
                            if "width" in sec:
                                w = int(sec["width"])  # type: ignore[arg-type]
                                self.data_style_inits.append(
                                    f"    lv_style_set_arc_width(&{svar}, {w});"
                                )
                                self.data_style_inits.append(
                                    f"    lv_style_set_line_width(&{svar}, {w});"
                                )

        var_decls: list[str] = []
        screen_bg_inits: list[str] = []
        for s_idx in sorted(self.screen_bg_style_vars):
            svar = self.screen_bg_style_vars[s_idx]
            bg_hex = screens[s_idx].background_color
            var_decls.append(f"static lv_style_t {svar};")
            screen_bg_inits.append(f"    lv_style_init(&{svar});")
            if bg_hex is not None:
                screen_bg_inits.append(
                    f"    lv_style_set_bg_color(&{svar}, {_format_color(bg_hex)});"
                )

        class_init_lines: list[str] = []
        for cls_name in sorted(self.document.style_classes):
            cls_styles = self.document.style_classes[cls_name]
            entries_cls: list[tuple[str, str]] = []
            for part in sorted(cls_styles):
                states = cls_styles[part]
                for state_key in sorted(states):
                    props = states[state_key]
                    if not props:
                        continue
                    var_name = _style_var_name(cls_name, part, state_key)
                    selector = _format_selector(part, state_key)
                    var_decls.append(f"static lv_style_t {var_name};")
                    class_init_lines.append(f"    lv_style_init(&{var_name});")
                    for prop_name in sorted(props):
                        if prop_name == "text_font":
                            font_expr = self._format_font_expr(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_text_font(&{var_name}, {font_expr});"
                            )
                            continue
                        if prop_name == "transition":
                            trans_var = self._register_transition(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_transition(&{var_name}, &{trans_var});"
                            )
                            continue
                        if prop_name == "bg_grad":
                            grad_var = self._register_gradient(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_bg_grad(&{var_name}, &{grad_var});"
                            )
                            continue
                        if prop_name == "image_colorkey":
                            ck_var = self._register_colorkey(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_image_colorkey(&{var_name}, &{ck_var});"
                            )
                            continue
                        if prop_name == "color_filter_dsc":
                            cf_var = self._register_color_filter(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_color_filter_dsc(&{var_name}, &{cf_var});"
                            )
                            continue
                        if prop_name == "bitmap_mask_src":
                            bm_expr = self._register_bitmap_mask(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_bitmap_mask_src(&{var_name}, {bm_expr});"
                            )
                            continue
                        if prop_name == "anim":
                            sa_var = self._register_style_anim(props[prop_name])
                            class_init_lines.append(
                                f"    lv_style_set_anim(&{var_name}, &{sa_var});"
                            )
                            continue
                        spec = STYLE_PROPERTIES[prop_name]
                        allow_size_expr = bool(spec.get("accepts_size_expr", False)) or (
                            spec.get("name") == "size"
                        )
                        args = _format_spec_args(
                            props[prop_name],
                            spec,
                            allow_size_expr=allow_size_expr,
                            asset_symbols=self.asset_symbols,
                        )
                        setter = str(spec["setter"]).replace("lv_obj_set_style_", "lv_style_set_")
                        class_init_lines.append(f"    {setter}(&{var_name}, {', '.join(args)});")
                    entries_cls.append((var_name, selector))
            self.class_style_index[cls_name] = entries_cls

        if (
            not self.transition_decls
            and not self.gradient_decls
            and not self.extra_style_decls
            and not self.data_style_decls
            and not var_decls
        ):
            return []
        init_lines: list[str] = [
            "static bool ui_styles_initialized = false;",
            "static void ui_init_styles(void)",
            "{",
            "    if (ui_styles_initialized) return;",
            "    ui_styles_initialized = true;",
            *self.transition_init_lines,
            *self.gradient_init_lines,
            *self.extra_style_init_lines,
            *self.data_style_inits,
            *screen_bg_inits,
            *class_init_lines,
            "}",
        ]
        style_helper_lines: list[str] = []
        non_empty_classes = [
            cls_name
            for cls_name in sorted(self.class_style_index)
            if self.class_style_index[cls_name]
        ]
        if non_empty_classes:
            self.need_string_h = True
            self.extra_header_decls.append(
                "void ui_apply_style_class(lv_obj_t *obj, const char *class_name);"
            )
            self.extra_header_decls.append(
                "void ui_remove_style_class(lv_obj_t *obj, const char *class_name);"
            )
            apply_lines = [
                "void ui_apply_style_class(lv_obj_t *obj, const char *class_name)",
                "{",
                "    if (obj == NULL || class_name == NULL) return;",
                "    ui_init_styles();",
            ]
            remove_lines = [
                "void ui_remove_style_class(lv_obj_t *obj, const char *class_name)",
                "{",
                "    if (obj == NULL || class_name == NULL) return;",
            ]
            for idx, cls_name in enumerate(non_empty_classes):
                kw = "if" if idx == 0 else "else if"
                escaped = _escape_c_string(cls_name)
                apply_lines.append(f"    {kw} (strcmp(class_name, {escaped}) == 0) {{")
                remove_lines.append(f"    {kw} (strcmp(class_name, {escaped}) == 0) {{")
                for style_var, selector in self.class_style_index[cls_name]:
                    apply_lines.append(f"        lv_obj_add_style(obj, &{style_var}, {selector});")
                    remove_lines.append(
                        f"        lv_obj_remove_style(obj, &{style_var}, {selector});"
                    )
                apply_lines.append("    }")
                remove_lines.append("    }")
            apply_lines.append("}")
            remove_lines.append("}")
            style_helper_lines = ["", *apply_lines, "", *remove_lines]
        all_decls = [
            *self.transition_decls,
            *self.gradient_decls,
            *self.extra_style_decls,
            *self.data_style_decls,
            *var_decls,
        ]
        return [*all_decls, "", *init_lines, *style_helper_lines]

    def emit(self) -> tuple[EmittedFile, ...]:
        screens = self.document.all_screens()
        multi_screen = len(screens) > 1
        self._emit_subjects()
        self._emit_translations()
        if self.document.event_dispatch is not None:
            self.extra_header_decls.append(
                f"extern void {self.document.event_dispatch}(char *handler, lv_event_t *e);"
            )
        self._emit_runtime_themes(screens)
        class_lines = self._emit_style_classes(screens)
        self._has_styles_init = bool(class_lines)
        self._emit_templates()

        for screen_idx, screen in enumerate(screens):
            self.current_overlay_id = None
            self.current_load_anims = []
            self.current_screen_prefix = f"{screen.id}_"
            entries: list[tuple[UiNode, str]] = []
            base_path = "$.screen.root" if screen_idx == 0 else f"$.screens[{screen_idx - 1}].root"
            _collect_nodes(screen.root, base_path, entries)
            _collect_guards(entries, self.document, self.guards)
            for node, _path in entries:
                self.handlers.update(node.events.values())
                if node.navigate_to is not None:
                    st = node.screen_transition
                    effective_st = st if (st is not None and st.type != "none") else None
                    fn_name = self._nav_fn_name(node.navigate_to, effective_st)
                    self.nav_actions.setdefault(fn_name, (node.navigate_to, effective_st))

            grid_prefix = f"{screen.id}_" if multi_screen else ""
            self.current_data_prefix = grid_prefix
            grid_lines, grid_refs = _emit_grid_arrays(entries, grid_prefix)
            self.all_grid_lines.extend(grid_lines)

            node_ids = {node.id for node, _path in entries}
            wrapper = _wrapper_name(node_ids)
            wrapper_field = "root" if "root" not in node_ids else "wrapper"
            handle_type = f"ui_{screen.id}_t"
            screen_fn = f"ui_create_screen_{screen.id}"
            screen_ex_fn = f"ui_create_screen_{screen.id}_ex"
            self.screen_fns.append(screen_fn)
            self.screen_ex_decls.append(
                f"void {screen_ex_fn}(lv_obj_t *parent, {handle_type} *handles);"
            )
            struct_lines = ["typedef struct {", f"    lv_obj_t *{wrapper_field};"]
            for node, _p in entries:
                struct_lines.append(f"    lv_obj_t *{node.id};")
            struct_lines.extend([f"}} {handle_type};", ""])
            self.handle_structs.extend(struct_lines)

            has_focus = any(
                node.input is not None
                and (
                    node.input.focusable
                    or node.input.tab_index is not None
                    or node.input.shortcut is not None
                )
                for node, _path in entries
            )
            group_var: str | None = None
            if has_focus:
                group_var = f"ui_focus_group_{screen.id}"
                group_fn = f"ui_get_focus_group_{screen.id}"
                self.group_decls.append(f"static lv_group_t *{group_var} = NULL;")
                self.group_fns.append(group_fn)
                self.function_blocks.append(
                    f"lv_group_t *{group_fn}(void)\n{{\n    return {group_var};\n}}"
                )

            body_lines: list[str] = []
            deferred_calls: list[_DeferredCall] = []
            focus_items: list[tuple[int, int, str]] = []

            if class_lines:
                body_lines.append("    ui_init_styles();")
            if self.subject_c_lines:
                body_lines.append("    ui_init_subjects();")
            if self.i18n_c_lines:
                body_lines.append("    ui_init_translations();")
            if group_var is not None:
                body_lines.append(f"    {group_var} = lv_group_create();")

            if screen.title is not None:
                body_lines.append(f"    /* Screen: {_sanitize_c_comment(screen.title)} */")
            if screen.width is not None and screen.height is not None:
                body_lines.append(
                    f"    /* Design viewport: {_format_int(screen.width)}x"
                    f"{_format_int(screen.height)} */"
                )
            body_lines.append(f"    lv_obj_t *{wrapper} = lv_obj_create(parent);")
            body_lines.append(f"    if (handles) handles->{wrapper_field} = {wrapper};")
            body_lines.append(f"    lv_obj_set_size({wrapper}, lv_pct(100), lv_pct(100));")
            body_lines.append(
                f"    lv_obj_set_style_pad_all({wrapper}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
            )
            body_lines.append(
                f"    lv_obj_set_style_border_width({wrapper}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
            )
            body_lines.append(
                f"    lv_obj_set_style_radius({wrapper}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
            )
            body_lines.append(f"    lv_obj_set_scrollbar_mode({wrapper}, LV_SCROLLBAR_MODE_OFF);")
            if screen.direction is not None:
                dir_const = ENUMS["lv_base_dir_t"]["values"][screen.direction]
                body_lines.append(
                    f"    lv_obj_set_style_base_dir({wrapper}, {dir_const}, "
                    "LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            if screen_idx in self.screen_bg_style_vars:
                svar = self.screen_bg_style_vars[screen_idx]
                body_lines.append(
                    f"    lv_obj_add_style({wrapper}, &{svar}, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            elif screen.background_color is not None:
                body_lines.append(
                    f"    lv_obj_set_style_bg_color({wrapper}, "
                    f"{_format_color(screen.background_color)}, "
                    "LV_PART_MAIN | LV_STATE_DEFAULT);"
                )

            self.current_handles_expr = "handles"
            self.current_handle_root_id = None
            self._current_template_params = None
            self._emit_node(
                screen.root,
                wrapper,
                base_path,
                body_lines,
                grid_refs,
                deferred_calls,
                focus_items,
            )
            self.current_handles_expr = None

            for call in deferred_calls:
                if call.prop_name == "__bind_needle__":
                    nv = call.value
                    target_id = nv.node[1:] if nv.node.startswith("@") else nv.node
                    if nv.length is not None:
                        body_lines.append(
                            f"    lv_scale_bind_line_needle_value(ui_{call.widget_id}, "
                            f"ui_{target_id}, {_format_int(nv.length)}, "
                            f"ui_get_subject_{nv.subject}());"
                        )
                    else:
                        body_lines.append(
                            f"    lv_scale_bind_image_needle_value(ui_{call.widget_id}, "
                            f"ui_{target_id}, ui_get_subject_{nv.subject}());"
                        )
                    continue
                self._emit_property_call(body_lines, f"ui_{call.widget_id}", call.spec, call.value)

            if group_var is not None and focus_items:
                for _tab, _order, var in sorted(focus_items):
                    body_lines.append(f"    lv_group_add_obj({group_var}, {var});")

            if self.current_load_anims:
                tl_var = f"ui_tl_{screen.id}"
                self.group_decls.append(f"static lv_anim_timeline_t *{tl_var} = NULL;")
                body_lines.append(f"    if ({tl_var} != NULL) lv_anim_timeline_delete({tl_var});")
                body_lines.append(f"    {tl_var} = lv_anim_timeline_create();")
                for a_idx, (target_var, anim) in enumerate(self.current_load_anims):
                    avar = f"a_{a_idx}"
                    parsed_ease = parse_easing(anim.easing, allow_cubic_bezier=True)
                    assert parsed_ease is not None
                    lvgl_cb, bezier, _css = parsed_ease
                    rep = (
                        "LV_ANIM_REPEAT_INFINITE"
                        if anim.repeat_count == 0
                        else str(anim.repeat_count)
                    )
                    body_lines.extend(
                        [
                            f"    {{ lv_anim_t {avar};",
                            f"      lv_anim_init(&{avar});",
                            f"      lv_anim_set_var(&{avar}, {target_var});",
                            f"      lv_anim_set_exec_cb(&{avar}, ui_anim_exec_{anim.prop});",
                            f"      lv_anim_set_values(&{avar}, {_format_int(anim.from_value)}, "
                            f"{_format_int(anim.to_value)});",
                            f"      lv_anim_set_duration(&{avar}, {anim.duration_ms});",
                            f"      lv_anim_set_path_cb(&{avar}, {lvgl_cb});",
                            f"      lv_anim_set_repeat_count(&{avar}, {rep});",
                        ]
                    )
                    if bezier is not None:
                        bx1, by1, bx2, by2 = bezier
                        body_lines.append(
                            f"      lv_anim_set_bezier3_param(&{avar}, "
                            f"LV_BEZIER_VAL_FLOAT({bx1:g}), LV_BEZIER_VAL_FLOAT({by1:g}), "
                            f"LV_BEZIER_VAL_FLOAT({bx2:g}), LV_BEZIER_VAL_FLOAT({by2:g}));"
                        )
                    if anim.reverse_duration_ms > 0:
                        body_lines.append(
                            f"      lv_anim_set_reverse_duration(&{avar}, "
                            f"{anim.reverse_duration_ms});"
                        )
                    body_lines.append(
                        f"      lv_anim_timeline_add({tl_var}, {anim.delay_ms}, &{avar}); }}"
                    )
                body_lines.append(f"    lv_anim_timeline_start({tl_var});")

            body_lines = _mark_unused_locals(body_lines, wrapper)
            ex_lines = [
                f"void {screen_ex_fn}(lv_obj_t *parent, {handle_type} *handles)",
                "{",
                *body_lines,
                "}",
            ]
            wrap_lines = [
                f"void {screen_fn}(lv_obj_t *parent)",
                "{",
                f"    {screen_ex_fn}(parent, NULL);",
                "}",
            ]
            self.function_blocks.append("\n".join(ex_lines))
            self.function_blocks.append("\n".join(wrap_lines))
            self.need_string_h = True
            lookup_fn = f"ui_{screen.id}_lookup"
            self.extra_header_decls.append(
                f"lv_obj_t *{lookup_fn}({handle_type} *handles, const char *id);"
            )
            lookup_lines = [
                f"lv_obj_t *{lookup_fn}({handle_type} *handles, const char *id)",
                "{",
                "    if (handles == NULL || id == NULL) return NULL;",
                f"    if (strcmp(id, {_escape_c_string(wrapper_field)}) == 0) "
                f"return handles->{wrapper_field};",
            ]
            for node, _p in entries:
                lookup_lines.append(
                    f"    if (strcmp(id, {_escape_c_string(node.id)}) == 0) "
                    f"return handles->{node.id};"
                )
            lookup_lines.extend(["    return NULL;", "}"])
            self.function_blocks.append("\n".join(lookup_lines))

        # Overlays can contribute grid/data descriptors too; emit them before
        # assembling the file so those static declarations precede their use.
        self._emit_overlays(bool(class_lines))

        nav_blocks: list[str] = []
        for fn_name in sorted(self.nav_actions):
            target_id, st = self.nav_actions[fn_name]
            if st is None:
                load_line = "    lv_screen_load(next);"
            else:
                anim_const = ENUMS["lv_screen_load_anim_t"]["values"][st.type]
                auto_del = "true" if st.auto_delete else "false"
                load_line = (
                    f"    lv_screen_load_anim(next, {anim_const}, "
                    f"{st.duration_ms}, {st.delay_ms}, {auto_del});"
                )
            nav_blocks.append(
                "\n".join(
                    [
                        f"static void {fn_name}(lv_event_t *e)",
                        "{",
                        "    (void)e;",
                        "    lv_obj_t *next = lv_obj_create(NULL);",
                        f"    ui_create_screen_{target_id}(next);",
                        load_line,
                        "}",
                    ]
                )
            )

        c_lines = [
            "/* Generated by shapeshifter (LVGL v" + LVGL_VERSION + "). Do not edit. */",
            '#include "ui_lvgl.h"',
        ]
        if self.need_string_h:
            c_lines.append("#include <string.h>")
        if self.document.theme is not None:
            c_lines.append(f"/* Theme: {_sanitize_c_comment(self.document.theme)} */")
        c_lines.append("")
        for guard, reason in sorted(self.guards.items()):
            c_lines.append(f"#if !defined({guard}) || !({guard})")
            c_lines.append(f'#error "{reason}"')
            c_lines.append("#endif")
        if self.max_grad_stops > 2:
            c_lines.append(
                f"#if !defined(LV_GRADIENT_MAX_STOPS) || "
                f"(LV_GRADIENT_MAX_STOPS < {self.max_grad_stops})"
            )
            c_lines.append(
                f'#error "bg_grad with {self.max_grad_stops} stops requires '
                f'LV_GRADIENT_MAX_STOPS >= {self.max_grad_stops}"'
            )
            c_lines.append("#endif")
        if self.guards or self.max_grad_stops > 2:
            c_lines.append("")
        if self.all_grid_lines:
            c_lines.extend(self.all_grid_lines)
            c_lines.append("")
        if self.data_decls:
            c_lines.extend(self.data_decls)
            c_lines.append("")
        if class_lines:
            c_lines.extend(class_lines)
            c_lines.append("")
        if self.theme_c_lines:
            c_lines.extend(self.theme_c_lines)
            c_lines.append("")
        if self.subject_c_lines:
            c_lines.extend(self.subject_c_lines)
            c_lines.append("")
        shortcut_lines = self._emit_shortcut_lines()

        if self.i18n_c_lines:
            c_lines.extend(self.i18n_c_lines)
            c_lines.append("")
        if self.bind_helpers:
            for helper_name in sorted(self.bind_helpers):
                c_lines.append(self.bind_helpers[helper_name])
                c_lines.append("")
        if self.action_helpers:
            for helper_name in sorted(self.action_helpers):
                c_lines.append(self.action_helpers[helper_name])
                c_lines.append("")
        if self.icon_lookup_blocks:
            for block in self.icon_lookup_blocks:
                c_lines.append(block)
                c_lines.append("")
        if self.anim_exec_props:
            for prop_name in sorted(self.anim_exec_props):
                c_lines.append(
                    f"static void ui_anim_exec_{prop_name}(void *obj, int32_t val)\n"
                    "{\n"
                    f"    {ANIM_PROP_LVGL_EXEC[prop_name]}\n"
                    "}"
                )
            c_lines.append("")
        if self.anim_trigger_cbs:
            for cb in self.anim_trigger_cbs:
                c_lines.append(cb)
                c_lines.append("")
        if self.group_decls:
            c_lines.extend(self.group_decls)
            c_lines.append("")
        if nav_blocks:
            for block in nav_blocks:
                c_lines.append(block)
                c_lines.append("")
        if self.overlay_c_blocks:
            for block in self.overlay_c_blocks:
                c_lines.append(block)
                c_lines.append("")
        if self.overlay_cbs:
            for cb_name in sorted(self.overlay_cbs):
                c_lines.append(self.overlay_cbs[cb_name])
                c_lines.append("")
        if self.document.event_dispatch is not None and self.handlers:
            for handler in sorted(self.handlers):
                c_lines.extend(
                    [
                        f"void {handler}(lv_event_t *e)",
                        "{",
                        f'    {self.document.event_dispatch}("{handler}", e);',
                        "}",
                        "",
                    ]
                )
        for idx, block in enumerate(self.function_blocks):
            c_lines.append(block)
            if idx < len(self.function_blocks) - 1:
                c_lines.append("")
        if shortcut_lines:
            c_lines.append("")
            c_lines.extend(shortcut_lines)
        c_lines.append("")

        for cb_sym in sorted(self.color_filter_callbacks):
            self.extra_header_decls.append(
                f"extern lv_color_t {cb_sym}(const lv_color_filter_dsc_t *, lv_color_t, lv_opa_t);"
            )

        packed_assets: list[PackedAsset] = []
        extern_assets: list[str] = []
        for sym in sorted(self.asset_symbols):
            asset_def = self.document.assets.get(sym)
            if asset_def is not None and asset_def.data_base64 is not None:
                raw_bytes = base64.b64decode(asset_def.data_base64)
                packed_assets.append(pack_image_bytes(sym, raw_bytes, asset_def.format))
            else:
                extern_assets.append(sym)
        packed_tuple = tuple(packed_assets)

        packed_fonts: list[PackedFont] = []
        for sym in sorted(self.packed_font_symbols):
            fdef = self.document.fonts.get(sym)
            if fdef is not None and fdef.data_base64 is not None:
                raw_font = base64.b64decode(fdef.data_base64)
                packed_fonts.append(
                    pack_font_bytes(
                        sym,
                        raw_font,
                        fdef.size,
                        strip_metadata=fdef.strip_metadata,
                        subset_chars=fdef.subset_chars,
                    )
                )
        packed_fonts_tuple = tuple(packed_fonts)

        used_sets = tuple(sorted(self.used_icon_sets))
        header = _emit_header(
            self.screen_fns,
            self.screen_ex_decls,
            self.handle_structs,
            self.theme_header_lines,
            self.subject_decls,
            [*sorted(self.extra_externs), *self.extra_header_decls],
            self.group_fns,
            sorted(self.handlers),
            extern_assets,
            sorted(self.font_symbols),
            has_icons=bool(used_sets),
            has_assets=bool(packed_tuple),
            has_fonts=bool(packed_fonts_tuple),
        )
        files = [
            EmittedFile(path="ui_lvgl.h", content=header),
            EmittedFile(path="ui_lvgl.c", content="\n".join(c_lines)),
        ]
        if used_sets:
            icon_sizes = {k: tuple(sorted(v)) for k, v in self.used_icon_sizes.items()}
            files.append(
                EmittedFile(
                    path="ui_icons.h", content=render_lvgl_icon_fonts_h(used_sets, icon_sizes)
                )
            )
            files.append(
                EmittedFile(
                    path="ui_icons.c", content=render_lvgl_icon_fonts_c(used_sets, icon_sizes)
                )
            )
        if packed_tuple:
            files.append(
                EmittedFile(path="ui_assets.h", content=render_lvgl_assets_h(packed_tuple))
            )
            files.append(
                EmittedFile(path="ui_assets.c", content=render_lvgl_assets_c(packed_tuple))
            )
        if packed_fonts_tuple:
            files.append(
                EmittedFile(path="ui_fonts.h", content=render_lvgl_fonts_h(packed_fonts_tuple))
            )
            files.append(
                EmittedFile(path="ui_fonts.c", content=render_lvgl_fonts_c(packed_fonts_tuple))
            )
        return tuple(files)

    def _register_action_callback(self, node: UiNode, trigger: str, actions: list[Any]) -> str:
        cb_name = f"ui_action_{self.current_screen_prefix}{node.id}_{trigger}"
        if cb_name in self.action_helpers:
            return cb_name
        lines = [
            f"static void {cb_name}(lv_event_t *e)",
            "{",
            "    (void)e;",
        ]
        for action in actions:
            subj = f"ui_get_subject_{action.state}()"
            var = self.document.state[action.state]
            if isinstance(action, UiSetStateAction):
                value = action.value
                if var.type == "int":
                    assert type(value) is int
                    lines.append(f"    lv_subject_set_int({subj}, {_format_int(value)});")
                elif var.type == "float":
                    assert isinstance(value, (int, float)) and not isinstance(value, bool)
                    lines.append(
                        f"    lv_subject_set_float({subj}, {_format_float(float(value))});"
                    )
                elif var.type == "bool":
                    assert isinstance(value, bool)
                    lines.append(f"    lv_subject_set_int({subj}, {1 if value else 0});")
                elif var.type == "string":
                    assert isinstance(value, str)
                    lines.append(f"    lv_subject_set_string({subj}, {_escape_c_string(value)});")
                elif var.type == "color":
                    assert isinstance(value, str)
                    lines.append(f"    lv_subject_set_color({subj}, {_format_color(value)});")
            elif isinstance(action, UiToggleStateAction):
                lines.append(
                    f"    lv_subject_set_int({subj}, lv_subject_get_int({subj}) == 0 ? 1 : 0);"
                )
            elif isinstance(action, UiAdjustStateAction):
                if var.type == "float":
                    lines.append(
                        f"    lv_subject_set_float({subj}, lv_subject_get_float({subj}) + "
                        f"{_format_float(float(action.delta))});"
                    )
                else:
                    sign = "-" if action.delta < 0 else "+"
                    lines.append(
                        f"    lv_subject_set_int({subj}, lv_subject_get_int({subj}) "
                        f"{sign} {_format_int(abs(int(action.delta)))});"
                    )
        lines.append("}")
        self.action_helpers[cb_name] = "\n".join(lines)
        return cb_name

    def _emit_node(
        self,
        node: UiNode,
        parent_var: str,
        path: str,
        body_lines: list[str],
        grid_refs: dict[str, tuple[str | None, str | None]],
        deferred_calls: list[_DeferredCall],
        focus_items: list[tuple[int, int, str]],
    ) -> None:
        widget = get_widget(node.kind)
        assert widget is not None
        var = f"ui_{node.id}"
        creator_fn = str(widget["creator"]["function"])
        creation_params = widget.get("creation_params", [])
        creator_args = [parent_var]
        for param in creation_params:
            param_name = param["name"]
            creator_args.append(
                _format_value(
                    node.properties[param_name],
                    param["value_type"],
                    allow_size_expr=False,
                    asset_symbols=self.asset_symbols,
                )
            )
        body_lines.append(f"    lv_obj_t *{var} = {creator_fn}({', '.join(creator_args)});")
        self._emit_handle_assign(body_lines, node.id, var)
        if node.remove_style_all:
            body_lines.append(f"    lv_obj_remove_style_all({var});")
        if node.remove_theme:
            body_lines.append(f"    lv_obj_remove_theme({var}, LV_PART_MAIN | LV_STATE_DEFAULT);")
        if node.name is not None:
            self.guards.setdefault("LV_USE_OBJ_NAME", "node.name requires LV_USE_OBJ_NAME")
            body_lines.append(f"    lv_obj_set_name_static({var}, {_escape_c_string(node.name)});")
        if node.obj_id is not None:
            self.guards.setdefault("LV_USE_OBJ_ID", "node.obj_id requires LV_USE_OBJ_ID")
            body_lines.append(f"    lv_obj_set_id({var}, (void *){_escape_c_string(node.obj_id)});")
        if node.user_data is not None:
            ud_sym = node.user_data[1:]
            self.extra_externs.add(f"extern void *{ud_sym};")
            body_lines.append(f"    lv_obj_set_user_data({var}, {ud_sym});")
        for bit in node.user_flags:
            body_lines.append(f"    lv_obj_set_user_flag({var}, {bit}U, true);")
        if node.delete_cb is not None:
            self.extra_externs.add(f"extern void {node.delete_cb}(void *user_data);")
            body_lines.append(f"    lv_obj_add_delete_cb({var}, {node.delete_cb}, NULL);")
        if node.external_data is not None:
            self.guards.setdefault("LV_USE_EXT_DATA", "node.external_data requires LV_USE_EXT_DATA")
            ed_sym = node.external_data.symbol[1:]
            self.extra_externs.add(f"extern void *{ed_sym};")
            if node.external_data.free_cb is not None:
                self.extra_externs.add(f"extern void {node.external_data.free_cb}(void *data);")
                free_expr = node.external_data.free_cb
            else:
                free_expr = "NULL"
            body_lines.append(f"    lv_obj_set_external_data({var}, {ed_sym}, {free_expr});")

        # Attach shared static style classes before inline resets/overrides.
        for cls_name in node.classes:
            for style_var, selector in self.class_style_index.get(cls_name, []):
                body_lines.append(f"    lv_obj_add_style({var}, &{style_var}, {selector});")

        # Structural containers (`obj`) reset LVGL theme box defaults so
        # flexbox/grid layouts behave predictably; explicit styles override them.
        if node.kind == "obj":
            main_default = node.styles.get("main", {}).get("default", {})
            class_defaults = [
                self.document.style_classes[c].get("main", {}).get("default", {})
                for c in node.classes
                if c in self.document.style_classes
            ]
            has_class_bg = any(
                key in cls_default
                for cls_default in class_defaults
                for key in ("bg_color", "bg_opa", "bg_grad", "bg_image_src")
            )
            has_class_border = any(
                key in cls_default
                for cls_default in class_defaults
                for key in ("border_width", "border_side")
            )
            has_class_radius = any(
                key in cls_default
                for cls_default in class_defaults
                for key in ("radius", "clip_corner")
            )
            has_class_pad = any(
                key in cls_default
                for cls_default in class_defaults
                for key in (
                    "pad_all",
                    "pad_hor",
                    "pad_ver",
                    "pad_top",
                    "pad_bottom",
                    "pad_left",
                    "pad_right",
                )
            )
            if "bg_opa" not in main_default and "bg_color" not in main_default and not has_class_bg:
                body_lines.append(
                    f"    lv_obj_set_style_bg_opa({var}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            if "border_width" not in main_default and not has_class_border:
                body_lines.append(
                    f"    lv_obj_set_style_border_width({var}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            if "radius" not in main_default and not has_class_radius:
                body_lines.append(
                    f"    lv_obj_set_style_radius({var}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            if "pad_all" not in main_default and not has_class_pad:
                body_lines.append(
                    f"    lv_obj_set_style_pad_all({var}, 0, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            if node.layout.scroll is None or node.layout.scroll.scrollbar_mode is None:
                body_lines.append(f"    lv_obj_set_scrollbar_mode({var}, LV_SCROLLBAR_MODE_OFF);")

        # Size and constraints.
        size = node.size
        if size.width is not None and size.height is not None:
            body_lines.append(
                f"    lv_obj_set_size({var}, {_format_size_expr(size.width)}, "
                f"{_format_size_expr(size.height)});"
            )
        elif size.width is not None:
            body_lines.append(f"    lv_obj_set_width({var}, {_format_size_expr(size.width)});")
        elif size.height is not None:
            body_lines.append(f"    lv_obj_set_height({var}, {_format_size_expr(size.height)});")
        for constraint in ("min_width", "max_width", "min_height", "max_height"):
            cval = getattr(size, constraint)
            if cval is not None:
                body_lines.append(
                    f"    lv_obj_set_style_{constraint}({var}, "
                    f"{_format_size_expr(cval)}, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )

        # Position and alignment.
        layout = node.layout
        if layout.align is not None:
            align_const = ENUMS["lv_align_t"]["values"][layout.align]
            x_ofs = node.position.x + layout.offset.x
            y_ofs = node.position.y + layout.offset.y
            body_lines.append(
                f"    lv_obj_align({var}, {align_const}, "
                f"{_format_int(x_ofs)}, {_format_int(y_ofs)});"
            )
        elif node.position.x != 0 or node.position.y != 0:
            body_lines.append(
                f"    lv_obj_set_pos({var}, {_format_int(node.position.x)}, "
                f"{_format_int(node.position.y)});"
            )

        # Container layout.
        if layout.type == "none":
            body_lines.append(f"    lv_obj_set_layout({var}, LV_LAYOUT_NONE);")
        if layout.type == "flex" or layout.flex is not None:
            body_lines.append(f"    lv_obj_set_layout({var}, LV_LAYOUT_FLEX);")
            flex = layout.flex
            if flex is not None:
                if flex.flow is not None:
                    flow_const = ENUMS["lv_flex_flow_t"]["values"][flex.flow]
                    body_lines.append(f"    lv_obj_set_flex_flow({var}, {flow_const});")
                if (
                    flex.main_place is not None
                    or flex.cross_place is not None
                    or flex.track_cross_place is not None
                    or node.kind == "button"
                ):
                    flex_align = ENUMS["lv_flex_align_t"]["values"]
                    default_cross = "center" if node.kind == "button" else "start"
                    main_p = flex_align[flex.main_place or "start"]
                    cross_p = flex_align[flex.cross_place or default_cross]
                    track_p = flex_align[flex.track_cross_place or default_cross]
                    body_lines.append(
                        f"    lv_obj_set_flex_align({var}, {main_p}, {cross_p}, {track_p});"
                    )
            elif node.kind == "button":
                body_lines.append(f"    lv_obj_set_flex_flow({var}, LV_FLEX_FLOW_ROW);")
                body_lines.append(
                    f"    lv_obj_set_flex_align({var}, LV_FLEX_ALIGN_CENTER, "
                    "LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);"
                )
        elif (
            node.kind == "button"
            and (node.children or node.icon is not None)
            and layout.type is None
            and layout.grid is None
        ):
            body_lines.append(f"    lv_obj_set_layout({var}, LV_LAYOUT_FLEX);")
            body_lines.append(f"    lv_obj_set_flex_flow({var}, LV_FLEX_FLOW_ROW);")
            body_lines.append(
                f"    lv_obj_set_flex_align({var}, LV_FLEX_ALIGN_CENTER, "
                "LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);"
            )
            if node.icon is not None and node.children:
                main_default = node.styles.get("main", {}).get("default", {})
                has_gap = "pad_column" in main_default or "pad_gap" in main_default
                if not has_gap:
                    has_gap = any(
                        "pad_column"
                        in self.document.style_classes[c].get("main", {}).get("default", {})
                        or "pad_gap"
                        in self.document.style_classes[c].get("main", {}).get("default", {})
                        for c in node.classes
                        if c in self.document.style_classes
                    )
                if not has_gap:
                    body_lines.append(
                        f"    lv_obj_set_style_pad_column({var}, 6, "
                        "LV_PART_MAIN | LV_STATE_DEFAULT);"
                    )
        if layout.grid is not None:
            col_name, row_name = grid_refs[node.id]
            col_expr = col_name if col_name is not None else "NULL"
            row_expr = row_name if row_name is not None else "NULL"
            body_lines.append(f"    lv_obj_set_grid_dsc_array({var}, {col_expr}, {row_expr});")
            if layout.grid.column_align is not None or layout.grid.row_align is not None:
                grid_align = ENUMS["lv_grid_align_t"]["values"]
                col_a = grid_align[layout.grid.column_align or "start"]
                row_a = grid_align[layout.grid.row_align or "start"]
                body_lines.append(f"    lv_obj_set_grid_align({var}, {col_a}, {row_a});")

        # Item layout.
        if layout.item is not None:
            item = layout.item
            if item.flex_grow is not None:
                body_lines.append(
                    f"    lv_obj_set_flex_grow({var}, {_format_int(item.flex_grow)});"
                )
            if item.flex_in_new_track:
                body_lines.append(_emit_flag_call(var, "flex_in_new_track"))
            if item.grid_cell is not None:
                cell = item.grid_cell
                grid_align = ENUMS["lv_grid_align_t"]["values"]
                c_align = grid_align[cell.column_align or "start"]
                r_align = grid_align[cell.row_align or "start"]
                c_pos = _format_int(cell.column_pos or 0)
                c_span = _format_int(cell.column_span or 1)
                r_pos = _format_int(cell.row_pos or 0)
                r_span = _format_int(cell.row_span or 1)
                body_lines.append(
                    f"    lv_obj_set_grid_cell({var}, {c_align}, {c_pos}, {c_span}, "
                    f"{r_align}, {r_pos}, {r_span});"
                )

        # Scroll behavior.
        if layout.scroll is not None:
            scroll = layout.scroll
            if scroll.direction is not None:
                dir_const = ENUMS["lv_dir_t"]["values"][scroll.direction]
                body_lines.append(f"    lv_obj_set_scroll_dir({var}, {dir_const});")
            if scroll.scrollbar_mode is not None:
                mode_const = ENUMS["lv_scrollbar_mode_t"]["values"][scroll.scrollbar_mode]
                body_lines.append(f"    lv_obj_set_scrollbar_mode({var}, {mode_const});")
            if scroll.snap_x is not None:
                snap_x = ENUMS["lv_scroll_snap_t"]["values"][scroll.snap_x]
                body_lines.append(f"    lv_obj_set_scroll_snap_x({var}, {snap_x});")
            if scroll.snap_y is not None:
                snap_y = ENUMS["lv_scroll_snap_t"]["values"][scroll.snap_y]
                body_lines.append(f"    lv_obj_set_scroll_snap_y({var}, {snap_y});")

        # Widget properties ordered by dependency tier (node_ref calls deferred to pass 2).
        resolved_props: dict[str, tuple[str, dict[str, Any], Any]] = {}
        for prop_name, value in node.properties.items():
            canonical, spec = resolve_widget_property(node.kind, prop_name)
            assert spec is not None
            if spec.get("creation_only"):
                continue
            resolved_props[canonical] = (prop_name, spec, value)

        range_spec = widget.get("properties", {}).get("range")
        if (
            isinstance(range_spec, dict)
            and "range" not in resolved_props
            and "min_value" in resolved_props
            and "max_value" in resolved_props
            and range_spec.get("classification") == "composite"
            and len(range_spec.get("params", [])) == 2
        ):
            min_val = resolved_props.pop("min_value")[2]
            max_val = resolved_props.pop("max_value")[2]
            min_key = str(range_spec["params"][0]["name"])
            max_key = str(range_spec["params"][1]["name"])
            resolved_props["range"] = ("range", range_spec, {min_key: min_val, max_key: max_val})

        for canonical in sorted(resolved_props, key=_property_sort_key):
            prop_name, spec, value = resolved_props[canonical]
            if node.kind == "label" and canonical == "text":
                tkey = is_translation_ref(value)
                if tkey is not None:
                    body_lines.append(
                        f"    lv_label_set_translation_tag({var}, {_escape_c_string(tkey)});"
                    )
                    continue
            ph_field = parse_placeholder(value)
            if ph_field is not None and self._current_template_params is not None:
                self._emit_runtime_property_call(
                    body_lines,
                    var,
                    node.kind,
                    spec,
                    ph_field,
                    self._current_template_params[ph_field],
                )
                continue
            if _has_node_ref(spec):
                deferred_calls.append(
                    _DeferredCall(
                        path=f"{path}.properties.{prop_name}",
                        widget_id=node.id,
                        prop_name=prop_name,
                        spec=spec,
                        value=value,
                    )
                )
                continue
            self._emit_property_call(body_lines, var, spec, value)

        # Structured Wave B widget data (chart series, line points, maps, etc.).
        slot_vars: dict[str, str] = {}
        if node.data is not None:
            emit_lvgl_widget_data(
                node,
                var,
                self.current_data_prefix,
                data_decls=self.data_decls,
                style_decls=[],
                style_inits=[],
                body_lines=body_lines,
                handlers=self.handlers,
                escape_str=_escape_c_string,
                format_color=_format_color,
                format_font=self._format_font_expr,
                asset_symbols=self.asset_symbols,
                extra_externs=self.extra_externs,
                guards=self.guards,
                slot_vars=slot_vars,
            )

        # Inline styles.
        for part in sorted(node.styles):
            part_states = node.styles[part]
            for state_key in sorted(part_states):
                selector = _format_selector(part, state_key)
                props = part_states[state_key]
                for prop_name in sorted(props):
                    if prop_name == "text_font":
                        font_expr = self._format_font_expr(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_text_font({var}, {font_expr}, {selector});"
                        )
                        continue
                    if prop_name == "transition":
                        trans_var = self._register_transition(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_transition({var}, &{trans_var}, {selector});"
                        )
                        continue
                    if prop_name == "bg_grad":
                        grad_var = self._register_gradient(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_bg_grad({var}, &{grad_var}, {selector});"
                        )
                        continue
                    if prop_name == "image_colorkey":
                        ck_var = self._register_colorkey(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_image_colorkey({var}, &{ck_var}, {selector});"
                        )
                        continue
                    if prop_name == "color_filter_dsc":
                        cf_var = self._register_color_filter(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_color_filter_dsc({var}, &{cf_var}, {selector});"
                        )
                        continue
                    if prop_name == "bitmap_mask_src":
                        bm_expr = self._register_bitmap_mask(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_bitmap_mask_src({var}, {bm_expr}, {selector});"
                        )
                        continue
                    if prop_name == "anim":
                        sa_var = self._register_style_anim(props[prop_name])
                        body_lines.append(
                            f"    lv_obj_set_style_anim({var}, &{sa_var}, {selector});"
                        )
                        continue
                    spec = STYLE_PROPERTIES[prop_name]
                    allow_size_expr = bool(spec.get("accepts_size_expr", False)) or (
                        spec.get("name") == "size"
                    )
                    args = _format_spec_args(
                        props[prop_name],
                        spec,
                        allow_size_expr=allow_size_expr,
                        asset_symbols=self.asset_symbols,
                    )
                    call_args = ", ".join([var, *args, selector])
                    body_lines.append(f"    {spec['setter']}({call_args});")

        # Built-in icon font glyph child (static glyph or ${param} icon name).
        if node.icon is not None:
            icon_field = parse_placeholder(node.icon)
            dynamic_icon = icon_field is not None and self._current_template_params is not None
            icon_set: str
            icon_name: str | None
            if dynamic_icon:
                assert icon_field is not None
                icon_set = self.document.icon_set
                icon_name = None
                lookup_fn = self._icon_lookup_fn(icon_set)
            else:
                resolved_icon = resolve_icon(node.icon, self.document.icon_set)
                assert resolved_icon is not None
                icon_set, icon_name = resolved_icon
                self.used_icon_sets.add(icon_set)
                if is_framework_icon_set(icon_set):
                    self.guards.setdefault(
                        "LV_USE_TINY_TTF",
                        f"framework icon set '{icon_set}' requires LV_USE_TINY_TTF",
                    )
                lookup_fn = ""
            icon_var = f"{var}_icon"
            body_lines.append(f"    lv_obj_t *{icon_var} = lv_label_create({var});")
            icon_size = int(node.icon_size) if node.icon_size is not None else 14
            if is_framework_icon_set(icon_set):
                self.used_icon_sizes.setdefault(icon_set, set()).add(icon_size)
            body_lines.append(
                f"    lv_obj_set_style_text_font({icon_var}, "
                f"{icon_font_expr(icon_set, icon_size)}, LV_PART_MAIN | LV_STATE_DEFAULT);"
            )
            if dynamic_icon:
                assert icon_field is not None
                body_lines.append(
                    f"    lv_label_set_text({icon_var}, {lookup_fn}(params->{icon_field}));"
                )
                self._emit_handle_assign(body_lines, node.id, icon_var, icon=True)
            else:
                assert icon_name is not None
                body_lines.append(
                    f"    lv_label_set_text({icon_var}, "
                    f"{icon_c_utf8_literal(icon_name, icon_set)});"
                )
            if node.icon_color is not None:
                body_lines.append(
                    f"    lv_obj_set_style_text_color({icon_var}, "
                    f"{_format_color(node.icon_color)}, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )
            elif "text_color" in node.styles.get("main", {}).get("default", {}):
                fg = str(node.styles["main"]["default"]["text_color"])
                body_lines.append(
                    f"    lv_obj_set_style_text_color({icon_var}, "
                    f"{_format_color(fg)}, LV_PART_MAIN | LV_STATE_DEFAULT);"
                )

        # Keyboard focus & scrolling ergonomics.
        if node.input is not None:
            if node.input.shortcut is not None:
                body_lines.append(f"    /* Shortcut: {_sanitize_c_comment(node.input.shortcut)} */")
            if node.input.accessible_label is not None:
                body_lines.append(
                    f"    /* Accessible label: "
                    f"{_sanitize_c_comment(node.input.accessible_label)} */"
                )
                if node.name is None:
                    self.guards.setdefault(
                        "LV_USE_OBJ_NAME",
                        "accessible_label metadata requires LV_USE_OBJ_NAME",
                    )
                    body_lines.append(
                        f"    lv_obj_set_name_static({var}, "
                        f"{_escape_c_string(node.input.accessible_label)});"
                    )
            if (
                node.input.focusable
                or node.input.tab_index is not None
                or node.input.shortcut is not None
            ):
                if "scroll_on_focus" not in node.flags:
                    body_lines.append(_emit_flag_call(var, "scroll_on_focus"))
                tab = node.input.tab_index if node.input.tab_index is not None else 1_000_000
                focus_items.append((tab, len(focus_items), var))

        # Flags and states (prefer dedicated LVGL v9.6.1 setters; templates may
        # use conditional ${field:flag_or_state} placeholders).
        for flag in node.flags:
            cond = parse_conditional_placeholder(flag)
            if cond is not None and self._current_template_params is not None:
                body_lines.append(_emit_flag_set_call(var, cond[1], f"params->{cond[0]}"))
                continue
            body_lines.append(_emit_flag_call(var, flag))
        for state in node.states:
            cond = parse_conditional_placeholder(state)
            if cond is not None and self._current_template_params is not None:
                body_lines.append(_emit_state_set_call(var, cond[1], f"params->{cond[0]}"))
                continue
            body_lines.append(_emit_state_call(var, state))
        if node.ext_click_area is not None:
            body_lines.append(f"    lv_obj_set_ext_click_area({var}, {node.ext_click_area});")
        if node.ext_draw_size is not None:
            body_lines.append(f"    lv_obj_set_ext_draw_size({var}, {node.ext_draw_size});")
        if node.transform is not None:
            tr = node.transform
            self.guards.setdefault("LV_USE_MATRIX", "node.transform requires LV_USE_MATRIX")
            self.guards.setdefault("LV_USE_FLOAT", "node.transform requires LV_USE_FLOAT")
            mat_var = f"{var}_matrix"
            body_lines.append(f"    lv_matrix_t {mat_var};")
            body_lines.append(f"    lv_matrix_identity(&{mat_var});")
            if tr.translate_x != 0.0 or tr.translate_y != 0.0:
                body_lines.append(
                    f"    lv_matrix_translate(&{mat_var}, "
                    f"{_format_float(tr.translate_x)}, {_format_float(tr.translate_y)});"
                )
            if tr.rotate != 0.0:
                body_lines.append(f"    lv_matrix_rotate(&{mat_var}, {_format_float(tr.rotate)});")
            if tr.skew_x != 0.0 or tr.skew_y != 0.0:
                body_lines.append(
                    f"    lv_matrix_skew(&{mat_var}, "
                    f"{_format_float(tr.skew_x)}, {_format_float(tr.skew_y)});"
                )
            if tr.scale_x != 1.0 or tr.scale_y != 1.0:
                body_lines.append(
                    f"    lv_matrix_scale(&{mat_var}, "
                    f"{_format_float(tr.scale_x)}, {_format_float(tr.scale_y)});"
                )
            body_lines.append(f"    lv_obj_set_transform({var}, &{mat_var});")
        if node.initial_scroll is not None:
            sc = node.initial_scroll
            anim_en = "LV_ANIM_ON" if sc.animated else "LV_ANIM_OFF"
            if sc.x is not None and sc.y is not None:
                body_lines.append(
                    f"    lv_obj_scroll_to({var}, {_format_int(sc.x)}, {_format_int(sc.y)}, "
                    f"{anim_en});"
                )
            elif sc.x is not None:
                body_lines.append(f"    lv_obj_scroll_to_x({var}, {_format_int(sc.x)}, {anim_en});")
            elif sc.y is not None:
                body_lines.append(f"    lv_obj_scroll_to_y({var}, {_format_int(sc.y)}, {anim_en});")
        if node.scroll_to_view:
            body_lines.append(f"    lv_obj_scroll_to_view({var}, LV_ANIM_OFF);")
        if node.fade_in is not None:
            body_lines.append(
                f"    lv_obj_fade_in({var}, {node.fade_in.duration_ms}U, {node.fade_in.delay_ms}U);"
            )
        if node.fade_out is not None:
            body_lines.append(
                f"    lv_obj_fade_out({var}, {node.fade_out.duration_ms}U, "
                f"{node.fade_out.delay_ms}U);"
            )

        # Reactive observer bindings (LVGL v9.6.1 lv_observer).
        if node.bind is not None:
            bind = node.bind
            if bind.text is not None:
                if isinstance(bind.text, UiTextBind):
                    subj = bind.text.subject
                    fmt_expr = _escape_c_string(bind.text.fmt) if bind.text.fmt else "NULL"
                else:
                    subj = bind.text
                    fmt_expr = "NULL"
                body_lines.append(
                    f"    lv_label_bind_text({var}, ui_get_subject_{subj}(), {fmt_expr});"
                )
            if bind.value is not None:
                bind_fn = f"lv_{node.kind}_bind_value"
                body_lines.append(f"    {bind_fn}({var}, ui_get_subject_{bind.value}());")
            if bind.checked is not None:
                body_lines.append(
                    f"    lv_obj_bind_checked({var}, ui_get_subject_{bind.checked}());"
                )
            for attr, setter_fn in (
                ("hidden_if", "lv_obj_set_hidden"),
                ("disabled_if", "lv_obj_set_disabled"),
            ):
                cond = getattr(bind, attr)
                if cond is None:
                    continue
                if isinstance(cond, UiBindCondition):
                    subj = cond.subject
                    ref_val = int(cond.eq) if isinstance(cond.eq, bool) else cond.eq
                    negate = cond.negate
                else:
                    subj = cond
                    ref_val = 1
                    negate = False
                if ref_val == 1 and not negate:
                    body_lines.append(
                        f"    lv_obj_bind_bool({var}, ui_get_subject_{subj}(), {setter_fn});"
                    )
                else:
                    op_name = "ne" if negate else "eq"
                    c_op = "!=" if negate else "=="
                    val_tag = f"n{abs(ref_val)}" if ref_val < 0 else str(ref_val)
                    cb_name = f"ui_bind_{attr}_{op_name}_{val_tag}"
                    if cb_name not in self.bind_helpers:
                        self.bind_helpers[cb_name] = (
                            f"static void {cb_name}(lv_observer_t *obs, lv_subject_t *subj)\n"
                            "{\n"
                            f"    {setter_fn}(lv_observer_get_target_obj(obs), "
                            f"lv_subject_get_int(subj) {c_op} {_format_int(ref_val)});\n"
                            "}"
                        )
                    body_lines.append(
                        f"    lv_subject_add_observer_obj(ui_get_subject_{subj}(), "
                        f"{cb_name}, {var}, NULL);"
                    )
            if bind.src is not None:
                body_lines.append(f"    lv_image_bind_src({var}, ui_get_subject_{bind.src}());")
            if bind.needle_value is not None:
                deferred_calls.append(
                    _DeferredCall(
                        path=f"{path}.bind.needle_value",
                        widget_id=node.id,
                        prop_name="__bind_needle__",
                        spec={},
                        value=bind.needle_value,
                    )
                )
            if bind.section_min is not None:
                sb = bind.section_min
                body_lines.append(
                    f"    lv_scale_bind_section_min_value({var}, {var}_sec_{sb.section}, "
                    f"ui_get_subject_{sb.subject}());"
                )
            if bind.section_max is not None:
                sb = bind.section_max
                body_lines.append(
                    f"    lv_scale_bind_section_max_value({var}, {var}_sec_{sb.section}, "
                    f"ui_get_subject_{sb.subject}());"
                )
            if bind.span_text is not None:
                stb = bind.span_text
                fmt_expr = _escape_c_string(stb.fmt) if stb.fmt else "NULL"
                body_lines.append(
                    f"    lv_spangroup_bind_span_text({var}, {var}_span_{stb.span}, "
                    f"ui_get_subject_{stb.subject}(), {fmt_expr});"
                )
            for spb in bind.style_prop:
                sel = _format_selector(spb.part, spb.state)
                for pconst in lvgl_style_prop_consts((spb.prop,)):
                    body_lines.append(
                        f"    lv_obj_bind_style_prop({var}, {pconst}, {sel}, "
                        f"ui_get_subject_{spb.subject}());"
                    )
            for scb in bind.style_class:
                sel = _format_selector(scb.part, scb.state)
                ref_i = int(scb.ref_value) if isinstance(scb.ref_value, bool) else scb.ref_value
                for style_var, _cls_sel in self.class_style_index.get(scb.style_class, []):
                    body_lines.append(
                        f"    lv_obj_bind_style({var}, &{style_var}, {sel}, "
                        f"ui_get_subject_{scb.subject}(), {_format_int(ref_i)});"
                    )

        # Events & screen navigation.
        for event_name in sorted(node.events):
            handler = node.events[event_name]
            event_const = EVENTS["values"][event_name]
            body_lines.append(f"    lv_obj_add_event_cb({var}, {handler}, {event_const}, NULL);")
        shortcut_action: str | None = None
        if "clicked" in node.events:
            shortcut_action = f"{node.events['clicked']}(NULL)"
        if node.actions:
            actions_by_trigger: dict[str, list[Any]] = {}
            for action in node.actions:
                actions_by_trigger.setdefault(action.trigger, []).append(action)
            for event_name in sorted(actions_by_trigger):
                event_const = EVENTS["values"][event_name]
                action_cb = self._register_action_callback(
                    node, event_name, actions_by_trigger[event_name]
                )
                body_lines.append(
                    f"    lv_obj_add_event_cb({var}, {action_cb}, {event_const}, NULL);"
                )
                if event_name == "clicked" and shortcut_action is None:
                    shortcut_action = f"{action_cb}(NULL)"
        if node.navigate_to is not None:
            st = node.screen_transition
            effective_st = st if (st is not None and st.type != "none") else None
            fn_name = self._nav_fn_name(node.navigate_to, effective_st)
            body_lines.append(f"    lv_obj_add_event_cb({var}, {fn_name}, LV_EVENT_CLICKED, NULL);")
            if shortcut_action is None:
                shortcut_action = f"{fn_name}(NULL)"
        if node.open_overlay is not None:
            open_cb = f"ui_open_overlay_cb_{node.open_overlay}"
            body_lines.append(f"    lv_obj_add_event_cb({var}, {open_cb}, LV_EVENT_CLICKED, NULL);")
            if shortcut_action is None:
                shortcut_action = f"ui_open_overlay_{node.open_overlay}()"
        if node.close_overlay and self.current_overlay_id is not None:
            close_cb = f"ui_close_overlay_cb_{self.current_overlay_id}"
            body_lines.append(
                f"    lv_obj_add_event_cb({var}, {close_cb}, LV_EVENT_CLICKED, NULL);"
            )
            if shortcut_action is None:
                shortcut_action = f"ui_close_overlay_{self.current_overlay_id}()"
        if (
            self.current_overlay_id is None
            and node.input is not None
            and node.input.shortcut is not None
            and shortcut_action is not None
        ):
            parsed_sc = parse_shortcut(node.input.shortcut)
            if parsed_sc is not None:
                self.shortcut_entries.append((parsed_sc[0], parsed_sc[1], shortcut_action))

        # Trigger-based animations (on_load -> timeline; on_hover/click/focus -> event cb).
        for a_idx, anim in enumerate(node.animations):
            self.anim_exec_props.add(anim.prop)
            if anim.trigger == "on_load":
                self.current_load_anims.append((var, anim))
                continue
            lv_ev = ANIM_TRIGGER_LVGL_EVENT[anim.trigger]
            cb_name = f"ui_trig_anim_{self.current_screen_prefix}{node.id}_{a_idx}"
            parsed_ease = parse_easing(anim.easing, allow_cubic_bezier=True)
            assert parsed_ease is not None
            lvgl_cb, bezier, _css = parsed_ease
            rep = "LV_ANIM_REPEAT_INFINITE" if anim.repeat_count == 0 else str(anim.repeat_count)
            cb_lines = [
                f"static void {cb_name}(lv_event_t *e)",
                "{",
                "    lv_anim_t a;",
                "    lv_anim_init(&a);",
                "    lv_anim_set_var(&a, lv_event_get_target_obj(e));",
                f"    lv_anim_set_exec_cb(&a, ui_anim_exec_{anim.prop});",
                f"    lv_anim_set_values(&a, {_format_int(anim.from_value)}, "
                f"{_format_int(anim.to_value)});",
                f"    lv_anim_set_duration(&a, {anim.duration_ms});",
                f"    lv_anim_set_delay(&a, {anim.delay_ms});",
                f"    lv_anim_set_path_cb(&a, {lvgl_cb});",
                f"    lv_anim_set_repeat_count(&a, {rep});",
            ]
            if bezier is not None:
                bx1, by1, bx2, by2 = bezier
                cb_lines.append(
                    f"    lv_anim_set_bezier3_param(&a, "
                    f"LV_BEZIER_VAL_FLOAT({bx1:g}), LV_BEZIER_VAL_FLOAT({by1:g}), "
                    f"LV_BEZIER_VAL_FLOAT({bx2:g}), LV_BEZIER_VAL_FLOAT({by2:g}));"
                )
            if anim.reverse_duration_ms > 0:
                cb_lines.append(
                    f"    lv_anim_set_reverse_duration(&a, {anim.reverse_duration_ms});"
                )
            cb_lines.extend(["    lv_anim_start(&a);", "}"])
            self.anim_trigger_cbs.append("\n".join(cb_lines))
            body_lines.append(f"    lv_obj_add_event_cb({var}, {cb_name}, {lv_ev}, NULL);")

        # Children in input order (routed to slot sub-containers when set),
        # then deterministic z reordering per parent container.
        children_by_parent: dict[str, list[UiNode]] = {}
        for index, child in enumerate(node.children):
            child_parent = slot_vars.get(child.slot, var) if child.slot else var
            children_by_parent.setdefault(child_parent, []).append(child)
            self._emit_node(
                child,
                child_parent,
                f"{path}.children[{index}]",
                body_lines,
                grid_refs,
                deferred_calls,
                focus_items,
            )
        for _parent_var, siblings in children_by_parent.items():
            if len(siblings) > 1:
                indexed = list(enumerate(siblings))
                ordered = sorted(indexed, key=lambda pair: (pair[1].position.z, pair[0]))
                if [child.id for _, child in ordered] != [child.id for child in siblings]:
                    for new_index, (_, child) in enumerate(ordered):
                        body_lines.append(f"    lv_obj_move_to_index(ui_{child.id}, {new_index});")

    def _emit_property_call(
        self, body_lines: list[str], var: str, spec: dict[str, Any], value: Any
    ) -> None:
        setter = str(spec["setter"])
        args = _format_spec_args(
            value,
            spec,
            allow_size_expr=False,
            asset_symbols=self.asset_symbols,
        )
        tail_args = [str(arg) for arg in spec.get("tail_args", [])]
        call_args = ", ".join([var, *args, *tail_args])
        body_lines.append(f"    {setter}({call_args});")


def _mark_unused_locals(body_lines: list[str], wrapper: str) -> list[str]:
    decl_re = re.compile(r"^\s+lv_obj_t \*(ui_[A-Za-z0-9_]+) = ")
    updated: list[str] = []
    for idx, line in enumerate(body_lines):
        updated.append(line)
        match = decl_re.match(line)
        if not match:
            continue
        var = match.group(1)
        if var == wrapper:
            continue
        word_re = re.compile(rf"\b{re.escape(var)}\b")
        used = any(
            other_idx != idx and word_re.search(other) for other_idx, other in enumerate(body_lines)
        )
        if not used:
            updated.append(f"    (void){var};")
    return updated


def emit_lvgl(document: UiDocument) -> EmitResult:
    """Emit deterministic LVGL v9.6.1 C/H files for ``document``."""
    diagnostics = check_lvgl_capabilities(document)
    if diagnostics:
        return EmitResult(files=(), diagnostics=diagnostics)
    try:
        files = _LvglEmitter(document).emit()
    except ValueError as exc:
        return EmitResult(
            files=(),
            diagnostics=(Diagnostic.error("emission-error", "$", str(exc)),),
        )
    return EmitResult(files=files, diagnostics=())


__all__ = ["emit_lvgl"]
