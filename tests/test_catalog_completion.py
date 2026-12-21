"""Tests completing LVGL v9.6.1 catalog, data builders, bindings, and widget coverage."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.catalog import STYLE_PROPERTIES, WIDGETS
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _write_lv_conf(out_dir: Path, *, enable_macros: list[str] = ()) -> None:  # type: ignore[assignment]
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    for macro in enable_macros:
        conf = re.sub(rf"(#define\s+{macro}\s+)0\b", r"\g<1>1", conf)
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")


def test_catalog_metadata_tags_special_styles_and_data_setters() -> None:
    special_styles = {k for k, v in STYLE_PROPERTIES.items() if v.get("handled_via") is not None}
    assert special_styles == {
        "anim",
        "bg_grad",
        "bitmap_mask_src",
        "color_filter_dsc",
        "grid_column_dsc_array",
        "grid_row_dsc_array",
        "image_colorkey",
        "text_font",
        "transition",
    }
    remaining_style_gaps = [
        k
        for k, v in STYLE_PROPERTIES.items()
        if v["classification"] == "unsupported" and v.get("handled_via") is None
    ]
    assert remaining_style_gaps == ["enabled"]

    assert WIDGETS["3dtexture"]["properties"]["src"]["classification"] == "property"
    assert WIDGETS["3dtexture"]["properties"]["src"]["setter"] == "lv_3dtexture_set_src"
    assert WIDGETS["image"]["properties"]["bitmap_map_src"]["classification"] == "property"
    assert (
        WIDGETS["image"]["properties"]["bitmap_map_src"]["setter"] == "lv_image_set_bitmap_map_src"
    )

    assert WIDGETS["ime_pinyin"]["functions"]["lv_ime_pinyin_set_dict"]["handled_via"] == (
        "widgets_data"
    )
    assert WIDGETS["lottie"]["functions"]["lv_lottie_set_src_data"]["handled_via"] == (
        "widgets_data"
    )
    assert WIDGETS["canvas"]["functions"]["lv_canvas_set_palette"]["handled_via"] == (
        "widgets_data"
    )
    assert WIDGETS["chart"]["functions"]["lv_chart_set_series_ext_x_array"]["handled_via"] == (
        "widgets_data"
    )


def test_new_data_builders_and_spinbox_bind_emit_and_compile(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "state": {
            "rpm": {"type": "int", "default": 1200, "min": 0, "max": 6000},
        },
        "translations": {
            "en": {"tab_home": "Home", "tab_cfg": "Config"},
            "es": {"tab_home": "Inicio", "tab_cfg": "Config"},
        },
        "screen": {
            "id": "cat_complete",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "img_mask",
                        "kind": "image",
                        "properties": {
                            "src": "&logo_img",
                            "bitmap_map_src": "&logo_alpha_map",
                        },
                    },
                    {
                        "id": "cv_pal",
                        "kind": "canvas",
                        "data": {
                            "width": 32,
                            "height": 32,
                            "palette": [
                                {"index": 0, "color": "#000000", "opa": 0},
                                {"index": 1, "color": "#89B4FA", "opa": 255},
                            ],
                        },
                    },
                    {
                        "id": "scatter",
                        "kind": "chart",
                        "properties": {"type": "scatter"},
                        "data": {
                            "series": [
                                {
                                    "color": "#A6E3A1",
                                    "x_values": [0, 10, 20, 30],
                                    "values": [5, 15, 10, 25],
                                }
                            ]
                        },
                    },
                    {
                        "id": "tv",
                        "kind": "tabview",
                        "data": {
                            "tabs": [
                                {"name": "Overview", "event": "on_tab_overview"},
                                {"translation_tag": "tab_cfg"},
                            ],
                            "active": 1,
                        },
                    },
                    {
                        "id": "tlv",
                        "kind": "tileview",
                        "data": {
                            "tiles": [
                                {"col": 0, "row": 0, "dir": "right"},
                                {"col": 1, "row": 0, "dir": ["left", "bottom"]},
                            ],
                            "active": {"col": 1, "row": 0},
                        },
                    },
                    {
                        "id": "mb",
                        "kind": "msgbox",
                        "data": {
                            "title": "Confirm",
                            "text": "Apply changes?",
                            "close_button": True,
                            "header_buttons": [{"icon": "&hdr_icon", "event": "on_mb_hdr"}],
                            "footer_buttons": [
                                {"text": "Cancel"},
                                {"text": "OK", "event": "on_mb_ok"},
                            ],
                        },
                    },
                    {
                        "id": "lot",
                        "kind": "lottie",
                        "data": {
                            "width": 64,
                            "height": 64,
                            "src_data": "&spinner_lottie",
                        },
                    },
                    {
                        "id": "lot_file",
                        "kind": "lottie",
                        "data": {
                            "width": 48,
                            "height": 48,
                            "src_file": "anim.json",
                        },
                    },
                    {
                        "id": "pinyin",
                        "kind": "ime_pinyin",
                        "data": {"dict": "&custom_py_dict"},
                    },
                    {
                        "id": "rpm_box",
                        "kind": "spinbox",
                        "properties": {"min": 0, "max": 6000},
                        "bind": {"value": "rpm"},
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    h_src = next(f.content for f in res.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")

    assert "extern const lv_image_dsc_t logo_alpha_map;" in h_src
    assert "extern const lv_image_dsc_t hdr_icon;" in h_src
    assert "extern lv_pinyin_dict_t custom_py_dict;" in h_src
    assert "extern const uint8_t spinner_lottie[];" in h_src
    assert "extern const size_t spinner_lottie_size;" in h_src
    assert "extern void on_tab_overview(lv_event_t *e);" in h_src
    assert "extern void on_mb_hdr(lv_event_t *e);" in h_src
    assert "extern void on_mb_ok(lv_event_t *e);" in h_src

    assert "lv_image_set_bitmap_map_src(ui_img_mask, &logo_alpha_map);" in c_src
    assert "lv_canvas_set_palette(ui_cv_pal, 0U, lv_color32_make(0, 0, 0, 0));" in c_src
    assert "lv_canvas_set_palette(ui_cv_pal, 1U, lv_color32_make(137, 180, 250, 255));" in c_src
    assert "lv_chart_set_series_ext_x_array(ui_scatter," in c_src
    assert 'lv_tabview_add_tab(ui_tv, "Overview");' in c_src
    assert 'lv_tabview_set_tab_translation_tag(ui_tv, "tab_cfg");' in c_src
    assert "lv_tabview_set_active(ui_tv, 1U, LV_ANIM_OFF);" in c_src
    assert "lv_tileview_add_tile(ui_tlv, 1U, 0U, LV_DIR_LEFT | LV_DIR_BOTTOM);" in c_src
    assert "lv_tileview_set_tile_by_index(ui_tlv, 1U, 0U, LV_ANIM_OFF);" in c_src
    assert 'lv_msgbox_add_title(ui_mb, "Confirm");' in c_src
    assert "lv_msgbox_add_close_button(ui_mb);" in c_src
    assert "lv_msgbox_add_header_button(ui_mb, &hdr_icon);" in c_src
    assert 'lv_msgbox_add_footer_button(ui_mb, "OK");' in c_src
    assert "lv_lottie_set_src_data(ui_lot, spinner_lottie, spinner_lottie_size);" in c_src
    assert 'lv_lottie_set_src_file(ui_lot_file, "anim.json");' in c_src
    assert "lv_ime_pinyin_set_dict(ui_pinyin, &custom_py_dict);" in c_src
    assert "lv_spinbox_bind_value(ui_rpm_box, ui_get_subject_rpm());" in c_src
    assert "#if !defined(LV_USE_TRANSLATION) || !(LV_USE_TRANSLATION)" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    assert "Overview" in index
    assert "Confirm" in index
    assert 'data-tiles="2"' in index
    assert 'data-lottie-src="&amp;spinner_lottie"' in index
    assert 'data-pinyin-dict="&amp;custom_py_dict"' in index

    if shutil.which("gcc") is not None:
        for f in res.files:
            (tmp_path / f.path).write_text(f.content, encoding="utf-8")
        _write_lv_conf(
            tmp_path,
            enable_macros=[
                "LV_USE_TRANSLATION",
                "LV_USE_IME_PINYIN",
                "LV_USE_LOTTIE",
                "LV_USE_VECTOR_GRAPHIC",
                "LV_USE_THORVG",
                "LV_USE_MATRIX",
                "LV_USE_FLOAT",
            ],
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
        assert proc.returncode == 0, f"gcc failed:\n{proc.stderr}"


def test_deprecated_win_data_builder_and_3dtexture_src(tmp_path: Path) -> None:
    win_doc = {
        "version": "1.0.0",
        "screen": {
            "id": "win_and_3d",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "w",
                        "kind": "win",
                        "data": {
                            "title": "Settings",
                            "buttons": [{"icon": "&close_ic", "width": 36, "event": "on_win_btn"}],
                        },
                    },
                    {
                        "id": "tex",
                        "kind": "3dtexture",
                        "properties": {"src": 42},
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(win_doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert 'lv_win_add_title(ui_w, "Settings");' in c_src
    assert "lv_win_add_button(ui_w, &close_ic, 36);" in c_src
    assert "lv_3dtexture_set_src(ui_tex, 42);" in c_src

    html_res = compile_json_text(json.dumps(win_doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    assert "Settings" in index

    if shutil.which("gcc") is not None:
        win_only = {
            "version": "1.0.0",
            "screen": {
                "id": "win_only",
                "root": win_doc["screen"]["root"]["children"][0],  # type: ignore[index]
            },
        }
        wres = compile_json_text(json.dumps(win_only), target="lvgl")
        assert wres.ok, wres.diagnostics
        for f in wres.files:
            (tmp_path / f.path).write_text(f.content, encoding="utf-8")
        _write_lv_conf(tmp_path)
        proc = subprocess.run(
            [
                "gcc",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-Wno-error=deprecated-declarations",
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


@pytest.mark.parametrize(
    ("kind", "data"),
    [
        ("tabview", {"tabs": [], "active": 0}),
        ("tabview", {"tabs": [{"name": "A"}], "active": 2}),
        ("tabview", {"tabs": [{}]}),
        ("tileview", {"tiles": [{"col": 300, "row": 0}]}),
        ("tileview", {"tiles": [{"col": 0, "row": 0, "dir": "diagonal"}]}),
        ("msgbox", {"header_buttons": [{"icon": "not_a_ref"}]}),
        ("msgbox", {"footer_buttons": [{"text": "OK", "event": "1bad"}]}),
        ("win", {"buttons": [{"width": 0}]}),
        ("lottie", {"width": 64, "height": 64}),
        ("lottie", {"width": 64, "height": 64, "src_data": "&a", "src_file": "a.json"}),
        ("ime_pinyin", {"dict": "no_amp"}),
        ("canvas", {"width": 8, "height": 8, "palette": [{"index": 256, "color": "#FFFFFF"}]}),
        ("chart", {"series": [{"color": "#FFFFFF", "x_values": [1], "values": [1, 2]}]}),
    ],
)
def test_new_data_validators_reject_invalid_payloads(kind: str, data: dict[str, object]) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {"id": "bad_data", "root": {"id": "n", "kind": kind, "data": data}},
    }
    res = compile_json_text(json.dumps(doc))
    assert not res.ok
    assert any(d.code == "invalid-widget-data" for d in res.diagnostics)


@pytest.mark.parametrize(
    "kind",
    [
        "arclabel",
        "barcode",
        "calendar_header_arrow",
        "calendar_header_dropdown",
        "checkbox",
        "ffmpeg_player",
        "gif",
        "gstreamer",
        "imagebutton",
        "ime_pinyin",
        "led",
        "msgbox",
        "qrcode",
        "roller",
        "spinner",
        "tabview",
        "tileview",
        "win",
    ],
)
def test_previously_unmentioned_widgets_emit_creator_and_guard(kind: str) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {"id": f"scr_{kind}", "root": {"id": "w", "kind": kind}},
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    creator = WIDGETS[kind]["creator"]["function"]
    assert f"{creator}(" in c_src
    for guard in WIDGETS[kind]["guards"]:
        assert guard in c_src
