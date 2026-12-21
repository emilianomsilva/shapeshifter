"""Validators and descriptors for the 4 remaining LVGL v9.6.1 style properties.

Covers ``image_colorkey``, ``color_filter_dsc``, ``anim``, and
``bitmap_mask_src``. Pure and I/O-free; consumed by semantic validation,
JSON Schema generation, and emitters.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Any

from shapeshifter_py.transitions import parse_easing

_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_ASSET_REF_RE = re.compile(r"^&([A-Za-z_][A-Za-z0-9_]*)$")

EXTRA_STYLE_PROPS: frozenset[str] = frozenset(
    {
        "anim",
        "bitmap_mask_src",
        "color_filter_dsc",
        "image_colorkey",
    }
)


@dataclass(frozen=True, slots=True)
class ColorKeySpec:
    """Normalized ``image_colorkey`` transparency range ``[low, high]``."""

    low: str
    high: str


@dataclass(frozen=True, slots=True)
class StyleAnimSpec:
    """Normalized ``anim`` style descriptor mapped to ``static lv_anim_t``."""

    duration_ms: int
    delay_ms: int = 0
    repeat_count: int = 1
    reverse_duration_ms: int = 0
    easing: str = "ease_out"


def parse_colorkey_spec(value: Any) -> tuple[ColorKeySpec | None, str | None]:
    """Validate an ``image_colorkey`` object ``{low, high}``."""
    if not isinstance(value, dict):
        return None, "image_colorkey must be an object with 'low' and 'high' hex colors"
    extra = sorted(set(value) - {"low", "high"})
    if extra:
        return None, f"unknown image_colorkey field(s): {', '.join(extra)}"
    low = value.get("low")
    high = value.get("high")
    if not isinstance(low, str) or not _COLOR_RE.fullmatch(low):
        return None, "image_colorkey.low must be a '#rrggbb' hex string"
    if not isinstance(high, str) or not _COLOR_RE.fullmatch(high):
        return None, "image_colorkey.high must be a '#rrggbb' hex string"
    return ColorKeySpec(low=low.upper(), high=high.upper()), None


def parse_color_filter_ref(value: Any) -> tuple[str | None, str | None]:
    """Validate a ``color_filter_dsc`` external C callback symbol reference."""
    if not isinstance(value, str):
        return None, "color_filter_dsc must be a C callback identifier string"
    sym = value[1:] if value.startswith("&") else value
    if not _IDENT_RE.fullmatch(sym):
        return None, f"invalid color_filter_dsc symbol '{value}'; expected C identifier"
    return sym, None


def parse_bitmap_mask_ref(value: Any) -> tuple[str | None, str | None]:
    """Validate a ``bitmap_mask_src`` asset symbol reference (``&symbol``)."""
    if not isinstance(value, str):
        return None, "bitmap_mask_src must be an asset symbol string like '&mask_img'"
    match = _ASSET_REF_RE.fullmatch(value)
    if not match:
        return None, f"invalid bitmap_mask_src '{value}'; expected '&c_symbol'"
    return match.group(1), None


def parse_style_anim_spec(value: Any) -> tuple[StyleAnimSpec | None, str | None]:
    """Validate a style ``anim`` descriptor object."""
    if not isinstance(value, dict):
        return None, "style anim must be a JSON object"
    allowed = {"duration_ms", "delay_ms", "repeat_count", "reverse_duration_ms", "easing"}
    extra = sorted(set(value) - allowed)
    if extra:
        return None, f"unknown style anim field(s): {', '.join(extra)}"
    duration_ms = value.get("duration_ms")
    if type(duration_ms) is not int or duration_ms < 0:
        return None, "style anim.duration_ms must be a non-negative integer"
    delay_ms = value.get("delay_ms", 0)
    if type(delay_ms) is not int or delay_ms < 0:
        return None, "style anim.delay_ms must be a non-negative integer"
    repeat_count = value.get("repeat_count", 1)
    if type(repeat_count) is not int or repeat_count < 0:
        return None, "style anim.repeat_count must be a non-negative integer"
    reverse_duration_ms = value.get("reverse_duration_ms", 0)
    if type(reverse_duration_ms) is not int or reverse_duration_ms < 0:
        return None, "style anim.reverse_duration_ms must be a non-negative integer"
    easing = value.get("easing", "ease_out")
    if not isinstance(easing, str) or parse_easing(easing, allow_cubic_bezier=True) is None:
        return None, f"invalid style anim.easing '{easing}'"
    return (
        StyleAnimSpec(
            duration_ms=duration_ms,
            delay_ms=delay_ms,
            repeat_count=repeat_count,
            reverse_duration_ms=reverse_duration_ms,
            easing=easing,
        ),
        None,
    )


__all__ = [
    "EXTRA_STYLE_PROPS",
    "ColorKeySpec",
    "StyleAnimSpec",
    "parse_bitmap_mask_ref",
    "parse_color_filter_ref",
    "parse_colorkey_spec",
    "parse_style_anim_spec",
]
