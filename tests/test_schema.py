"""Validate ``schemas/ui_json_v1.schema.json`` against valid and invalid fixtures."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import pytest

from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data
from shapeshifter_py.validation import validate_document

_SCHEMA_PATH = Path(__file__).resolve().parents[1] / "schemas" / "ui_json_v1.schema.json"


def _load_schema() -> dict[str, Any]:
    data = json.loads(_SCHEMA_PATH.read_text(encoding="utf-8"))
    assert isinstance(data, dict)
    return data


def _resolve_ref(ref: str, root: dict[str, Any]) -> dict[str, Any]:
    assert ref.startswith("#/"), f"unsupported $ref: {ref}"
    node: Any = root
    for part in ref[2:].split("/"):
        node = node[part]
    assert isinstance(node, dict)
    return node


def _is_int(value: Any) -> bool:
    return type(value) is int


def _validate(
    value: Any, schema: dict[str, Any], root: dict[str, Any], path: str = "$"
) -> list[str]:
    if "$ref" in schema:
        target = _resolve_ref(schema["$ref"], root)
        return _validate(value, target, root, path)

    errors: list[str] = []
    if "const" in schema and (value != schema["const"] or type(value) is not type(schema["const"])):
        return [f"{path}: expected const {schema['const']!r}, got {value!r}"]
    if "enum" in schema and not any(
        value == opt and type(value) is type(opt) for opt in schema["enum"]
    ):
        return [f"{path}: value {value!r} not in enum"]

    expected_type = schema.get("type")
    if expected_type is not None:
        ok = (
            (expected_type == "object" and isinstance(value, dict))
            or (expected_type == "array" and isinstance(value, list))
            or (expected_type == "string" and isinstance(value, str))
            or (expected_type == "boolean" and type(value) is bool)
            or (expected_type == "integer" and _is_int(value))
            or (expected_type == "number" and type(value) in (int, float))
            or (expected_type == "null" and value is None)
        )
        if not ok:
            return [f"{path}: expected {expected_type}, got {type(value).__name__}"]

    if "anyOf" in schema and not any(
        not _validate(value, option, root, path) for option in schema["anyOf"]
    ):
        errors.append(f"{path}: failed anyOf")

    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{path}: shorter than minLength {schema['minLength']}")
        if "pattern" in schema and re.search(schema["pattern"], value) is None:
            errors.append(f"{path}: does not match pattern {schema['pattern']!r}")

    if type(value) in (int, float):
        if "minimum" in schema and value < schema["minimum"]:
            errors.append(f"{path}: below minimum {schema['minimum']}")
        if "maximum" in schema and value > schema["maximum"]:
            errors.append(f"{path}: above maximum {schema['maximum']}")

    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{path}: fewer than minItems {schema['minItems']}")
        if "items" in schema:
            for idx, item in enumerate(value):
                errors.extend(_validate(item, schema["items"], root, f"{path}[{idx}]"))

    if isinstance(value, dict):
        props = schema.get("properties", {})
        for req in schema.get("required", []):
            if req not in value:
                errors.append(f"{path}: missing required key '{req}'")
        if "propertyNames" in schema:
            for key in value:
                errors.extend(_validate(key, schema["propertyNames"], root, f"{path}.<key:{key}>"))
        addl = schema.get("additionalProperties", True)
        for key, item in value.items():
            if key in props:
                errors.extend(_validate(item, props[key], root, f"{path}.{key}"))
            elif addl is False:
                errors.append(f"{path}.{key}: additional property not allowed")
            elif isinstance(addl, dict):
                errors.extend(_validate(item, addl, root, f"{path}.{key}"))

    if "if" in schema and not _validate(value, schema["if"], root, path) and "then" in schema:
        errors.extend(_validate(value, schema["then"], root, path))

    if "allOf" in schema:
        for sub in schema["allOf"]:
            errors.extend(_validate(value, sub, root, path))

    return errors


def test_schema_metadata_and_accepts_valid_documents() -> None:
    schema = _load_schema()
    assert schema["$schema"] == "https://json-schema.org/draft/2020-12/schema"

    valid_docs = [
        {
            "version": SUPPORTED_VERSION,
            "screen": {
                "id": "minimal",
                "root": {"kind": "obj"},
            },
        },
        {
            "version": SUPPORTED_VERSION,
            "screen": {
                "id": "full",
                "title": "Demo",
                "width": 800,
                "height": 480,
                "direction": "ltr",
                "background_color": "#101820",
                "root": {
                    "id": "root",
                    "kind": "obj",
                    "position": {"x": 0, "y": 0, "z": 0},
                    "size": {"width": "100%", "height": 480},
                    "styles": {
                        "main": {
                            "default": {"bg_color": "#ffffff", "width": "content", "pad_all": 8}
                        }
                    },
                    "flags": ["scrollable"],
                    "states": ["focused"],
                    "events": {"clicked": "on_click"},
                    "children": [
                        {
                            "id": "s",
                            "kind": "slider",
                            "properties": {"min": -100, "max": -50, "value": -75},
                        },
                        {
                            "id": "bm",
                            "kind": "buttonmatrix",
                            "properties": {
                                "button_ctrl": {"btn_id": 0, "ctrl": ["disabled", "checked"]}
                            },
                        },
                        {
                            "id": "a",
                            "kind": "arc",
                            "properties": {"angles": {"start": 0, "end": 180.5}},
                        },
                    ],
                },
            },
        },
    ]
    for doc in valid_docs:
        parsed = parse_data(doc)
        assert parsed.ok, parsed.diagnostics
        assert parsed.document is not None
        assert validate_document(parsed.document) == ()
        assert _validate(doc, schema, schema) == []


@pytest.mark.parametrize(
    "doc",
    [
        {"version": "2.0.0", "screen": {"id": "s", "root": {"kind": "obj"}}},
        {"version": "1.0.0", "screen": {"id": "s", "root": {"kind": "not_a_widget"}}},
        {"version": "1.0.0", "screen": {"id": "s", "root": {"kind": "obj", "extra": 1}}},
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "slider", "properties": {"no_such_prop": 1}},
            },
        },
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "obj", "styles": {"bad_part": {"default": {}}}},
            },
        },
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "obj", "styles": {"main": {"default": {"bg_color": "red"}}}},
            },
        },
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "obj", "events": {"clicked": "1invalid"}},
            },
        },
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "obj", "flags": ["unknown_flag"]},
            },
        },
        {
            "version": "1.0.0",
            "screen": {
                "id": "s",
                "root": {"kind": "slider", "properties": {"range": {"min": 0}}},
            },
        },
    ],
)
def test_schema_rejects_invalid_documents(doc: dict[str, Any]) -> None:
    schema = _load_schema()
    assert _validate(doc, schema, schema) != []
