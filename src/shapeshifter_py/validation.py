"""Catalog-driven semantic validation for the canonical UI IR.

Validation is pure and in-memory. It reports structured diagnostics instead of
raising so the pipeline can display every issue deterministically.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Any, Literal

from pydantic import JsonValue

from shapeshifter_py.assets import ASSET_FORMATS
from shapeshifter_py.catalog import (
    ENUMS,
    EVENTS,
    FLAGS,
    PARTS,
    STATES,
    STYLE_PROPERTIES,
    get_widget,
)
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.fonts import resolve_font
from shapeshifter_py.gradients import parse_grad_spec
from shapeshifter_py.icons import ICON_SETS, resolve_icon
from shapeshifter_py.ir.models import (
    UiAdjustStateAction,
    UiBindCondition,
    UiDocument,
    UiLayout,
    UiNode,
    UiPosition,
    UiScreen,
    UiSetStateAction,
    UiSize,
    UiTextBind,
    UiToggleStateAction,
)
from shapeshifter_py.motion import ANIM_PROPS, ANIM_TRIGGERS, is_translation_ref
from shapeshifter_py.parser import MAX_TREE_DEPTH, SUPPORTED_VERSION
from shapeshifter_py.style_extras import (
    parse_bitmap_mask_ref,
    parse_color_filter_ref,
    parse_colorkey_spec,
    parse_style_anim_spec,
)
from shapeshifter_py.templates import (
    PARAM_TYPES,
    contains_placeholder_syntax,
    parse_conditional_placeholder,
    parse_placeholder,
    placeholder_compatible,
)
from shapeshifter_py.transitions import parse_easing, parse_transition_spec
from shapeshifter_py.widgets_data import validate_widget_data

ValidationProfile = Literal["desktop", "touch", "embedded"]

_IDENTIFIER_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
_SIZE_PERCENT_RE = re.compile(r"^(?:0|[1-9][0-9]?|100)%$")
_GRID_FR_RE = re.compile(r"^(?:fr:([0-9]+)|([0-9]+)fr)$")
_STATE_SPLIT_RE = re.compile(r"[|+]")
_INT32_MIN = -(2**31)
_INT32_MAX = 2**31 - 1
_TOUCH_MIN_PX = 40
_INTERACTIVE_KINDS = frozenset({"button", "switch", "checkbox", "slider", "dropdown"})


def _wcag_luminance(hex_color: str) -> float:
    rgb = [int(hex_color[i : i + 2], 16) / 255.0 for i in (1, 3, 5)]
    lin = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def _contrast_ratio(fg: str, bg: str) -> float:
    l1, l2 = sorted((_wcag_luminance(fg), _wcag_luminance(bg)), reverse=True)
    return (l1 + 0.05) / (l2 + 0.05)


@dataclass(frozen=True, slots=True)
class _NodeRecord:
    node: UiNode
    path: str
    depth: int
    parent: UiNode | None


class _Validator:
    def __init__(self, document: UiDocument, profile: ValidationProfile = "desktop") -> None:
        self.document = document
        self.profile = profile
        self.diagnostics: list[Diagnostic] = []
        self.node_ids: set[str] = set()
        self.nodes: list[_NodeRecord] = []
        self.screen_ids: set[str] = set()
        self.overlay_ids: set[str] = set()
        self._template_params: dict[str, str] | None = None

    def error(self, code: str, path: str, message: str) -> None:
        self.diagnostics.append(Diagnostic.error(code, path, message))

    def warn(self, code: str, path: str, message: str) -> None:
        self.diagnostics.append(Diagnostic.warning(code, path, message))

    def validate(self) -> tuple[Diagnostic, ...]:
        if self.document.version != SUPPORTED_VERSION:
            self.error(
                "unsupported-version",
                "$.version",
                f"unsupported schema version '{self.document.version}'; "
                f"expected '{SUPPORTED_VERSION}'",
            )
        if self.document.icon_set not in ICON_SETS:
            self.error(
                "unknown-icon-set",
                "$.icon_set",
                f"unknown icon set '{self.document.icon_set}'; "
                f"expected one of {', '.join(ICON_SETS)}",
            )
        if self.document.event_dispatch is not None and not _IDENTIFIER_RE.fullmatch(
            self.document.event_dispatch
        ):
            self.error(
                "invalid-handler",
                "$.event_dispatch",
                "event_dispatch must be a valid C function identifier",
            )
        for theme_name in sorted(self.document.themes):
            if not _IDENTIFIER_RE.fullmatch(theme_name):
                self.error(
                    "invalid-id",
                    f"$.themes.{theme_name}",
                    "theme name must be a valid C/CSS identifier",
                )
        if self.document.theme is not None and self.document.theme not in self.document.themes:
            self.error(
                "unknown-theme",
                "$.theme",
                f"unknown theme '{self.document.theme}'",
            )
        self._validate_assets()
        self._validate_fonts()
        self._validate_state()
        self._validate_translations()
        for cls_name, cls_styles in sorted(self.document.style_classes.items()):
            cls_path = f"$.style_classes.{cls_name}"
            if not _IDENTIFIER_RE.fullmatch(cls_name):
                self.error(
                    "invalid-id",
                    cls_path,
                    "style class name must be a valid C/CSS identifier",
                )
            self._validate_style_mapping(cls_styles, cls_path)

        all_screens = self.document.all_screens()
        for idx, screen in enumerate(all_screens):
            base = "$.screen" if idx == 0 else f"$.screens[{idx - 1}]"
            if screen.id in self.screen_ids:
                self.error(
                    "duplicate-screen-id",
                    f"{base}.id",
                    f"duplicate screen id '{screen.id}'",
                )
            else:
                self.screen_ids.add(screen.id)
            self._validate_screen_obj(screen, base)

        for o_idx, overlay in enumerate(self.document.overlays):
            obase = f"$.overlays[{o_idx}]"
            if not overlay.id or not _IDENTIFIER_RE.fullmatch(overlay.id):
                self.error("invalid-id", f"{obase}.id", "overlay id must be a valid C identifier")
            elif overlay.id in self.overlay_ids:
                self.error(
                    "duplicate-overlay-id",
                    f"{obase}.id",
                    f"duplicate overlay id '{overlay.id}'",
                )
            else:
                self.overlay_ids.add(overlay.id)
            self._validate_color(overlay.scrim_color, f"{obase}.scrim_color")
            if type(overlay.scrim_opa) is not int or not (0 <= overlay.scrim_opa <= 255):
                self.error(
                    "invalid-value",
                    f"{obase}.scrim_opa",
                    "scrim_opa must be an integer in [0, 255]",
                )

        for idx, screen in enumerate(all_screens):
            base = "$.screen" if idx == 0 else f"$.screens[{idx - 1}]"
            self.node_ids = set()
            self.nodes = []
            self._collect_nodes(screen.root, f"{base}.root", 1, None)
            for record in self.nodes:
                self._validate_node(record)

        for o_idx, overlay in enumerate(self.document.overlays):
            obase = f"$.overlays[{o_idx}]"
            self.node_ids = set()
            self.nodes = []
            self._collect_nodes(overlay.root, f"{obase}.root", 1, None)
            for record in self.nodes:
                self._validate_node(record)

        for tname, template in sorted(self.document.templates.items()):
            self._validate_template(tname, template)
        return tuple(self.diagnostics)

    def _validate_template(self, name: str, template: Any) -> None:
        base = f"$.templates.{name}"
        if not _IDENTIFIER_RE.fullmatch(name):
            self.error("invalid-id", base, "template name must be a valid C identifier")
        param_types: dict[str, str] = {}
        for pname, pspec in sorted(template.params.items()):
            ppath = f"{base}.params.{pname}"
            if not _IDENTIFIER_RE.fullmatch(pname):
                self.error("invalid-id", ppath, "template param name must be a valid C identifier")
            if pspec.type not in PARAM_TYPES:
                self.error(
                    "invalid-value",
                    f"{ppath}.type",
                    f"invalid template param type '{pspec.type}'; expected one of "
                    f"{', '.join(PARAM_TYPES)}",
                )
            param_types[pname] = pspec.type
        self.node_ids = set()
        self.nodes = []
        self._template_params = param_types
        self._collect_nodes(template.root, f"{base}.root", 1, None)
        for record in self.nodes:
            if record.parent is not None and record.node.id == "root":
                self.error(
                    "invalid-id",
                    f"{self._node_path(record)}.id",
                    "template child id 'root' is reserved for the template root handle",
                )
            self._validate_node(record)
        self._template_params = None

    def _node_path(self, record: _NodeRecord) -> str:
        return record.path

    def _validate_screen_obj(self, screen: UiScreen, base: str) -> None:
        if not screen.id or not _IDENTIFIER_RE.fullmatch(screen.id):
            self.error(
                "invalid-id",
                f"{base}.id",
                "screen id must be a non-empty C identifier",
            )
        for field in ("width", "height"):
            value = getattr(screen, field)
            if value is not None and (type(value) is not int or value <= 0):
                self.error(
                    "invalid-value",
                    f"{base}.{field}",
                    f"screen {field} must be a positive integer",
                )
        if screen.background_color is not None:
            self._validate_color(screen.background_color, f"{base}.background_color")
        if screen.direction is not None:
            self._validate_enum(screen.direction, "lv_base_dir_t", f"{base}.direction")

    def _collect_nodes(
        self,
        node: UiNode,
        path: str,
        depth: int,
        parent: UiNode | None,
    ) -> None:
        if depth > MAX_TREE_DEPTH:
            self.error(
                "max-depth-exceeded",
                path,
                f"widget tree depth exceeds limit {MAX_TREE_DEPTH}",
            )
            return
        if not node.id or not _IDENTIFIER_RE.fullmatch(node.id):
            self.error(
                "invalid-id",
                f"{path}.id",
                "widget id must be a non-empty C identifier",
            )
        if node.id in self.node_ids:
            self.error(
                "duplicate-id",
                f"{path}.id",
                f"duplicate widget id '{node.id}'",
            )
        else:
            self.node_ids.add(node.id)
        self.nodes.append(_NodeRecord(node, path, depth, parent))
        for index, child in enumerate(node.children):
            self._collect_nodes(child, f"{path}.children[{index}]", depth + 1, node)

    def _validate_node(self, record: _NodeRecord) -> None:
        node = record.node
        path = record.path
        if self._template_params is not None:
            if node.navigate_to is not None:
                self.error(
                    "invalid-template-feature",
                    f"{path}.navigate_to",
                    "screen navigation is not supported inside runtime templates",
                )
            if node.open_overlay is not None or node.close_overlay:
                self.error(
                    "invalid-template-feature",
                    f"{path}.open_overlay",
                    "overlay actions are not supported inside runtime templates",
                )
            if node.animations:
                self.error(
                    "invalid-template-feature",
                    f"{path}.animations",
                    "trigger animations are not supported inside runtime templates",
                )
            if node.input is not None and node.input.shortcut is not None:
                self.error(
                    "invalid-template-feature",
                    f"{path}.input.shortcut",
                    "keyboard shortcuts are not supported inside runtime templates",
                )
        if node.slot is not None:
            parent = record.parent
            if parent is None or parent.kind not in {"tabview", "tileview"}:
                self.error(
                    "invalid-slot",
                    f"{path}.slot",
                    "slot is only supported on children of 'tabview' or 'tileview'",
                )
            else:
                key = "tabs" if parent.kind == "tabview" else "tiles"
                entries = parent.data.get(key, []) if isinstance(parent.data, dict) else []
                valid_slots = {
                    str(e["id"])
                    for e in (entries if isinstance(entries, list) else [])
                    if isinstance(e, dict) and isinstance(e.get("id"), str)
                }
                if node.slot not in valid_slots:
                    self.error(
                        "unknown-slot",
                        f"{path}.slot",
                        f"slot '{node.slot}' does not match any {key[:-1]} id on '{parent.id}'",
                    )
        for area_field in ("ext_click_area", "ext_draw_size"):
            area_val = getattr(node, area_field)
            if area_val is not None and (type(area_val) is not int or area_val < 0):
                self.error(
                    "invalid-value",
                    f"{path}.{area_field}",
                    f"{area_field} must be a non-negative integer",
                )
        if node.transform is not None:
            for tfield in (
                "translate_x",
                "translate_y",
                "scale_x",
                "scale_y",
                "rotate",
                "skew_x",
                "skew_y",
            ):
                tval = getattr(node.transform, tfield)
                if (
                    isinstance(tval, bool)
                    or not isinstance(tval, (int, float))
                    or not math.isfinite(float(tval))
                ):
                    self.error(
                        "invalid-value",
                        f"{path}.transform.{tfield}",
                        f"transform.{tfield} must be a finite number",
                    )
        if node.user_data is not None and (
            not node.user_data.startswith("&") or not _IDENTIFIER_RE.fullmatch(node.user_data[1:])
        ):
            self.error(
                "invalid-value",
                f"{path}.user_data",
                "user_data must be a C symbol reference '&c_symbol'",
            )
        for uf_idx, bit in enumerate(node.user_flags):
            if type(bit) is not int or not (0 <= bit <= 3):
                self.error(
                    "invalid-value",
                    f"{path}.user_flags[{uf_idx}]",
                    "user_flags bit index must be an integer in [0, 3]",
                )
        if node.delete_cb is not None and not _IDENTIFIER_RE.fullmatch(node.delete_cb):
            self.error(
                "invalid-handler",
                f"{path}.delete_cb",
                "delete_cb must be a valid C function identifier",
            )
        if node.external_data is not None:
            ed = node.external_data
            if not ed.symbol.startswith("&") or not _IDENTIFIER_RE.fullmatch(ed.symbol[1:]):
                self.error(
                    "invalid-value",
                    f"{path}.external_data.symbol",
                    "external_data.symbol must be a C symbol reference '&c_symbol'",
                )
            if ed.free_cb is not None and not _IDENTIFIER_RE.fullmatch(ed.free_cb):
                self.error(
                    "invalid-handler",
                    f"{path}.external_data.free_cb",
                    "external_data.free_cb must be a valid C function identifier",
                )
        for fade_attr in ("fade_in", "fade_out"):
            fade = getattr(node, fade_attr)
            if fade is None:
                continue
            if type(fade.duration_ms) is not int or fade.duration_ms < 0:
                self.error(
                    "invalid-value",
                    f"{path}.{fade_attr}.duration_ms",
                    f"{fade_attr}.duration_ms must be a non-negative integer",
                )
            if type(fade.delay_ms) is not int or fade.delay_ms < 0:
                self.error(
                    "invalid-value",
                    f"{path}.{fade_attr}.delay_ms",
                    f"{fade_attr}.delay_ms must be a non-negative integer",
                )
        if (
            node.initial_scroll is not None
            and node.initial_scroll.x is None
            and node.initial_scroll.y is None
        ):
            self.error(
                "invalid-value",
                f"{path}.initial_scroll",
                "initial_scroll requires at least 'x' or 'y'",
            )
        self._validate_position(node, f"{path}.position")
        self._validate_size(node.size, f"{path}.size")
        self._validate_layout(node.layout, f"{path}.layout", node.position)
        widget = get_widget(node.kind)
        if widget is None:
            self.error(
                "unknown-kind",
                f"{path}.kind",
                f"unknown widget kind '{node.kind}'",
            )
        else:
            self._validate_widget_properties(node, widget, f"{path}.properties")
        for idx, cls_name in enumerate(node.classes):
            if cls_name not in self.document.style_classes:
                self.error(
                    "unknown-style-class",
                    f"{path}.classes[{idx}]",
                    f"unknown style class '{cls_name}'",
                )
        if node.icon is not None:
            icon_field = parse_placeholder(node.icon)
            if icon_field is not None and self._template_params is not None:
                ptype = self._template_params.get(icon_field)
                if ptype is None:
                    self.error(
                        "unknown-template-param",
                        f"{path}.icon",
                        f"unknown template param '{icon_field}'",
                    )
                elif ptype != "string":
                    self.error(
                        "invalid-template-placeholder",
                        f"{path}.icon",
                        f"icon placeholder requires a 'string' param, got '{ptype}'",
                    )
            elif resolve_icon(node.icon, self.document.icon_set) is None:
                self.error(
                    "unknown-icon",
                    f"{path}.icon",
                    f"unknown icon '{node.icon}' (default set '{self.document.icon_set}')",
                )
        if node.icon_color is not None:
            self._validate_color(node.icon_color, f"{path}.icon_color")
        if node.icon_size is not None and (type(node.icon_size) is not int or node.icon_size <= 0):
            self.error(
                "invalid-value",
                f"{path}.icon_size",
                "icon_size must be a positive integer",
            )
        if node.navigate_to is not None and node.navigate_to not in self.screen_ids:
            self.error(
                "unknown-screen-reference",
                f"{path}.navigate_to",
                f"navigate_to target '{node.navigate_to}' does not match any screen id",
            )
        if node.screen_transition is not None:
            st = node.screen_transition
            st_path = f"{path}.screen_transition"
            if node.navigate_to is None:
                self.error(
                    "invalid-value",
                    st_path,
                    "screen_transition requires navigate_to",
                )
            self._validate_enum(st.type, "lv_screen_load_anim_t", f"{st_path}.type")
            if type(st.duration_ms) is not int or st.duration_ms < 0:
                self.error(
                    "invalid-value",
                    f"{st_path}.duration_ms",
                    "duration_ms must be a non-negative integer",
                )
            if type(st.delay_ms) is not int or st.delay_ms < 0:
                self.error(
                    "invalid-value",
                    f"{st_path}.delay_ms",
                    "delay_ms must be a non-negative integer",
                )
        if (
            node.input is not None
            and node.input.tab_index is not None
            and (type(node.input.tab_index) is not int or node.input.tab_index < 0)
        ):
            self.error(
                "invalid-value",
                f"{path}.input.tab_index",
                "tab_index must be a non-negative integer",
            )
        if node.bind is not None:
            self._validate_bindings(node, f"{path}.bind")
        self._validate_actions(node, f"{path}.actions")
        if node.open_overlay is not None and node.open_overlay not in self.overlay_ids:
            self.error(
                "unknown-overlay-reference",
                f"{path}.open_overlay",
                f"open_overlay target '{node.open_overlay}' does not match any overlay id",
            )
        for a_idx, anim in enumerate(node.animations):
            apath = f"{path}.animations[{a_idx}]"
            if anim.trigger not in ANIM_TRIGGERS:
                self.error(
                    "invalid-animation",
                    f"{apath}.trigger",
                    f"invalid trigger '{anim.trigger}'; expected one of {', '.join(ANIM_TRIGGERS)}",
                )
            if anim.prop not in ANIM_PROPS:
                self.error(
                    "invalid-animation",
                    f"{apath}.prop",
                    f"invalid animation prop '{anim.prop}'; "
                    f"expected one of {', '.join(ANIM_PROPS)}",
                )
            if parse_easing(anim.easing, allow_cubic_bezier=True) is None:
                self.error(
                    "invalid-animation",
                    f"{apath}.easing",
                    f"invalid easing '{anim.easing}'; expected named easing or "
                    "cubic-bezier(x1, y1, x2, y2)",
                )
            for field_name in ("duration_ms", "delay_ms", "repeat_count", "reverse_duration_ms"):
                fval = getattr(anim, field_name)
                if type(fval) is not int or fval < 0:
                    self.error(
                        "invalid-animation",
                        f"{apath}.{field_name}",
                        f"{field_name} must be a non-negative integer",
                    )
        if node.kind == "label":
            tkey = is_translation_ref(node.properties.get("text"))
            if tkey is not None:
                if not self.document.translations:
                    self.error(
                        "unknown-translation-key",
                        f"{path}.properties.text",
                        f"translation ref 't:{tkey}' requires top-level 'translations'",
                    )
                else:
                    default_lang = (
                        self.document.default_language or sorted(self.document.translations)[0]
                    )
                    if tkey not in self.document.translations.get(default_lang, {}):
                        self.error(
                            "unknown-translation-key",
                            f"{path}.properties.text",
                            f"translation key '{tkey}' not found in language '{default_lang}'",
                        )
        if node.data is not None:
            for d_path, d_msg in validate_widget_data(node.kind, node.data, f"{path}.data"):
                self.error("invalid-widget-data", d_path, d_msg)
        self._validate_styles(node, f"{path}.styles")
        self._validate_flags_states(node, path)
        self._validate_events(node, f"{path}.events")
        self._validate_accessibility(node, path)

    def _validate_translations(self) -> None:
        trans = self.document.translations
        if self.document.default_language is not None and (
            not trans or self.document.default_language not in trans
        ):
            self.error(
                "unknown-language",
                "$.default_language",
                f"default_language '{self.document.default_language}' not in translations",
            )
        for lang, entries in sorted(trans.items()):
            if not lang or not re.fullmatch(r"[A-Za-z0-9_-]+", lang):
                self.error(
                    "invalid-id",
                    f"$.translations.{lang}",
                    "language code must contain only letters, digits, '_' or '-'",
                )
            for tkey in sorted(entries):
                if not re.fullmatch(r"[A-Za-z0-9_.-]+", tkey):
                    self.error(
                        "invalid-id",
                        f"$.translations.{lang}.{tkey}",
                        "translation key must contain only letters, digits, '_', '.', or '-'",
                    )

    def _validate_assets(self) -> None:
        for sym, asset in sorted(self.document.assets.items()):
            apath = f"$.assets.{sym}"
            if not _IDENTIFIER_RE.fullmatch(sym):
                self.error("invalid-id", apath, "asset symbol must be a valid C identifier")
            if asset.format not in ASSET_FORMATS:
                valid = ", ".join(sorted(ASSET_FORMATS))
                self.error(
                    "invalid-asset-format",
                    f"{apath}.format",
                    f"unsupported asset format '{asset.format}'; expected one of {valid}",
                )
            if not asset.path and not asset.data_base64:
                self.error(
                    "invalid-asset",
                    apath,
                    "asset definition must specify 'path' or 'data_base64'",
                )

    def _validate_fonts(self) -> None:
        for sym, font_def in sorted(self.document.fonts.items()):
            fpath = f"$.fonts.{sym}"
            if not _IDENTIFIER_RE.fullmatch(sym):
                self.error("invalid-id", fpath, "font symbol must be a valid C identifier")
            if type(font_def.size) is not int or font_def.size <= 0:
                self.error(
                    "invalid-value",
                    f"{fpath}.size",
                    "font size must be a positive integer",
                )
            if not font_def.path and not font_def.data_base64:
                self.error(
                    "invalid-font",
                    fpath,
                    "font definition must specify 'path' or 'data_base64'",
                )

    def _validate_state(self) -> None:
        for name, var in sorted(self.document.state.items()):
            path = f"$.state.{name}"
            if not _IDENTIFIER_RE.fullmatch(name):
                self.error("invalid-id", path, "state variable name must be a valid C identifier")
            if var.type == "int":
                if type(var.default) is not int:
                    self.error("invalid-value", f"{path}.default", "int state default must be int")
                if var.min is not None and type(var.min) is not int:
                    self.error("invalid-value", f"{path}.min", "min must be an integer")
                if var.max is not None and type(var.max) is not int:
                    self.error("invalid-value", f"{path}.max", "max must be an integer")
                if type(var.min) is int and type(var.max) is int and var.min > var.max:
                    self.error("invalid-value", f"{path}.max", "max must be >= min")
                if type(var.default) is int and type(var.min) is int and var.default < var.min:
                    self.error("invalid-value", f"{path}.default", "default must be >= min")
                if type(var.default) is int and type(var.max) is int and var.default > var.max:
                    self.error("invalid-value", f"{path}.default", "default must be <= max")
            elif var.type == "bool":
                if type(var.default) is not bool:
                    self.error(
                        "invalid-value", f"{path}.default", "bool state default must be bool"
                    )
                if var.min is not None or var.max is not None:
                    self.error("invalid-value", path, "bool state cannot define min or max")
            elif var.type == "string":
                if not isinstance(var.default, str):
                    self.error(
                        "invalid-value", f"{path}.default", "string state default must be str"
                    )
                if type(var.buffer_size) is not int or var.buffer_size < 1:
                    self.error(
                        "invalid-value",
                        f"{path}.buffer_size",
                        "buffer_size must be a positive integer",
                    )
            elif var.type == "float":
                if (
                    isinstance(var.default, bool)
                    or not isinstance(var.default, (int, float))
                    or not math.isfinite(float(var.default))
                ):
                    self.error(
                        "invalid-value", f"{path}.default", "float state default must be a number"
                    )
                if var.min is not None and (
                    isinstance(var.min, bool)
                    or not isinstance(var.min, (int, float))
                    or not math.isfinite(float(var.min))
                ):
                    self.error("invalid-value", f"{path}.min", "min must be a finite number")
                if var.max is not None and (
                    isinstance(var.max, bool)
                    or not isinstance(var.max, (int, float))
                    or not math.isfinite(float(var.max))
                ):
                    self.error("invalid-value", f"{path}.max", "max must be a finite number")
                if (
                    isinstance(var.min, (int, float))
                    and not isinstance(var.min, bool)
                    and isinstance(var.max, (int, float))
                    and not isinstance(var.max, bool)
                    and float(var.min) > float(var.max)
                ):
                    self.error("invalid-value", f"{path}.max", "max must be >= min")
            elif var.type == "color":
                if not isinstance(var.default, str) or not _COLOR_RE.fullmatch(var.default):
                    self.error(
                        "invalid-value",
                        f"{path}.default",
                        "color state default must be a '#rrggbb' hex string",
                    )
                if var.min is not None or var.max is not None:
                    self.error("invalid-value", path, "color state cannot define min or max")
            elif var.type == "pointer":
                if var.default is not None and (
                    not isinstance(var.default, str)
                    or not var.default.startswith("&")
                    or not _IDENTIFIER_RE.fullmatch(var.default[1:])
                ):
                    self.error(
                        "invalid-value",
                        f"{path}.default",
                        "pointer state default must be '&c_symbol' or null",
                    )
                if var.min is not None or var.max is not None:
                    self.error("invalid-value", path, "pointer state cannot define min or max")
            else:
                self.error(
                    "invalid-value",
                    f"{path}.type",
                    f"invalid state type '{var.type}'; expected "
                    "'int', 'float', 'string', 'bool', 'color', or 'pointer'",
                )

    def _validate_bindings(self, node: UiNode, path: str) -> None:
        bind = node.bind
        assert bind is not None
        value_kinds = {"slider", "arc", "bar", "dropdown", "roller", "spinbox"}
        if bind.text is not None:
            if isinstance(bind.text, UiTextBind):
                subj = bind.text.subject
                fmt = bind.text.fmt
            else:
                subj = bind.text
                fmt = None
            if node.kind != "label":
                self.error(
                    "invalid-binding",
                    f"{path}.text",
                    f"text binding is supported only on 'label', not '{node.kind}'",
                )
            if subj not in self.document.state:
                self.error(
                    "unknown-state-subject",
                    f"{path}.text",
                    f"unknown state subject '{subj}'",
                )
            if fmt is not None and not fmt:
                self.error("invalid-value", f"{path}.text.fmt", "format string must not be empty")
        if bind.value is not None:
            if node.kind not in value_kinds:
                self.error(
                    "invalid-binding",
                    f"{path}.value",
                    f"value binding is not supported on '{node.kind}'",
                )
            var = self.document.state.get(bind.value)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.value",
                    f"unknown state subject '{bind.value}'",
                )
            elif var.type != "int":
                self.error(
                    "invalid-binding",
                    f"{path}.value",
                    f"value binding requires an 'int' subject, got '{var.type}'",
                )
        if bind.checked is not None:
            var = self.document.state.get(bind.checked)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.checked",
                    f"unknown state subject '{bind.checked}'",
                )
            elif var.type not in {"bool", "int"}:
                self.error(
                    "invalid-binding",
                    f"{path}.checked",
                    f"checked binding requires a 'bool' or 'int' subject, got '{var.type}'",
                )
        for attr in ("hidden_if", "disabled_if"):
            cond = getattr(bind, attr)
            if cond is None:
                continue
            subj = cond.subject if isinstance(cond, UiBindCondition) else cond
            var = self.document.state.get(subj)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.{attr}",
                    f"unknown state subject '{subj}'",
                )
            elif var.type not in {"bool", "int"}:
                self.error(
                    "invalid-binding",
                    f"{path}.{attr}",
                    f"{attr} requires a 'bool' or 'int' subject, got '{var.type}'",
                )
        if bind.src is not None:
            if node.kind != "image":
                self.error(
                    "invalid-binding",
                    f"{path}.src",
                    f"src binding is supported only on 'image', not '{node.kind}'",
                )
            var = self.document.state.get(bind.src)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.src",
                    f"unknown state subject '{bind.src}'",
                )
            elif var.type != "pointer":
                self.error(
                    "invalid-binding",
                    f"{path}.src",
                    f"src binding requires a 'pointer' subject, got '{var.type}'",
                )
        if bind.needle_value is not None:
            nv = bind.needle_value
            if node.kind != "scale":
                self.error(
                    "invalid-binding",
                    f"{path}.needle_value",
                    f"needle_value binding is supported only on 'scale', not '{node.kind}'",
                )
            var = self.document.state.get(nv.subject)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.needle_value.subject",
                    f"unknown state subject '{nv.subject}'",
                )
            elif var.type != "int":
                self.error(
                    "invalid-binding",
                    f"{path}.needle_value.subject",
                    f"needle_value binding requires an 'int' subject, got '{var.type}'",
                )
            target_id = nv.node[1:] if nv.node.startswith("@") else nv.node
            if target_id not in self.node_ids:
                self.error(
                    "undefined-node-reference",
                    f"{path}.needle_value.node",
                    f"needle node '{nv.node}' does not match any widget id",
                )
            if nv.length is not None and (type(nv.length) is not int or nv.length < 0):
                self.error(
                    "invalid-value",
                    f"{path}.needle_value.length",
                    "needle length must be a non-negative integer",
                )
        for sec_attr in ("section_min", "section_max"):
            sb = getattr(bind, sec_attr)
            if sb is None:
                continue
            if node.kind != "scale":
                self.error(
                    "invalid-binding",
                    f"{path}.{sec_attr}",
                    f"{sec_attr} binding is supported only on 'scale', not '{node.kind}'",
                )
            var = self.document.state.get(sb.subject)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.{sec_attr}.subject",
                    f"unknown state subject '{sb.subject}'",
                )
            elif var.type != "int":
                self.error(
                    "invalid-binding",
                    f"{path}.{sec_attr}.subject",
                    f"{sec_attr} requires an 'int' subject, got '{var.type}'",
                )
            secs = node.data.get("sections", []) if isinstance(node.data, dict) else []
            if not isinstance(secs, list) or not (0 <= sb.section < len(secs)):
                self.error(
                    "invalid-binding",
                    f"{path}.{sec_attr}.section",
                    f"section index {sb.section} out of range for scale.data.sections",
                )
        if bind.span_text is not None:
            stb = bind.span_text
            if node.kind != "spangroup":
                self.error(
                    "invalid-binding",
                    f"{path}.span_text",
                    f"span_text binding is supported only on 'spangroup', not '{node.kind}'",
                )
            var = self.document.state.get(stb.subject)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{path}.span_text.subject",
                    f"unknown state subject '{stb.subject}'",
                )
            spans = node.data.get("spans", []) if isinstance(node.data, dict) else []
            if not isinstance(spans, list) or not (0 <= stb.span < len(spans)):
                self.error(
                    "invalid-binding",
                    f"{path}.span_text.span",
                    f"span index {stb.span} out of range for spangroup.data.spans",
                )
            if stb.fmt is not None and not stb.fmt:
                self.error(
                    "invalid-value", f"{path}.span_text.fmt", "format string must not be empty"
                )
        for sp_idx, spb in enumerate(bind.style_prop):
            sp_path = f"{path}.style_prop[{sp_idx}]"
            if spb.subject not in self.document.state:
                self.error(
                    "unknown-state-subject",
                    f"{sp_path}.subject",
                    f"unknown state subject '{spb.subject}'",
                )
            if spb.prop not in STYLE_PROPERTIES or spb.prop == "enabled":
                self.error(
                    "unknown-style-property",
                    f"{sp_path}.prop",
                    f"invalid style property '{spb.prop}' for style_prop binding",
                )
            if spb.part not in PARTS["values"]:
                self.error("unknown-style-part", f"{sp_path}.part", f"unknown part '{spb.part}'")
            tokens = _STATE_SPLIT_RE.split(spb.state)
            if not spb.state or any(t not in ENUMS["lv_state_t"]["values"] for t in tokens):
                self.error(
                    "invalid-style-state", f"{sp_path}.state", f"invalid state '{spb.state}'"
                )
        for sc_idx, scb in enumerate(bind.style_class):
            sc_path = f"{path}.style_class[{sc_idx}]"
            var = self.document.state.get(scb.subject)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{sc_path}.subject",
                    f"unknown state subject '{scb.subject}'",
                )
            elif var.type not in {"int", "bool"}:
                self.error(
                    "invalid-binding",
                    f"{sc_path}.subject",
                    f"style_class binding requires 'int' or 'bool' subject, got '{var.type}'",
                )
            if scb.style_class not in self.document.style_classes:
                self.error(
                    "unknown-style-class",
                    f"{sc_path}.style_class",
                    f"unknown style class '{scb.style_class}'",
                )
            if scb.part not in PARTS["values"]:
                self.error("unknown-style-part", f"{sc_path}.part", f"unknown part '{scb.part}'")
            tokens = _STATE_SPLIT_RE.split(scb.state)
            if not scb.state or any(t not in ENUMS["lv_state_t"]["values"] for t in tokens):
                self.error(
                    "invalid-style-state", f"{sc_path}.state", f"invalid state '{scb.state}'"
                )

    def _validate_accessibility(self, node: UiNode, path: str) -> None:
        if node.kind == "button" and node.icon is not None:
            has_text_child = any(
                child.kind == "label" and bool(child.properties.get("text"))
                for child in node.children
            )
            has_label = node.input is not None and bool(node.input.accessible_label)
            if not has_text_child and not has_label:
                self.warn(
                    "missing-accessible-label",
                    f"{path}.input.accessible_label",
                    "icon-only button should define input.accessible_label",
                )
        main_default = node.styles.get("main", {}).get("default", {})
        fg = main_default.get("text_color")
        bg = main_default.get("bg_color")
        if (
            isinstance(fg, str)
            and isinstance(bg, str)
            and _COLOR_RE.fullmatch(fg)
            and _COLOR_RE.fullmatch(bg)
            and _contrast_ratio(fg, bg) < 4.5
        ):
            self.warn(
                "low-contrast",
                f"{path}.styles.main.default",
                f"text_color {fg} on bg_color {bg} has contrast ratio "
                f"{_contrast_ratio(fg, bg):.2f}:1 (< 4.5:1)",
            )
        if self.profile == "touch" and node.kind in _INTERACTIVE_KINDS:
            w = node.size.width
            h = node.size.height
            if (type(w) is int and w < _TOUCH_MIN_PX) or (type(h) is int and h < _TOUCH_MIN_PX):
                self.warn(
                    "small-touch-target",
                    f"{path}.size",
                    f"interactive widget should be at least {_TOUCH_MIN_PX}x"
                    f"{_TOUCH_MIN_PX}px for touch profile",
                )

    def _validate_position(self, node: UiNode, path: str) -> None:
        for field in ("x", "y", "z"):
            value = getattr(node.position, field)
            if type(value) is not int or not (_INT32_MIN <= value <= _INT32_MAX):
                self.error(
                    "invalid-value",
                    f"{path}.{field}",
                    f"position.{field} must be a 32-bit signed integer",
                )

    def _validate_size(self, size: UiSize, path: str) -> None:
        for field in ("width", "height"):
            value = getattr(size, field)
            if value is None:
                continue
            self._validate_dimension(value, f"{path}.{field}", positive=True, allow_content=True)
        for field in ("min_width", "min_height", "max_width", "max_height"):
            value = getattr(size, field)
            if value is None:
                continue
            self._validate_dimension(value, f"{path}.{field}", positive=False, allow_content=True)
        for low, high in (("min_width", "max_width"), ("min_height", "max_height")):
            low_value = getattr(size, low)
            high_value = getattr(size, high)
            if type(low_value) is int and type(high_value) is int and low_value > high_value:
                self.error(
                    "invalid-value",
                    f"{path}.{high}",
                    f"{high} must be greater than or equal to {low}",
                )

    def _validate_dimension(
        self,
        value: JsonValue,
        path: str,
        *,
        positive: bool,
        allow_content: bool,
    ) -> None:
        if type(value) is int:
            if positive and value <= 0:
                self.error("invalid-value", path, "dimension must be a positive integer")
                return
            if not positive and value < 0:
                self.error("invalid-value", path, "constraint must not be negative")
                return
            if not (_INT32_MIN <= value <= _INT32_MAX):
                self.error("invalid-value", path, "dimension is outside 32-bit range")
            return
        if isinstance(value, str):
            if allow_content and value == "content":
                return
            if _SIZE_PERCENT_RE.fullmatch(value):
                return
            self.error(
                "invalid-value",
                path,
                "dimension must be an integer, 'content', or a percentage like '50%'",
            )
            return
        self.error(
            "invalid-value",
            path,
            "dimension must be an integer, 'content', or a percentage like '50%'",
        )

    def _validate_layout(self, layout: UiLayout, path: str, position: UiPosition) -> None:
        if layout.type is not None and layout.type not in {"none", "flex", "grid"}:
            self.error(
                "invalid-value",
                f"{path}.type",
                "layout type must be 'none', 'flex', or 'grid'",
            )
        flex_active = layout.flex is not None or layout.type == "flex"
        grid_active = layout.grid is not None or layout.type == "grid"
        if flex_active and grid_active:
            self.error(
                "invalid-value",
                path,
                "layout cannot combine flex and grid configuration",
            )
        if layout.type == "none" and (layout.flex is not None or layout.grid is not None):
            self.error(
                "invalid-value",
                path,
                "layout type 'none' cannot include flex or grid configuration",
            )
        if layout.type == "grid" and layout.grid is None:
            self.error(
                "invalid-value",
                f"{path}.grid",
                "grid layout requires grid track configuration",
            )
        if layout.align is not None:
            self._validate_enum(layout.align, "lv_align_t", f"{path}.align")
        offset_nonzero = (
            type(layout.offset.x) is int
            and type(layout.offset.y) is int
            and (layout.offset.x != 0 or layout.offset.y != 0)
        )
        if offset_nonzero and layout.align is None:
            self.error(
                "invalid-value",
                f"{path}.offset",
                "non-zero layout offset requires layout.align",
            )
        if layout.align is not None:
            for field in ("x", "y"):
                value = getattr(layout.offset, field)
                position_value = getattr(position, field)
                if (
                    type(value) is int
                    and type(position_value) is int
                    and not (_INT32_MIN <= position_value + value <= _INT32_MAX)
                ):
                    self.error(
                        "invalid-value",
                        f"{path}.offset.{field}",
                        f"offset must keep position.{field} within 32-bit signed range",
                    )
        for field in ("x", "y"):
            value = getattr(layout.offset, field)
            if type(value) is not int or not (_INT32_MIN <= value <= _INT32_MAX):
                self.error(
                    "invalid-value",
                    f"{path}.offset.{field}",
                    "offset must be a 32-bit signed integer",
                )
        if layout.flex is not None:
            flex = layout.flex
            if flex.flow is not None:
                self._validate_enum(flex.flow, "lv_flex_flow_t", f"{path}.flex.flow")
            for field in ("main_place", "cross_place", "track_cross_place"):
                value = getattr(flex, field)
                if value is not None:
                    self._validate_enum(value, "lv_flex_align_t", f"{path}.flex.{field}")
        if layout.grid is not None:
            grid = layout.grid
            for axis in ("columns", "rows"):
                tracks = getattr(grid, axis)
                if not tracks:
                    self.error(
                        "invalid-value",
                        f"{path}.grid.{axis}",
                        f"grid {axis} must be a non-empty track list",
                    )
                    continue
                for index, track in enumerate(tracks):
                    self._validate_grid_track(track, f"{path}.grid.{axis}[{index}]")
            for field in ("column_align", "row_align"):
                value = getattr(grid, field)
                if value is not None:
                    self._validate_enum(value, "lv_grid_align_t", f"{path}.grid.{field}")
                    if value == "stretch":
                        self.error(
                            "invalid-value",
                            f"{path}.grid.{field}",
                            "grid container track alignment does not support "
                            "'stretch'; use it only on grid cells",
                        )
        if layout.item is not None:
            item = layout.item
            if item.flex_grow is not None and (
                type(item.flex_grow) is not int or not (0 <= item.flex_grow <= 255)
            ):
                self.error(
                    "invalid-value",
                    f"{path}.item.flex_grow",
                    "flex_grow must be an integer in [0, 255]",
                )
            if item.grid_cell is not None:
                cell = item.grid_cell
                for field in ("column_pos", "row_pos"):
                    value = getattr(cell, field)
                    if value is not None and (
                        type(value) is not int or not (0 <= value <= _INT32_MAX)
                    ):
                        self.error(
                            "invalid-value",
                            f"{path}.item.grid_cell.{field}",
                            f"{field} must be an integer in [0, {_INT32_MAX}]",
                        )
                for field in ("column_span", "row_span"):
                    value = getattr(cell, field)
                    if value is not None and (
                        type(value) is not int or not (1 <= value <= _INT32_MAX)
                    ):
                        self.error(
                            "invalid-value",
                            f"{path}.item.grid_cell.{field}",
                            f"{field} must be an integer in [1, {_INT32_MAX}]",
                        )
                for field in ("column_align", "row_align"):
                    value = getattr(cell, field)
                    if value is not None:
                        self._validate_enum(
                            value,
                            "lv_grid_align_t",
                            f"{path}.item.grid_cell.{field}",
                        )
        if layout.scroll is not None:
            scroll = layout.scroll
            if scroll.direction is not None:
                self._validate_enum(scroll.direction, "lv_dir_t", f"{path}.scroll.direction")
            if scroll.scrollbar_mode is not None:
                self._validate_enum(
                    scroll.scrollbar_mode,
                    "lv_scrollbar_mode_t",
                    f"{path}.scroll.scrollbar_mode",
                )
            for field in ("snap_x", "snap_y"):
                value = getattr(scroll, field)
                if value is not None:
                    self._validate_enum(value, "lv_scroll_snap_t", f"{path}.scroll.{field}")

    def _validate_grid_track(self, track: JsonValue, path: str) -> None:
        if type(track) is int:
            if not (1 <= track <= _INT32_MAX):
                self.error(
                    "invalid-value",
                    path,
                    "pixel track size must be a positive 32-bit integer",
                )
            return
        if isinstance(track, str):
            if track == "content":
                return
            match = _GRID_FR_RE.fullmatch(track)
            if match:
                amount = int(match.group(1) or match.group(2))
                if 1 <= amount <= 255:
                    return
            self.error(
                "invalid-value",
                path,
                "grid track must be a positive pixel int, 'content', 'fr:N', or 'Nfr'",
            )
            return
        self.error(
            "invalid-value",
            path,
            "grid track must be a positive pixel int, 'content', 'fr:N', or 'Nfr'",
        )

    def _validate_widget_properties(self, node: UiNode, widget: dict[str, Any], path: str) -> None:
        properties = widget["properties"]
        aliases = widget.get("aliases", {})
        unsupported = widget.get("unsupported_properties", {})
        seen_canonical: dict[str, str] = {}
        for name, value in node.properties.items():
            if name in properties:
                canonical = name
                spec = properties[name]
            elif name in aliases:
                canonical = aliases[name]
                spec = properties.get(canonical)
            elif name in unsupported:
                self.error(
                    "unsupported-property",
                    f"{path}.{name}",
                    unsupported[name],
                )
                continue
            else:
                self.error(
                    "unknown-property",
                    f"{path}.{name}",
                    f"widget kind '{node.kind}' has no property '{name}'",
                )
                continue
            if spec is None:
                self.error(
                    "unknown-property",
                    f"{path}.{name}",
                    f"widget kind '{node.kind}' has no property '{name}'",
                )
                continue
            if canonical in seen_canonical:
                self.error(
                    "duplicate-property",
                    f"{path}.{name}",
                    f"property '{name}' aliases '{canonical}' already set by "
                    f"'{seen_canonical[canonical]}'",
                )
                continue
            seen_canonical[canonical] = name
            if spec["classification"] == "unsupported":
                self.error(
                    "unsupported-property",
                    f"{path}.{name}",
                    spec.get("reason", "property is unsupported"),
                )
                continue
            ph_field = parse_placeholder(value)
            if ph_field is not None and self._template_params is not None:
                self._validate_property_placeholder(ph_field, spec, f"{path}.{name}")
                continue
            if contains_placeholder_syntax(value):
                self.error(
                    "invalid-template-placeholder",
                    f"{path}.{name}",
                    "placeholders must be the exact string '${param}' "
                    "and may only appear inside templates",
                )
                continue
            self._validate_spec_value(
                value,
                spec,
                f"{path}.{name}",
                allow_size_expr=False,
                allow_content=False,
            )
        for param in widget.get("creation_params", []):
            name = param["name"]
            if name not in node.properties:
                self.error(
                    "missing-property",
                    f"{path}.{name}",
                    f"widget kind '{node.kind}' requires creation property '{name}'",
                )

    def _validate_property_placeholder(self, field: str, spec: dict[str, Any], path: str) -> None:
        assert self._template_params is not None
        ptype = self._template_params.get(field)
        if ptype is None:
            self.error(
                "unknown-template-param",
                path,
                f"unknown template param '{field}'",
            )
            return
        params = spec.get("params", [])
        if spec.get("classification") != "property" or len(params) != 1:
            self.error(
                "invalid-template-placeholder",
                path,
                "placeholders are supported only on single-value widget properties",
            )
            return
        if spec.get("creation_only"):
            self.error(
                "invalid-template-placeholder",
                path,
                "placeholders are not supported on creation-only properties",
            )
            return
        value_kind = str(params[0].get("value_type", {}).get("kind", ""))
        if not placeholder_compatible(ptype, value_kind):
            self.error(
                "invalid-template-placeholder",
                path,
                f"template param '{field}' of type '{ptype}' cannot populate "
                f"'{value_kind}' property value",
            )

    def _validate_spec_value(
        self,
        value: JsonValue,
        spec: dict[str, Any],
        path: str,
        *,
        allow_size_expr: bool,
        allow_content: bool,
    ) -> None:
        params = spec.get("params", [])
        classification = spec.get("classification")
        if classification == "property":
            if len(params) != 1:
                self.error(
                    "invalid-value",
                    path,
                    "property metadata is malformed (expected one value parameter)",
                )
                return
            self._validate_value(
                value,
                params[0]["value_type"],
                path,
                allow_size_expr=allow_size_expr,
                allow_content=allow_content,
            )
            return
        if classification == "composite":
            if not isinstance(value, dict):
                keys = ", ".join(f"'{p['name']}'" for p in params)
                self.error(
                    "invalid-value",
                    path,
                    f"value must be an object with keys {keys}",
                )
                return
            expected = {p["name"]: p for p in params}
            for key in value:
                if key not in expected:
                    self.error(
                        "unknown-property-field",
                        f"{path}.{key}",
                        f"unknown field '{key}' for composite value",
                    )
            for name, param in expected.items():
                if name not in value:
                    self.error(
                        "missing-property-field",
                        f"{path}.{name}",
                        f"missing required field '{name}'",
                    )
                    continue
                self._validate_value(
                    value[name],
                    param["value_type"],
                    f"{path}.{name}",
                    allow_size_expr=allow_size_expr,
                    allow_content=allow_content
                    and name
                    in {
                        "width",
                        "height",
                        "min_width",
                        "max_width",
                        "min_height",
                        "max_height",
                    },
                )
            return
        self.error(
            "unsupported-property",
            path,
            spec.get("reason", "property is unsupported"),
        )

    def _validate_styles(self, node: UiNode, path: str) -> None:
        self._validate_style_mapping(node.styles, path)

    def _validate_style_mapping(
        self, styles: dict[str, dict[str, dict[str, JsonValue]]], path: str
    ) -> None:
        valid_parts = PARTS["values"]
        valid_states = ENUMS["lv_state_t"]["values"]
        for part, states in styles.items():
            if part not in valid_parts:
                self.error(
                    "unknown-style-part",
                    f"{path}.{part}",
                    f"unknown style part '{part}'",
                )
                continue
            for state_key, props in states.items():
                tokens = _STATE_SPLIT_RE.split(state_key)
                if not state_key or any(not token for token in tokens):
                    self.error(
                        "invalid-style-state",
                        f"{path}.{part}.{state_key}",
                        "style state selector must contain non-empty state names",
                    )
                    continue
                invalid_state = next(
                    (token for token in tokens if token not in valid_states or token == "any"),
                    None,
                )
                if invalid_state is not None:
                    self.error(
                        "invalid-style-state",
                        f"{path}.{part}.{state_key}",
                        f"unknown style state '{invalid_state}'",
                    )
                    continue
                for prop_name, value in props.items():
                    prop_path = f"{path}.{part}.{state_key}.{prop_name}"
                    if prop_name == "text_font":
                        if resolve_font(value) is None:
                            self.error(
                                "invalid-font",
                                prop_path,
                                f"invalid font '{value}'; use xs/sm/md/lg/xl/2xl/3xl "
                                "or '&c_font_symbol'",
                            )
                        continue
                    if prop_name == "transition":
                        _spec, err = parse_transition_spec(value)
                        if err is not None:
                            self.error("invalid-transition", prop_path, err)
                        continue
                    if prop_name == "bg_grad":
                        _gspec, gerr = parse_grad_spec(value)
                        if gerr is not None:
                            self.error("invalid-gradient", prop_path, gerr)
                        continue
                    if prop_name == "image_colorkey":
                        _ck, ck_err = parse_colorkey_spec(value)
                        if ck_err is not None:
                            self.error("invalid-style-property", prop_path, ck_err)
                        continue
                    if prop_name == "color_filter_dsc":
                        _cf, cf_err = parse_color_filter_ref(value)
                        if cf_err is not None:
                            self.error("invalid-style-property", prop_path, cf_err)
                        continue
                    if prop_name == "bitmap_mask_src":
                        _bm, bm_err = parse_bitmap_mask_ref(value)
                        if bm_err is not None:
                            self.error("invalid-style-property", prop_path, bm_err)
                        continue
                    if prop_name == "anim":
                        _sa, sa_err = parse_style_anim_spec(value)
                        if sa_err is not None:
                            self.error("invalid-style-property", prop_path, sa_err)
                        continue
                    spec = STYLE_PROPERTIES.get(prop_name)
                    if spec is None:
                        self.error(
                            "unknown-style-property",
                            prop_path,
                            f"unknown style property '{prop_name}'",
                        )
                        continue
                    if spec["classification"] == "unsupported":
                        self.error(
                            "unsupported-style-property",
                            prop_path,
                            spec.get("reason", "style property is unsupported"),
                        )
                        continue
                    allow_size_expr = bool(spec.get("accepts_size_expr", False)) or (
                        spec.get("name") == "size"
                    )
                    allow_content = prop_name in {
                        "width",
                        "height",
                        "min_width",
                        "max_width",
                        "min_height",
                        "max_height",
                        "length",
                        "size",
                    }
                    self._validate_spec_value(
                        value,
                        spec,
                        prop_path,
                        allow_size_expr=allow_size_expr,
                        allow_content=allow_content,
                    )

    def _validate_flags_states(self, node: UiNode, path: str) -> None:
        flag_values = FLAGS["values"]
        state_values = STATES["values"]
        seen_flags: set[str] = set()
        for index, flag in enumerate(node.flags):
            flag_path = f"{path}.flags[{index}]"
            cond = parse_conditional_placeholder(flag)
            if cond is not None:
                if self._template_params is None:
                    self.error(
                        "invalid-template-placeholder",
                        flag_path,
                        "conditional flag placeholders are only valid inside templates",
                    )
                    continue
                field_name, target = cond
                ptype = self._template_params.get(field_name)
                if ptype is None:
                    self.error(
                        "unknown-template-param",
                        flag_path,
                        f"unknown template param '{field_name}'",
                    )
                    continue
                if ptype != "bool":
                    self.error(
                        "invalid-template-placeholder",
                        flag_path,
                        f"conditional flag requires a 'bool' param, got '{ptype}'",
                    )
                    continue
                if target not in flag_values:
                    self.error("unknown-flag", flag_path, f"unknown object flag '{target}'")
                    continue
                if target in seen_flags:
                    self.error("duplicate-flag", flag_path, f"duplicate object flag '{target}'")
                seen_flags.add(target)
                continue
            if flag not in flag_values:
                self.error("unknown-flag", flag_path, f"unknown object flag '{flag}'")
                continue
            if flag in seen_flags:
                self.error("duplicate-flag", flag_path, f"duplicate object flag '{flag}'")
            seen_flags.add(flag)
        seen_states: set[str] = set()
        for index, state in enumerate(node.states):
            state_path = f"{path}.states[{index}]"
            cond = parse_conditional_placeholder(state)
            if cond is not None:
                if self._template_params is None:
                    self.error(
                        "invalid-template-placeholder",
                        state_path,
                        "conditional state placeholders are only valid inside templates",
                    )
                    continue
                field_name, target = cond
                ptype = self._template_params.get(field_name)
                if ptype is None:
                    self.error(
                        "unknown-template-param",
                        state_path,
                        f"unknown template param '{field_name}'",
                    )
                    continue
                if ptype != "bool":
                    self.error(
                        "invalid-template-placeholder",
                        state_path,
                        f"conditional state requires a 'bool' param, got '{ptype}'",
                    )
                    continue
                if target not in state_values:
                    self.error("unknown-state", state_path, f"unknown widget state '{target}'")
                    continue
                if target in seen_states:
                    self.error(
                        "duplicate-state",
                        state_path,
                        f"duplicate widget state '{target}'",
                    )
                seen_states.add(target)
                continue
            if state not in state_values:
                self.error("unknown-state", state_path, f"unknown widget state '{state}'")
                continue
            if state in seen_states:
                self.error(
                    "duplicate-state",
                    state_path,
                    f"duplicate widget state '{state}'",
                )
            seen_states.add(state)

    def _validate_events(self, node: UiNode, path: str) -> None:
        event_values = EVENTS["values"]
        for event_name, handler in node.events.items():
            event_path = f"{path}.{event_name}"
            if event_name not in event_values:
                self.error(
                    "unknown-event",
                    event_path,
                    f"unknown event '{event_name}'",
                )
            if not isinstance(handler, str) or not _IDENTIFIER_RE.fullmatch(handler):
                self.error(
                    "invalid-handler",
                    event_path,
                    "event handler must be a valid C function identifier",
                )

    def _validate_actions(self, node: UiNode, path: str) -> None:
        event_values = EVENTS["values"]
        for index, action in enumerate(node.actions):
            action_path = f"{path}[{index}]"
            if action.trigger not in event_values:
                self.error(
                    "unknown-event",
                    f"{action_path}.trigger",
                    f"unknown event '{action.trigger}'",
                )
            var = self.document.state.get(action.state)
            if var is None:
                self.error(
                    "unknown-state-subject",
                    f"{action_path}.state",
                    f"unknown state subject '{action.state}'",
                )
                continue
            if isinstance(action, UiSetStateAction):
                value = action.value
                value_path = f"{action_path}.value"
                if var.type == "int":
                    if type(value) is not int:
                        self.error("invalid-value", value_path, "int state requires an integer")
                    elif not (_INT32_MIN <= value <= _INT32_MAX):
                        self.error("invalid-value", value_path, "value is outside int32 range")
                elif var.type == "float":
                    if (
                        isinstance(value, bool)
                        or not isinstance(value, (int, float))
                        or not math.isfinite(float(value))
                    ):
                        self.error("invalid-value", value_path, "float state requires a number")
                elif var.type == "bool":
                    if type(value) is not bool:
                        self.error("invalid-value", value_path, "bool state requires a boolean")
                elif var.type == "string":
                    if not isinstance(value, str):
                        self.error("invalid-value", value_path, "string state requires a string")
                    elif len(value.encode("utf-8")) >= var.buffer_size:
                        self.error(
                            "invalid-value",
                            value_path,
                            "string value must fit within the state buffer_size (including NUL)",
                        )
                elif var.type == "color":
                    if not isinstance(value, str) or not _COLOR_RE.fullmatch(value):
                        self.error(
                            "invalid-value",
                            value_path,
                            "color state requires a '#rrggbb' hex string",
                        )
                elif var.type == "pointer":
                    self.error(
                        "invalid-action",
                        value_path,
                        "pointer state subjects cannot be written by declarative actions",
                    )
            elif isinstance(action, UiAdjustStateAction):
                if var.type not in {"int", "float"}:
                    self.error(
                        "invalid-action",
                        f"{action_path}.state",
                        f"adjust_state requires an int or float state, got '{var.type}'",
                    )
                elif var.type == "int":
                    if type(action.delta) is not int:
                        self.error(
                            "invalid-value",
                            f"{action_path}.delta",
                            "adjust_state delta must be an integer for int state",
                        )
                    elif not (-_INT32_MAX <= action.delta <= _INT32_MAX):
                        self.error(
                            "invalid-value",
                            f"{action_path}.delta",
                            "adjust_state delta must fit in a signed 32-bit magnitude",
                        )
                elif var.type == "float" and (
                    isinstance(action.delta, bool)
                    or not isinstance(action.delta, (int, float))
                    or not math.isfinite(float(action.delta))
                ):
                    self.error(
                        "invalid-value",
                        f"{action_path}.delta",
                        "adjust_state delta must be a finite number for float state",
                    )
            elif isinstance(action, UiToggleStateAction) and var.type not in {"bool", "int"}:
                self.error(
                    "invalid-action",
                    f"{action_path}.state",
                    f"toggle_state requires a bool or int state, got '{var.type}'",
                )

    def _validate_enum(self, value: str, enum_name: str, path: str) -> None:
        values = ENUMS[enum_name]["values"]
        if value not in values:
            self.error(
                "invalid-enum-value",
                path,
                f"invalid value '{value}' for enum {enum_name}",
            )

    def _validate_color(self, value: str, path: str) -> None:
        if not isinstance(value, str) or not _COLOR_RE.fullmatch(value):
            self.error(
                "invalid-value",
                path,
                "color must be a '#rrggbb' hex string",
            )

    def _validate_value(
        self,
        value: JsonValue,
        value_type: dict[str, Any],
        path: str,
        *,
        allow_size_expr: bool,
        allow_content: bool,
    ) -> None:
        kind = value_type.get("kind")
        if kind == "int":
            if type(value) is not int:
                if allow_size_expr and isinstance(value, str):
                    self._validate_dimension(
                        value,
                        path,
                        positive=False,
                        allow_content=allow_content,
                    )
                    return
                self.error("invalid-value", path, "value must be an integer")
                return
            lo = value_type.get("min")
            hi = value_type.get("max")
            if (lo is not None and value < lo) or (hi is not None and value > hi):
                self.error(
                    "invalid-value",
                    path,
                    f"integer value {value} is outside [{lo}, {hi}]",
                )
            return
        if kind == "precise":
            if type(value) not in (int, float):
                self.error("invalid-value", path, "value must be an integer or number")
                return
            if isinstance(value, float) and not math.isfinite(value):
                self.error("invalid-value", path, "number must be finite")
            return
        if kind == "float":
            if type(value) not in (int, float):
                self.error("invalid-value", path, "value must be a number")
                return
            if isinstance(value, float) and not math.isfinite(value):
                self.error("invalid-value", path, "number must be finite")
            return
        if kind == "bool":
            if type(value) is not bool:
                self.error("invalid-value", path, "value must be a boolean")
            return
        if kind in {"string", "asset"}:
            if not isinstance(value, str):
                self.error("invalid-value", path, "value must be a string")
            elif kind == "asset" and not value:
                self.error("invalid-value", path, "asset/source string must not be empty")
            return
        if kind == "color":
            self._validate_color(value, path)  # type: ignore[arg-type]
            return
        if kind == "node_ref":
            if not isinstance(value, str) or not value:
                self.error(
                    "invalid-value",
                    path,
                    "node reference must be a non-empty widget id",
                )
                return
            target = value[1:] if value.startswith("@") else value
            if target not in self.node_ids:
                self.error(
                    "undefined-node-reference",
                    path,
                    f"widget reference '{value}' does not match any widget id",
                )
            return
        if kind == "enum":
            enum_name = value_type["enum"]
            values = ENUMS.get(enum_name, {}).get("values", {})
            if isinstance(value, str):
                if value not in values:
                    self.error(
                        "invalid-enum-value",
                        path,
                        f"invalid value '{value}' for enum {enum_name}",
                    )
                return
            if isinstance(value, list) and value:
                for index, item in enumerate(value):
                    if not isinstance(item, str) or item not in values:
                        self.error(
                            "invalid-enum-value",
                            f"{path}[{index}]",
                            f"invalid list value {item!r} for enum {enum_name}",
                        )
                return
            self.error(
                "invalid-value",
                path,
                f"value must be an enum string or non-empty list for {enum_name}",
            )
            return
        self.error(
            "invalid-value",
            path,
            f"unsupported value type descriptor '{kind}'",
        )


def validate_document(
    document: UiDocument,
    *,
    profile: ValidationProfile = "desktop",
) -> tuple[Diagnostic, ...]:
    """Validate a canonical document against the LVGL catalog.

    Returns a deterministic tuple of diagnostics (empty when valid).
    """
    return _Validator(document, profile=profile).validate()


__all__ = ["ValidationProfile", "validate_document"]
