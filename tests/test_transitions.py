"""Tests for declarative style transitions and screen-load transitions."""

from __future__ import annotations

import json
from pathlib import Path

from typer.testing import CliRunner

from shapeshifter_py.cli import app
from shapeshifter_py.pipeline import compile_json_text
from shapeshifter_py.transitions import lvgl_style_prop_consts

runner = CliRunner()
_REPO_ROOT = Path(__file__).resolve().parents[1]


def test_style_class_and_inline_transitions_dedup_and_emit_lvgl_and_html() -> None:
    doc = {
        "version": "1.0.0",
        "style_classes": {
            "btn_anim": {
                "main": {
                    "default": {
                        "bg_color": "#1E1E2E",
                        "text_color": "#CDD6F4",
                        "transition": {
                            "props": ["bg_color", "text_color"],
                            "duration_ms": 150,
                            "delay_ms": 10,
                            "easing": "ease_out",
                        },
                    },
                    "hovered": {"bg_color": "#313244"},
                }
            }
        },
        "screen": {
            "id": "home",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "btn_cls",
                        "kind": "button",
                        "classes": ["btn_anim"],
                        "children": [
                            {"id": "lbl_1", "kind": "label", "properties": {"text": "Class"}}
                        ],
                    },
                    {
                        "id": "btn_inline_same",
                        "kind": "button",
                        "styles": {
                            "main": {
                                "default": {
                                    "transition": {
                                        "props": ["bg_color", "text_color"],
                                        "duration_ms": 150,
                                        "delay_ms": 10,
                                        "easing": "ease_out",
                                    }
                                }
                            }
                        },
                    },
                    {
                        "id": "btn_inline_scale",
                        "kind": "button",
                        "styles": {
                            "main": {
                                "default": {
                                    "transition": {
                                        "props": ["transform_scale", "pad_all"],
                                        "duration_ms": 180,
                                        "easing": "overshoot",
                                    }
                                }
                            }
                        },
                    },
                ],
            },
        },
    }
    lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert lvgl.ok, lvgl.diagnostics
    c_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.c")
    assert "static const lv_style_prop_t ui_trans_props_0[]" in c_src
    assert "static lv_style_transition_dsc_t ui_trans_0;" in c_src
    assert (
        "lv_style_transition_dsc_init(&ui_trans_0, ui_trans_props_0, "
        "lv_anim_path_ease_out, 150, 10, NULL);"
    ) in c_src
    assert (
        "lv_style_transition_dsc_init(&ui_trans_1, ui_trans_props_1, "
        "lv_anim_path_overshoot, 180, 0, NULL);"
    ) in c_src
    # Class and identical inline button reuse ui_trans_0; scale button gets ui_trans_1.
    assert "lv_style_set_transition(&ui_style_btn_anim_main_default, &ui_trans_0);" in c_src
    assert (
        "lv_obj_set_style_transition(ui_btn_inline_same, &ui_trans_0, "
        "LV_PART_MAIN | LV_STATE_DEFAULT);"
    ) in c_src
    assert (
        "lv_obj_set_style_transition(ui_btn_inline_scale, &ui_trans_1, "
        "LV_PART_MAIN | LV_STATE_DEFAULT);"
    ) in c_src
    assert "LV_STYLE_TRANSFORM_SCALE_X, LV_STYLE_TRANSFORM_SCALE_Y" in c_src
    assert "LV_STYLE_PAD_TOP, LV_STYLE_PAD_BOTTOM, LV_STYLE_PAD_LEFT, LV_STYLE_PAD_RIGHT" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    css = next(f.content for f in html_res.files if f.path == "styles.css")
    assert "transition: background-color 150ms ease-out 10ms, color 150ms ease-out 10ms;" in css
    assert "cubic-bezier(0.34, 1.56, 0.64, 1)" in css


