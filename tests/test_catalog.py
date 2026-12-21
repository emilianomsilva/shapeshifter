"""Catalog metadata and LVGL v9.6.1 header coverage tests."""

from __future__ import annotations

import re
from pathlib import Path

from shapeshifter_py.catalog import (
    BASE_FUNCTIONS,
    ENUMS,
    EVENTS,
    FLAGS,
    LVGL_VERSION,
    PARTS,
    SCHEMA_VERSION,
    STATES,
    STYLE_API,
    STYLE_PROPERTIES,
    WIDGETS,
    catalog_data,
    enum_values,
    get_style_property,
    get_widget,
    resolve_widget_property,
    widget_kinds,
)

_LVGL_INCLUDE = Path(__file__).resolve().parents[1] / "vendor" / "lvgl" / "include" / "lvgl"
_CREATOR_RE = re.compile(r"\blv_obj_t\s*\*\s*(lv_[a-z0-9_]+_create(?:_from_file)?)\s*\(")
_SUB_OBJECT_CREATORS = frozenset(
    {
        "lv_menu_cont_create",
        "lv_menu_page_create",
        "lv_menu_section_create",
        "lv_menu_separator_create",
    }
)


def test_catalog_versions_and_accessors() -> None:
    assert LVGL_VERSION == "9.6.1"
    assert SCHEMA_VERSION == "1.0.0"
    assert catalog_data()["lvgl_version"] == "9.6.1"
    kinds = widget_kinds()
    assert kinds == tuple(WIDGETS)
    assert "obj" in kinds
    assert "slider" in kinds
    assert "lottie" in kinds
    assert "3dtexture" in kinds
    assert get_widget("slider") is WIDGETS["slider"]
    assert get_widget("nonexistent") is None
    assert get_style_property("bg_color") is STYLE_PROPERTIES["bg_color"]
    assert get_style_property("nonexistent") is None
    assert enum_values("lv_align_t")["center"] == "LV_ALIGN_CENTER"
    assert enum_values("nonexistent") == {}
    assert BASE_FUNCTIONS
    assert STYLE_API
    assert ENUMS
    assert FLAGS["values"]
    assert STATES["values"]
    assert PARTS["values"]
    assert EVENTS["values"]


def test_resolve_widget_property_handles_aliases() -> None:
    canonical, spec = resolve_widget_property("slider", "min")
    assert canonical == "min_value"
    assert spec is not None
    assert spec["setter"] == "lv_slider_set_min_value"

    canonical_direct, spec_direct = resolve_widget_property("slider", "value")
    assert canonical_direct == "value"
    assert spec_direct is not None

    assert resolve_widget_property("slider", "missing") == ("missing", None)
    assert resolve_widget_property("missing_widget", "x") == ("x", None)


def test_catalog_covers_public_lvgl_widget_creators() -> None:
    assert _LVGL_INCLUDE.is_dir(), "vendor/lvgl headers must be present"
    header_creators: set[str] = set()
    for header in sorted((_LVGL_INCLUDE / "widgets").glob("*.h")):
        text = header.read_text(encoding="utf-8", errors="ignore")
        for match in _CREATOR_RE.finditer(text):
            header_creators.add(match.group(1))
    catalog_creators = {entry["creator"]["function"] for entry in WIDGETS.values()}
    missing = sorted(header_creators - catalog_creators - _SUB_OBJECT_CREATORS)
    assert missing == [], f"public LVGL widget creators missing from catalog: {missing}"


def test_catalog_covers_style_gen_setters() -> None:
    style_gen = _LVGL_INCLUDE / "core" / "lv_obj_style_gen.h"
    assert style_gen.is_file()
    text = style_gen.read_text(encoding="utf-8", errors="ignore")
    header_setters = set(re.findall(r"\b(lv_obj_set_style_[a-z0-9_]+)\s*\(", text))
    catalog_setters = {spec["setter"] for spec in STYLE_PROPERTIES.values()}
    assert sorted(header_setters - catalog_setters) == []


def test_catalog_widget_creators_exist_in_vendored_headers() -> None:
    all_header_text = "\n".join(
        path.read_text(encoding="utf-8", errors="ignore")
        for path in sorted(_LVGL_INCLUDE.rglob("*.h"))
    )
    missing: list[str] = []
    for kind, widget in sorted(WIDGETS.items()):
        creator = widget["creator"]["function"]
        if not re.search(rf"\b{re.escape(creator)}\s*\(", all_header_text):
            missing.append(f"{kind}:{creator}")
    assert missing == []


def test_generated_json_schema_is_up_to_date() -> None:
    import json
    import sys

    tools_dir = str(Path(__file__).resolve().parents[1] / "tools")
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)
    import schema_gen

    schema_path = Path(__file__).resolve().parents[1] / "schemas" / "ui_json_v1.schema.json"
    assert schema_path.is_file(), "schemas/ui_json_v1.schema.json must exist"
    expected = json.dumps(schema_gen.build_schema(), indent=2, sort_keys=True) + "\n"
    assert schema_path.read_text(encoding="utf-8") == expected


def test_hex_bitmask_enums_are_flagged_accurately() -> None:
    for enum_name in ("lv_border_side_t", "lv_buttonmatrix_ctrl_t", "lv_text_decor_t"):
        assert ENUMS[enum_name]["bitmask"] is True, enum_name
