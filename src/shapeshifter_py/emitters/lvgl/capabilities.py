"""LVGL emitter capability checks.

The emitter consumes only canonical IR, but it must still verify that every
kind, property, style, flag, state, and event used by the document is covered
by the LVGL catalog and representable by this emitter. Any gap is reported as
a structured error instead of being dropped.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

from pydantic import JsonValue

from shapeshifter_py.catalog import (
    ENUMS,
    EVENTS,
    FLAGS,
    PARTS,
    STATES,
    STYLE_PROPERTIES,
    get_widget,
    resolve_widget_property,
)
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.fonts import resolve_font
from shapeshifter_py.gradients import parse_grad_spec
from shapeshifter_py.icons import ICON_SETS, resolve_icon
from shapeshifter_py.ir.models import UiDocument, UiNode, UiScreen
from shapeshifter_py.style_extras import (
    parse_bitmap_mask_ref,
    parse_color_filter_ref,
    parse_colorkey_spec,
    parse_style_anim_spec,
)
from shapeshifter_py.templates import parse_conditional_placeholder, parse_placeholder
from shapeshifter_py.transitions import parse_transition_spec
from shapeshifter_py.widgets_data import validate_widget_data

_IDENTIFIER_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_STATE_SPLIT_RE = re.compile(r"[|+]")


@dataclass(frozen=True, slots=True)
class _NodeEntry:
    node: UiNode
    path: str


class _CapabilityChecker:
    def __init__(self, document: UiDocument) -> None:
        self.document = document
        self.diagnostics: list[Diagnostic] = []
        self.entries: list[_NodeEntry] = []

    def error(self, code: str, path: str, message: str) -> None:
        self.diagnostics.append(Diagnostic.error(code, path, message))

    def collect(self, node: UiNode, path: str) -> None:
        self.entries.append(_NodeEntry(node, path))
        for index, child in enumerate(node.children):
            self.collect(child, f"{path}.children[{index}]")

    def check(self) -> tuple[Diagnostic, ...]:
        if self.document.icon_set not in ICON_SETS:
            self.error(
                "unknown-icon-set",
                "$.icon_set",
                f"unknown icon set '{self.document.icon_set}'",
            )
        screen_ids = {s.id for s in self.document.all_screens()}
        for cls_name, cls_styles in sorted(self.document.style_classes.items()):
            self._check_style_map(cls_styles, f"$.style_classes.{cls_name}", set(), "")
        for idx, screen in enumerate(self.document.all_screens()):
            base = "$.screen" if idx == 0 else f"$.screens[{idx - 1}]"
            self._check_screen(screen, base, screen_ids)
        for tname, template in sorted(self.document.templates.items()):
            pseudo = UiScreen(id=f"template_{tname}", root=template.root)
            self._check_screen(
                pseudo,
                f"$.templates.{tname}",
                screen_ids,
                template_params={k: v.type for k, v in template.params.items()},
                template_name=tname,
                action_prefix=f"tpl_{tname}_",
            )
        overlay_ids = {o.id for o in self.document.overlays}
        for o_idx, overlay in enumerate(self.document.overlays):
            obase = f"$.overlays[{o_idx}]"
            pseudo_screen = UiScreen(id=overlay.id, title=overlay.title, root=overlay.root)
            self._check_screen(
                pseudo_screen,
                obase,
                screen_ids,
                action_prefix=f"ov_{overlay.id}_",
            )
            if not _IDENTIFIER_RE.fullmatch(overlay.id):
                self.error("invalid-id", f"{obase}.id", "overlay id must be a valid C identifier")
        for screen in self.document.all_screens():
            self.entries = []
            self.collect(screen.root, "$.screen.root")
            for entry in self.entries:
                if (
                    entry.node.open_overlay is not None
                    and entry.node.open_overlay not in overlay_ids
                ):
                    self.error(
                        "unknown-overlay-reference",
                        f"{entry.path}.open_overlay",
                        f"open_overlay '{entry.node.open_overlay}' does not match any overlay id",
                    )
        return tuple(self.diagnostics)

    def _check_screen(
        self,
        screen: UiScreen,
        base: str,
        screen_ids: set[str],
        *,
        template_params: dict[str, str] | None = None,
        template_name: str | None = None,
        action_prefix: str | None = None,
    ) -> None:
        self.entries = []
        self.collect(screen.root, f"{base}.root")
        node_ids = {entry.node.id for entry in self.entries}
        local_names = {f"ui_{node_id}" for node_id in node_ids}
        local_names.add(_wrapper_name(node_ids))
        local_names.update({f"ui_{node_id}_icon" for node_id in node_ids})
        cb_prefix = (
            action_prefix
            if action_prefix is not None
            else f"tpl_{template_name}_"
            if template_name is not None
            else f"{screen.id}_"
        )
        for entry in self.entries:
            for action in entry.node.actions:
                local_names.add(f"ui_action_{cb_prefix}{entry.node.id}_{action.trigger}")
        screen_function = (
            f"ui_template_{template_name}_create"
            if template_name is not None
            else f"ui_create_screen_{screen.id}"
        )
        if not _IDENTIFIER_RE.fullmatch(screen.id):
            self.error(
                "invalid-id",
                f"{base}.id",
                "screen id must be a valid C identifier",
            )
        handlers: dict[str, str] = {}
        for entry in self.entries:
            node = entry.node
            path = entry.path
            if not _IDENTIFIER_RE.fullmatch(node.id):
                self.error(
                    "invalid-id",
                    f"{path}.id",
                    "widget id must be a valid C identifier",
                )
            for cls_idx, cls_name in enumerate(node.classes):
                if cls_name not in self.document.style_classes:
                    self.error(
                        "unknown-style-class",
                        f"{path}.classes[{cls_idx}]",
                        f"unknown style class '{cls_name}'",
                    )
            if node.icon is not None:
                is_dynamic_icon = (
                    template_params is not None and parse_placeholder(node.icon) is not None
                )
                if not is_dynamic_icon and resolve_icon(node.icon, self.document.icon_set) is None:
                    self.error(
                        "unknown-icon",
                        f"{path}.icon",
                        f"unknown icon '{node.icon}'",
                    )
            if node.navigate_to is not None and node.navigate_to not in screen_ids:
                self.error(
                    "unknown-screen-reference",
                    f"{path}.navigate_to",
                    f"navigate_to target '{node.navigate_to}' does not match any screen id",
                )
            if node.data is not None:
                for d_path, d_msg in validate_widget_data(node.kind, node.data, f"{path}.data"):
                    self.error("invalid-widget-data", d_path, d_msg)
                self._check_data_symbols(node, path, local_names, screen_function)
            for sym_raw, sym_path in (
                (node.user_data, f"{path}.user_data"),
                (node.delete_cb, f"{path}.delete_cb"),
                (
                    node.external_data.symbol if node.external_data else None,
                    f"{path}.external_data.symbol",
                ),
                (
                    node.external_data.free_cb if node.external_data else None,
                    f"{path}.external_data.free_cb",
                ),
            ):
                if isinstance(sym_raw, str) and sym_raw:
                    cname = sym_raw[1:] if sym_raw.startswith("&") else sym_raw
                    if _IDENTIFIER_RE.fullmatch(cname) and (
                        cname in local_names or cname == screen_function
                    ):
                        self.error(
                            "emitter-symbol-collision",
                            sym_path,
                            f"symbol '{cname}' collides with generated names",
                        )
            widget = get_widget(node.kind)
            if widget is None:
                self.error(
                    "unknown-kind",
                    f"{path}.kind",
                    f"unknown widget kind '{node.kind}'",
                )
            else:
                self._check_widget(
                    entry,
                    widget,
                    node_ids,
                    local_names,
                    screen_function,
                    template_params=template_params,
                )
            self._check_styles(entry, local_names, screen_function)
            self._check_flags_states(entry, template_params=template_params)
            for event_name in sorted(node.events):
                event_path = f"{path}.events.{event_name}"
                handler = node.events[event_name]
                if event_name not in EVENTS["values"]:
                    self.error(
                        "unknown-event",
                        event_path,
                        f"unknown event '{event_name}'",
                    )
                if not _IDENTIFIER_RE.fullmatch(handler):
                    self.error(
                        "invalid-handler",
                        event_path,
                        "event handler must be a valid C function identifier",
                    )
                    continue
                if handler in local_names:
                    self.error(
                        "emitter-symbol-collision",
                        event_path,
                        f"handler '{handler}' collides with generated local variable names",
                    )
                if handler == screen_function:
                    self.error(
                        "emitter-symbol-collision",
                        event_path,
                        f"handler '{handler}' collides with the generated screen entry function",
                    )
                handlers.setdefault(handler, event_path)

    def _check_widget(
        self,
        entry: _NodeEntry,
        widget: dict[str, object],
        node_ids: set[str],
        local_names: set[str],
        screen_function: str,
        *,
        template_params: dict[str, str] | None = None,
    ) -> None:
        node = entry.node
        path = entry.path
        creator = widget.get("creator")
        if not isinstance(creator, dict):
            self.error(
                "unsupported-kind",
                f"{path}.kind",
                f"widget kind '{node.kind}' has no creator in the LVGL catalog",
            )
        unsupported = widget.get("unsupported_properties", {})
        assert isinstance(unsupported, dict)
        seen_canonical: dict[str, str] = {}
        for prop_name in sorted(node.properties):
            prop_path = f"{path}.properties.{prop_name}"
            if prop_name in unsupported:
                self.error(
                    "unsupported-property",
                    prop_path,
                    str(unsupported[prop_name]),
                )
                continue
            canonical, spec = resolve_widget_property(node.kind, prop_name)
            if spec is None:
                self.error(
                    "unknown-property",
                    prop_path,
                    f"widget kind '{node.kind}' has no property '{prop_name}'",
                )
                continue
            if canonical in seen_canonical:
                self.error(
                    "duplicate-property",
                    prop_path,
                    f"property '{prop_name}' aliases '{canonical}' already set by "
                    f"'{seen_canonical[canonical]}'",
                )
                continue
            seen_canonical[canonical] = prop_name
            if spec.get("classification") == "unsupported":
                self.error(
                    "unsupported-property",
                    prop_path,
                    str(spec.get("reason", "property is unsupported")),
                )
                continue
            if not (
                template_params is not None
                and parse_placeholder(node.properties[prop_name]) is not None
            ):
                self._check_property_references(
                    node.properties[prop_name],
                    spec,
                    prop_path,
                    node_ids,
                    local_names,
                    screen_function,
                )
        creation_params = widget.get("creation_params", [])
        assert isinstance(creation_params, list)
        for param in creation_params:
            param_name = param["name"]
            if param_name not in node.properties:
                self.error(
                    "missing-property",
                    f"{path}.properties.{param_name}",
                    f"widget kind '{node.kind}' requires creation property '{param_name}'",
                )

    def _check_property_references(
        self,
        value: object,
        spec: dict[str, object],
        path: str,
        node_ids: set[str],
        local_names: set[str],
        screen_function: str,
    ) -> None:
        params = spec.get("params", [])
        if not isinstance(params, list):
            return
        classification = spec.get("classification")
        if classification == "property" and len(params) == 1:
            param = params[0]
            if isinstance(param, dict):
                self._check_value_references(
                    value, param, path, node_ids, local_names, screen_function
                )
            return
        if classification == "composite" and isinstance(value, dict):
            for param in params:
                if not isinstance(param, dict):
                    continue
                name = param.get("name")
                if isinstance(name, str) and name in value:
                    self._check_value_references(
                        value[name],
                        param,
                        f"{path}.{name}",
                        node_ids,
                        local_names,
                        screen_function,
                    )

    def _check_value_references(
        self,
        value: object,
        param: dict[str, object],
        path: str,
        node_ids: set[str],
        local_names: set[str],
        screen_function: str,
    ) -> None:
        value_type = param.get("value_type")
        if not isinstance(value_type, dict):
            return
        kind = value_type.get("kind")
        if kind == "node_ref":
            if not isinstance(value, str) or not value:
                self.error(
                    "undefined-node-reference",
                    path,
                    "node reference must be a non-empty widget id",
                )
                return
            target = value[1:] if value.startswith("@") else value
            if target not in node_ids:
                self.error(
                    "undefined-node-reference",
                    path,
                    f"widget reference '{value}' does not match any widget id",
                )
            return
        if kind == "asset" and isinstance(value, str) and value.startswith("&"):
            symbol = value[1:]
            if not _IDENTIFIER_RE.fullmatch(symbol):
                self.error(
                    "invalid-asset-symbol",
                    path,
                    f"asset symbol reference '{value}' must be a valid C identifier",
                )
                return
            if symbol in local_names:
                self.error(
                    "emitter-symbol-collision",
                    path,
                    f"asset symbol '{symbol}' collides with generated local variable names",
                )
            if symbol == screen_function:
                self.error(
                    "emitter-symbol-collision",
                    path,
                    f"asset symbol '{symbol}' collides with the generated screen entry function",
                )

    def _check_styles(
        self,
        entry: _NodeEntry,
        local_names: set[str],
        screen_function: str,
    ) -> None:
        self._check_style_map(
            entry.node.styles, f"{entry.path}.styles", local_names, screen_function
        )

    def _check_style_map(
        self,
        styles: dict[str, dict[str, dict[str, JsonValue]]],
        base_path: str,
        local_names: set[str],
        screen_function: str,
    ) -> None:
        valid_parts = PARTS["values"]
        valid_states = ENUMS["lv_state_t"]["values"]
        for part, states in sorted(styles.items()):
            if part not in valid_parts:
                self.error(
                    "unknown-style-part",
                    f"{base_path}.{part}",
                    f"unknown style part '{part}'",
                )
                continue
            for state_key, props in sorted(states.items()):
                state_path = f"{base_path}.{part}.{state_key}"
                tokens = _STATE_SPLIT_RE.split(state_key)
                if not state_key or any(not token for token in tokens):
                    self.error(
                        "invalid-style-state",
                        state_path,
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
                        state_path,
                        f"unknown style state '{invalid_state}'",
                    )
                    continue
                for prop_name in sorted(props):
                    prop_path = f"{state_path}.{prop_name}"
                    if prop_name == "text_font":
                        resolved_font = resolve_font(props[prop_name])
                        if resolved_font is None:
                            self.error(
                                "invalid-font",
                                prop_path,
                                f"invalid font '{props[prop_name]}'",
                            )
                        elif resolved_font[0] == "extern":
                            symbol = str(resolved_font[1])
                            if symbol in local_names or (
                                screen_function and symbol == screen_function
                            ):
                                self.error(
                                    "emitter-symbol-collision",
                                    prop_path,
                                    f"font symbol '{symbol}' collides with generated names",
                                )
                        continue
                    if prop_name == "transition":
                        _spec, err = parse_transition_spec(props[prop_name])
                        if err is not None:
                            self.error("invalid-transition", prop_path, err)
                        continue
                    if prop_name == "bg_grad":
                        _gspec, gerr = parse_grad_spec(props[prop_name])
                        if gerr is not None:
                            self.error("invalid-gradient", prop_path, gerr)
                        continue
                    if prop_name == "image_colorkey":
                        _ck, ck_err = parse_colorkey_spec(props[prop_name])
                        if ck_err is not None:
                            self.error("invalid-style-property", prop_path, ck_err)
                        continue
                    if prop_name == "color_filter_dsc":
                        _cf, cf_err = parse_color_filter_ref(props[prop_name])
                        if cf_err is not None:
                            self.error("invalid-style-property", prop_path, cf_err)
                        continue
                    if prop_name == "bitmap_mask_src":
                        bm_sym, bm_err = parse_bitmap_mask_ref(props[prop_name])
                        if bm_err is not None:
                            self.error("invalid-style-property", prop_path, bm_err)
                        elif bm_sym is not None and (
                            bm_sym in local_names or (screen_function and bm_sym == screen_function)
                        ):
                            self.error(
                                "emitter-symbol-collision",
                                prop_path,
                                f"bitmap mask symbol '{bm_sym}' collides with generated names",
                            )
                        continue
                    if prop_name == "anim":
                        _sa, sa_err = parse_style_anim_spec(props[prop_name])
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
                    elif spec.get("classification") == "unsupported":
                        self.error(
                            "unsupported-style-property",
                            prop_path,
                            str(spec.get("reason", "style property is unsupported")),
                        )
                    else:
                        self._check_property_references(
                            props[prop_name],
                            spec,
                            prop_path,
                            set(),
                            local_names,
                            screen_function,
                        )

    def _check_data_symbols(
        self,
        node: UiNode,
        path: str,
        local_names: set[str],
        screen_function: str,
    ) -> None:
        data = node.data
        if not isinstance(data, dict):
            return

        def _check_sym(sym: object, sym_path: str, code: str) -> None:
            if not isinstance(sym, str) or not sym:
                return
            name = sym[1:] if sym.startswith("&") else sym
            if not _IDENTIFIER_RE.fullmatch(name):
                return
            if name in local_names or name == screen_function:
                self.error(
                    code,
                    sym_path,
                    f"symbol '{name}' collides with generated names",
                )

        if node.kind == "ime_pinyin":
            _check_sym(data.get("dict"), f"{path}.data.dict", "emitter-symbol-collision")
        elif node.kind == "lottie":
            _check_sym(data.get("src_data"), f"{path}.data.src_data", "emitter-symbol-collision")
        elif node.kind == "animimg":
            for field in ("src", "src_reverse"):
                frames = data.get(field)
                if isinstance(frames, list):
                    for idx, frame in enumerate(frames):
                        _check_sym(frame, f"{path}.data.{field}[{idx}]", "emitter-symbol-collision")
        elif node.kind == "list":
            items = data.get("items")
            if isinstance(items, list):
                for idx, item in enumerate(items):
                    if isinstance(item, dict):
                        _check_sym(
                            item.get("event"),
                            f"{path}.data.items[{idx}].event",
                            "emitter-symbol-collision",
                        )
        elif node.kind == "menu":
            pages = data.get("pages")
            if isinstance(pages, list):
                for p_idx, page in enumerate(pages):
                    if isinstance(page, dict):
                        pitems = page.get("items")
                        if isinstance(pitems, list):
                            for i_idx, item in enumerate(pitems):
                                if isinstance(item, dict):
                                    _check_sym(
                                        item.get("event"),
                                        f"{path}.data.pages[{p_idx}].items[{i_idx}].event",
                                        "emitter-symbol-collision",
                                    )
        elif node.kind == "tabview":
            tabs = data.get("tabs")
            if isinstance(tabs, list):
                for idx, tab in enumerate(tabs):
                    if isinstance(tab, dict):
                        _check_sym(
                            tab.get("event"),
                            f"{path}.data.tabs[{idx}].event",
                            "emitter-symbol-collision",
                        )
        elif node.kind == "msgbox":
            for btn_list in ("header_buttons", "footer_buttons"):
                btns = data.get(btn_list)
                if isinstance(btns, list):
                    for idx, btn in enumerate(btns):
                        if isinstance(btn, dict):
                            _check_sym(
                                btn.get("icon"),
                                f"{path}.data.{btn_list}[{idx}].icon",
                                "emitter-symbol-collision",
                            )
                            _check_sym(
                                btn.get("event"),
                                f"{path}.data.{btn_list}[{idx}].event",
                                "emitter-symbol-collision",
                            )
        elif node.kind == "win":
            btns = data.get("buttons")
            if isinstance(btns, list):
                for idx, btn in enumerate(btns):
                    if isinstance(btn, dict):
                        _check_sym(
                            btn.get("icon"),
                            f"{path}.data.buttons[{idx}].icon",
                            "emitter-symbol-collision",
                        )
                        _check_sym(
                            btn.get("event"),
                            f"{path}.data.buttons[{idx}].event",
                            "emitter-symbol-collision",
                        )
        elif node.kind == "gltf":
            _check_sym(
                data.get("environment"), f"{path}.data.environment", "emitter-symbol-collision"
            )
        elif node.kind == "table":
            cud = data.get("cell_user_data")
            if isinstance(cud, list):
                for idx, entry in enumerate(cud):
                    if isinstance(entry, dict):
                        _check_sym(
                            entry.get("symbol"),
                            f"{path}.data.cell_user_data[{idx}].symbol",
                            "emitter-symbol-collision",
                        )

    def _check_flags_states(
        self, entry: _NodeEntry, *, template_params: dict[str, str] | None = None
    ) -> None:
        node = entry.node
        path = entry.path
        for index, flag in enumerate(node.flags):
            cond = parse_conditional_placeholder(flag)
            if cond is not None and template_params is not None:
                if cond[1] not in FLAGS["values"]:
                    self.error(
                        "unknown-flag",
                        f"{path}.flags[{index}]",
                        f"unknown object flag '{cond[1]}'",
                    )
                continue
            if flag not in FLAGS["values"]:
                self.error(
                    "unknown-flag",
                    f"{path}.flags[{index}]",
                    f"unknown object flag '{flag}'",
                )
        for index, state in enumerate(node.states):
            cond = parse_conditional_placeholder(state)
            if cond is not None and template_params is not None:
                if cond[1] not in STATES["values"]:
                    self.error(
                        "unknown-state",
                        f"{path}.states[{index}]",
                        f"unknown widget state '{cond[1]}'",
                    )
                continue
            if state not in STATES["values"]:
                self.error(
                    "unknown-state",
                    f"{path}.states[{index}]",
                    f"unknown widget state '{state}'",
                )


def _wrapper_name(node_ids: set[str]) -> str:
    reserved = {f"ui_{node_id}" for node_id in node_ids}
    candidate = "ui_screen"
    suffix = 0
    while candidate in reserved:
        suffix += 1
        candidate = f"ui_screen_{suffix}"
    return candidate


def check_lvgl_capabilities(document: UiDocument) -> tuple[Diagnostic, ...]:
    """Check that the LVGL emitter covers every construct in ``document``."""
    return _CapabilityChecker(document).check()


__all__ = ["check_lvgl_capabilities"]
