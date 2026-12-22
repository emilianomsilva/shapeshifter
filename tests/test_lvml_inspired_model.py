"""Tests for LVML-inspired component APIs, slots, and declarative state actions."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest

from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data
from shapeshifter_py.validation import validate_document

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _base_doc(
    *,
    components: dict[str, Any] | None = None,
    state: dict[str, Any] | None = None,
    children: list[dict[str, Any]] | None = None,
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    doc: dict[str, Any] = {
        "version": SUPPORTED_VERSION,
        "screen": {
            "id": "main",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": children or [],
            },
        },
    }
    if components is not None:
        doc["components"] = components
    if state is not None:
        doc["state"] = state
    if extra:
        doc.update(extra)
    return doc


def _parse_validate_emit(doc: dict[str, Any]) -> dict[str, str]:
    parsed = parse_data(doc)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    diags = validate_document(parsed.document)
    assert not [d for d in diags if d.severity.value == "error"], diags
    result = emit_lvgl(parsed.document)
    assert result.ok, result.diagnostics
    return {f.path: f.content for f in result.files}


def _panel_component() -> dict[str, Any]:
    return {
        "params": {
            "title": {"type": "string", "default": "Untitled"},
            "tone": {
                "type": "enum",
                "values": ["neutral", "accent"],
                "default": "neutral",
            },
            "show_icon": {"type": "bool", "default": False},
        },
        "slots": {
            "body": {"required": True},
            "footer": {},
        },
        "template": {
            "kind": "obj",
            "children": [
                {
                    "kind": "label",
                    "properties": {"text": "$title"},
                },
                {
                    "kind": "label",
                    "properties": {"text": "$tone"},
                },
                {
                    "kind": "label",
                    "properties": {"text": "icon"},
                    "flags": ["hidden"],
                },
                {
                    "kind": "obj",
                    "children": [{"component_slot": "body"}],
                },
                {
                    "component_slot": "footer",
                    "children": [
                        {
                            "kind": "label",
                            "properties": {"text": "default footer"},
                        }
                    ],
                },
            ],
        },
    }


def test_typed_component_defaults_and_slots_expand_in_place() -> None:
    doc = _base_doc(
        components={"Panel": _panel_component()},
        children=[
            {
                "id": "first",
                "component": "Panel",
                "props": {"title": "Files", "tone": "accent"},
                "slots": {
                    "body": [
                        {
                            "kind": "label",
                            "properties": {"text": "first body"},
                        }
                    ],
                    "footer": [
                        {
                            "kind": "label",
                            "properties": {"text": "custom footer"},
                        }
                    ],
                },
            },
            {
                "id": "second",
                "component": "Panel",
                "props": {"title": "Diagnostics"},
                "slots": {
                    "body": [
                        {
                            "kind": "label",
                            "properties": {"text": "second body"},
                        }
                    ]
                },
            },
        ],
    )
    parsed = parse_data(doc)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    panel = parsed.document.components["Panel"]
    assert not isinstance(panel.params, tuple)
    assert panel.params["title"].default == "Untitled"
    assert panel.params["tone"].values == ("neutral", "accent")
    assert panel.slots["body"].required is True

    files = _parse_validate_emit(doc)
    c = files["ui_lvgl.c"]
    assert "Files" in c
    assert 'lv_label_set_text(ui_node_1, "accent");' in c
    assert 'lv_label_set_text(ui_node_7, "neutral");' in c
    assert "first body" in c
    assert "second body" in c
    assert "custom footer" in c
    assert "default footer" in c


def test_component_api_reports_typed_prop_and_slot_errors() -> None:
    component = _panel_component()
    extra_component = {
        "params": {
            "bad": {"type": "nope"},
            "broken_default": {"type": "int", "default": "x"},
            "bad_enum": {"type": "enum", "values": [], "default": "x"},
        },
        "template": {
            "kind": "obj",
            "children": [
                {"component_slot": "missing"},
                {"component_slot": "dupe"},
                {"component_slot": "dupe"},
            ],
        },
        "slots": {"dupe": {}},
    }
    doc = _base_doc(
        components={"Panel": component, "Broken": extra_component},
        children=[
            {
                "component": "Panel",
                "props": {"title": 42, "tone": "loud", "extra": True},
                "slots": {"body": [], "nope": []},
            }
        ],
    )
    parsed = parse_data(doc)
    assert not parsed.ok
    codes = {d.code for d in parsed.diagnostics}
    assert {
        "invalid-component-prop-value",
        "unknown-component-prop",
        "missing-component-slot",
        "unknown-component-slot",
        "invalid-value",
    } <= codes
    paths = {d.path for d in parsed.diagnostics}
    assert "$.screen.root.children[0].props.title" in paths
    assert "$.components.Broken.template.children[0].component_slot" in paths
    assert any(d.code == "duplicate-component-slot" for d in parsed.diagnostics)


def test_slot_placeholder_cannot_be_component_root() -> None:
    parsed = parse_data(
        _base_doc(
            components={
                "Bad": {
                    "slots": {"body": {}},
                    "template": {"component_slot": "body"},
                }
            }
        )
    )
    assert not parsed.ok
    assert any(d.code == "invalid-component-slot" for d in parsed.diagnostics)


def _state() -> dict[str, Any]:
    return {
        "count": {"type": "int", "default": 1, "min": 0, "max": 10},
        "ratio": {"type": "float", "default": 0.5},
        "enabled": {"type": "bool", "default": False},
        "label": {"type": "string", "default": "idle", "buffer_size": 16},
        "accent": {"type": "color", "default": "#89b4fa"},
    }


def test_declarative_state_actions_emit_grouped_callbacks() -> None:
    doc = _base_doc(
        state=_state(),
        children=[
            {
                "id": "apply",
                "kind": "button",
                "input": {"shortcut": "ctrl+s"},
                "actions": [
                    {"type": "set_state", "state": "count", "value": 5},
                    {"type": "adjust_state", "state": "count", "delta": -2},
                    {"type": "set_state", "state": "ratio", "value": 2},
                    {"type": "toggle_state", "state": "enabled"},
                    {"type": "set_state", "state": "label", "value": "saved"},
                    {"type": "set_state", "state": "accent", "value": "#a6e3a1"},
                    {"type": "adjust_state", "state": "ratio", "delta": 0.25},
                ],
            },
            {
                "id": "changed",
                "kind": "slider",
                "actions": [
                    {
                        "type": "set_state",
                        "state": "label",
                        "value": "changed",
                        "trigger": "value_changed",
                    }
                ],
            },
        ],
    )
    files = _parse_validate_emit(doc)
    c = files["ui_lvgl.c"]
    assert "static void ui_action_main_apply_clicked(lv_event_t *e)" in c
    assert "lv_subject_set_int(ui_get_subject_count(), 5);" in c
    assert (
        "lv_subject_set_int(ui_get_subject_count(), "
        "lv_subject_get_int(ui_get_subject_count()) - 2);" in c
    )
    assert "lv_subject_set_float(ui_get_subject_ratio(), 2.0f);" in c
    assert (
        "lv_subject_set_int(ui_get_subject_enabled(), "
        "lv_subject_get_int(ui_get_subject_enabled()) == 0 ? 1 : 0);" in c
    )
    assert 'lv_subject_set_string(ui_get_subject_label(), "saved");' in c
    assert "lv_subject_set_color(ui_get_subject_accent(), lv_color_hex(0xA6E3A1));" in c
    assert (
        "lv_subject_set_float(ui_get_subject_ratio(), "
        "lv_subject_get_float(ui_get_subject_ratio()) + 0.25f);" in c
    )
    assert "static void ui_action_main_changed_value_changed(lv_event_t *e)" in c
    assert (
        "lv_obj_add_event_cb(ui_apply, ui_action_main_apply_clicked, LV_EVENT_CLICKED, NULL);" in c
    )
    assert (
        "lv_obj_add_event_cb(ui_changed, ui_action_main_changed_value_changed, "
        "LV_EVENT_VALUE_CHANGED, NULL);" in c
    )
    # The shortest shortcut action for ctrl+s uses the generated action callback.
    assert "ui_action_main_apply_clicked(NULL)" in c


def test_action_validation_rejects_bad_subject_types_and_triggers() -> None:
    doc = _base_doc(
        state={
            **_state(),
            "ptr": {"type": "pointer", "default": None},
        },
        extra={"event_dispatch": "app_dispatch"},
        children=[
            {
                "id": "bad",
                "kind": "button",
                "actions": [
                    {"type": "set_state", "state": "missing", "value": 1},
                    {"type": "set_state", "state": "count", "value": True},
                    {"type": "adjust_state", "state": "enabled", "delta": 1},
                    {"type": "toggle_state", "state": "label"},
                    {"type": "set_state", "state": "label", "value": "too long for buffer"},
                    {"type": "set_state", "state": "ptr", "value": "x"},
                    {"type": "set_state", "state": "accent", "value": "red"},
                    {"type": "set_state", "state": "count", "value": 1, "trigger": "nope"},
                ],
            }
        ],
    )
    parsed = parse_data(doc)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    diags = validate_document(parsed.document)
    codes = {d.code for d in diags}
    assert "unknown-state-subject" in codes
    assert "invalid-action" in codes
    assert "unknown-event" in codes
    assert codes >= {"invalid-value"}
    assert any("unknown state subject 'missing'" in d.message for d in diags)
    assert any("requires an int or float state" in d.message for d in diags)
    assert any("bool or int state" in d.message for d in diags)
    assert any("pointer state subjects" in d.message for d in diags)
    assert any("buffer_size" in d.message for d in diags)


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_components_slots_actions_compile_against_vendored_lvgl(tmp_path: Path) -> None:
    doc = _base_doc(
        components={"Panel": _panel_component()},
        state=_state(),
        children=[
            {
                "id": "panel_one",
                "component": "Panel",
                "props": {"title": "Compiled", "tone": "accent"},
                "slots": {
                    "body": [
                        {
                            "id": "panel_body",
                            "kind": "label",
                            "properties": {"text": "Body"},
                            "bind": {"text": {"subject": "label"}},
                        }
                    ]
                },
            },
            {
                "id": "apply",
                "kind": "button",
                "properties": {},
                "actions": [
                    {"type": "set_state", "state": "count", "value": 5},
                    {"type": "adjust_state", "state": "count", "delta": -2},
                    {"type": "adjust_state", "state": "ratio", "delta": 0.25},
                    {"type": "toggle_state", "state": "enabled"},
                    {"type": "set_state", "state": "label", "value": "saved"},
                    {"type": "set_state", "state": "accent", "value": "#a6e3a1"},
                ],
            },
        ],
    )
    files = _parse_validate_emit(doc)
    for name, content in files.items():
        (tmp_path / name).write_text(content, encoding="utf-8")
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = conf.replace("#define LV_USE_FLOAT 0", "#define LV_USE_FLOAT 1")
    (tmp_path / "lv_conf.h").write_text(conf, encoding="utf-8")
    proc = subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-fsyntax-only",
            "-DLV_CONF_INCLUDE_SIMPLE",
            f"-I{tmp_path}",
            f"-I{_LVGL_DIR}",
            str(tmp_path / "ui_lvgl.c"),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr


def test_html_target_rejects_actions_and_templates_instead_of_dropping_them() -> None:
    from shapeshifter_py.emitters.html import emit_html

    doc = _base_doc(
        state={"count": {"type": "int", "default": 0}},
        children=[
            {
                "id": "inc",
                "kind": "button",
                "actions": [{"type": "adjust_state", "state": "count", "delta": 1}],
            }
        ],
        extra={
            "templates": {
                "row": {
                    "params": {"name": {"type": "string"}},
                    "root": {
                        "id": "row",
                        "kind": "label",
                        "properties": {"text": "${name}"},
                    },
                }
            }
        },
    )
    parsed = parse_data(doc)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    res = emit_html(parsed.document)
    assert not res.ok
    assert not res.files
    assert {d.code for d in res.diagnostics} == {"unsupported-html-feature"}
    paths = {d.path for d in res.diagnostics}
    assert paths == {"$.templates", "$.screen.root.children[0].actions"}


def test_action_callback_names_are_reserved_against_external_handlers() -> None:
    doc = _base_doc(
        state={"count": {"type": "int", "default": 0}},
        children=[
            {
                "id": "btn",
                "kind": "button",
                "actions": [{"type": "adjust_state", "state": "count", "delta": 1}],
            },
            {
                "id": "btn2",
                "kind": "button",
                "events": {"clicked": "ui_action_main_btn_clicked"},
            },
        ],
    )
    parsed = parse_data(doc)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    result = emit_lvgl(parsed.document)
    assert not result.ok
    assert any(
        d.code == "emitter-symbol-collision"
        and d.path == "$.screen.root.children[1].events.clicked"
        for d in result.diagnostics
    )


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_self_hosted_renderer_shell_model_compiles(tmp_path: Path) -> None:
    """Representative renderer-shell JSON using every new self-hosting feature."""

    doc = _base_doc(
        components={
            "Shell": {
                "params": {
                    "title": {"type": "string", "default": "Shapeshifter"},
                    "dense": {"type": "bool", "default": False},
                },
                "slots": {"sidebar": {"required": True}, "content": {"required": True}},
                "template": {
                    "kind": "obj",
                    "children": [
                        {"kind": "label", "properties": {"text": "$title"}},
                        {"kind": "obj", "children": [{"component_slot": "sidebar"}]},
                        {"kind": "obj", "children": [{"component_slot": "content"}]},
                    ],
                },
            }
        },
        state={
            "active_page": {"type": "int", "default": 0, "min": 0, "max": 3},
            "sidebar_open": {"type": "bool", "default": True},
            "status": {"type": "string", "default": "Ready", "buffer_size": 64},
        },
        extra={
            "event_dispatch": "renderer_dispatch",
            "templates": {
                "file_row": {
                    "params": {
                        "name": {"type": "string"},
                        "selected": {"type": "bool"},
                    },
                    "root": {
                        "id": "row",
                        "kind": "button",
                        "states": ["${selected:checked}"],
                        "events": {"clicked": "on_file_click"},
                        "children": [
                            {
                                "id": "row_label",
                                "kind": "label",
                                "properties": {"text": "${name}"},
                            }
                        ],
                    },
                }
            },
        },
        children=[
            {
                "id": "shell",
                "component": "Shell",
                "props": {"title": "Workbench"},
                "slots": {
                    "sidebar": [
                        {
                            "id": "page_button",
                            "kind": "button",
                            "input": {"shortcut": "ctrl+1"},
                            "actions": [
                                {"type": "set_state", "state": "active_page", "value": 1},
                                {"type": "toggle_state", "state": "sidebar_open"},
                                {"type": "set_state", "state": "status", "value": "Page 1"},
                            ],
                        }
                    ],
                    "content": [
                        {
                            "id": "file_list",
                            "kind": "obj",
                            "layout": {"type": "flex", "scroll": {"direction": "ver"}},
                            "children": [],
                        }
                    ],
                },
            }
        ],
    )
    files = _parse_validate_emit(doc)
    for name, content in files.items():
        (tmp_path / name).write_text(content, encoding="utf-8")
    assert "ui_template_file_row_render(" in files["ui_lvgl.h"]
    assert "void renderer_dispatch(char *handler, lv_event_t *e);" in files["ui_lvgl.h"]
    assert "ui_shell_lookup(" not in files["ui_lvgl.h"]  # shell expands to an obj
    assert "ui_main_lookup(" in files["ui_lvgl.h"]
    assert "static void ui_action_main_page_button_clicked(lv_event_t *e)" in files["ui_lvgl.c"]

    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = conf.replace("#define LV_USE_FLOAT 0", "#define LV_USE_FLOAT 1")
    (tmp_path / "lv_conf.h").write_text(conf, encoding="utf-8")
    proc = subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-fsyntax-only",
            "-DLV_CONF_INCLUDE_SIMPLE",
            f"-I{tmp_path}",
            f"-I{_LVGL_DIR}",
            str(tmp_path / "ui_lvgl.c"),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr


def test_static_schema_describes_component_api_and_actions() -> None:
    schema = json.loads(
        (_REPO_ROOT / "schemas" / "ui_json_v1.schema.json").read_text(encoding="utf-8")
    )
    defs = schema["$defs"]
    assert {"UiComponentParam", "UiComponentSlotDef", "UiSetStateAction"} <= set(defs)
    actions = defs["UiNode"]["properties"]["actions"]["items"]
    assert actions["discriminator"]["propertyName"] == "type"
    assert set(actions["discriminator"]["mapping"]) == {
        "set_state",
        "adjust_state",
        "toggle_state",
    }
    params = defs["UiComponentDef"]["properties"]["params"]
    assert len(params["anyOf"]) == 2
    assert "slots" in defs["UiComponentDef"]["properties"]
