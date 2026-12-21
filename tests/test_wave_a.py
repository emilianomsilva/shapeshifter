"""Tests for Wave A LVGL v9.6.1 capabilities.

Covers:
- Reactive data binding (lv_observer / lv_subject_t + HTML reactive JS)
- Typed widget handle structs (ui_<screen>_t + _ex creator)
- Runtime theme switching (ui_set_theme / ui_theme_id_t + HTML uiSetTheme)
- Multi-stop gradients (bg_grad -> lv_grad_dsc_t + CSS gradients)
- gcc -std=c11 -Wall -Wextra compile smoke verification against vendor/lvgl/
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _wave_a_doc() -> dict[str, object]:
    return {
        "version": "1.0.0",
        "theme": "mocha",
        "themes": {
            "mocha": {
                "bg_base": "#11111B",
                "bg_surface": "#1E1E2E",
                "fg_primary": "#CDD6F4",
                "accent": "#89B4FA",
            },
            "latte": {
                "bg_base": "#EFF1F5",
                "bg_surface": "#E6E9EF",
                "fg_primary": "#4C4F69",
                "accent": "#1E66F5",
            },
        },
        "state": {
            "volume": {"type": "int", "default": 42, "min": 0, "max": 100},
            "muted": {"type": "bool", "default": False},
            "title": {"type": "string", "default": "Shapeshifter", "buffer_size": 64},
        },
        "style_classes": {
            "card": {
                "main": {
                    "default": {
                        "bg_color": "$bg_surface",
                        "text_color": "$fg_primary",
                        "radius": 8,
                    }
                }
            },
            "accent_grad": {
                "main": {
                    "default": {
                        "bg_grad": {
                            "dir": "ver",
                            "stops": [
                                {"color": "#1E1E2E", "frac": 0, "opa": 255},
                                {"color": "#89B4FA", "frac": 255, "opa": 220},
                            ],
                        }
                    }
                }
            },
        },
        "screen": {
            "id": "mixer",
            "title": "Mixer",
            "width": 640,
            "height": 400,
            "background_color": "$bg_base",
            "root": {
                "id": "panel",
                "kind": "obj",
                "classes": ["card"],
                "size": {"width": "100%", "height": "100%"},
                "children": [
                    {
                        "id": "header_bg",
                        "kind": "obj",
                        "classes": ["accent_grad"],
                        "size": {"width": "100%", "height": 48},
                    },
                    {
                        "id": "lbl_title",
                        "kind": "label",
                        "bind": {"text": "title"},
                        "properties": {"text": "Fallback"},
                    },
                    {
                        "id": "lbl_vol",
                        "kind": "label",
                        "bind": {
                            "text": {"subject": "volume", "fmt": "%d%%"},
                            "hidden_if": {"subject": "muted", "eq": True},
                        },
                        "properties": {"text": "42%"},
                    },
                    {
                        "id": "sl_vol",
                        "kind": "slider",
                        "size": {"width": 200, "height": 14},
                        "bind": {
                            "value": "volume",
                            "disabled_if": "muted",
                        },
                        "properties": {"min": 0, "max": 100, "value": 42},
                    },
                    {
                        "id": "sw_mute",
                        "kind": "switch",
                        "bind": {"checked": "muted"},
                    },
                ],
            },
        },
    }


def test_wave_a_lvgl_and_html_emission() -> None:
    doc = _wave_a_doc()
    lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert lvgl.ok, lvgl.diagnostics
    h_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.c")

    # Handle struct + _ex creator + backwards-compatible wrapper
    assert "typedef struct {" in h_src
    assert "} ui_mixer_t;" in h_src
    assert "lv_obj_t *sl_vol;" in h_src
    assert "void ui_create_screen_mixer_ex(lv_obj_t *parent, ui_mixer_t *handles);" in h_src
    assert "if (handles) handles->sl_vol = ui_sl_vol;" in c_src

    # Runtime theme switching
    assert "UI_THEME_LATTE = 0" in h_src
    assert "UI_THEME_MOCHA = 1" in h_src
    assert "void ui_set_theme(ui_theme_id_t theme);" in h_src
    assert "lv_obj_report_style_change(NULL);" in c_src
    assert "ui_style_screen_bg_mixer" in c_src

    # Reactive subjects & bindings
    assert "LV_USE_OBSERVER" in c_src
    assert "void ui_init_subjects(void);" in h_src
    assert "lv_subject_t *ui_get_subject_volume(void);" in h_src
    assert "ui_subj_volume = lv_subject_create(LV_SUBJECT_TYPE_INT);" in c_src
    assert "lv_subject_set_min_value_int(ui_subj_volume, 0);" in c_src
    assert "lv_subject_set_max_value_int(ui_subj_volume, 100);" in c_src
    assert "lv_subject_set_int(ui_subj_volume, 42);" in c_src
    assert "lv_subject_set_int(ui_subj_muted, 0);" in c_src
    assert "ui_subj_title = lv_subject_create(LV_SUBJECT_TYPE_STRING);" in c_src
    assert 'lv_subject_set_string(ui_subj_title, "Shapeshifter");' in c_src
    assert 'lv_label_bind_text(ui_lbl_vol, ui_get_subject_volume(), "%d%%");' in c_src
    assert "lv_slider_bind_value(ui_sl_vol, ui_get_subject_volume());" in c_src
    assert "lv_obj_bind_checked(ui_sw_mute, ui_get_subject_muted());" in c_src
    assert "lv_obj_bind_bool(ui_lbl_vol, ui_get_subject_muted(), lv_obj_set_hidden);" in c_src
    assert "lv_obj_bind_bool(ui_sl_vol, ui_get_subject_muted(), lv_obj_set_disabled);" in c_src

    # Multi-stop gradient
    assert "static lv_grad_dsc_t ui_grad_0;" in c_src
    assert "lv_grad_vertical_init(&ui_grad_0);" in c_src
    assert "lv_grad_init_stops(&ui_grad_0, ui_grad_0_c, ui_grad_0_o, ui_grad_0_f, 2);" in c_src
    assert "lv_style_set_bg_grad(&ui_style_accent_grad_main_default, &ui_grad_0);" in c_src

    # HTML emitter
    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    css = next(f.content for f in html_res.files if f.path == "styles.css")
    assert "var(--tok-bg_surface, #1E1E2E)" in css
    assert "var(--tok-bg_base, #11111B)" in css
    assert "background-image: linear-gradient(to bottom," in css
    assert "window.uiSetTheme" in index
    assert "window.uiState =" in index
    assert "window.uiSetState" in index
    assert 'data-bind-value="volume"' in index
    assert 'data-bind-checked="muted"' in index


def test_wave_a_validation_errors() -> None:
    bad_state = {
        "version": "1.0.0",
        "state": {"bad": {"type": "int", "default": 150, "min": 0, "max": 100}},
        "screen": {"id": "s", "root": {"id": "r", "kind": "obj"}},
    }
    res1 = compile_json_text(json.dumps(bad_state))
    assert not res1.ok
    assert any(d.code == "invalid-value" for d in res1.diagnostics)

    bad_bind = {
        "version": "1.0.0",
        "state": {"msg": {"type": "string", "default": "hi"}},
        "screen": {
            "id": "s",
            "root": {
                "id": "sl",
                "kind": "slider",
                "bind": {"value": "msg"},
            },
        },
    }
    res2 = compile_json_text(json.dumps(bad_bind))
    assert not res2.ok
    assert any(d.code == "invalid-binding" for d in res2.diagnostics)

    unknown_subj = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "lbl",
                "kind": "label",
                "bind": {"text": "missing"},
            },
        },
    }
    res3 = compile_json_text(json.dumps(unknown_subj))
    assert not res3.ok
    assert any(d.code == "unknown-state-subject" for d in res3.diagnostics)

    bad_grad = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "r",
                "kind": "obj",
                "styles": {
                    "main": {
                        "default": {
                            "bg_grad": {
                                "dir": "ver",
                                "stops": [{"color": "#112233"}],
                            }
                        }
                    }
                },
            },
        },
    }
    res4 = compile_json_text(json.dumps(bad_grad))
    assert not res4.ok
    assert any(d.code == "invalid-gradient" for d in res4.diagnostics)


def test_wave_a_three_stop_gradient_and_complex_guards() -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "r",
                "kind": "obj",
                "styles": {
                    "main": {
                        "default": {
                            "bg_grad": {
                                "dir": "radial",
                                "stops": [
                                    {"color": "#11111B"},
                                    {"color": "#89B4FA"},
                                    {"color": "#A6E3A1"},
                                ],
                            }
                        }
                    }
                },
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert "LV_USE_DRAW_SW_COMPLEX_GRADIENTS" in c_src
    assert "LV_GRADIENT_MAX_STOPS < 3" in c_src


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_wave_a_generated_c_compiles_cleanly(tmp_path: Path) -> None:
    res = compile_json_text(json.dumps(_wave_a_doc()), target="lvgl")
    assert res.ok, res.diagnostics
    for emitted in res.files:
        (tmp_path / emitted.path).write_text(emitted.content, encoding="utf-8")

    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = re.sub(r"(#define\s+LV_USE_OBSERVER\s+)0\b", r"\g<1>1", conf)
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
