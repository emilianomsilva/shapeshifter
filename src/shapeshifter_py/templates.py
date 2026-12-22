"""Helpers shared by parser/validation/emitters for dynamic templates."""

from __future__ import annotations

import re
from typing import Any

PLACEHOLDER_RE = re.compile(r"^\$\{([A-Za-z_][A-Za-z0-9_]*)\}$")
CONDITIONAL_PLACEHOLDER_RE = re.compile(
    r"^\$\{([A-Za-z_][A-Za-z0-9_]*):([A-Za-z_][A-Za-z0-9_]*)\}$"
)
PARAM_TYPES: tuple[str, ...] = ("string", "int", "float", "bool", "color")
PARAM_C_TYPES: dict[str, str] = {
    "string": "const char *",
    "int": "int32_t",
    "float": "float",
    "bool": "bool",
    "color": "uint32_t",
}


def parse_placeholder(value: Any) -> str | None:
    """Return the field name for an exact ``${field}`` placeholder, else None."""
    if not isinstance(value, str):
        return None
    match = PLACEHOLDER_RE.fullmatch(value)
    return match.group(1) if match else None


def parse_conditional_placeholder(value: Any) -> tuple[str, str] | None:
    """Return ``(field, target)`` for ``${field:flag_or_state}`` placeholders."""
    if not isinstance(value, str):
        return None
    match = CONDITIONAL_PLACEHOLDER_RE.fullmatch(value)
    if not match:
        return None
    return match.group(1), match.group(2)


def contains_placeholder_syntax(value: Any) -> bool:
    """Return True when a string contains the ``${`` placeholder marker."""
    return isinstance(value, str) and "${" in value


def placeholder_compatible(param_type: str, value_kind: str) -> bool:
    """Return whether a template parameter type can feed a LVGL value kind."""
    if param_type == "string":
        return value_kind in {"string", "asset", "enum"}
    if param_type == "int":
        return value_kind == "int"
    if param_type == "float":
        return value_kind in {"float", "precise", "int"}
    if param_type == "bool":
        return value_kind == "bool"
    if param_type == "color":
        return value_kind == "color"
    return False


__all__ = [
    "CONDITIONAL_PLACEHOLDER_RE",
    "PARAM_C_TYPES",
    "PARAM_TYPES",
    "PLACEHOLDER_RE",
    "contains_placeholder_syntax",
    "parse_conditional_placeholder",
    "parse_placeholder",
    "placeholder_compatible",
]
