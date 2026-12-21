"""Tests for the strict JSON parser and canonical IR normalizer."""

from __future__ import annotations

import json

import pytest

from shapeshifter_py.parser import (
    MAX_TREE_DEPTH,
    SUPPORTED_VERSION,
    normalize_identifier,
    parse_data,
    parse_json_text,
)


def _minimal_doc(**root_overrides: object) -> dict[str, object]:
    root: dict[str, object] = {"kind": "obj"}
    root.update(root_overrides)
    return {
        "version": SUPPORTED_VERSION,
        "screen": {
            "id": "main",
            "root": root,
        },
    }


def test_normalize_identifier() -> None:
    assert normalize_identifier("main-screen") == "main_screen"
    assert normalize_identifier("  123abc!  ") == "_123abc"
    assert normalize_identifier("foo__bar--baz") == "foo_bar_baz"
    assert normalize_identifier("_ok_1") == "ok_1"
    assert normalize_identifier("   ") == ""
    assert normalize_identifier("!!!") == ""


def test_parse_minimal_document_defaults_and_auto_ids() -> None:
    result = parse_json_text(
        json.dumps(
            _minimal_doc(
                children=[
                    {"kind": "label"},
                    {"id": "node_1", "kind": "button"},
                    {"kind": "slider"},
                ]
            )
        )
    )
    assert result.ok
    assert result.document is not None
    root = result.document.screen.root
    assert root.id == "node_0"
    assert root.position.x == 0
    assert root.position.y == 0
    assert root.position.z == 0
    assert [child.id for child in root.children] == ["node_2", "node_1", "node_3"]


def test_parse_canonicalizes_mappings_and_preserves_child_order() -> None:
    raw = """
    {
      "version": "1.0.0",
      "screen": {
        "id": "Home-Screen",
        "root": {
          "id": "root-box",
          "kind": "obj",
          "properties": {},
          "styles": {
            "main": {
              "pressed": {"radius": 4, "bg_color": "#112233"},
              "default": {"radius": 2, "bg_color": "#ffffff"}
            }
          },
          "events": {"value_changed": "on_val", "clicked": "on_click"},
          "children": [
            {"id": "second", "kind": "label", "properties": {"text": "B", "long_mode": "wrap"}},
            {"id": "first", "kind": "label", "properties": {"long_mode": "clip", "text": "A"}}
          ]
        }
      }
    }
    """
    result = parse_json_text(raw)
    assert result.ok
    assert result.document is not None
    assert result.document.screen.id == "Home_Screen"
    root = result.document.screen.root
    assert root.id == "root_box"
    assert list(root.events.keys()) == ["clicked", "value_changed"]
    assert list(root.styles["main"].keys()) == ["default", "pressed"]
    assert list(root.styles["main"]["default"].keys()) == ["bg_color", "radius"]
    assert [child.id for child in root.children] == ["second", "first"]
    assert list(root.children[0].properties.keys()) == ["long_mode", "text"]


def test_parse_does_not_mutate_input_dict() -> None:
    payload = _minimal_doc(children=[{"kind": "label"}])
    result = parse_data(payload)
    assert result.ok
    screen = payload["screen"]
    assert isinstance(screen, dict)
    root = screen["root"]
    assert isinstance(root, dict)
    assert "id" not in root


def test_parse_rejects_invalid_json_and_duplicate_keys() -> None:
    bad = parse_json_text("{not json")
    assert not bad.ok
    assert bad.diagnostics[0].code == "invalid-json"

    dup = parse_json_text('{"version":"1.0.0","version":"1.0.0"}')
    assert not dup.ok
    assert dup.diagnostics[0].code == "duplicate-key"

    nan = parse_json_text('{"version":"1.0.0","x":NaN}')
    assert not nan.ok
    assert nan.diagnostics[0].code == "invalid-json"


def test_parse_rejects_non_object_and_unsupported_version() -> None:
    non_obj = parse_data([])
    assert not non_obj.ok
    assert non_obj.diagnostics[0].code == "invalid-type"

    wrong_version = parse_data({"version": "2.0.0", "screen": {"id": "m", "root": {"kind": "obj"}}})
    assert not wrong_version.ok
    assert wrong_version.diagnostics[0].code == "unsupported-version"


def test_parse_rejects_unknown_fields_missing_fields_and_coercion() -> None:
    extra = parse_data(_minimal_doc(unknown_key=1))
    assert not extra.ok
    assert any(d.code == "unknown-field" for d in extra.diagnostics)

    missing = parse_data({"version": SUPPORTED_VERSION, "screen": {"id": "m", "root": {}}})
    assert not missing.ok
    assert any(d.code == "missing-field" for d in missing.diagnostics)

    coerced = parse_data(_minimal_doc(position={"x": "10", "y": 0, "z": 0}))
    assert not coerced.ok
    assert any(d.code == "invalid-type" for d in coerced.diagnostics)

    bool_as_int = parse_data(_minimal_doc(position={"x": True, "y": 0, "z": 0}))
    assert not bool_as_int.ok
    assert any(d.code == "invalid-type" for d in bool_as_int.diagnostics)


def test_parse_rejects_duplicate_and_invalid_ids() -> None:
    dup = parse_data(
        _minimal_doc(
            id="same",
            children=[{"id": "same", "kind": "label"}],
        )
    )
    assert not dup.ok
    assert any(d.code == "duplicate-id" for d in dup.diagnostics)

    normalized_dup = parse_data(
        _minimal_doc(
            id="my-node",
            children=[{"id": "my_node", "kind": "label"}],
        )
    )
    assert not normalized_dup.ok
    assert any(d.code == "duplicate-id" for d in normalized_dup.diagnostics)

    empty_id = parse_data(_minimal_doc(id="!!!"))
    assert not empty_id.ok
    assert any(
        d.code == "invalid-id" and d.path == "$.screen.root.id" for d in empty_id.diagnostics
    )

    bad_screen = parse_data(
        {"version": SUPPORTED_VERSION, "screen": {"id": "!!!", "root": {"kind": "obj"}}}
    )
    assert not bad_screen.ok
    assert any(d.code == "invalid-id" and d.path == "$.screen.id" for d in bad_screen.diagnostics)


def test_parse_rejects_string_child_and_excessive_depth() -> None:
    string_child = parse_data(_minimal_doc(children=["child_ref"]))
    assert not string_child.ok
    assert any(d.code == "invalid-type" for d in string_child.diagnostics)

    node: dict[str, object] = {"kind": "obj"}
    for _ in range(MAX_TREE_DEPTH):
        node = {"kind": "obj", "children": [node]}
    deep = parse_data({"version": SUPPORTED_VERSION, "screen": {"id": "main", "root": node}})
    assert not deep.ok
    assert any(d.code == "max-depth-exceeded" for d in deep.diagnostics)


@pytest.mark.parametrize("raw_id", [123, True, 1.5])
def test_parse_rejects_non_string_id(raw_id: object) -> None:
    result = parse_data(_minimal_doc(id=raw_id))
    assert not result.ok
    assert any(d.code == "invalid-id" for d in result.diagnostics)