def test_screen_transition_lvgl_and_html() -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "home",
            "root": {
                "id": "go_settings",
                "kind": "button",
                "navigate_to": "settings",
                "screen_transition": {
                    "type": "fade_in",
                    "duration_ms": 200,
                    "delay_ms": 25,
                    "auto_delete": True,
                },
            },
        },
        "screens": [
            {
                "id": "settings",
                "root": {
                    "id": "go_home",
                    "kind": "button",
                    "navigate_to": "home",
                    "screen_transition": {
                        "type": "move_right",
                        "duration_ms": 180,
                        "auto_delete": False,
                    },
                },
            }
        ],
    }
    lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert lvgl.ok, lvgl.diagnostics
    c_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.c")
    assert "lv_screen_load_anim(next, LV_SCREEN_LOAD_ANIM_FADE_IN, 200, 25, true);" in c_src
    assert "lv_screen_load_anim(next, LV_SCREEN_LOAD_ANIM_MOVE_RIGHT, 180, 0, false);" in c_src
    assert "ui_nav_to_settings_fade_in_200_25_1" in c_src
    assert "ui_nav_to_home_move_right_180_0_0" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    css = next(f.content for f in html_res.files if f.path == "styles.css")
    assert 'data-nav-anim="fade_in"' in index
    assert 'data-nav-duration="200"' in index
    assert 'data-nav-delay="25"' in index
    assert "@keyframes ss-fade-in" in css
    assert "@keyframes ss-move-right" in css


def test_transition_validation_errors() -> None:
    bad_style = {
        "version": "1.0.0",
        "screen": {
            "id": "home",
            "root": {
                "id": "btn",
                "kind": "button",
                "styles": {
                    "main": {
                        "default": {
                            "transition": {
                                "props": ["nonexistent"],
                                "duration_ms": 100,
                            }
                        }
                    }
                },
            },
        },
    }
    res1 = compile_json_text(json.dumps(bad_style))
    assert not res1.ok
    assert any(d.code == "invalid-transition" for d in res1.diagnostics)

    bad_easing = {
        "version": "1.0.0",
        "screen": {
            "id": "home",
            "root": {
                "id": "btn",
                "kind": "button",
                "styles": {
                    "main": {
                        "default": {
                            "transition": {
                                "props": ["bg_color"],
                                "duration_ms": 100,
                                "easing": "wobble",
                            }
                        }
                    }
                },
            },
        },
    }
    res2 = compile_json_text(json.dumps(bad_easing))
    assert not res2.ok
    assert any(d.code == "invalid-transition" for d in res2.diagnostics)

    orphan_screen_trans = {
        "version": "1.0.0",
        "screen": {
            "id": "home",
            "root": {
                "id": "btn",
                "kind": "button",
                "screen_transition": {"type": "fade_in", "duration_ms": 200},
            },
        },
    }
    res3 = compile_json_text(json.dumps(orphan_screen_trans))
    assert not res3.ok
    assert any("screen_transition requires navigate_to" in d.message for d in res3.diagnostics)

    bad_anim_type = {
        "version": "1.0.0",
        "screen": {
            "id": "home",
            "root": {
                "id": "btn",
                "kind": "button",
                "navigate_to": "home",
                "screen_transition": {"type": "spin_wildly", "duration_ms": 200},
            },
        },
    }
    res4 = compile_json_text(json.dumps(bad_anim_type))
    assert not res4.ok
    assert any(d.code == "invalid-enum-value" for d in res4.diagnostics)


def test_filebadger_multipage_and_transitions(tmp_path: Path) -> None:
    app_json = _REPO_ROOT / "examples" / "filebadger" / "app.json"
    out_lvgl = tmp_path / "fb_lvgl"
    res = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_lvgl)])
    assert res.exit_code == 0, res.stderr
    c_src = (out_lvgl / "ui_lvgl.c").read_text(encoding="utf-8")
    assert "void ui_create_screen_filebadger(lv_obj_t *parent)" in c_src
    assert "void ui_create_screen_settings(lv_obj_t *parent)" in c_src
    assert "lv_screen_load_anim(next, LV_SCREEN_LOAD_ANIM_FADE_IN, 200, 0, true);" in c_src
    assert "lv_screen_load_anim(next, LV_SCREEN_LOAD_ANIM_MOVE_RIGHT, 220, 0, true);" in c_src
    assert "lv_style_transition_dsc_init(" in c_src

    out_html = tmp_path / "fb_html"
    hres = runner.invoke(app, ["convert", str(app_json), "--to", "html", "-o", str(out_html)])
    assert hres.exit_code == 0, hres.stderr
    index = (out_html / "index.html").read_text(encoding="utf-8")
    css = (out_html / "styles.css").read_text(encoding="utf-8")
    assert 'id="screen-filebadger"' in index
    assert 'id="screen-settings"' in index
    assert "transition:" in css
    assert "@keyframes ss-fade-in" in css


def test_shorthand_dedup() -> None:
    assert lvgl_style_prop_consts(("pad_hor", "pad_left")) == (
        "LV_STYLE_PAD_LEFT",
        "LV_STYLE_PAD_RIGHT",
    )
