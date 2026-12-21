"""LVGL v9.6.1 metadata catalog.

The checked-in data in :mod:`._generated` is produced by
``tools/lvgl_catalog_gen.py`` from the vendored public headers. All catalog
consumers (validation, schema generation, emitter, docs) read these accessors
so there is a single source of truth.
"""

from __future__ import annotations

from typing import Any

from shapeshifter_py.catalog._generated import CATALOG_DATA

LVGL_VERSION: str = CATALOG_DATA["lvgl_version"]
SCHEMA_VERSION: str = CATALOG_DATA["schema_version"]
ENUMS: dict[str, dict[str, Any]] = CATALOG_DATA["enums"]
WIDGETS: dict[str, dict[str, Any]] = CATALOG_DATA["widgets"]
STYLE_PROPERTIES: dict[str, dict[str, Any]] = CATALOG_DATA["style_properties"]
STYLE_API: dict[str, dict[str, Any]] = CATALOG_DATA["style_api"]
BASE_FUNCTIONS: dict[str, dict[str, Any]] = CATALOG_DATA["base_functions"]
FLAGS: dict[str, Any] = CATALOG_DATA["flags"]
STATES: dict[str, Any] = CATALOG_DATA["states"]
PARTS: dict[str, Any] = CATALOG_DATA["parts"]
EVENTS: dict[str, Any] = CATALOG_DATA["events"]


def catalog_data() -> dict[str, Any]:
    """Return the raw generated catalog mapping."""
    return CATALOG_DATA


def widget_kinds() -> tuple[str, ...]:
    """Return all supported widget kinds in deterministic order."""
    return tuple(WIDGETS)


def get_widget(kind: str) -> dict[str, Any] | None:
    """Look up a widget catalog entry by kind."""
    return WIDGETS.get(kind)


def get_style_property(name: str) -> dict[str, Any] | None:
    """Look up a style property entry by canonical name."""
    return STYLE_PROPERTIES.get(name)


def enum_values(enum_name: str) -> dict[str, str]:
    """Return the snake_case value map for an enum, or an empty mapping."""
    enum = ENUMS.get(enum_name)
    if enum is None:
        return {}
    return dict(enum["values"])


def resolve_widget_property(kind: str, name: str) -> tuple[str, dict[str, Any] | None]:
    """Resolve a property name (including aliases) for a widget kind."""
    widget = WIDGETS.get(kind)
    if widget is None:
        return name, None
    properties = widget["properties"]
    if name in properties:
        return name, properties[name]
    aliases = widget.get("aliases", {})
    if name in aliases:
        canonical = aliases[name]
        return canonical, properties.get(canonical)
    return name, None
