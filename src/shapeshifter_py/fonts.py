"""Semantic font scale shared by validation, schema generation, and emitters."""

from __future__ import annotations

import re
from dataclasses import dataclass

_IDENTIFIER_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


@dataclass(frozen=True, slots=True)
class FontSpec:
    """Metadata for a semantic font token."""

    name: str
    px: int
    lvgl_symbol: str
    lvgl_guard: str
    css_family: str = "system-ui, -apple-system, sans-serif"


FONT_SCALE: dict[str, FontSpec] = {
    "xs": FontSpec("xs", 12, "lv_font_montserrat_12", "LV_FONT_MONTSERRAT_12"),
    "sm": FontSpec("sm", 14, "lv_font_montserrat_14", "LV_FONT_MONTSERRAT_14"),
    "md": FontSpec("md", 16, "lv_font_montserrat_16", "LV_FONT_MONTSERRAT_16"),
    "lg": FontSpec("lg", 18, "lv_font_montserrat_18", "LV_FONT_MONTSERRAT_18"),
    "xl": FontSpec("xl", 20, "lv_font_montserrat_20", "LV_FONT_MONTSERRAT_20"),
    "2xl": FontSpec("2xl", 24, "lv_font_montserrat_24", "LV_FONT_MONTSERRAT_24"),
    "3xl": FontSpec("3xl", 28, "lv_font_montserrat_28", "LV_FONT_MONTSERRAT_28"),
}


def resolve_font(value: object) -> tuple[str, FontSpec | str] | None:
    """Resolve a font name or ``&c_symbol`` reference.

    Returns ``("builtin", FontSpec)`` for semantic scale tokens,
    ``("extern", symbol_name)`` for ``&symbol`` C font references, or ``None``.
    """
    if not isinstance(value, str) or not value:
        return None
    if value in FONT_SCALE:
        return ("builtin", FONT_SCALE[value])
    if value.startswith("&"):
        symbol = value[1:]
        if _IDENTIFIER_RE.fullmatch(symbol):
            return ("extern", symbol)
    return None


__all__ = ["FONT_SCALE", "FontSpec", "resolve_font"]
