"""Tests for dynamic max-resolution preview sizing, flexbox defaults, and HTML/CSS parity."""

from __future__ import annotations

import json
import sys
from pathlib import Path

from shapeshifter_py.pipeline import compile_json_text

_TOOLS_DIR = str(Path(__file__).resolve().parents[1] / "tools")
if _TOOLS_DIR not in sys.path:
    sys.path.insert(0, _TOOLS_DIR)

import preview  # noqa: E402


def test_preview_main_c_detects_screen_resolution_and_starts_maximized(tmp_path: Path) -> None:
    (tmp_path / "ui_lvgl.h").write_text("void ui_create_screen_app(lv_obj_t *parent);\n")
    preview._write_main_c(tmp_path, "app", 800, 480, "My App", maximize=True, auto_size=True)
    main_c = (tmp_path / "main.c").read_text(encoding="utf-8")
    assert "#include <SDL2/SDL.h>" in main_c
    assert "SDL_GetDisplayUsableBounds(0, &usable)" in main_c
    assert "SDL_GetDesktopDisplayMode(0, &dm)" in main_c
    assert "SDL_MaximizeWindow(sdl_win)" in main_c
    assert "lv_sdl_window_set_resizeable(disp, true)" in main_c
    assert "lv_sdl_window_set_size(disp, actual_w, actual_h)" in main_c
    assert "lv_obj_set_size(scr, lv_pct(100), lv_pct(100))" in main_c

    preview._write_main_c(tmp_path, "app", 1280, 720, "My App", maximize=False, auto_size=False)
    fixed_c = (tmp_path / "main.c").read_text(encoding="utf-8")
    assert "int win_w = 1280;" in fixed_c
    assert "int win_h = 720;" in fixed_c
    assert "SDL_MaximizeWindow" not in fixed_c


def test_html_emitter_flexbox_viewport_and_style_data_bind_parity() -> None:
    doc = {
        "version": "1.0.0",
        "state": {
            "accent": {"type": "color", "default": "#89B4FA"},
            "active": {"type": "bool", "default": True},
            "img_ptr": {"type": "pointer", "default": "&logo"},
            "status": {"type": "string", "default": "OK"},
        },
        "style_classes": {
            "hi": {"main": {"default": {"border_color": "#A6E3A1", "border_width": 2}}},
        },
        "screen": {
            "id": "resp",
            "root": {
                "id": "shell",
                "kind": "obj",
                "styles": {
                    "main": {
                        "default": {
                            "border_side": ["bottom", "right"],
                            "border_width": 2,
                            "margin_hor": 8,
                            "margin_ver": 4,
                            "min_width": 200,
                            "max_height": 1200,
                            "opa": 230,
                            "text_letter_space": 1,
                            "text_line_space": 4,
                            "text_decor": ["underline", "strikethrough"],
                            "outline_color": "#89B4FA",
                            "outline_width": 2,
                            "outline_pad": 3,
                            "shadow_width": 12,
                            "shadow_offset_x": 0,
                            "shadow_offset_y": 4,
                            "shadow_spread": 1,
                            "shadow_color": "#000000",
                            "clip_corner": True,
                            "translate_x": 12,
                            "translate_y": -4,
                            "transform_rotation": 150,
                            "transform_skew_x": 20,
                            "transform_scale": 320,
                            "anim": {
                                "duration_ms": 250,
                                "delay_ms": 10,
                                "easing": "cubic-bezier(0.2, 0, 0.4, 1)",
                            },
                        }
                    }
                },
                "children": [
                    {
                        "id": "tv",
                        "kind": "tabview",
                        "data": {
                            "tabs": [
                                {"id": "ta", "name": "Tab A"},
                                {"id": "tb", "name": "Tab B"},
                            ],
                            "active": 0,
                        },
                        "children": [
                            {
                                "id": "la",
                                "kind": "label",
                                "slot": "ta",
                                "properties": {"text": "A"},
                            },
                            {
                                "id": "lb",
                                "kind": "label",
                                "slot": "tb",
                                "properties": {"text": "B"},
                            },
                        ],
                    },
                    {
                        "id": "pic",
                        "kind": "image",
                        "bind": {
                            "src": "img_ptr",
                            "style_prop": [{"subject": "accent", "prop": "bg_color"}],
                            "style_class": [
                                {"subject": "active", "style_class": "hi", "ref_value": 1}
                            ],
                        },
                    },
                    {
                        "id": "rich",
                        "kind": "spangroup",
                        "data": {"spans": [{"text": "Status"}]},
                        "bind": {"span_text": {"subject": "status", "span": 0}},
                    },
                    {
                        "id": "fe",
                        "kind": "file_explorer",
                        "data": {"sort": "kind"},
                    },
                    {
                        "id": "scene",
                        "kind": "gltf",
                        "data": {"environment": "&env_ibl"},
                    },
                    {
                        "id": "tbl",
                        "kind": "table",
                        "data": {"cell_user_data": [{"row": 0, "col": 0, "symbol": "&ud"}]},
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="html")
    assert res.ok, res.diagnostics
    files = {f.path: f.content for f in res.files}
    css = files["styles.css"]
    html = files["index.html"]

    assert "html, body { display: flex; flex-direction: column;" in css
    assert "width: 100dvw; height: 100dvh;" in css
    assert ".ss-screen > .ss-node { flex: 1 1 auto; min-width: 0; min-height: 0; }" in css
    assert "border-bottom-style: solid; border-bottom-width: 2px;" in css
    assert "border-right-style: solid; border-right-width: 2px;" in css
    assert "margin-left: 8px; margin-right: 8px;" in css
    assert "margin-top: 4px; margin-bottom: 4px;" in css
    assert "min-width: 200px;" in css
    assert "max-height: 1200px;" in css
    assert "letter-spacing: 1px;" in css
    assert "line-height: calc(1em + 4px);" in css
    assert "text-decoration: underline line-through;" in css
    assert "outline-color: #89B4FA;" in css
    assert "outline-offset: 3px;" in css
    assert "box-shadow: 0px 4px 12px 1px #000000;" in css
    assert "overflow: hidden;" in css
    assert "transform: translate(12px, -4px) rotate(15deg) skew(2deg, 0deg) scale(1.25);" in css
    assert "--ss-anim-dur: 250ms;" in css
    assert "--ss-anim-ease: cubic-bezier(0.2, 0, 0.4, 1);" in css
    assert ".ss-kind-tabview { display: flex; flex-direction: column; min-height: 0; }" in css

    assert 'data-bind-src="img_ptr"' in html
    assert "data-bind-style-prop=" in html
    assert "data-bind-style-class=" in html
    assert 'data-bind-span-text="status"' in html
    assert 'data-tab-slot="ta"' in html
    assert "data-bind-span-text" in html
    assert 'data-sort="kind"' in html
    assert 'data-environment="&amp;env_ibl"' in html
    assert 'data-cell-user-data="1"' in html
    assert "data-bind-style-prop" in html
