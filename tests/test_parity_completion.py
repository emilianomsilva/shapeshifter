"""Tests for 100% declarative LVGL v9.6.1 parity completion."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.catalog import BASE_FUNCTIONS, WIDGETS
from shapeshifter_py.pipeline import compile_json_text
from shapeshifter_py.transitions import parse_easing

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _write_lv_conf(
    out_dir: Path,
    *,
    enable_macros: tuple[str, ...] = (),
    extra_defines: tuple[str, ...] = (),
) -> None:
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    for macro in enable_macros:
        conf = re.sub(rf"(#define\s+{macro}\s+)0\b", r"\g<1>1", conf)
    if extra_defines:
        conf = "\n".join(f"#define {d}" for d in extra_defines) + "\n" + conf
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")


def test_base_catalog_includes_new_declarative_properties() -> None:
    assert BASE_FUNCTIONS["lv_obj_set_ext_click_area"]["classification"] == "property"
    assert BASE_FUNCTIONS["lv_obj_set_ext_draw_size"]["classification"] == "property"
    assert BASE_FUNCTIONS["lv_obj_bind_style"]["classification"] == "property"
    assert BASE_FUNCTIONS["lv_obj_bind_style_prop"]["classification"] == "property"


def test_parse_easing_supports_custom_cubic_bezier() -> None:
    res = parse_easing("cubic-bezier(0.25, -0.1, 0.5, 1.25)")
    assert res == (
        "lv_anim_path_custom_bezier3",
        (0.25, -0.1, 0.5, 1.25),
        "cubic-bezier(0.25, -0.1, 0.5, 1.25)",
    )
    assert parse_easing("cubic-bezier(1.5, 0, 0.5, 1)") is None
    assert parse_easing("cubic-bezier(0.2, 0, 0.5, 1)", allow_cubic_bezier=False) is None
    assert parse_easing("ease_out") == ("lv_anim_path_ease_out", None, "ease-out")


def test_full_parity_slots_bindings_bezier_and_ext_areas_compile_werror(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "state": {
            "speed": {"type": "int", "default": 40, "min": 0, "max": 120},
            "sec_min": {"type": "int", "default": 0, "min": 0, "max": 120},
            "sec_max": {"type": "int", "default": 80, "min": 0, "max": 120},
            "temp_f": {"type": "float", "default": 21.5, "min": -20.0, "max": 60.0},
            "accent": {"type": "color", "default": "#89B4FA"},
            "icon_ptr": {"type": "pointer", "default": "&dyn_icon"},
            "is_alert": {"type": "bool", "default": False},
            "status_txt": {"type": "string", "default": "OK"},
        },
        "style_classes": {
            "alert_ring": {
                "main": {"default": {"border_color": "#F38BA8", "border_width": 2}},
            }
        },
        "screen": {
            "id": "parity_full",
            "root": {
                "id": "root",
                "kind": "obj",
                "ext_click_area": 8,
                "ext_draw_size": 12,
                "styles": {
                    "main": {
                        "default": {
                            "anim": {
                                "duration_ms": 200,
                                "easing": "cubic-bezier(0.2, 0, 0.4, 1)",
                            }
                        }
                    }
                },
                "animations": [
                    {
                        "trigger": "on_load",
                        "prop": "opa",
                        "from": 0,
                        "to": 255,
                        "duration_ms": 300,
                        "easing": "cubic-bezier(0.25, 0.1, 0.25, 1)",
                    },
                    {
                        "trigger": "on_click",
                        "prop": "translate_y",
                        "from": 0,
                        "to": -6,
                        "duration_ms": 150,
                        "easing": "cubic-bezier(0.3, 1.2, 0.6, 1)",
                    },
                ],
                "children": [
                    {
                        "id": "dyn_img",
                        "kind": "image",
                        "bind": {
                            "src": "icon_ptr",
                            "style_prop": [{"subject": "accent", "prop": "bg_color"}],
                            "style_class": [
                                {"subject": "is_alert", "style_class": "alert_ring", "ref_value": 1}
                            ],
                        },
                    },
                    {
                        "id": "needle_l",
                        "kind": "line",
                        "data": {"points": [[0, 0], [0, 30]]},
                    },
                    {
                        "id": "needle_i",
                        "kind": "image",
                        "properties": {"src": "&needle_src"},
                    },
                    {
                        "id": "sc_line",
                        "kind": "scale",
                        "data": {
                            "sections": [{"min": 0, "max": 80, "color": "#A6E3A1", "width": 3}]
                        },
                        "bind": {
                            "needle_value": {
                                "subject": "speed",
                                "node": "@needle_l",
                                "length": 36,
                            },
                            "section_min": {"subject": "sec_min", "section": 0},
                            "section_max": {"subject": "sec_max", "section": 0},
                        },
                    },
                    {
                        "id": "sc_img",
                        "kind": "scale",
                        "bind": {
                            "needle_value": {"subject": "speed", "node": "@needle_i"},
                        },
                    },
                    {
                        "id": "rich",
                        "kind": "spangroup",
                        "data": {"spans": [{"text": "Status"}]},
                        "bind": {
                            "span_text": {
                                "subject": "status_txt",
                                "span": 0,
                                "fmt": "State: %s",
                            }
                        },
                    },
                    {
                        "id": "tv",
                        "kind": "tabview",
                        "data": {
                            "tabs": [
                                {"id": "tab_a", "name": "A"},
                                {"id": "tab_b", "name": "B"},
                            ],
                            "active": 0,
                        },
                        "children": [
                            {
                                "id": "lbl_a",
                                "kind": "label",
                                "slot": "tab_a",
                                "properties": {"text": "In Tab A"},
                            },
                            {
                                "id": "lbl_b",
                                "kind": "label",
                                "slot": "tab_b",
                                "properties": {"text": "In Tab B"},
                            },
                        ],
                    },
                    {
                        "id": "tlv",
                        "kind": "tileview",
                        "data": {
                            "tiles": [
                                {"id": "t0", "col": 0, "row": 0, "dir": "right"},
                                {"id": "t1", "col": 1, "row": 0, "dir": "left"},
                            ]
                        },
                        "children": [
                            {
                                "id": "tile_lbl",
                                "kind": "label",
                                "slot": "t1",
                                "properties": {"text": "On Tile 1"},
                            }
                        ],
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    h_src = next(f.content for f in res.files if f.path == "ui_lvgl.h")

    assert "extern const lv_image_dsc_t dyn_icon;" in h_src
    assert "lv_obj_set_ext_click_area(ui_root, 8);" in c_src
    assert "lv_obj_set_ext_draw_size(ui_root, 12);" in c_src
    assert "lv_anim_path_custom_bezier3" in c_src
    assert "lv_anim_set_bezier3_param(" in c_src
    assert "LV_SUBJECT_TYPE_FLOAT" in c_src
    assert "LV_SUBJECT_TYPE_COLOR" in c_src
    assert "LV_SUBJECT_TYPE_POINTER" in c_src
    assert "lv_image_bind_src(ui_dyn_img, ui_get_subject_icon_ptr());" in c_src
    assert "lv_obj_bind_style_prop(ui_dyn_img, LV_STYLE_BG_COLOR," in c_src
    assert "lv_obj_bind_style(ui_dyn_img, &ui_style_alert_ring_main_default," in c_src
    assert "lv_scale_bind_line_needle_value(ui_sc_line, ui_needle_l, 36," in c_src
    assert "lv_scale_bind_image_needle_value(ui_sc_img, ui_needle_i," in c_src
    assert "lv_scale_bind_section_min_value(ui_sc_line, ui_sc_line_sec_0," in c_src
    assert "lv_scale_bind_section_max_value(ui_sc_line, ui_sc_line_sec_0," in c_src
    assert (
        "lv_spangroup_bind_span_text(ui_rich, ui_rich_span_0, "
        'ui_get_subject_status_txt(), "State: %s");'
    ) in c_src
    assert "lv_obj_t *ui_lbl_a = lv_label_create(ui_tv_tab_0);" in c_src
    assert "lv_obj_t *ui_lbl_b = lv_label_create(ui_tv_tab_1);" in c_src
    assert "lv_obj_t *ui_tile_lbl = lv_label_create(ui_tlv_tile_1);" in c_src
    assert "#if !defined(LV_USE_FLOAT) || !(LV_USE_FLOAT)" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    assert 'data-slot="tab_a"' in index
    assert 'data-slot="tab_b"' in index
    assert 'data-slot="t1"' in index
    assert "In Tab A" in index
    assert "On Tile 1" in index

    if shutil.which("gcc") is not None:
        for f in res.files:
            (tmp_path / f.path).write_text(f.content, encoding="utf-8")
        _write_lv_conf(tmp_path, enable_macros=("LV_USE_FLOAT",))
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
        assert proc.returncode == 0, f"gcc failed:\n{proc.stderr}"


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_3d_widgets_syntax_check_with_3d_support_enabled(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "widgets_3d",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "tex",
                        "kind": "3dtexture",
                        "properties": {"src": 7, "flip": {"h_flip": True, "v_flip": False}},
                    },
                    {
                        "id": "scene",
                        "kind": "gltf",
                        "properties": {
                            "antialiasing_mode": "dynamic",
                            "background_mode": "solid",
                        },
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    for f in res.files:
        (tmp_path / f.path).write_text(f.content, encoding="utf-8")
    _write_lv_conf(
        tmp_path,
        enable_macros=(
            "LV_USE_3DTEXTURE",
            "LV_USE_GLTF",
            "LV_USE_FLOAT",
            "LV_USE_OPENGLES",
            "LV_USE_MATRIX",
        ),
        extra_defines=("LV_DRAW_HAS_3D_SUPPORT 1",),
    )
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
    assert proc.returncode == 0, f"gcc 3D syntax check failed:\n{proc.stderr}"
    assert WIDGETS["3dtexture"]["creator"]["function"] == "lv_3dtexture_create"
    assert WIDGETS["gltf"]["creator"]["function"] == "lv_gltf_create"


def test_data_symbol_and_slot_validation_errors() -> None:
    bad_slot = {
        "version": "1.0.0",
        "screen": {
            "id": "bad_slot",
            "root": {
                "id": "r",
                "kind": "obj",
                "children": [{"id": "c", "kind": "label", "slot": "nope"}],
            },
        },
    }
    res1 = compile_json_text(json.dumps(bad_slot))
    assert not res1.ok
    assert any(d.code == "invalid-slot" for d in res1.diagnostics)

    bad_tab_slot = {
        "version": "1.0.0",
        "screen": {
            "id": "bad_tab",
            "root": {
                "id": "tv",
                "kind": "tabview",
                "data": {"tabs": [{"id": "a", "name": "A"}]},
                "children": [{"id": "c", "kind": "label", "slot": "missing"}],
            },
        },
    }
    res2 = compile_json_text(json.dumps(bad_tab_slot))
    assert not res2.ok
    assert any(d.code == "unknown-slot" for d in res2.diagnostics)

    collision = {
        "version": "1.0.0",
        "screen": {
            "id": "coll",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {"id": "p", "kind": "ime_pinyin", "data": {"dict": "&ui_root"}},
                    {
                        "id": "l",
                        "kind": "lottie",
                        "data": {"width": 8, "height": 8, "src_data": "&ui_p"},
                    },
                    {
                        "id": "m",
                        "kind": "msgbox",
                        "data": {
                            "footer_buttons": [{"text": "OK", "event": "ui_create_screen_coll"}]
                        },
                    },
                ],
            },
        },
    }
    res3 = compile_json_text(json.dumps(collision))
    assert not res3.ok
    diags = {(d.code, d.path) for d in res3.diagnostics}
    assert ("emitter-symbol-collision", "$.screen.root.children[0].data.dict") in diags
    assert ("emitter-symbol-collision", "$.screen.root.children[1].data.src_data") in diags
    assert (
        "emitter-symbol-collision",
        "$.screen.root.children[2].data.footer_buttons[0].event",
    ) in diags
