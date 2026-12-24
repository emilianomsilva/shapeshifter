"""Tests for Wave C: trigger animations, overlays, i18n, and shortcut dispatch."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.motion import parse_shortcut
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _wave_c_doc() -> dict[str, object]:
    return {
        "version": "1.0.0",
        "default_language": "en",
        "translations": {
            "en": {"hello": "Hello", "open_modal": "Open Dialog", "close": "Close"},
            "es": {"hello": "Hola", "open_modal": "Abrir Diálogo", "close": "Cerrar"},
        },
        "overlays": [
            {
                "id": "confirm_dlg",
                "title": "Confirm",
                "modal": True,
                "scrim_color": "#000000",
                "scrim_opa": 160,
                "root": {
                    "id": "dlg_card",
                    "kind": "obj",
                    "size": {"width": 320, "height": 180},
                    "layout": {"align": "center"},
                    "styles": {"main": {"default": {"bg_color": "#1E1E2E", "radius": 8}}},
                    "children": [
                        {
                            "id": "dlg_btn_close",
                            "kind": "button",
                            "close_overlay": True,
                            "input": {"shortcut": "Escape"},
                            "children": [
                                {
                                    "id": "dlg_btn_close_lbl",
                                    "kind": "label",
                                    "properties": {"text": "t:close"},
                                }
                            ],
                        }
                    ],
                },
            }
        ],
        "screen": {
            "id": "home",
            "title": "Wave C",
            "width": 640,
            "height": 480,
            "root": {
                "id": "root_box",
                "kind": "obj",
                "size": {"width": "100%", "height": "100%"},
                "children": [
                    {
                        "id": "hero_lbl",
                        "kind": "label",
                        "properties": {"text": "t:hello"},
                        "animations": [
                            {
                                "trigger": "on_load",
                                "prop": "opa",
                                "from": 0,
                                "to": 255,
                                "duration_ms": 300,
                                "delay_ms": 50,
                                "easing": "ease_out",
                                "repeat_count": 1,
                                "reverse_duration_ms": 0,
                            },
                            {
                                "trigger": "on_hover",
                                "prop": "translate_y",
                                "from": 0,
                                "to": -4,
                                "duration_ms": 120,
                                "easing": "ease_in_out",
                                "reverse_duration_ms": 120,
                            },
                        ],
                    },
                    {
                        "id": "btn_open",
                        "kind": "button",
                        "open_overlay": "confirm_dlg",
                        "input": {"focusable": True, "shortcut": "Ctrl+K"},
                        "animations": [
                            {
                                "trigger": "on_click",
                                "prop": "transform_scale",
                                "from": 256,
                                "to": 230,
                                "duration_ms": 80,
                                "reverse_duration_ms": 80,
                            }
                        ],
                        "children": [
                            {
                                "id": "btn_open_lbl",
                                "kind": "label",
                                "properties": {"text": "t:open_modal"},
                            }
                        ],
                    },
                    {
                        "id": "btn_ping",
                        "kind": "button",
                        "events": {"clicked": "on_ping"},
                        "input": {"shortcut": "Alt+P"},
                    },
                ],
            },
        },
    }


def test_parse_shortcut() -> None:
    assert parse_shortcut("Ctrl+K") == (1, "'k'")
    assert parse_shortcut("Ctrl+Shift+N") == (3, "'n'")
    assert parse_shortcut("Alt+Left") == (4, "LV_KEY_LEFT")
    assert parse_shortcut("Escape") == (0, "LV_KEY_ESC")
    assert parse_shortcut("F5") is None


def test_wave_c_lvgl_and_html_emission() -> None:
    doc = _wave_c_doc()
    lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert lvgl.ok, lvgl.diagnostics
    h_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.c")

    # Animations & timeline
    assert "static void ui_anim_exec_opa(void *obj, int32_t val)" in c_src
    assert "static void ui_anim_exec_translate_y(void *obj, int32_t val)" in c_src
    assert "static void ui_anim_exec_transform_scale(void *obj, int32_t val)" in c_src
    assert "lv_anim_timeline_create();" in c_src
    assert "lv_anim_timeline_start(ui_tl_home);" in c_src
    assert "lv_anim_set_reverse_duration(" in c_src
    assert "LV_EVENT_HOVER_OVER" in c_src
    assert "LV_EVENT_CLICKED" in c_src

    # Overlays
    assert "lv_obj_t *ui_open_overlay_confirm_dlg(void);" in h_src
    assert "void ui_close_overlay_confirm_dlg(void);" in h_src
    assert "lv_obj_create(lv_layer_top());" in c_src
    assert "LV_EVENT_DELETE" in c_src
    assert "ui_open_overlay_cb_confirm_dlg" in c_src
    assert "ui_close_overlay_cb_confirm_dlg" in c_src

    # Non-modal overlay passes pointer events through
    non_modal_doc = json.loads(json.dumps(doc))
    non_modal_doc["overlays"][0]["modal"] = False
    nm_res = compile_json_text(json.dumps(non_modal_doc), target="lvgl")
    assert nm_res.ok, nm_res.diagnostics
    nm_c = next(f.content for f in nm_res.files if f.path == "ui_lvgl.c")
    assert "lv_obj_set_clickable(ui_overlay_confirm_dlg, false);" in nm_c
    assert "lv_obj_set_scrollable(ui_overlay_confirm_dlg, false);" in nm_c

    # Translations
    assert "LV_USE_TRANSLATION" in c_src
    assert "void ui_set_language(const char *lang);" in h_src
    assert "lv_translation_add_static(" in c_src
    assert 'lv_label_set_translation_tag(ui_hero_lbl, "hello");' in c_src

    # Shortcut dispatch
    assert "bool ui_handle_shortcut(uint32_t key, uint8_t mods);" in h_src
    assert "if (mods == 1U && key == (uint32_t)'k')" in c_src
    assert "ui_open_overlay_confirm_dlg();" in c_src
    assert "on_ping(NULL);" in c_src

    # HTML emitter
    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    css = next(f.content for f in html_res.files if f.path == "styles.css")
    assert 'id="overlay-confirm_dlg"' in index
    assert "window.uiOpenOverlay" in index
    assert "window.uiSetLanguage" in index
    assert 'data-i18n="hello"' in index
    assert 'data-shortcut="Ctrl+K"' in index
    assert 'data-click-anim="ss-kf-btn_open-0"' in index
    assert "@keyframes ss-kf-hero_lbl-0" in css


def test_wave_c_validation_errors() -> None:
    bad_anim = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "r",
                "kind": "obj",
                "animations": [
                    {
                        "trigger": "on_sneeze",
                        "prop": "opa",
                        "from": 0,
                        "to": 255,
                    }
                ],
            },
        },
    }
    res1 = compile_json_text(json.dumps(bad_anim))
    assert not res1.ok
    assert any(d.code == "invalid-animation" for d in res1.diagnostics)

    bad_ov = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {"id": "b", "kind": "button", "open_overlay": "ghost"},
        },
    }
    res2 = compile_json_text(json.dumps(bad_ov))
    assert not res2.ok
    assert any(d.code == "unknown-overlay-reference" for d in res2.diagnostics)

    bad_i18n = {
        "version": "1.0.0",
        "translations": {"en": {"hi": "Hi"}},
        "screen": {
            "id": "s",
            "root": {"id": "l", "kind": "label", "properties": {"text": "t:missing"}},
        },
    }
    res3 = compile_json_text(json.dumps(bad_i18n))
    assert not res3.ok
    assert any(d.code == "unknown-translation-key" for d in res3.diagnostics)


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_wave_c_generated_c_compiles_with_werror(tmp_path: Path) -> None:
    res = compile_json_text(json.dumps(_wave_c_doc()), target="lvgl")
    assert res.ok, res.diagnostics
    for emitted in res.files:
        (tmp_path / emitted.path).write_text(emitted.content, encoding="utf-8")

    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = re.sub(r"(#define\s+LV_USE_TRANSLATION\s+)0\b", r"\g<1>1", conf)
    (tmp_path / "lv_conf.h").write_text(conf, encoding="utf-8")

    proc = subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-DLV_CONF_INCLUDE_SIMPLE",
            f"-I{tmp_path}",
            f"-I{_LVGL_DIR}",
            "-c",
            str(tmp_path / "ui_lvgl.c"),
            "-o",
            str(tmp_path / "ui_lvgl.o"),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"gcc failed:\n{proc.stderr}"


def test_overlay_expands_components() -> None:
    doc = {
        "version": "1.0.0",
        "components": {
            "DlgTitle": {
                "params": ["text"],
                "template": {
                    "kind": "label",
                    "properties": {"text": "$text"},
                },
            }
        },
        "overlays": [
            {
                "id": "info_modal",
                "root": {
                    "id": "card",
                    "kind": "obj",
                    "children": [{"component": "DlgTitle", "props": {"text": "Expanded OK"}}],
                },
            }
        ],
        "screen": {
            "id": "main",
            "root": {"id": "btn", "kind": "button", "open_overlay": "info_modal"},
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert 'lv_label_set_text(ui_node_0, "Expanded OK");' in c_src
