"""Tests for default button vertical centering, named themes, and pure-JSON imports."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from typer.testing import CliRunner

from shapeshifter_py.cli import app
from shapeshifter_py.imports import load_json_with_imports, resolve_imports
from shapeshifter_py.ir.models import UiDocument, UiNode, UiScreen
from shapeshifter_py.pipeline import compile_json_text
from shapeshifter_py.validation import validate_document

runner = CliRunner()


def _base_screen(root: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": "main",
        "title": "Test",
        "width": 400,
        "height": 300,
        "root": root,
    }


def test_button_defaults_to_vertical_and_horizontal_centering() -> None:
    doc = {
        "version": "1.0.0",
        "screen": _base_screen(
            {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "btn_plain",
                        "kind": "button",
                        "size": {"width": 120, "height": 36},
                        "children": [
                            {"id": "lbl_plain", "kind": "label", "properties": {"text": "Save"}}
                        ],
                    },
                    {
                        "id": "btn_icon_label",
                        "kind": "button",
                        "size": {"width": "content", "height": 36},
                        "icon": "plus",
                        "children": [
                            {"id": "lbl_add", "kind": "label", "properties": {"text": "Add"}}
                        ],
                    },
                    {
                        "id": "btn_flex_start",
                        "kind": "button",
                        "size": {"width": 140, "height": 36},
                        "layout": {
                            "type": "flex",
                            "flex": {"flow": "row", "main_place": "start"},
                        },
                        "children": [
                            {"id": "lbl_nav", "kind": "label", "properties": {"text": "Home"}}
                        ],
                    },
                ],
            }
        ),
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")

    assert "#if !defined(LV_USE_FLEX) || !(LV_USE_FLEX)" in c_src
    assert (
        "lv_obj_set_flex_align(ui_btn_plain, LV_FLEX_ALIGN_CENTER, "
        "LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);"
    ) in c_src
    assert (
        "lv_obj_set_flex_align(ui_btn_icon_label, LV_FLEX_ALIGN_CENTER, "
        "LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);"
    ) in c_src
    assert (
        "lv_obj_set_style_pad_column(ui_btn_icon_label, 6, LV_PART_MAIN | LV_STATE_DEFAULT);"
    ) in c_src
    assert (
        "lv_obj_set_flex_align(ui_btn_flex_start, LV_FLEX_ALIGN_START, "
        "LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);"
    ) in c_src


def test_button_explicit_pad_column_skips_default_gap() -> None:
    doc = {
        "version": "1.0.0",
        "screen": _base_screen(
            {
                "id": "btn",
                "kind": "button",
                "icon": "copy",
                "styles": {"main": {"default": {"pad_column": 12}}},
                "children": [{"id": "lbl", "kind": "label", "properties": {"text": "Copy"}}],
            }
        ),
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert "lv_obj_set_style_pad_column(ui_btn, 12," in c_src
    assert "lv_obj_set_style_pad_column(ui_btn, 6," not in c_src


def test_named_themes_selection_override_and_html_output() -> None:
    doc = {
        "version": "1.0.0",
        "theme": "dark",
        "themes": {
            "dark": {"bg": "#11111B", "fg": "#CDD6F4"},
            "light": {"bg": "#EFF1F5", "fg": "#4C4F69"},
        },
        "tokens": {"r_sm": 4},
        "screen": {
            "id": "themed",
            "background_color": "$bg",
            "root": {
                "id": "title",
                "kind": "label",
                "properties": {"text": "Hello"},
                "styles": {"main": {"default": {"text_color": "$fg", "radius": "$r_sm"}}},
            },
        },
    }
    dark_lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert dark_lvgl.ok, dark_lvgl.diagnostics
    dark_c = next(f.content for f in dark_lvgl.files if f.path == "ui_lvgl.c")
    assert "/* Theme: dark */" in dark_c
    assert "0x11111B" in dark_c
    assert "0xCDD6F4" in dark_c

    light_lvgl = compile_json_text(json.dumps(doc), target="lvgl", theme="light")
    assert light_lvgl.ok, light_lvgl.diagnostics
    light_c = next(f.content for f in light_lvgl.files if f.path == "ui_lvgl.c")
    assert "/* Theme: light */" in light_c
    assert "0xEFF1F5" in light_c
    assert "0x4C4F69" in light_c

    light_html = compile_json_text(json.dumps(doc), target="html", theme="light")
    assert light_html.ok, light_html.diagnostics
    index_html = next(f.content for f in light_html.files if f.path == "index.html")
    styles_css = next(f.content for f in light_html.files if f.path == "styles.css")
    assert '<html lang="en" data-theme="light">' in index_html
    assert '[data-theme="dark"]' in styles_css
    assert '[data-theme="light"]' in styles_css
    assert "--tok-r_sm: 4;" in styles_css


def test_unknown_theme_and_direct_ir_validation() -> None:
    doc = {
        "version": "1.0.0",
        "themes": {"dark": {"bg": "#11111B"}},
        "theme": "missing",
        "screen": _base_screen({"id": "root", "kind": "obj"}),
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert not res.ok
    assert any(d.code == "unknown-theme" for d in res.diagnostics)

    no_themes = {
        "version": "1.0.0",
        "theme": "dark",
        "screen": _base_screen({"id": "root", "kind": "obj"}),
    }
    res2 = compile_json_text(json.dumps(no_themes), target="lvgl")
    assert not res2.ok
    assert any(d.code == "unknown-theme" for d in res2.diagnostics)

    ir_doc = UiDocument(
        version="1.0.0",
        theme="ghost",
        themes={"dark": {"bg": "#11111B"}},
        screen=UiScreen(id="s", root=UiNode(id="r", kind="obj")),
    )
    diags = validate_document(ir_doc)
    assert any(d.code == "unknown-theme" for d in diags)


def test_resolve_imports_nested_merge_and_parent_override() -> None:
    files: dict[str, dict[str, Any]] = {
        "base/palette.json": {"themes": {"dark": {"bg": "#11111B", "fg": "#CDD6F4"}}},
        "base/extra.json": {
            "imports": ["palette.json"],
            "themes": {"dark": {"accent": "#89B4FA"}},
            "tokens": {"pad": 8},
        },
        "screens/home.json": {
            "screen": {
                "id": "home",
                "background_color": "$bg",
                "root": {"id": "root", "kind": "obj"},
            }
        },
    }
    entry: dict[str, Any] = {
        "version": "1.0.0",
        "imports": ["base/extra.json", "screens/home.json"],
        "tokens": {"pad": 12},
        "themes": {"dark": {"bg": "#000000"}},
    }
    res = resolve_imports("app.json", entry, lambda path: files[path])
    assert res.ok and res.data is not None, res.diagnostics
    assert res.data["tokens"] == {"pad": 12}
    assert res.data["themes"]["dark"] == {
        "bg": "#000000",
        "fg": "#CDD6F4",
        "accent": "#89B4FA",
    }
    assert res.data["screen"]["id"] == "home"


def test_resolve_imports_detects_cycles_conflicts_missing_and_traversal() -> None:
    cycle_files: dict[str, dict[str, Any]] = {
        "a.json": {"imports": ["b.json"]},
        "b.json": {"imports": ["a.json"]},
    }
    cyc = resolve_imports("app.json", {"imports": ["a.json"]}, lambda p: cycle_files[p])
    assert not cyc.ok
    assert any(d.code == "import-cycle" for d in cyc.diagnostics)

    conflict_files: dict[str, dict[str, Any]] = {
        "t1.json": {"tokens": {"accent": "#89B4FA"}},
        "t2.json": {"tokens": {"accent": "#1E66F5"}},
    }
    conf = resolve_imports(
        "app.json",
        {"imports": ["t1.json", "t2.json"]},
        lambda p: conflict_files[p],
    )
    assert not conf.ok
    assert any(
        d.code == "import-conflict" and "t1.json" in d.message and "t2.json" in d.path
        for d in conf.diagnostics
    )

    def _raise_missing(path: str) -> dict[str, Any]:
        raise FileNotFoundError(path)

    miss = resolve_imports("app.json", {"imports": ["nope.json"]}, _raise_missing)
    assert not miss.ok
    assert any(d.code == "missing-import" for d in miss.diagnostics)

    esc = resolve_imports("app.json", {"imports": ["../secret.json"]}, lambda p: {})
    assert not esc.ok
    assert any(d.code == "invalid-import-path" for d in esc.diagnostics)


def test_load_json_with_imports_and_cli_theme_errors(tmp_path: Path) -> None:
    (tmp_path / "screen.json").write_text(
        json.dumps({"screen": _base_screen({"id": "root", "kind": "obj"})}),
        encoding="utf-8",
    )
    app_path = tmp_path / "app.json"
    app_path.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "imports": ["screen.json"],
                "themes": {"mocha": {"bg": "#11111B"}},
                "theme": "mocha",
            }
        ),
        encoding="utf-8",
    )
    loaded = load_json_with_imports(app_path)
    assert loaded.ok and loaded.data is not None

    ok_res = runner.invoke(app, ["validate", str(app_path), "--theme", "mocha"])
    assert ok_res.exit_code == 0, ok_res.stderr

    bad_theme = runner.invoke(
        app, ["validate", str(app_path), "--theme", "nonexistent", "--format", "json"]
    )
    assert bad_theme.exit_code == 1
    payload = json.loads(bad_theme.stdout)
    assert payload["ok"] is False
    assert any(d["code"] == "unknown-theme" for d in payload["diagnostics"])
