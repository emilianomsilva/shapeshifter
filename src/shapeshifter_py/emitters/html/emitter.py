"""Deterministic HTML5/CSS3 flexbox preview emitter consuming canonical UI IR."""

from __future__ import annotations

import html
import json
import re
from typing import Any

from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.emitters.base import EmitResult, EmittedFile
from shapeshifter_py.fonts import FontSpec, resolve_font
from shapeshifter_py.gradients import css_gradient_value, parse_grad_spec
from shapeshifter_py.icons import (
    icon_html,
    is_framework_icon_set,
    render_html_icon_font_css,
    resolve_icon,
)
from shapeshifter_py.ir.models import UiBindCondition, UiDocument, UiNode, UiScreen, UiTextBind
from shapeshifter_py.motion import css_anim_transform, is_translation_ref
from shapeshifter_py.style_extras import parse_style_anim_spec
from shapeshifter_py.transitions import css_transition_value, parse_easing, parse_transition_spec

_STATE_SPLIT_RE = re.compile(r"[|+]")
_SIZE_PERCENT_RE = re.compile(r"^(0|[1-9][0-9]?|100)%$")
_GRID_FR_RE = re.compile(r"^(?:fr:([0-9]+)|([0-9]+)fr)$")

_FLEX_ALIGN_CSS: dict[str, str] = {
    "start": "flex-start",
    "end": "flex-end",
    "center": "center",
    "space_evenly": "space-evenly",
    "space_around": "space-around",
    "space_between": "space-between",
}

_GRID_ALIGN_CSS: dict[str, str] = {
    "start": "start",
    "center": "center",
    "end": "end",
    "stretch": "stretch",
    "space_evenly": "space-evenly",
    "space_around": "space-around",
    "space_between": "space-between",
}

_STATE_PSEUDO: dict[str, str] = {
    "pressed": ":active",
    "hovered": ":hover",
    "focused": ":focus",
    "focus_key": ":focus-visible",
    "disabled": ":disabled",
    "checked": ".is-checked",
}


def _css_dim(value: int | str) -> str:
    if not isinstance(value, str):
        return f"{value}px"
    if value == "content":
        return "fit-content"
    match = _SIZE_PERCENT_RE.fullmatch(value)
    if match:
        return f"{int(match.group(1))}%"
    return value


def _css_track(track: int | str) -> str:
    if not isinstance(track, str):
        return f"{track}px"
    if track == "content":
        return "max-content"
    match = _GRID_FR_RE.fullmatch(track)
    if match:
        return f"{int(match.group(1) or match.group(2))}fr"
    return track


def _css_opa(value: Any) -> str:
    if type(value) in (int, float):
        return f"{max(0.0, min(1.0, float(value) / 255.0)):.3f}".rstrip("0").rstrip(".") or "0"
    return "1"


def _style_props_to_css(
    props: dict[str, Any],
    *,
    theme_tokens: dict[str, str] | None = None,
    packed_fonts: dict[str, int] | None = None,
) -> list[str]:
    def _cv(prop: str, raw: str) -> str:
        if theme_tokens and prop in theme_tokens:
            return f"var(--tok-{theme_tokens[prop]}, {raw})"
        return raw

    decls: list[str] = []
    for key in sorted(props):
        val = props[key]
        if key == "bg_color" and isinstance(val, str):
            decls.append(f"background-color: {_cv(key, val)};")
        elif key == "bg_opa":
            decls.append(
                f"opacity: {_css_opa(val)};" if val == 0 else f"--bg-opa: {_css_opa(val)};"
            )
        elif key == "text_color" and isinstance(val, str):
            decls.append(f"color: {_cv(key, val)};")
        elif key == "text_align" and isinstance(val, str):
            decls.append(f"text-align: {val};")
        elif key == "text_font":
            resolved = resolve_font(val)
            if resolved is not None and resolved[0] == "builtin":
                spec = resolved[1]
                assert isinstance(spec, FontSpec)
                decls.append(f"font-size: {spec.px}px;")
            elif resolved is not None and resolved[0] == "extern":
                sym = str(resolved[1])
                if packed_fonts and sym in packed_fonts:
                    decls.append(
                        f'font-family: "ss-font-{sym}", system-ui, sans-serif; '
                        f"font-size: {packed_fonts[sym]}px;"
                    )
        elif key == "radius":
            decls.append(f"border-radius: {_css_dim(val)};")
        elif key == "border_color" and isinstance(val, str):
            decls.append(f"border-color: {_cv(key, val)};")
        elif key == "border_width" and type(val) is int:
            decls.append(f"border-style: solid; border-width: {val}px;")
        elif key == "border_side" and isinstance(val, (str, list)):
            sides = val if isinstance(val, list) else [val]
            if any(s in {"top", "bottom", "left", "right"} for s in sides):
                decls.append("border-width: 0;")
                for side in sides:
                    if side in {"top", "bottom", "left", "right"}:
                        width = props.get("border_width", 1)
                        decls.append(f"border-{side}-style: solid; border-{side}-width: {width}px;")
        elif key == "pad_all":
            decls.append(f"padding: {_css_dim(val)};")
        elif key == "pad_hor":
            decls.append(f"padding-left: {_css_dim(val)}; padding-right: {_css_dim(val)};")
        elif key == "pad_ver":
            decls.append(f"padding-top: {_css_dim(val)}; padding-bottom: {_css_dim(val)};")
        elif key == "pad_top":
            decls.append(f"padding-top: {_css_dim(val)};")
        elif key == "pad_bottom":
            decls.append(f"padding-bottom: {_css_dim(val)};")
        elif key == "pad_left":
            decls.append(f"padding-left: {_css_dim(val)};")
        elif key == "pad_right":
            decls.append(f"padding-right: {_css_dim(val)};")
        elif key == "pad_row":
            decls.append(f"row-gap: {_css_dim(val)};")
        elif key == "pad_column":
            decls.append(f"column-gap: {_css_dim(val)};")
        elif key == "pad_gap":
            decls.append(f"gap: {_css_dim(val)};")
        elif key == "margin_all":
            decls.append(f"margin: {_css_dim(val)};")
        elif key == "margin_hor":
            decls.append(f"margin-left: {_css_dim(val)}; margin-right: {_css_dim(val)};")
        elif key == "margin_ver":
            decls.append(f"margin-top: {_css_dim(val)}; margin-bottom: {_css_dim(val)};")
        elif key == "margin_top":
            decls.append(f"margin-top: {_css_dim(val)};")
        elif key == "margin_bottom":
            decls.append(f"margin-bottom: {_css_dim(val)};")
        elif key == "margin_left":
            decls.append(f"margin-left: {_css_dim(val)};")
        elif key == "margin_right":
            decls.append(f"margin-right: {_css_dim(val)};")
        elif key == "width":
            decls.append(f"width: {_css_dim(val)};")
        elif key == "height":
            decls.append(f"height: {_css_dim(val)};")
        elif key == "min_width":
            decls.append(f"min-width: {_css_dim(val)};")
        elif key == "max_width":
            decls.append(f"max-width: {_css_dim(val)};")
        elif key == "min_height":
            decls.append(f"min-height: {_css_dim(val)};")
        elif key == "max_height":
            decls.append(f"max-height: {_css_dim(val)};")
        elif key == "opa":
            decls.append(f"opacity: {_css_opa(val)};")
        elif key == "text_letter_space" and type(val) is int:
            decls.append(f"letter-spacing: {val}px;")
        elif key == "text_line_space" and type(val) is int:
            decls.append(f"line-height: calc(1em + {val}px);")
        elif key == "text_decor" and isinstance(val, (str, list)):
            decors = val if isinstance(val, list) else [val]
            mapped_dec = [
                "line-through" if d == "strikethrough" else d
                for d in decors
                if d in {"underline", "strikethrough"}
            ]
            if mapped_dec:
                decls.append(f"text-decoration: {' '.join(mapped_dec)};")
        elif key == "outline_color" and isinstance(val, str):
            decls.append(f"outline-color: {_cv(key, val)};")
        elif key == "outline_width" and type(val) is int:
            decls.append(f"outline-style: solid; outline-width: {val}px;")
        elif key == "outline_pad" and type(val) is int:
            decls.append(f"outline-offset: {val}px;")
        elif key == "clip_corner" and isinstance(val, bool) and val:
            decls.append("overflow: hidden;")
        elif key == "shadow_width" and type(val) is int and val > 0:
            sx = props.get("shadow_offset_x", 0)
            sy = props.get("shadow_offset_y", 0)
            sp = props.get("shadow_spread", 0)
            sc = props.get("shadow_color", "#000000")
            s_col = _cv("shadow_color", str(sc)) if isinstance(sc, str) else "#000000"
            decls.append(f"box-shadow: {sx}px {sy}px {val}px {sp}px {s_col};")
        elif key == "flex_grow" and type(val) is int:
            decls.append(f"flex-grow: {val};")
        elif key == "transition":
            trans_spec, _err = parse_transition_spec(val)
            if trans_spec is not None:
                decls.append(f"transition: {css_transition_value(trans_spec)};")
        elif key == "bg_grad":
            grad_spec, _gerr = parse_grad_spec(val)
            if grad_spec is not None:
                decls.append(f"background-image: {css_gradient_value(grad_spec)};")
        elif key == "anim":
            sa_spec, _serr = parse_style_anim_spec(val)
            if sa_spec is not None:
                parsed_ease = parse_easing(sa_spec.easing, allow_cubic_bezier=True)
                css_e = parsed_ease[2] if parsed_ease is not None else "ease-out"
                decls.append(f"--ss-anim-dur: {sa_spec.duration_ms}ms;")
                decls.append(f"--ss-anim-delay: {sa_spec.delay_ms}ms;")
                decls.append(f"--ss-anim-ease: {css_e};")
    # Compose inline style-level transform_* properties into a single CSS transform.
    t_parts: list[str] = []
    if "translate_x" in props or "translate_y" in props:
        tx = props.get("translate_x", 0)
        ty = props.get("translate_y", 0)
        t_parts.append(f"translate({_css_dim(tx)}, {_css_dim(ty)})")
    if "transform_rotation" in props and type(props["transform_rotation"]) in (int, float):
        deg = float(props["transform_rotation"]) / 10.0
        t_parts.append(f"rotate({deg:g}deg)")
    if "transform_skew_x" in props or "transform_skew_y" in props:
        skx = float(props.get("transform_skew_x", 0)) / 10.0
        sky = float(props.get("transform_skew_y", 0)) / 10.0
        t_parts.append(f"skew({skx:g}deg, {sky:g}deg)")
    if "transform_scale" in props and type(props["transform_scale"]) in (int, float):
        sc = float(props["transform_scale"]) / 256.0
        t_parts.append(f"scale({sc:g})")
    elif "transform_scale_x" in props or "transform_scale_y" in props:
        sx = float(props.get("transform_scale_x", 256)) / 256.0
        sy = float(props.get("transform_scale_y", 256)) / 256.0
        t_parts.append(f"scale({sx:g}, {sy:g})")
    if t_parts:
        decls.append(f"transform: {' '.join(t_parts)};")
    # Avoid setting element opacity: 0 when bg_opa: 0 is used for transparent containers.
    cleaned: list[str] = []
    for d in decls:
        if d == "opacity: 0;":
            cleaned.append("background-color: transparent;")
        elif d.startswith("--bg-opa:"):
            continue
        else:
            cleaned.append(d)
    return cleaned


