"""Generate ``schemas/ui_json_v1.schema.json`` from the IR and LVGL catalog."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from shapeshifter_py.catalog import (
    ENUMS,
    EVENTS,
    FLAGS,
    LVGL_VERSION,
    PARTS,
    SCHEMA_VERSION,
    STATES,
    STYLE_PROPERTIES,
    WIDGETS,
)
from shapeshifter_py.fonts import FONT_SCALE
from shapeshifter_py.gradients import GRAD_DIRS, GRAD_EXTENDS
from shapeshifter_py.icons import (
    ALL_ICON_NAMES,
    BUILTIN_ICON_SETS,
    FRAMEWORK_ICON_NAMES,
    FRAMEWORK_ICON_SETS,
    ICON_NAMES,
    ICON_SETS,
)
from shapeshifter_py.ir.models import UiDocument
from shapeshifter_py.motion import ANIM_PROPS, ANIM_TRIGGERS
from shapeshifter_py.transitions import EASINGS, TRANSITIONABLE_STYLE_PROPS

REPO_ROOT = Path(__file__).resolve().parents[1]
OUTPUT_PATH = REPO_ROOT / "schemas" / "ui_json_v1.schema.json"


def _value_type_schema(
    value_type: dict[str, Any], *, allow_size_expr: bool = False
) -> dict[str, Any]:
    kind = value_type["kind"]
    if kind == "int":
        int_schema: dict[str, Any] = {"type": "integer"}
        if "min" in value_type:
            int_schema["minimum"] = value_type["min"]
        if "max" in value_type:
            int_schema["maximum"] = value_type["max"]
        if allow_size_expr:
            return {
                "anyOf": [
                    int_schema,
                    {"type": "string", "pattern": r"^(?:content|(?:0|[1-9][0-9]?|100)%)$"},
                ]
            }
        return int_schema
    if kind in {"precise", "float"}:
        return {"type": "number"}
    if kind == "bool":
        return {"type": "boolean"}
    if kind == "string":
        return {"type": "string"}
    if kind == "asset":
        return {"type": "string", "minLength": 1}
    if kind == "color":
        return {"type": "string", "pattern": r"^#[0-9A-Fa-f]{6}$"}
    if kind == "node_ref":
        return {"type": "string", "minLength": 1}
    if kind == "enum":
        enum_name = str(value_type["enum"])
        values = sorted(ENUMS.get(enum_name, {}).get("values", {}))
        single = {"type": "string", "enum": values}
        return {
            "anyOf": [
                single,
                {"type": "array", "minItems": 1, "items": single},
            ]
        }
    return {}


_PLACEHOLDER_SCHEMA = {
    "type": "string",
    "pattern": r"^\$\{[A-Za-z_][A-Za-z0-9_]*\}$",
}
_CONDITIONAL_PLACEHOLDER_SCHEMA = {
    "type": "string",
    "pattern": r"^\$\{[A-Za-z_][A-Za-z0-9_]*:[A-Za-z_][A-Za-z0-9_]*\}$",
}


def _spec_schema(spec: dict[str, Any], *, allow_size_expr: bool = False) -> dict[str, Any]:
    classification = spec.get("classification")
    params = spec.get("params", [])
    if classification == "property" and len(params) == 1:
        value_schema = _value_type_schema(params[0]["value_type"], allow_size_expr=allow_size_expr)
        return {"anyOf": [value_schema, _PLACEHOLDER_SCHEMA]}
    if classification == "composite":
        props: dict[str, Any] = {}
        required: list[str] = []
        for param in params:
            name = str(param["name"])
            param_size = allow_size_expr and name in {
                "width",
                "height",
                "min_width",
                "max_width",
                "min_height",
                "max_height",
            }
            props[name] = _value_type_schema(param["value_type"], allow_size_expr=param_size)
            required.append(name)
        return {
            "type": "object",
            "additionalProperties": False,
            "properties": props,
            "required": required,
        }
    return {}


def build_schema() -> dict[str, Any]:
    """Return the static JSON Schema dictionary for UI documents v1.0.0."""
    schema: dict[str, Any] = UiDocument.model_json_schema()
    schema["$schema"] = "https://json-schema.org/draft/2020-12/schema"
    schema["$id"] = "https://shapeshifter.local/schemas/ui_json_v1.schema.json"
    schema["title"] = f"Shapeshifter UI Document v{SCHEMA_VERSION} (LVGL v{LVGL_VERSION})"

    # Enrich top-level version const, icon set enum, imports, and themes.
    schema["properties"]["version"] = {"const": SCHEMA_VERSION}
    schema["properties"]["icon_set"] = {"type": "string", "enum": sorted(ICON_SETS)}
    schema["properties"]["imports"] = {
        "type": "array",
        "items": {"type": "string", "minLength": 1},
        "description": "Relative JSON files merged before parsing (resolved at the CLI edge).",
    }
    schema["properties"]["event_dispatch"] = {
        "anyOf": [
            {"type": "string", "pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
            {"type": "null"},
        ],
        "description": (
            "Optional C dispatcher function (char *handler, lv_event_t *e) used to emit "
            "generated event-handler definitions instead of requiring one C function per handler."
        ),
    }
    schema["properties"]["theme"] = {
        "anyOf": [
            {"type": "string", "pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
            {"type": "null"},
        ],
        "description": "Active named theme key from `themes`.",
    }
    schema["properties"]["themes"] = {
        "type": "object",
        "propertyNames": {"pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
        "additionalProperties": {"type": "object"},
        "description": "Named pure-JSON token palettes selectable via `theme` or `--theme`.",
    }
    schema["properties"]["state"] = {
        "type": "object",
        "propertyNames": {"pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
        "additionalProperties": {"$ref": "#/$defs/UiStateVar"},
        "description": "Typed reactive state subjects mapped to LVGL lv_subject_t.",
    }
    schema["properties"]["assets"] = {
        "type": "object",
        "propertyNames": {"pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
        "additionalProperties": {"$ref": "#/$defs/UiAssetDef"},
        "description": (
            "Declared PNG/BMP image assets packed into ui_assets.{h,c} and HTML data URIs."
        ),
    }
    schema["properties"]["fonts"] = {
        "type": "object",
        "propertyNames": {"pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
        "additionalProperties": {"$ref": "#/$defs/UiFontDef"},
        "description": (
            "Declared TrueType (.ttf) fonts packed into ui_fonts.{h,c} (LV_USE_TINY_TTF) "
            "and HTML @font-face data URIs."
        ),
    }

    defs = schema.setdefault("$defs", {})
    # Style properties derived from the catalog (plus typed text_font scale / extern ref).
    style_props: dict[str, Any] = {}
    for prop_name in sorted(STYLE_PROPERTIES):
        if prop_name == "text_font":
            style_props[prop_name] = {
                "anyOf": [
                    {"type": "string", "enum": sorted(FONT_SCALE)},
                    {"type": "string", "pattern": r"^&[A-Za-z_][A-Za-z0-9_]*$"},
                ]
            }
            continue
        if prop_name == "transition":
            style_props[prop_name] = {
                "type": "object",
                "additionalProperties": False,
                "required": ["props", "duration_ms"],
                "properties": {
                    "props": {
                        "type": "array",
                        "minItems": 1,
                        "items": {"type": "string", "enum": sorted(TRANSITIONABLE_STYLE_PROPS)},
                    },
                    "duration_ms": {"type": "integer", "minimum": 0},
                    "delay_ms": {"type": "integer", "minimum": 0},
                    "easing": {"type": "string", "enum": sorted(EASINGS)},
                },
            }
            continue
        if prop_name == "bg_grad":
            style_props[prop_name] = {
                "type": "object",
                "additionalProperties": False,
                "required": ["dir", "stops"],
                "properties": {
                    "dir": {"type": "string", "enum": list(GRAD_DIRS)},
                    "extend": {"type": "string", "enum": sorted(GRAD_EXTENDS)},
                    "from_x": {"type": "integer"},
                    "from_y": {"type": "integer"},
                    "to_x": {"type": "integer"},
                    "to_y": {"type": "integer"},
                    "start_angle": {"type": "integer"},
                    "end_angle": {"type": "integer"},
                    "stops": {
                        "type": "array",
                        "minItems": 2,
                        "items": {
                            "type": "object",
                            "additionalProperties": False,
                            "required": ["color"],
                            "properties": {
                                "color": {"type": "string", "pattern": r"^#[0-9A-Fa-f]{6}$"},
                                "frac": {"type": "integer", "minimum": 0, "maximum": 255},
                                "opa": {"type": "integer", "minimum": 0, "maximum": 255},
                            },
                        },
                    },
                },
            }
            continue
        if prop_name == "image_colorkey":
            style_props[prop_name] = {
                "type": "object",
                "additionalProperties": False,
                "required": ["low", "high"],
                "properties": {
                    "low": {"type": "string", "pattern": r"^#[0-9A-Fa-f]{6}$"},
                    "high": {"type": "string", "pattern": r"^#[0-9A-Fa-f]{6}$"},
                },
            }
            continue
        if prop_name == "color_filter_dsc":
            style_props[prop_name] = {
                "type": "string",
                "pattern": r"^&?[A-Za-z_][A-Za-z0-9_]*$",
            }
            continue
        if prop_name == "bitmap_mask_src":
            style_props[prop_name] = {
                "type": "string",
                "pattern": r"^&[A-Za-z_][A-Za-z0-9_]*$",
            }
            continue
        if prop_name == "anim":
            style_props[prop_name] = {
                "type": "object",
                "additionalProperties": False,
                "required": ["duration_ms"],
                "properties": {
                    "duration_ms": {"type": "integer", "minimum": 0},
                    "delay_ms": {"type": "integer", "minimum": 0},
                    "repeat_count": {"type": "integer", "minimum": 0},
                    "reverse_duration_ms": {"type": "integer", "minimum": 0},
                    "easing": {
                        "anyOf": [
                            {"type": "string", "enum": sorted(EASINGS)},
                            {
                                "type": "string",
                                "pattern": (
                                    r"^cubic-bezier\(\s*[+-]?\d+(?:\.\d+)?\s*,"
                                    r"\s*[+-]?\d+(?:\.\d+)?\s*,"
                                    r"\s*[+-]?\d+(?:\.\d+)?\s*,"
                                    r"\s*[+-]?\d+(?:\.\d+)?\s*\)$"
                                ),
                            },
                        ]
                    },
                },
            }
            continue
        spec = STYLE_PROPERTIES[prop_name]
        if spec.get("classification") == "unsupported":
            continue
        allow_size = bool(spec.get("accepts_size_expr", False)) or spec.get("name") == "size"
        style_props[prop_name] = _spec_schema(spec, allow_size_expr=allow_size)
    defs["StyleProperties"] = {
        "type": "object",
        "additionalProperties": False,
        "properties": style_props,
    }
    schema["properties"]["style_classes"] = {
        "type": "object",
        "additionalProperties": {
            "type": "object",
            "propertyNames": {"enum": sorted(PARTS["values"])},
            "additionalProperties": {
                "type": "object",
                "additionalProperties": {"$ref": "#/$defs/StyleProperties"},
            },
        },
    }

    # Widget property schemas derived from the catalog.
    widget_defs: dict[str, Any] = {}
    for kind in sorted(WIDGETS):
        widget = WIDGETS[kind]
        props: dict[str, Any] = {}
        for prop_name in sorted(widget["properties"]):
            spec = widget["properties"][prop_name]
            if spec.get("classification") == "unsupported":
                continue
            props[prop_name] = _spec_schema(spec)
        for alias_name, canonical in sorted(widget.get("aliases", {}).items()):
            if canonical in props:
                props[alias_name] = props[canonical]
        widget_defs[kind] = {
            "type": "object",
            "additionalProperties": False,
            "properties": props,
        }
    defs["WidgetProperties"] = widget_defs

    # Enrich UiAssetDef with allowed LVGL packed color formats.
    asset_schema = defs.get("UiAssetDef")
    if isinstance(asset_schema, dict):
        asset_schema.get("properties", {})["format"] = {
            "type": "string",
            "enum": ["argb8888", "rgb565"],
        }

    # Enrich UiFontDef with positive pixel size constraint.
    font_schema = defs.get("UiFontDef")
    if isinstance(font_schema, dict):
        font_schema.get("properties", {})["size"] = {
            "type": "integer",
            "minimum": 1,
        }

    # Enrich UiStateVar with allowed type enum and positive buffer_size.
    sv_schema = defs.get("UiStateVar")
    if isinstance(sv_schema, dict):
        sv_props = sv_schema.get("properties", {})
        sv_props["type"] = {
            "type": "string",
            "enum": ["int", "float", "string", "bool", "color", "pointer"],
        }
        sv_props["buffer_size"] = {"type": "integer", "minimum": 1}

    # Enrich UiAnimation with trigger, prop, and easing enums/bezier.
    anim_schema = defs.get("UiAnimation")
    if isinstance(anim_schema, dict):
        ap = anim_schema.get("properties", {})
        ap["trigger"] = {"type": "string", "enum": list(ANIM_TRIGGERS)}
        ap["prop"] = {"type": "string", "enum": list(ANIM_PROPS)}
        ap["easing"] = {
            "anyOf": [
                {"type": "string", "enum": sorted(EASINGS)},
                {
                    "type": "string",
                    "pattern": (
                        r"^cubic-bezier\(\s*[+-]?\d+(?:\.\d+)?\s*,"
                        r"\s*[+-]?\d+(?:\.\d+)?\s*,"
                        r"\s*[+-]?\d+(?:\.\d+)?\s*,"
                        r"\s*[+-]?\d+(?:\.\d+)?\s*\)$"
                    ),
                },
            ]
        }
        for k in ("duration_ms", "delay_ms", "repeat_count", "reverse_duration_ms"):
            ap[k] = {"type": "integer", "minimum": 0}

    # Enrich UiTemplateParam with the supported runtime value types.
    tp_schema = defs.get("UiTemplateParam")
    if isinstance(tp_schema, dict):
        tp_schema.get("properties", {})["type"] = {
            "type": "string",
            "enum": ["string", "int", "float", "bool", "color"],
        }

    # Enrich UiScreenTransition with catalog screen-load animation enum.
    st_schema = defs.get("UiScreenTransition")
    if isinstance(st_schema, dict):
        st_props = st_schema.get("properties", {})
        st_props["type"] = {
            "type": "string",
            "enum": sorted(ENUMS["lv_screen_load_anim_t"]["values"]),
        }
        st_props["duration_ms"] = {"type": "integer", "minimum": 0}
        st_props["delay_ms"] = {"type": "integer", "minimum": 0}

    # Enrich UiNode discriminator fields with catalog enumerations.
    node_schema = defs.get("UiNode")
    if isinstance(node_schema, dict):
        nd_props = node_schema.get("properties", {})
        if "data" in nd_props:
            nd_props["data"] = {
                "anyOf": [
                    {"type": "object"},
                    {"type": "null"},
                ],
                "description": (
                    "Structured composite widget payload for animimg, buttonmatrix, calendar, "
                    "canvas, chart, dropdown, file_explorer, gltf, ime_pinyin, keyboard, line, "
                    "list, lottie, menu, msgbox, scale, spangroup, table, tabview, tileview, "
                    "or win."
                ),
            }
    if isinstance(node_schema, dict):
        node_props = node_schema.get("properties", {})
        if "id" in node_props:
            node_props["id"] = {"type": "string", "minLength": 1}
        # Input JSON may omit id (normalized to deterministic auto IDs).
        if "required" in node_schema and "id" in node_schema["required"]:
            node_schema["required"] = [r for r in node_schema["required"] if r != "id"]
        node_props["kind"] = {"type": "string", "enum": sorted(WIDGETS)}
        node_props["icon"] = {
            "anyOf": [
                {"type": "string", "enum": sorted(ALL_ICON_NAMES)},
                {
                    "type": "string",
                    "enum": sorted(
                        {
                            *(f"{s}:{n}" for s in BUILTIN_ICON_SETS for n in ICON_NAMES),
                            *(
                                f"{s}:{n}"
                                for s in FRAMEWORK_ICON_SETS
                                for n in FRAMEWORK_ICON_NAMES
                            ),
                        }
                    ),
                },
                _PLACEHOLDER_SCHEMA,
            ]
        }
        node_props["icon_color"] = {
            "anyOf": [
                {"type": "string", "pattern": r"^#[0-9A-Fa-f]{6}$"},
                {"type": "null"},
            ]
        }
        node_props["flags"] = {
            "type": "array",
            "items": {
                "anyOf": [
                    {"type": "string", "enum": sorted(FLAGS["values"])},
                    _CONDITIONAL_PLACEHOLDER_SCHEMA,
                ]
            },
        }
        node_props["states"] = {
            "type": "array",
            "items": {
                "anyOf": [
                    {"type": "string", "enum": sorted(STATES["values"])},
                    _CONDITIONAL_PLACEHOLDER_SCHEMA,
                ]
            },
        }
        node_props["events"] = {
            "type": "object",
            "propertyNames": {"enum": sorted(EVENTS["values"])},
            "additionalProperties": {"type": "string", "pattern": r"^[A-Za-z_][A-Za-z0-9_]*$"},
        }
        node_props["styles"] = {
            "type": "object",
            "propertyNames": {"enum": sorted(PARTS["values"])},
            "additionalProperties": {
                "type": "object",
                "additionalProperties": {"$ref": "#/$defs/StyleProperties"},
            },
        }
        node_schema["allOf"] = [
            {
                "if": {"properties": {"kind": {"const": kind}}, "required": ["kind"]},
                "then": {
                    "properties": {"properties": {"$ref": f"#/$defs/WidgetProperties/{kind}"}}
                },
            }
            for kind in sorted(WIDGETS)
        ]

    return schema


def main() -> None:
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    rendered = json.dumps(build_schema(), indent=2, sort_keys=True) + "\n"
    OUTPUT_PATH.write_text(rendered, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
