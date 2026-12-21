"""Shared declarative transition constants and validators.

Single source of truth consumed by semantic validation, JSON Schema generation,
and both LVGL v9.6.1 C and HTML5/CSS3 emitters. Pure and I/O-free.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Any

from shapeshifter_py.catalog import STYLE_PROPERTIES

EASINGS: dict[str, tuple[str, str]] = {
    "linear": ("lv_anim_path_linear", "linear"),
    "ease_in": ("lv_anim_path_ease_in", "ease-in"),
    "ease_out": ("lv_anim_path_ease_out", "ease-out"),
    "ease_in_out": ("lv_anim_path_ease_in_out", "ease-in-out"),
    "overshoot": ("lv_anim_path_overshoot", "cubic-bezier(0.34, 1.56, 0.64, 1)"),
    "bounce": ("lv_anim_path_bounce", "cubic-bezier(0.68, -0.55, 0.27, 1.55)"),
    "step": ("lv_anim_path_step", "steps(1, end)"),
}

_BEZIER_RE = re.compile(
    r"^cubic-bezier\(\s*([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)\s*,"
    r"\s*([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)\s*\)$"
)


def parse_easing(
    easing: str,
    *,
    allow_cubic_bezier: bool = True,
) -> tuple[str, tuple[float, float, float, float] | None, str] | None:
    """Resolve an easing name or ``cubic-bezier(x1, y1, x2, y2)`` expression.

    Returns ``(lvgl_path_cb, bezier_params_or_none, css_easing)`` or ``None``.
    """
    named = EASINGS.get(easing)
    if named is not None:
        return named[0], None, named[1]
    if not allow_cubic_bezier:
        return None
    match = _BEZIER_RE.fullmatch(easing.strip())
    if not match:
        return None
    coords = tuple(float(match.group(i)) for i in range(1, 5))
    if not all(math.isfinite(c) for c in coords):
        return None
    x1, y1, x2, y2 = coords
    if not (0.0 <= x1 <= 1.0 and 0.0 <= x2 <= 1.0):
        return None
    css_val = f"cubic-bezier({x1:g}, {y1:g}, {x2:g}, {y2:g})"
    return "lv_anim_path_custom_bezier3", (x1, y1, x2, y2), css_val


_NON_TRANSITIONABLE_PROPS = frozenset({"transition", "enabled"})

_SHORTHAND_LVGL_STYLE_PROPS: dict[str, tuple[str, ...]] = {
    "pad_all": (
        "LV_STYLE_PAD_TOP",
        "LV_STYLE_PAD_BOTTOM",
        "LV_STYLE_PAD_LEFT",
        "LV_STYLE_PAD_RIGHT",
    ),
    "pad_hor": ("LV_STYLE_PAD_LEFT", "LV_STYLE_PAD_RIGHT"),
    "pad_ver": ("LV_STYLE_PAD_TOP", "LV_STYLE_PAD_BOTTOM"),
    "pad_gap": ("LV_STYLE_PAD_ROW", "LV_STYLE_PAD_COLUMN"),
    "margin_all": (
        "LV_STYLE_MARGIN_TOP",
        "LV_STYLE_MARGIN_BOTTOM",
        "LV_STYLE_MARGIN_LEFT",
        "LV_STYLE_MARGIN_RIGHT",
    ),
    "margin_hor": ("LV_STYLE_MARGIN_LEFT", "LV_STYLE_MARGIN_RIGHT"),
    "margin_ver": ("LV_STYLE_MARGIN_TOP", "LV_STYLE_MARGIN_BOTTOM"),
    "size": ("LV_STYLE_WIDTH", "LV_STYLE_HEIGHT"),
    "transform_scale": ("LV_STYLE_TRANSFORM_SCALE_X", "LV_STYLE_TRANSFORM_SCALE_Y"),
}

_CSS_PROP_MAP: dict[str, tuple[str, ...]] = {
    "bg_color": ("background-color",),
    "bg_opa": ("background-color", "opacity"),
    "opa": ("opacity",),
    "opa_layered": ("opacity",),
    "text_color": ("color",),
    "text_opa": ("color",),
    "text_letter_space": ("letter-spacing",),
    "text_line_space": ("line-height",),
    "border_color": ("border-color",),
    "border_opa": ("border-color",),
    "border_width": ("border-width",),
    "outline_color": ("outline-color",),
    "outline_opa": ("outline-color",),
    "outline_width": ("outline-width",),
    "outline_pad": ("outline-offset",),
    "radius": ("border-radius",),
    "shadow_width": ("box-shadow",),
    "shadow_opa": ("box-shadow",),
    "shadow_color": ("box-shadow",),
    "shadow_offset_x": ("box-shadow",),
    "shadow_offset_y": ("box-shadow",),
    "shadow_spread": ("box-shadow",),
    "pad_all": ("padding",),
    "pad_hor": ("padding-left", "padding-right"),
    "pad_ver": ("padding-top", "padding-bottom"),
    "pad_top": ("padding-top",),
    "pad_bottom": ("padding-bottom",),
    "pad_left": ("padding-left",),
    "pad_right": ("padding-right",),
    "pad_row": ("row-gap",),
    "pad_column": ("column-gap",),
    "pad_gap": ("gap",),
    "margin_all": ("margin",),
    "margin_hor": ("margin-left", "margin-right"),
    "margin_ver": ("margin-top", "margin-bottom"),
    "margin_top": ("margin-top",),
    "margin_bottom": ("margin-bottom",),
    "margin_left": ("margin-left",),
    "margin_right": ("margin-right",),
    "width": ("width",),
    "height": ("height",),
    "min_width": ("min-width",),
    "max_width": ("max-width",),
    "min_height": ("min-height",),
    "max_height": ("max-height",),
    "size": ("width", "height"),
    "translate_x": ("transform",),
    "translate_y": ("transform",),
    "transform_scale": ("transform",),
    "transform_scale_x": ("transform",),
    "transform_scale_y": ("transform",),
    "transform_rotation": ("transform",),
    "transform_skew_x": ("transform",),
    "transform_skew_y": ("transform",),
}

TRANSITIONABLE_STYLE_PROPS: frozenset[str] = frozenset(
    name for name in STYLE_PROPERTIES if name not in _NON_TRANSITIONABLE_PROPS
)


@dataclass(frozen=True, slots=True)
class TransitionSpec:
    """Validated declarative style transition descriptor."""

    props: tuple[str, ...]
    duration_ms: int
    delay_ms: int = 0
    easing: str = "ease_out"


def lvgl_style_prop_consts(props: tuple[str, ...]) -> tuple[str, ...]:
    """Expand style property names into unique ordered ``LV_STYLE_*`` constants."""
    seen: set[str] = set()
    out: list[str] = []
    for prop in props:
        consts = _SHORTHAND_LVGL_STYLE_PROPS.get(prop)
        if consts is None:
            consts = (f"LV_STYLE_{prop.upper()}",)
        for const in consts:
            if const not in seen:
                seen.add(const)
                out.append(const)
    return tuple(out)


def css_transition_value(spec: TransitionSpec) -> str:
    """Format a :class:`TransitionSpec` as a CSS ``transition`` property value."""
    _lvgl_cb, css_easing = EASINGS[spec.easing]
    seen: set[str] = set()
    css_props: list[str] = []
    for prop in spec.props:
        mapped = _CSS_PROP_MAP.get(prop, (prop.replace("_", "-"),))
        for css_prop in mapped:
            if css_prop not in seen:
                seen.add(css_prop)
                css_props.append(css_prop)
    parts = [
        f"{css_prop} {spec.duration_ms}ms {css_easing}"
        + (f" {spec.delay_ms}ms" if spec.delay_ms else "")
        for css_prop in css_props
    ]
    return ", ".join(parts)


def parse_transition_spec(value: Any) -> tuple[TransitionSpec | None, str | None]:
    """Validate a raw JSON ``transition`` object.

    Returns ``(spec, None)`` on success or ``(None, error_message)`` on failure.
    """
    if not isinstance(value, dict):
        return None, "transition must be an object with 'props' and 'duration_ms'"
    allowed = {"props", "duration_ms", "delay_ms", "easing"}
    unknown = sorted(set(value) - allowed)
    if unknown:
        return None, f"unknown transition field(s): {', '.join(unknown)}"
    raw_props = value.get("props")
    if not isinstance(raw_props, list) or not raw_props:
        return None, "transition.props must be a non-empty list of style property names"
    props: list[str] = []
    for item in raw_props:
        if not isinstance(item, str) or item not in TRANSITIONABLE_STYLE_PROPS:
            return (
                None,
                f"invalid or non-transitionable style property {item!r} in transition.props",
            )
        props.append(item)
    duration = value.get("duration_ms")
    if type(duration) is not int or duration < 0:
        return None, "transition.duration_ms must be a non-negative integer"
    delay = value.get("delay_ms", 0)
    if type(delay) is not int or delay < 0:
        return None, "transition.delay_ms must be a non-negative integer"
    easing = value.get("easing", "ease_out")
    if not isinstance(easing, str) or easing not in EASINGS:
        valid = ", ".join(sorted(EASINGS))
        return None, f"invalid transition.easing {easing!r}; expected one of {valid}"
    return (
        TransitionSpec(
            props=tuple(props),
            duration_ms=duration,
            delay_ms=delay,
            easing=easing,
        ),
        None,
    )


__all__ = [
    "EASINGS",
    "TRANSITIONABLE_STYLE_PROPS",
    "TransitionSpec",
    "css_transition_value",
    "lvgl_style_prop_consts",
    "parse_easing",
    "parse_transition_spec",
]