def _selector_suffix(state_key: str) -> str:
    if state_key == "default":
        return ""
    tokens = _STATE_SPLIT_RE.split(state_key)
    return "".join(_STATE_PSEUDO.get(tok, f"[data-state~='{tok}']") for tok in tokens)


def _node_inline_layout_css(node: UiNode) -> list[str]:
    decls: list[str] = []
    size = node.size
    if size.width is not None:
        decls.append(f"width: {_css_dim(size.width)};")
    if size.height is not None:
        decls.append(f"height: {_css_dim(size.height)};")
    if size.min_width is not None:
        decls.append(f"min-width: {_css_dim(size.min_width)};")
    if size.min_height is not None:
        decls.append(f"min-height: {_css_dim(size.min_height)};")
    if size.max_width is not None:
        decls.append(f"max-width: {_css_dim(size.max_width)};")
    if size.max_height is not None:
        decls.append(f"max-height: {_css_dim(size.max_height)};")

    layout = node.layout
    if layout.type == "flex" or layout.flex is not None:
        decls.append("display: flex;")
        if layout.flex is not None:
            flow = layout.flex.flow or "row"
            direction = "column" if flow.startswith("column") else "row"
            if flow.endswith("reverse"):
                direction += "-reverse"
            decls.append(f"flex-direction: {direction};")
            if "wrap" in flow:
                decls.append("flex-wrap: wrap;")
            if layout.flex.main_place:
                decls.append(f"justify-content: {_FLEX_ALIGN_CSS[layout.flex.main_place]};")
            if layout.flex.cross_place:
                decls.append(f"align-items: {_FLEX_ALIGN_CSS[layout.flex.cross_place]};")
    if layout.grid is not None:
        decls.append("display: grid;")
        if layout.grid.columns is not None:
            tracks = " ".join(_css_track(t) for t in layout.grid.columns)
            decls.append(f"grid-template-columns: {tracks};")
        if layout.grid.rows is not None:
            tracks = " ".join(_css_track(t) for t in layout.grid.rows)
            decls.append(f"grid-template-rows: {tracks};")
        if layout.grid.column_align:
            decls.append(f"justify-items: {_GRID_ALIGN_CSS[layout.grid.column_align]};")
        if layout.grid.row_align:
            decls.append(f"align-items: {_GRID_ALIGN_CSS[layout.grid.row_align]};")
    if layout.item is not None:
        if layout.item.flex_grow is not None:
            decls.append(f"flex-grow: {layout.item.flex_grow};")
            decls.append("min-width: 0; min-height: 0;")
        if layout.item.grid_cell is not None:
            cell = layout.item.grid_cell
            col_start = (cell.column_pos or 0) + 1
            col_span = cell.column_span or 1
            row_start = (cell.row_pos or 0) + 1
            row_span = cell.row_span or 1
            decls.append(f"grid-column: {col_start} / span {col_span};")
            decls.append(f"grid-row: {row_start} / span {row_span};")
            if cell.column_align:
                decls.append(f"justify-self: {_GRID_ALIGN_CSS[cell.column_align]};")
            if cell.row_align:
                decls.append(f"align-self: {_GRID_ALIGN_CSS[cell.row_align]};")
    if layout.scroll is not None:
        d = layout.scroll.direction or "all"
        if d == "ver":
            decls.append("overflow-y: auto; overflow-x: hidden;")
        elif d == "hor":
            decls.append("overflow-x: auto; overflow-y: hidden;")
        elif d == "none":
            decls.append("overflow: hidden;")
        else:
            decls.append("overflow: auto;")
    if node.position.z != 0:
        decls.append(f"order: {node.position.z};")
    return decls


