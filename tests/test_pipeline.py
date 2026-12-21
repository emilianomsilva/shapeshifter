"""Tests for the pure in-memory compiler pipeline."""

from __future__ import annotations

import json

from shapeshifter_py.ir.models import UiDocument, UiNode, UiScreen
from shapeshifter_py.pipeline import (
    compile_document,
    compile_json_text,
    validate_json_text,
)


def _doc(root: dict[str, object]) -> str:
    return json.dumps(
        {
            "version": "1.0.0",
            "screen": {"id": "main", "root": root},
        }
    )


def test_validate_json_text_success_and_failures() -> None:
    ok = validate_json_text(_doc({"id": "root", "kind": "obj"}))
    assert ok.ok
    assert ok.document is not None

    parse_err = validate_json_text("{bad")
    assert not parse_err.ok
    assert parse_err.document is None
    assert parse_err.diagnostics[0].code == "invalid-json"

    val_err = validate_json_text(_doc({"id": "root", "kind": "unknown_widget"}))
    assert not val_err.ok
    assert val_err.diagnostics[0].code == "unknown-kind"


def test_compile_json_text_emits_lvgl_files() -> None:
    result = compile_json_text(
        _doc(
            {
                "id": "root",
                "kind": "obj",
                "children": [{"id": "lbl", "kind": "label", "properties": {"text": "Hi"}}],
            }
        )
    )
    assert result.ok
    assert result.target == "lvgl"
    assert [f.path for f in result.files] == ["ui_lvgl.h", "ui_lvgl.c"]


def test_compile_json_text_stops_on_validation_capability_and_target_errors() -> None:
    invalid = compile_json_text(_doc({"id": "root", "kind": "missing"}))
    assert not invalid.ok
    assert invalid.files == ()
    assert invalid.diagnostics[0].code == "unknown-kind"

    collision = compile_json_text(
        _doc(
            {
                "id": "root",
                "kind": "obj",
                "events": {"clicked": "ui_root"},
            }
        )
    )
    assert not collision.ok
    assert collision.files == ()
    assert collision.diagnostics[0].code == "emitter-symbol-collision"

    unknown_target = compile_json_text(_doc({"id": "root", "kind": "obj"}), target="unknown_target")
    assert not unknown_target.ok
    assert unknown_target.files == ()
    assert unknown_target.diagnostics[0].code == "unknown-target"


def test_compile_document_validates_before_emitting() -> None:
    bad = UiDocument(
        version="1.0.0",
        screen=UiScreen(id="main", root=UiNode(id="root", kind="nope")),
    )
    result = compile_document(bad)
    assert not result.ok
    assert result.files == ()
    assert result.diagnostics[0].code == "unknown-kind"
