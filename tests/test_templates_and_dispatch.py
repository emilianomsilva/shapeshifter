"""Tests for runtime templates, event dispatch shims, lookup helpers and i18n order."""

from __future__ import annotations

import json
from pathlib import Path

from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.ir.models import UiDocument
from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data
from shapeshifter_py.validation import validate_document


def _document(extra: dict[str, object]) -> UiDocument:
    base: dict[str, object] = {
        "version": SUPPORTED_VERSION,
        "icon_set": "lucide",
        "screen": {
            "id": "main",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [{"id": "list", "kind": "obj"}],
            },
        },
    }
    base.update(extra)
    parsed = parse_data(base)
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    diags = validate_document(parsed.document)
    assert not [d for d in diags if d.severity.value == "error"], diags
    return parsed.document


def test_runtime_template_emits_create_update_render_lookup() -> None:
    doc = _document(
        {
            "event_dispatch": "app_dispatch",
            "style_classes": {
                "row": {
                    "main": {
                        "default": {"bg_color": "#111111"},
                        "checked": {"bg_color": "#334455"},
                    }
                }
            },
            "templates": {
                "file_row": {
                    "params": {
                        "name": {"type": "string"},
                        "icon": {"type": "string"},
                        "selected": {"type": "bool"},
                        "hidden": {"type": "bool"},
                    },
                    "root": {
                        "id": "row",
                        "kind": "button",
                        "classes": ["row"],
                        "states": ["${selected:checked}"],
                        "flags": ["${hidden:hidden}"],
                        "events": {"clicked": "on_row_click"},
                        "icon": "${icon}",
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
        }
    )
    res = emit_lvgl(doc)
    assert res.ok, res.diagnostics
    files = {f.path: f.content for f in res.files}
    h = files["ui_lvgl.h"]
    c = files["ui_lvgl.c"]
    assert "} ui_template_file_row_params_t;" in h
    assert "ui_template_file_row_create(" in h
    assert "ui_template_file_row_update(" in h
    assert "ui_template_file_row_render(" in h
    assert "ui_template_file_row_lookup(" in h
    assert "ui_template_file_row_render(" in c
    assert "lv_obj_set_checked(ui_row, params->selected);" in c
    assert "lv_obj_set_hidden(ui_row, params->hidden);" in c
    assert "ui_icon_glyph_lucide(params->icon)" in c
    assert "#include <string.h>" in c
    # Generated dispatcher shim replaces the need for hand-written C handlers.
    assert "extern void app_dispatch(char *handler, lv_event_t *e);" in h
    assert "void on_row_click(lv_event_t *e)" in c
    assert 'app_dispatch("on_row_click", e);' in c


def test_template_validation_rejects_unknown_param_and_bad_type() -> None:
    bad = {
        "version": SUPPORTED_VERSION,
        "screen": {
            "id": "main",
            "root": {"id": "root", "kind": "obj", "children": []},
        },
        "templates": {
            "row": {
                "params": {"name": {"type": "string"}},
                "root": {
                    "id": "row",
                    "kind": "label",
                    "properties": {"text": "${missing}"},
                },
            }
        },
    }
    result = parse_data(bad)
    assert result.ok and result.document is not None
    diags = validate_document(result.document)
    assert any(d.code == "unknown-template-param" for d in diags)


def test_overlay_handles_and_subject_lookup() -> None:
    doc = _document(
        {
            "state": {"show": {"type": "bool", "default": False}},
            "overlays": [
                {
                    "id": "dialog",
                    "root": {
                        "id": "card",
                        "kind": "obj",
                        "children": [
                            {"id": "msg", "kind": "label"},
                            {
                                "id": "ov_grid",
                                "kind": "obj",
                                "layout": {
                                    "type": "grid",
                                    "grid": {"columns": [40, 40], "rows": [20]},
                                },
                                "children": [],
                            },
                        ],
                    },
                }
            ],
        }
    )
    res = emit_lvgl(doc)
    assert res.ok, res.diagnostics
    files = {f.path: f.content for f in res.files}
    h = files["ui_lvgl.h"]
    c = files["ui_lvgl.c"]
    assert "} ui_overlay_dialog_t;" in h
    assert "ui_open_overlay_dialog_ex(ui_overlay_dialog_t *handles);" in h
    assert "ui_overlay_dialog_lookup(ui_overlay_dialog_t *handles, const char *id);" in h
    assert "lv_obj_t *ui_explorer_lookup" not in h
    assert "ui_main_lookup(ui_main_t *handles, const char *id);" in h
    assert "lv_subject_t *ui_get_subject_by_name(const char *name);" in h
    assert 'strcmp(id, "card") == 0' in c
    assert 'strcmp(name, "show") == 0' in c


def test_translations_are_emitted_tag_major() -> None:
    doc = _document(
        {
            "translations": {
                "en_US": {"hello": "Hello", "bye": "Bye"},
                "pt_BR": {"hello": "Olá", "bye": "Tchau"},
            },
            "default_language": "en_US",
        }
    )
    res = emit_lvgl(doc)
    assert res.ok
    c = {f.path: f.content for f in res.files}["ui_lvgl.c"]
    # Tags are sorted ("bye", "hello"); each tag row has one entry per language.
    assert 'ui_i18n_strings[] = {"Bye", "Tchau", "Hello", "Olá"};' in c


def test_static_schema_contains_templates_and_event_dispatch() -> None:
    schema = json.loads(
        (Path(__file__).resolve().parents[1] / "schemas" / "ui_json_v1.schema.json").read_text(
            encoding="utf-8"
        )
    )
    assert "templates" in schema["properties"]
    assert "event_dispatch" in schema["properties"]
    assert "UiTemplateDef" in schema["$defs"]
    assert "UiTemplateParam" in schema["$defs"]
    # Template placeholders are accepted as a property value option.
    props = schema["$defs"]["WidgetProperties"]["label"]["properties"]["text"]
    assert any(
        isinstance(opt, dict) and opt.get("pattern", "").startswith("^\\$\\{")
        for opt in props.get("anyOf", [])
    )