def _render_node_html(
    node: UiNode,
    document: UiDocument,
    css_rules: list[str],
    depth: int = 2,
) -> str:
    indent = "  " * depth
    node_cls = f"ss-node ss-kind-{node.kind} ss-id-{node.id}"
    extra_classes = [f"ss-cls-{c}" for c in node.classes]
    all_classes = " ".join([node_cls, *extra_classes])

    packed_fonts = {
        sym: fdef.size for sym, fdef in document.fonts.items() if fdef.data_base64 is not None
    }
    base_css = _node_inline_layout_css(node)
    if node.remove_style_all:
        base_css.append("all: unset;")
    if node.transform is not None:
        tr = node.transform
        parts_t: list[str] = []
        if tr.translate_x != 0.0 or tr.translate_y != 0.0:
            parts_t.append(f"translate({tr.translate_x:g}px, {tr.translate_y:g}px)")
        if tr.rotate != 0.0:
            parts_t.append(f"rotate({tr.rotate:g}deg)")
        if tr.skew_x != 0.0 or tr.skew_y != 0.0:
            parts_t.append(f"skew({tr.skew_x:g}deg, {tr.skew_y:g}deg)")
        if tr.scale_x != 1.0 or tr.scale_y != 1.0:
            parts_t.append(f"scale({tr.scale_x:g}, {tr.scale_y:g})")
        if parts_t:
            base_css.append(f"transform: {' '.join(parts_t)};")
    default_props = node.styles.get("main", {}).get("default", {})
    base_css.extend(_style_props_to_css(default_props, packed_fonts=packed_fonts))
    if base_css:
        css_rules.append(f".ss-id-{node.id} {{ {' '.join(base_css)} }}")

    for part, states in sorted(node.styles.items()):
        for state_key, props in sorted(states.items()):
            if part == "main" and state_key == "default":
                continue
            decls = _style_props_to_css(props, packed_fonts=packed_fonts)
            if decls:
                pseudo = _selector_suffix(state_key)
                css_rules.append(f".ss-id-{node.id}{pseudo} {{ {' '.join(decls)} }}")

    attrs = [f'id="{html.escape(node.id)}"', f'class="{html.escape(all_classes)}"']
    if node.name is not None:
        attrs.append(f'data-name="{html.escape(node.name)}"')
    if node.obj_id is not None:
        attrs.append(f'data-obj-id="{html.escape(node.obj_id)}"')
    if node.initial_scroll is not None:
        if node.initial_scroll.x is not None:
            attrs.append(f'data-scroll-x="{node.initial_scroll.x}"')
        if node.initial_scroll.y is not None:
            attrs.append(f'data-scroll-y="{node.initial_scroll.y}"')
    if node.fade_in is not None:
        attrs.append(f'data-fade-in="{node.fade_in.duration_ms},{node.fade_in.delay_ms}"')
    if node.fade_out is not None:
        attrs.append(f'data-fade-out="{node.fade_out.duration_ms},{node.fade_out.delay_ms}"')
    if node.input is not None:
        if node.input.accessible_label:
            attrs.append(f'aria-label="{html.escape(node.input.accessible_label)}"')
        if node.input.role:
            attrs.append(f'role="{html.escape(node.input.role)}"')
        if node.input.shortcut:
            attrs.append(f'title="{html.escape(node.input.shortcut)}"')
            attrs.append(f'data-shortcut="{html.escape(node.input.shortcut)}"')
        if node.input.tab_index is not None:
            attrs.append(f'tabindex="{node.input.tab_index}"')
        elif node.input.focusable:
            attrs.append('tabindex="0"')
    if node.navigate_to is not None:
        attrs.append(f'data-navigate-to="{html.escape(node.navigate_to)}"')
        if node.screen_transition is not None and node.screen_transition.type != "none":
            st = node.screen_transition
            attrs.append(f'data-nav-anim="{html.escape(st.type)}"')
            attrs.append(f'data-nav-duration="{st.duration_ms}"')
            attrs.append(f'data-nav-delay="{st.delay_ms}"')
    if node.open_overlay is not None:
        attrs.append(f'data-open-overlay="{html.escape(node.open_overlay)}"')
    if node.close_overlay:
        attrs.append('data-close-overlay="true"')
    for a_idx, anim in enumerate(node.animations):
        kf_name = f"ss-kf-{node.id}-{a_idx}"
        fp, fv = css_anim_transform(anim.prop, anim.from_value)
        tp, tv = css_anim_transform(anim.prop, anim.to_value)
        css_rules.append(f"@keyframes {kf_name} {{ from {{ {fp}: {fv}; }} to {{ {tp}: {tv}; }} }}")
        parsed_ease = parse_easing(anim.easing, allow_cubic_bezier=True)
        css_ease = parsed_ease[2] if parsed_ease is not None else "ease-out"
        iters = "infinite" if anim.repeat_count == 0 else str(anim.repeat_count)
        direction = "alternate" if anim.reverse_duration_ms > 0 else "normal"
        anim_val = (
            f"{kf_name} {anim.duration_ms}ms {css_ease} {anim.delay_ms}ms {iters} {direction} both"
        )
        if anim.trigger == "on_load":
            css_rules.append(f".ss-id-{node.id} {{ animation: {anim_val}; }}")
        elif anim.trigger == "on_hover":
            css_rules.append(f".ss-id-{node.id}:hover {{ animation: {anim_val}; }}")
        elif anim.trigger == "on_focus":
            css_rules.append(f".ss-id-{node.id}:focus {{ animation: {anim_val}; }}")
        elif anim.trigger == "on_click":
            attrs.append(f'data-click-anim="{kf_name}"')
            css_rules.append(f".ss-id-{node.id}.is-animating {{ animation: {anim_val}; }}")
    if node.bind is not None:
        b = node.bind
        if b.text is not None:
            if isinstance(b.text, UiTextBind):
                attrs.append(f'data-bind-text="{html.escape(b.text.subject)}"')
                if b.text.fmt is not None:
                    attrs.append(f'data-bind-fmt="{html.escape(b.text.fmt)}"')
            else:
                attrs.append(f'data-bind-text="{html.escape(b.text)}"')
        if b.value is not None:
            attrs.append(f'data-bind-value="{html.escape(b.value)}"')
        if b.checked is not None:
            attrs.append(f'data-bind-checked="{html.escape(b.checked)}"')
        for attr_name, data_key in (
            ("hidden_if", "data-bind-hidden-if"),
            ("disabled_if", "data-bind-disabled-if"),
        ):
            cond = getattr(b, attr_name)
            if cond is None:
                continue
            if isinstance(cond, UiBindCondition):
                ref_val = int(cond.eq) if isinstance(cond.eq, bool) else cond.eq
                op = "!=" if cond.negate else "=="
                attrs.append(f'{data_key}="{html.escape(cond.subject)}{op}{ref_val}"')
            else:
                attrs.append(f'{data_key}="{html.escape(cond)}==1"')
    if node.bind is not None:
        if node.bind.src is not None:
            attrs.append(f'data-bind-src="{html.escape(node.bind.src)}"')
        if node.bind.span_text is not None:
            attrs.append(f'data-bind-span-text="{html.escape(node.bind.span_text.subject)}"')
            if node.bind.span_text.fmt:
                attrs.append(f'data-bind-span-fmt="{html.escape(node.bind.span_text.fmt)}"')
        if node.bind.style_prop:
            sp_json = json.dumps(
                [{"subject": s.subject, "prop": s.prop} for s in node.bind.style_prop],
                sort_keys=True,
            )
            attrs.append(f'data-bind-style-prop="{html.escape(sp_json)}"')
        if node.bind.style_class:
            sc_json = json.dumps(
                [
                    {
                        "subject": s.subject,
                        "cls": f"ss-cls-{s.style_class}",
                        "ref": int(s.ref_value) if isinstance(s.ref_value, bool) else s.ref_value,
                    }
                    for s in node.bind.style_class
                ],
                sort_keys=True,
            )
            attrs.append(f'data-bind-style-class="{html.escape(sc_json)}"')
    for ev_name, handler in sorted(node.events.items()):
        attrs.append(f'data-event-{html.escape(ev_name)}="{html.escape(handler)}"')

    icon_markup = ""
    if node.icon is not None:
        resolved = resolve_icon(node.icon, document.icon_set)
        if resolved is not None:
            icon_set, icon_name = resolved
            markup = icon_html(icon_set, icon_name, size=node.icon_size or 16)
            if node.icon_color:
                color = html.escape(node.icon_color)
                icon_markup = f'<span style="color: {color}; display:inline-flex;">{markup}</span>'
            else:
                icon_markup = markup

    tag = "div"
    inner_parts: list[str] = []
    if icon_markup:
        inner_parts.append(icon_markup)

    if node.kind == "button":
        tag = "button"
        attrs.append('type="button"')
    elif node.kind == "label":
        tag = "span"
        raw_text = str(node.properties.get("text", ""))
        tkey = is_translation_ref(raw_text)
        if tkey is not None and document.translations:
            lang = document.default_language or sorted(document.translations)[0]
            resolved_txt = document.translations.get(lang, {}).get(tkey, tkey)
            attrs.append(f'data-i18n="{html.escape(tkey)}"')
            inner_parts.append(html.escape(resolved_txt).replace("\n", "<br>"))
        else:
            inner_parts.append(html.escape(raw_text).replace("\n", "<br>"))
    elif node.kind == "textarea":
        placeholder = html.escape(str(node.properties.get("placeholder_text", "")))
        value = html.escape(str(node.properties.get("text", "")))
        return (
            f'{indent}<input type="text" {" ".join(attrs)} '
            f'placeholder="{placeholder}" value="{value}">'
        )
    elif node.kind == "dropdown":
        options_raw = str(node.properties.get("options", "")).split("\n")
        raw_sel = node.properties.get("selected", 0)
        selected = raw_sel if type(raw_sel) is int else 0
        opts_html = "".join(
            f"<option{' selected' if i == selected else ''}>{html.escape(opt)}</option>"
            for i, opt in enumerate(options_raw)
        )
        return f"{indent}<select {' '.join(attrs)}>{opts_html}</select>"
    elif node.kind == "slider":
        lo = node.properties.get("min", node.properties.get("min_value", 0))
        hi = node.properties.get("max", node.properties.get("max_value", 100))
        val = node.properties.get("value", 50)
        return f'{indent}<input type="range" {" ".join(attrs)} min="{lo}" max="{hi}" value="{val}">'
    elif node.kind == "bar":
        lo = node.properties.get("min", node.properties.get("min_value", 0))
        hi = node.properties.get("max", node.properties.get("max_value", 100))
        val = node.properties.get("value", 0)
        span = (
            float(hi) - float(lo)
            if isinstance(hi, (int, float)) and isinstance(lo, (int, float))
            else 100.0
        )
        pct = (
            0.0
            if span == 0
            else (
                (float(val) - float(lo)) / span * 100.0
                if isinstance(val, (int, float)) and isinstance(lo, (int, float))
                else 0.0
            )
        )
        return (
            f'{indent}<div {" ".join(attrs)} role="progressbar">'
            f'<div class="ss-bar-fill" style="width:{pct:.1f}%"></div></div>'
        )
    elif node.kind in {"switch", "checkbox"}:
        checked = " checked" if "checked" in node.states else ""
        label_text = html.escape(str(node.properties.get("text", "")))
        return (
            f"{indent}<label {' '.join(attrs)}>"
            f'<input type="checkbox"{checked}> {icon_markup}{label_text}</label>'
        )
    elif node.kind == "chart" and node.data:
        series_list = node.data.get("series", [])
        svg_lines: list[str] = []
        if isinstance(series_list, list):
            for ser in series_list:
                if not isinstance(ser, dict):
                    continue
                vals = ser.get("values", [])
                if not isinstance(vals, list) or not vals:
                    continue
                nums = [float(v) for v in vals if isinstance(v, (int, float))]
                lo, hi = min(nums), max(nums)
                val_span = hi - lo or 1.0
                pts = " ".join(
                    f"{(i * 100 / max(1, len(nums) - 1)):.1f},"
                    f"{(100 - (v - lo) * 100 / val_span):.1f}"
                    for i, v in enumerate(nums)
                )
                color = html.escape(str(ser.get("color", "#89b4fa")))
                svg_lines.append(
                    f'<polyline fill="none" stroke="{color}" stroke-width="2" points="{pts}"/>'
                )
        return (
            f"{indent}<div {' '.join(attrs)}>"
            f'<svg viewBox="0 0 100 100" preserveAspectRatio="none" '
            f'style="width:100%;height:100%;">{"".join(svg_lines)}</svg></div>'
        )
    elif node.kind == "line" and node.data:
        raw_pts = node.data.get("points", [])
        pts = (
            " ".join(f"{p[0]},{p[1]}" for p in raw_pts if isinstance(p, list) and len(p) == 2)
            if isinstance(raw_pts, list)
            else ""
        )
        stroke = html.escape(
            str(node.styles.get("main", {}).get("default", {}).get("line_color", "#89b4fa"))
        )
        return (
            f'{indent}<svg {" ".join(attrs)} style="overflow:visible;">'
            f'<polyline fill="none" stroke="{stroke}" stroke-width="2" points="{pts}"/></svg>'
        )
    elif node.kind in {"buttonmatrix", "keyboard"} and node.data:
        raw_map = node.data.get("map", [])
        rows_html: list[str] = []
        if isinstance(raw_map, list):
            for row in raw_map:
                if not isinstance(row, list):
                    continue
                btns = "".join(
                    f'<button type="button" class="ss-btnm-key">{html.escape(str(lbl))}</button>'
                    for lbl in row
                )
                rows_html.append(f'<div style="display:flex;gap:4px;">{btns}</div>')
        return (
            f"{indent}<div {' '.join(attrs)} "
            f'style="display:flex;flex-direction:column;gap:4px;">{"".join(rows_html)}</div>'
        )
    elif node.kind == "spangroup" and node.data:
        spans = node.data.get("spans", [])
        runs: list[str] = []
        if isinstance(spans, list):
            for span_item in spans:
                if not isinstance(span_item, dict):
                    continue
                style_parts: list[str] = []
                if "color" in span_item:
                    style_parts.append(f"color:{html.escape(str(span_item['color']))}")
                if "font" in span_item:
                    resolved_f = resolve_font(span_item["font"])
                    if resolved_f is not None and resolved_f[0] == "builtin":
                        assert isinstance(resolved_f[1], FontSpec)
                        style_parts.append(f"font-size:{resolved_f[1].px}px")
                    elif resolved_f is not None and resolved_f[0] == "extern":
                        sym = str(resolved_f[1])
                        if sym in packed_fonts:
                            style_parts.append(f"font-family:'ss-font-{sym}',system-ui,sans-serif")
                            style_parts.append(f"font-size:{packed_fonts[sym]}px")
                st_attr = f' style="{";".join(style_parts)}"' if style_parts else ""
                runs.append(f"<span{st_attr}>{html.escape(str(span_item.get('text', '')))}</span>")
        return f"{indent}<div {' '.join(attrs)}>{''.join(runs)}</div>"
    elif node.kind == "list" and node.data:
        items_html: list[str] = []
        items_data = node.data.get("items", [])
        if isinstance(items_data, list):
            for item in items_data:
                if not isinstance(item, dict):
                    continue
                txt = html.escape(str(item.get("text", "")))
                if item.get("kind") == "text":
                    items_html.append(f'<div class="ss-list-hdr">{txt}</div>')
                else:
                    ev = item.get("event")
                    ev_attr = f' data-event-clicked="{html.escape(str(ev))}"' if ev else ""
                    items_html.append(f'<button type="button"{ev_attr}>{txt}</button>')
        return (
            f"{indent}<div {' '.join(attrs)} "
            f'style="display:flex;flex-direction:column;gap:2px;">{"".join(items_html)}</div>'
        )
    elif node.kind == "scale" and node.data:
        labels = node.data.get("text_src", [])
        lbl_html = (
            "".join(f"<span>{html.escape(str(t))}</span>" for t in labels)
            if isinstance(labels, list)
            else ""
        )
        return (
            f"{indent}<div {' '.join(attrs)} "
            f'style="display:flex;justify-content:space-between;align-items:center;">'
            f"{lbl_html}</div>"
        )
    elif node.kind == "calendar" and node.data:
        days = node.data.get("day_names", ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"])
        hdr = (
            "".join(f"<span>{html.escape(str(d))}</span>" for d in days)
            if isinstance(days, list)
            else ""
        )
        return (
            f"{indent}<div {' '.join(attrs)} "
            f'style="display:grid;grid-template-columns:repeat(7,1fr);gap:2px;">{hdr}</div>'
        )
    elif node.kind == "image":
        src_val = node.properties.get("src")
        if isinstance(src_val, str) and src_val.startswith("&"):
            sym = src_val[1:]
            asset_def = document.assets.get(sym)
            if asset_def is not None and asset_def.data_base64 is not None:
                mime = html.escape(asset_def.mime_type or "image/png")
                return (
                    f"{indent}<img {' '.join(attrs)} "
                    f'src="data:{mime};base64,{asset_def.data_base64}" alt="{html.escape(sym)}">'
                )
        if isinstance(src_val, str):
            return f'{indent}<img {" ".join(attrs)} src="{html.escape(src_val)}" alt="">'
    elif node.kind == "canvas" and node.data:
        cw = int(node.data["width"])  # type: ignore[arg-type]
        ch = int(node.data["height"])  # type: ignore[arg-type]
        svg_parts: list[str] = []
        fill_cfg = node.data.get("fill")
        if isinstance(fill_cfg, dict):
            fc = html.escape(str(fill_cfg["color"]))
            fop = int(fill_cfg.get("opa", 255)) / 255.0  # type: ignore[arg-type]
            svg_parts.append(
                f'<rect x="0" y="0" width="{cw}" height="{ch}" fill="{fc}" opacity="{fop:.2f}"/>'
            )
        ops = node.data.get("ops", [])
        if isinstance(ops, list):
            for raw_op in ops:
                if not isinstance(raw_op, dict):
                    continue
                c_op: dict[str, Any] = raw_op
                canvas_op_type = c_op.get("type")
                if canvas_op_type == "rect":
                    rx = int(c_op.get("radius", 0))
                    bc = html.escape(str(c_op["bg_color"]))
                    opv = int(c_op.get("opa", 255)) / 255.0
                    stroke_attr = ""
                    if "border_color" in c_op:
                        stroke_attr = (
                            f' stroke="{html.escape(str(c_op["border_color"]))}" '
                            f'stroke-width="{int(c_op.get("border_width", 1))}"'
                        )
                    svg_parts.append(
                        f'<rect x="{c_op["x"]}" y="{c_op["y"]}" width="{c_op["w"]}" '
                        f'height="{c_op["h"]}" rx="{rx}" fill="{bc}" '
                        f'opacity="{opv:.2f}"{stroke_attr}/>'
                    )
                elif canvas_op_type == "line":
                    lc = html.escape(str(c_op["color"]))
                    lw = int(c_op.get("width", 1))
                    svg_parts.append(
                        f'<line x1="{c_op["x1"]}" y1="{c_op["y1"]}" '
                        f'x2="{c_op["x2"]}" y2="{c_op["y2"]}" '
                        f'stroke="{lc}" stroke-width="{lw}"/>'
                    )
                elif canvas_op_type == "arc":
                    ac = html.escape(str(c_op["color"]))
                    aw = int(c_op.get("width", 2))
                    svg_parts.append(
                        f'<circle cx="{c_op["cx"]}" cy="{c_op["cy"]}" r="{c_op["r"]}" '
                        f'fill="none" stroke="{ac}" stroke-width="{aw}"/>'
                    )
                elif canvas_op_type == "text":
                    tc = html.escape(str(c_op["color"]))
                    ty = int(c_op["y"]) + 14
                    svg_parts.append(
                        f'<text x="{c_op["x"]}" y="{ty}" fill="{tc}" font-size="14">'
                        f"{html.escape(str(c_op['text']))}</text>"
                    )
        return (
            f'{indent}<svg {" ".join(attrs)} viewBox="0 0 {cw} {ch}" '
            f'width="{cw}" height="{ch}">{"".join(svg_parts)}</svg>'
        )
    elif node.kind == "animimg" and node.data:
        frames = node.data.get("src", [])
        if isinstance(frames, list) and frames:
            first = str(frames[0])
            if first.startswith("&"):
                sym = first[1:]
                asset_def = document.assets.get(sym)
                if asset_def is not None and asset_def.data_base64 is not None:
                    mime = html.escape(asset_def.mime_type or "image/png")
                    fnames = html.escape(",".join(str(f) for f in frames))
                    return (
                        f"{indent}<img {' '.join(attrs)} "
                        f'data-animimg-frames="{fnames}" '
                        f'src="data:{mime};base64,{asset_def.data_base64}" '
                        f'alt="{html.escape(sym)}">'
                    )
        return f"{indent}<div {' '.join(attrs)}>animimg</div>"
    elif node.kind == "menu" and node.data:
        pages = node.data.get("pages", [])
        p_html: list[str] = []
        if isinstance(pages, list) and pages and isinstance(pages[0], dict):
            title_val = html.escape(str(pages[0].get("title", "")))
            if title_val:
                p_html.append(f"<strong>{title_val}</strong>")
            menu_items = pages[0].get("items", [])
            if isinstance(menu_items, list):
                for item in menu_items:
                    if isinstance(item, dict):
                        p_html.append(f"<div>{html.escape(str(item.get('text', '')))}</div>")
        return f"{indent}<div {' '.join(attrs)}>{''.join(p_html)}</div>"
    elif node.kind == "tabview" and node.data:
        tabs = node.data.get("tabs", [])
        active_idx = int(node.data.get("active", 0))  # type: ignore[arg-type]
        tab_bar: list[str] = []
        tab_panels: list[str] = []
        children_by_slot: dict[str, list[UiNode]] = {}
        unslotted: list[UiNode] = []
        for child in node.children:
            if child.slot is not None:
                children_by_slot.setdefault(child.slot, []).append(child)
            else:
                unslotted.append(child)
        if isinstance(tabs, list):
            for idx, tab in enumerate(tabs):
                if isinstance(tab, dict):
                    label = html.escape(str(tab.get("name") or tab.get("translation_tag") or ""))
                    active_cls = " is-active" if idx == active_idx else ""
                    tid = tab.get("id")
                    tab_slot = (
                        f' data-tab-slot="{html.escape(tid)}"' if isinstance(tid, str) else ""
                    )
                    tab_bar.append(
                        f'<button type="button" class="ss-tab{active_cls}"'
                        f' data-tab-index="{idx}"{tab_slot}>{label}</button>'
                    )
                    if isinstance(tid, str) and tid in children_by_slot:
                        panel_children = "\n".join(
                            _render_node_html(c, document, css_rules, depth + 2)
                            for c in children_by_slot[tid]
                        )
                        hidden_attr = "" if idx == active_idx else " hidden"
                        tab_panels.append(
                            f'<div class="ss-tab-panel" data-slot="{html.escape(tid)}"'
                            f"{hidden_attr}>\n{panel_children}\n{indent}</div>"
                        )
        extra_children = "".join(
            _render_node_html(c, document, css_rules, depth + 1) for c in unslotted
        )
        return (
            f"{indent}<div {' '.join(attrs)}>"
            f'<div class="ss-tab-bar">{"".join(tab_bar)}</div>'
            f"{''.join(tab_panels)}{extra_children}</div>"
        )
    elif node.kind == "tileview" and node.data:
        tiles = node.data.get("tiles", [])
        count = len(tiles) if isinstance(tiles, list) else 0
        children_by_slot = {}
        unslotted = []
        for child in node.children:
            if child.slot is not None:
                children_by_slot.setdefault(child.slot, []).append(child)
            else:
                unslotted.append(child)
        tile_html: list[str] = []
        if isinstance(tiles, list):
            for tile in tiles:
                if isinstance(tile, dict):
                    tid = tile.get("id")
                    if isinstance(tid, str) and tid in children_by_slot:
                        t_children = "\n".join(
                            _render_node_html(c, document, css_rules, depth + 2)
                            for c in children_by_slot[tid]
                        )
                        tile_html.append(
                            f'<div class="ss-tile" data-slot="{html.escape(tid)}">'
                            f"{t_children}</div>"
                        )
        extra_children = "".join(
            _render_node_html(c, document, css_rules, depth + 1) for c in unslotted
        )
        return (
            f'{indent}<div {" ".join(attrs)} data-tiles="{count}">'
            f"{''.join(tile_html)}{extra_children}</div>"
        )
    elif node.kind == "msgbox" and node.data:
        parts_mb: list[str] = []
        if isinstance(node.data.get("title"), str):
            parts_mb.append(f"<strong>{html.escape(str(node.data['title']))}</strong>")
        if isinstance(node.data.get("text"), str):
            parts_mb.append(f"<p>{html.escape(str(node.data['text']))}</p>")
        fbtns = node.data.get("footer_buttons", [])
        if isinstance(fbtns, list) and fbtns:
            b_html = "".join(
                f"<button>{html.escape(str(b.get('text', '')))}</button>"
                for b in fbtns
                if isinstance(b, dict)
            )
            parts_mb.append(f'<div class="ss-msgbox-footer">{b_html}</div>')
        return f"{indent}<div {' '.join(attrs)}>{''.join(parts_mb)}</div>"
    elif node.kind == "win" and node.data:
        win_title = html.escape(str(node.data.get("title", "")))
        return f"{indent}<div {' '.join(attrs)}><strong>{win_title}</strong></div>"
    elif node.kind == "lottie" and node.data:
        src = html.escape(str(node.data.get("src_file") or node.data.get("src_data") or ""))
        return f'{indent}<div {" ".join(attrs)} data-lottie-src="{src}">lottie</div>'
    elif node.kind == "ime_pinyin" and node.data:
        dref = html.escape(str(node.data.get("dict", "")))
        return f'{indent}<div {" ".join(attrs)} data-pinyin-dict="{dref}">ime_pinyin</div>'
    elif node.kind == "file_explorer" and node.data:
        sort_v = html.escape(str(node.data.get("sort", "none")))
        return f'{indent}<div {" ".join(attrs)} data-sort="{sort_v}">file_explorer ({sort_v})</div>'
    elif node.kind == "gltf" and node.data:
        env = html.escape(str(node.data.get("environment", "")))
        return f'{indent}<div {" ".join(attrs)} data-environment="{env}">gltf</div>'
    elif node.kind == "table" and node.data:
        cud = node.data.get("cell_user_data", [])
        n_cud = len(cud) if isinstance(cud, list) else 0
        return f'{indent}<div {" ".join(attrs)} data-cell-user-data="{n_cud}">table</div>'

    for child in node.children:
        inner_parts.append(_render_node_html(child, document, css_rules, depth + 1))

    attr_str = " ".join(attrs)
    if node.children:
        joined = "\n".join(inner_parts)
        return f"{indent}<{tag} {attr_str}>\n{joined}\n{indent}</{tag}>"
    return f"{indent}<{tag} {attr_str}>{''.join(inner_parts)}</{tag}>"


def _emit_screen_html(
    screen: UiScreen,
    document: UiDocument,
    css_rules: list[str],
    active: bool,
    screen_idx: int = 0,
) -> str:
    bg_path = (
        "$.screen.background_color"
        if screen_idx == 0
        else f"$.screens[{screen_idx - 1}].background_color"
    )
    bg_tok = document.theme_bindings.get(bg_path) if len(document.themes) >= 2 else None
    if screen.background_color and bg_tok:
        bg = f" background-color: var(--tok-{bg_tok}, {screen.background_color});"
    elif screen.background_color:
        bg = f" background-color: {screen.background_color};"
    else:
        bg = ""
    dir_attr = f' dir="{html.escape(screen.direction)}"' if screen.direction else ""
    css_rules.append(f"#screen-{screen.id} {{ width: 100%; height: 100%;{bg} }}")
    hidden_attr = "" if active else " hidden"
    body = _render_node_html(screen.root, document, css_rules, depth=2)
    sid = html.escape(screen.id)
    return (
        f'  <section id="screen-{sid}" class="ss-screen"{dir_attr}{hidden_attr}>\n'
        f"{body}\n  </section>"
    )


def _collect_used_framework_icon_sets(document: UiDocument) -> tuple[str, ...]:
    used: set[str] = set()

    def _walk(node: UiNode) -> None:
        if node.icon is not None:
            resolved = resolve_icon(node.icon, document.icon_set)
            if resolved is not None and is_framework_icon_set(resolved[0]):
                used.add(resolved[0])
        for child in node.children:
            _walk(child)

    for screen in document.all_screens():
        _walk(screen.root)
    for overlay in document.overlays:
        _walk(overlay.root)
    return tuple(sorted(used))


def _unsupported_html_diagnostics(document: UiDocument) -> tuple[Diagnostic, ...]:
    """Reject constructs the HTML preview target cannot render yet."""
    diagnostics: list[Diagnostic] = []
    if document.templates:
        diagnostics.append(
            Diagnostic.error(
                "unsupported-html-feature",
                "$.templates",
                "runtime templates are supported only by the lvgl target",
            )
        )

    def _walk(node: UiNode, path: str) -> None:
        if node.actions:
            diagnostics.append(
                Diagnostic.error(
                    "unsupported-html-feature",
                    f"{path}.actions",
                    "declarative state actions are supported only by the lvgl target",
                )
            )
        for idx, child in enumerate(node.children):
            _walk(child, f"{path}.children[{idx}]")

    for idx, screen in enumerate(document.all_screens()):
        base = "$.screen" if idx == 0 else f"$.screens[{idx - 1}]"
        _walk(screen.root, f"{base}.root")
    for idx, overlay in enumerate(document.overlays):
        _walk(overlay.root, f"$.overlays[{idx}].root")
    return tuple(diagnostics)


def emit_html(document: UiDocument) -> EmitResult:
    """Emit deterministic 100%-viewport HTML5/CSS3 preview files."""
    unsupported = _unsupported_html_diagnostics(document)
    if unsupported:
        return EmitResult(files=(), diagnostics=unsupported)
    css_rules: list[str] = []
    css_rules.extend(render_html_icon_font_css(_collect_used_framework_icon_sets(document)))
    packed_fonts: dict[str, int] = {}
    for sym in sorted(document.fonts):
        fdef = document.fonts[sym]
        if fdef.data_base64 is not None:
            packed_fonts[sym] = fdef.size
            mime = fdef.mime_type or "font/ttf"
            css_rules.append(
                f'@font-face {{ font-family: "ss-font-{sym}"; '
                f'src: url("data:{mime};base64,{fdef.data_base64}") format("truetype"); '
                "font-display: swap; }"
            )
    css_rules.extend(
        [
            ":root {",
            *[
                f"  --tok-{k}: {v};"
                for k, v in sorted(document.tokens.items())
                if isinstance(v, (str, int, float))
            ],
            "}",
        ]
    )
    for theme_name in sorted(document.themes):
        theme_tokens = document.themes[theme_name]
        css_rules.append(f'[data-theme="{theme_name}"] {{')
        for k, v in sorted(theme_tokens.items()):
            if isinstance(v, (str, int, float)):
                css_rules.append(f"  --tok-{k}: {v};")
        css_rules.append("}")
    css_rules.extend(
        [
            "*, *::before, *::after { box-sizing: border-box; }",
            (
                "html, body { display: flex; flex-direction: column; margin: 0; padding: 0; "
                "width: 100%; height: 100%; max-width: 100%; max-height: 100%; "
                "overflow: hidden; font-family: system-ui, -apple-system, sans-serif; "
                "font-size: 14px; }"
            ),
            (
                ".ss-screen { display: flex; flex-direction: column; flex: 1 1 auto; "
                "width: 100vw; height: 100vh; width: 100dvw; height: 100dvh; "
                "max-width: 100%; max-height: 100%; overflow: hidden; }"
            ),
            ".ss-screen[hidden] { display: none; }",
            ".ss-screen > .ss-node { flex: 1 1 auto; min-width: 0; min-height: 0; }",
            ".ss-node { min-width: 0; min-height: 0; }",
            ".ss-kind-obj { display: flex; flex-direction: column; }",
            (
                ".ss-kind-button { display: inline-flex; align-items: center; "
                "justify-content: center; gap: 6px; cursor: pointer; border: none; }"
            ),
            (
                ".ss-kind-button:focus-visible, input:focus-visible, select:focus-visible, "
                "[tabindex]:focus-visible { outline: 2px solid #89b4fa; outline-offset: 2px; }"
            ),
            ".ss-kind-bar { background: #313244; border-radius: 4px; overflow: hidden; }",
            ".ss-bar-fill { height: 100%; background: #89b4fa; }",
            ".ss-icon { flex-shrink: 0; }",
            ".ss-kind-tabview { display: flex; flex-direction: column; min-height: 0; }",
            ".ss-tab-bar { display: flex; gap: 4px; flex-shrink: 0; }",
            (
                ".ss-tab { cursor: pointer; padding: 6px 12px; "
                "border: none; background: transparent; }"
            ),
            ".ss-tab.is-active { font-weight: 600; border-bottom: 2px solid currentColor; }",
            (
                ".ss-tab-panel { display: flex; flex-direction: column; "
                "flex: 1 1 auto; min-height: 0; }"
            ),
            ".ss-tab-panel[hidden] { display: none; }",
            ".ss-kind-tileview { display: flex; overflow: auto; min-height: 0; }",
            ".ss-tile { display: flex; flex-direction: column; flex: 1 0 100%; min-width: 0; }",
            ".ss-msgbox-footer { display: flex; justify-content: flex-end; gap: 8px; }",
        ]
    )
    multi_theme = len(document.themes) >= 2
    for cls_name, cls_styles in sorted(document.style_classes.items()):
        for part, states in sorted(cls_styles.items()):
            for state_key, props in sorted(states.items()):
                if part != "main":
                    continue
                tok_map: dict[str, str] | None = None
                if multi_theme and document.theme_bindings:
                    prefix = f"$.style_classes.{cls_name}.{part}.{state_key}."
                    tok_map = {
                        k.removeprefix(prefix): v
                        for k, v in document.theme_bindings.items()
                        if k.startswith(prefix)
                    }
                decls = _style_props_to_css(props, theme_tokens=tok_map, packed_fonts=packed_fonts)
                if decls:
                    pseudo = _selector_suffix(state_key)
                    css_rules.append(f".ss-cls-{cls_name}{pseudo} {{ {' '.join(decls)} }}")

    screens = document.all_screens()
    sections = [
        _emit_screen_html(screen, document, css_rules, active=(idx == 0), screen_idx=idx)
        for idx, screen in enumerate(screens)
    ]
    title = html.escape(document.screen.title or document.screen.id)
    nav_script = ""
    if len(screens) > 1:
        css_rules.extend(
            [
                "@keyframes ss-fade-in { from { opacity: 0; } to { opacity: 1; } }",
                (
                    "@keyframes ss-move-left { from { transform: translateX(36px); opacity: 0.4; }"
                    " to { transform: translateX(0); opacity: 1; } }"
                ),
                (
                    "@keyframes ss-move-right { "
                    "from { transform: translateX(-36px); opacity: 0.4; } "
                    "to { transform: translateX(0); opacity: 1; } }"
                ),
                (
                    "@keyframes ss-move-top { "
                    "from { transform: translateY(36px); opacity: 0.4; } "
                    "to { transform: translateY(0); opacity: 1; } }"
                ),
                (
                    "@keyframes ss-move-bottom { "
                    "from { transform: translateY(-36px); opacity: 0.4; } "
                    "to { transform: translateY(0); opacity: 1; } }"
                ),
                ".ss-anim-fade_in, .ss-anim-fade_on, .ss-anim-fade_out { "
                "animation: ss-fade-in var(--ss-nav-dur, 200ms) ease-out "
                "var(--ss-nav-delay, 0ms) both; }",
                ".ss-anim-move_left, .ss-anim-over_left, .ss-anim-out_left { "
                "animation: ss-move-left var(--ss-nav-dur, 200ms) ease-out "
                "var(--ss-nav-delay, 0ms) both; }",
                ".ss-anim-move_right, .ss-anim-over_right, .ss-anim-out_right { "
                "animation: ss-move-right var(--ss-nav-dur, 200ms) ease-out "
                "var(--ss-nav-delay, 0ms) both; }",
                ".ss-anim-move_top, .ss-anim-over_top, .ss-anim-out_top { "
                "animation: ss-move-top var(--ss-nav-dur, 200ms) ease-out "
                "var(--ss-nav-delay, 0ms) both; }",
                ".ss-anim-move_bottom, .ss-anim-over_bottom, .ss-anim-out_bottom { "
                "animation: ss-move-bottom var(--ss-nav-dur, 200ms) ease-out "
                "var(--ss-nav-delay, 0ms) both; }",
            ]
        )
        nav_script = (
            "\n  <script>\n"
            "  document.addEventListener('click', (e) => {\n"
            "    const target = e.target.closest('[data-navigate-to]');\n"
            "    if (!target) return;\n"
            "    const id = target.getAttribute('data-navigate-to');\n"
            "    const anim = target.getAttribute('data-nav-anim');\n"
            "    const dur = target.getAttribute('data-nav-duration') || '200';\n"
            "    const delay = target.getAttribute('data-nav-delay') || '0';\n"
            "    document.querySelectorAll('.ss-screen').forEach((s) => {\n"
            "      const isNext = s.id === 'screen-' + id;\n"
            "      s.hidden = !isNext;\n"
            "      s.className = 'ss-screen';\n"
            "      if (isNext && anim) {\n"
            "        s.style.setProperty('--ss-nav-dur', dur + 'ms');\n"
            "        s.style.setProperty('--ss-nav-delay', delay + 'ms');\n"
            "        void s.offsetWidth;\n"
            "        s.classList.add('ss-anim-' + anim);\n"
            "      }\n"
            "    });\n"
            "  });\n"
            "  </script>"
        )
    html_open = (
        f'<html lang="en" data-theme="{html.escape(document.theme)}">'
        if document.theme is not None
        else '<html lang="en">'
    )
    runtime_scripts: list[str] = []
    if nav_script:
        runtime_scripts.append(nav_script)
    overlay_sections: list[str] = []
    if document.overlays:
        css_rules.append(
            ".ss-overlay { position: fixed; inset: 0; display: flex; "
            "align-items: center; justify-content: center; z-index: 1000; }"
        )
        css_rules.append(".ss-overlay[hidden] { display: none; }")
        for overlay in document.overlays:
            body = _render_node_html(overlay.root, document, css_rules, depth=2)
            bg_style = ""
            if overlay.modal:
                r = int(overlay.scrim_color[1:3], 16)
                g = int(overlay.scrim_color[3:5], 16)
                b = int(overlay.scrim_color[5:7], 16)
                a = f"{overlay.scrim_opa / 255.0:.3f}".rstrip("0").rstrip(".") or "0"
                bg_style = f' style="background: rgba({r}, {g}, {b}, {a});"'
            oid = html.escape(overlay.id)
            overlay_sections.append(
                f'  <div id="overlay-{oid}" class="ss-overlay"{bg_style} hidden>\n{body}\n  </div>'
            )
        runtime_scripts.append(
            "\n  <script>\n"
            "  window.uiOpenOverlay = (id) => {\n"
            "    const el = document.getElementById('overlay-' + id);\n"
            "    if (el) el.hidden = false;\n"
            "  };\n"
            "  window.uiCloseOverlay = (id) => {\n"
            "    const el = document.getElementById('overlay-' + id);\n"
            "    if (el) el.hidden = true;\n"
            "  };\n"
            "  document.addEventListener('click', (e) => {\n"
            "    const op = e.target.closest('[data-open-overlay]');\n"
            "    if (op) window.uiOpenOverlay(op.dataset.openOverlay);\n"
            "    const cl = e.target.closest('[data-close-overlay]');\n"
            "    if (cl) {\n"
            "      const ov = cl.closest('.ss-overlay');\n"
            "      if (ov) ov.hidden = true;\n"
            "    }\n"
            "  });\n"
            "  </script>"
        )
    if document.translations:
        trans_json = json.dumps(document.translations, sort_keys=True)
        runtime_scripts.append(
            "\n  <script>\n"
            f"  window.uiTranslations = {trans_json};\n"
            "  window.uiSetLanguage = (lang) => {\n"
            "    const dict = window.uiTranslations[lang];\n"
            "    if (!dict) return;\n"
            "    document.querySelectorAll('[data-i18n]').forEach((el) => {\n"
            "      const k = el.dataset.i18n;\n"
            "      if (Object.prototype.hasOwnProperty.call(dict, k)) el.textContent = dict[k];\n"
            "    });\n"
            "  };\n"
            "  </script>"
        )
    runtime_scripts.append(
        "\n  <script>\n"
        "  document.addEventListener('click', (e) => {\n"
        "    const tab = e.target.closest('.ss-tab');\n"
        "    if (tab) {\n"
        "      const tv = tab.closest('.ss-kind-tabview');\n"
        "      if (tv) {\n"
        "        const slot = tab.dataset.tabSlot;\n"
        "        tv.querySelectorAll('.ss-tab').forEach((t) => {\n"
        "          t.classList.toggle('is-active', t === tab);\n"
        "        });\n"
        "        tv.querySelectorAll(':scope > .ss-tab-panel').forEach((p) => {\n"
        "          p.hidden = slot ? p.dataset.slot !== slot : true;\n"
        "        });\n"
        "      }\n"
        "    }\n"
        "    const el = e.target.closest('[data-click-anim]');\n"
        "    if (!el) return;\n"
        "    el.classList.remove('is-animating');\n"
        "    void el.offsetWidth;\n"
        "    el.classList.add('is-animating');\n"
        "  });\n"
        "  document.addEventListener('keydown', (e) => {\n"
        "    const want = [];\n"
        "    if (e.ctrlKey) want.push('ctrl');\n"
        "    if (e.shiftKey) want.push('shift');\n"
        "    if (e.altKey) want.push('alt');\n"
        "    want.push(e.key.toLowerCase());\n"
        "    const combo = want.join('+');\n"
        "    document.querySelectorAll('[data-shortcut]').forEach((el) => {\n"
        "      if (el.dataset.shortcut.toLowerCase() === combo) {\n"
        "        e.preventDefault(); el.click();\n"
        "      }\n"
        "    });\n"
        "  });\n"
        "  </script>"
    )
    if multi_theme:
        runtime_scripts.append(
            "\n  <script>\n"
            "  window.uiSetTheme = (name) => {\n"
            "    document.documentElement.setAttribute('data-theme', name);\n"
            "  };\n"
            "  </script>"
        )
    if document.state:
        init_state = {k: v.default for k, v in sorted(document.state.items())}
        state_json = json.dumps(init_state, sort_keys=True)
        runtime_scripts.append(
            "\n  <script>\n"
            f"  window.uiState = {state_json};\n"
            "  function _ssEvalCond(expr) {\n"
            "    const m = /^([A-Za-z_][A-Za-z0-9_]*)(==|!=)(-?[0-9]+)$/.exec(expr);\n"
            "    if (!m) return false;\n"
            "    const raw = window.uiState[m[1]];\n"
            "    const num = typeof raw === 'boolean' ? (raw ? 1 : 0) : Number(raw);\n"
            "    return m[2] === '==' ? num === Number(m[3]) : num !== Number(m[3]);\n"
            "  }\n"
            "  function _ssApplyState() {\n"
            "    document.querySelectorAll('[data-bind-text]').forEach((el) => {\n"
            "      const val = window.uiState[el.dataset.bindText];\n"
            "      const fmt = el.dataset.bindFmt;\n"
            "      el.textContent = fmt ? fmt.replace(/%[sd]/, String(val)) : String(val);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-value]').forEach((el) => {\n"
            "      const val = window.uiState[el.dataset.bindValue];\n"
            "      if (el.tagName === 'SELECT') el.selectedIndex = Number(val);\n"
            "      else if (el.tagName === 'INPUT') el.value = String(val);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-checked]').forEach((el) => {\n"
            "      const val = Boolean(window.uiState[el.dataset.bindChecked]);\n"
            "      const inp = el.tagName === 'INPUT' ? el : el.querySelector('input');\n"
            "      if (inp) inp.checked = val;\n"
            "      el.classList.toggle('is-checked', val);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-hidden-if]').forEach((el) => {\n"
            "      el.hidden = _ssEvalCond(el.dataset.bindHiddenIf);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-disabled-if]').forEach((el) => {\n"
            "      el.disabled = _ssEvalCond(el.dataset.bindDisabledIf);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-src]').forEach((el) => {\n"
            "      const val = window.uiState[el.dataset.bindSrc];\n"
            "      if (val && el.tagName === 'IMG') el.src = String(val);\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-span-text]').forEach((el) => {\n"
            "      const val = window.uiState[el.dataset.bindSpanText];\n"
            "      const fmt = el.dataset.bindSpanFmt;\n"
            "      if (val !== undefined) {\n"
            "        const span = el.querySelector('span') || el;\n"
            "        span.textContent = fmt ? fmt.replace(/%[sd]/, String(val)) : String(val);\n"
            "      }\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-style-prop]').forEach((el) => {\n"
            "      const items = JSON.parse(el.dataset.bindStyleProp || '[]');\n"
            "      items.forEach((it) => {\n"
            "        const val = window.uiState[it.subject];\n"
            "        if (val !== undefined && val !== null) {\n"
            "          const cssP = it.prop === 'bg_color' ? 'backgroundColor' :\n"
            "            it.prop === 'text_color' ? 'color' :\n"
            "            it.prop.replace(/_([a-z])/g, (_, c) => c.toUpperCase());\n"
            "          el.style[cssP] = String(val);\n"
            "        }\n"
            "      });\n"
            "    });\n"
            "    document.querySelectorAll('[data-bind-style-class]').forEach((el) => {\n"
            "      const items = JSON.parse(el.dataset.bindStyleClass || '[]');\n"
            "      items.forEach((it) => {\n"
            "        const raw = window.uiState[it.subject];\n"
            "        const num = typeof raw === 'boolean' ? (raw ? 1 : 0) : Number(raw);\n"
            "        el.classList.toggle(it.cls, num === Number(it.ref));\n"
            "      });\n"
            "    });\n"
            "  }\n"
            "  window.uiSetState = (key, val) => { window.uiState[key] = val; _ssApplyState(); };\n"
            "  document.addEventListener('input', (e) => {\n"
            "    const el = e.target.closest('[data-bind-value]');\n"
            "    if (!el) return;\n"
            "    window.uiSetState(el.dataset.bindValue, Number(el.value));\n"
            "  });\n"
            "  document.addEventListener('change', (e) => {\n"
            "    const chk = e.target.closest('[data-bind-checked]');\n"
            "    if (chk) window.uiSetState(chk.dataset.bindChecked, e.target.checked);\n"
            "    const sel = e.target.closest('select[data-bind-value]');\n"
            "    if (sel) window.uiSetState(sel.dataset.bindValue, sel.selectedIndex);\n"
            "  });\n"
            "  _ssApplyState();\n"
            "  </script>"
        )

    html_text = "\n".join(
        [
            "<!doctype html>",
            html_open,
            "<head>",
            '  <meta charset="utf-8">',
            '  <meta name="viewport" content="width=device-width, initial-scale=1">',
            f"  <title>{title}</title>",
            '  <link rel="stylesheet" href="styles.css">',
            "</head>",
            "<body>",
            *sections,
            *overlay_sections,
            *runtime_scripts,
            "</body>",
            "</html>",
            "",
        ]
    )
    return EmitResult(
        files=(
            EmittedFile(path="index.html", content=html_text),
            EmittedFile(path="styles.css", content="\n".join(css_rules) + "\n"),
        ),
        diagnostics=(),
    )


__all__ = ["emit_html"]
