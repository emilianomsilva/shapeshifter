"""Tests for Wave B composite data/vector widgets across LVGL, HTML, and gcc."""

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


def _wave_b_doc() -> dict[str, object]:
    return {
        "version": "1.0.0",
        "screen": {
            "id": "widgets_b",
            "title": "Wave B",
            "width": 1024,
            "height": 768,
            "root": {
                "id": "container",
                "kind": "obj",
                "size": {"width": "100%", "height": "100%"},
                "children": [
                    {
                        "id": "sales_chart",
                        "kind": "chart",
                        "size": {"width": 300, "height": 140},
                        "properties": {"type": "line"},
                        "data": {
                            "series": [
                                {
                                    "color": "#89B4FA",
                                    "axis": "primary_y",
                                    "values": [10, 25, 40, 32, 60],
                                },
                                {
                                    "color": "#A6E3A1",
                                    "axis": "secondary_y",
                                    "values": [5, 15, 22, 18, 30],
                                },
                            ]
                        },
                    },
                    {
                        "id": "spark_line",
                        "kind": "line",
                        "data": {"points": [[0, 0], [40, 20], [80, 10], [120, 40]]},
                    },
                    {
                        "id": "keypad",
                        "kind": "buttonmatrix",
                        "size": {"width": 200, "height": 120},
                        "data": {
                            "map": [["1", "2", "3"], ["OK", "Cancel"]],
                            "ctrl_map": [
                                ["none", "checkable", "disabled"],
                                [["width_2", "checked"], "none"],
                            ],
                        },
                    },
                    {
                        "id": "gauge_scale",
                        "kind": "scale",
                        "size": {"width": 180, "height": 40},
                        "data": {
                            "text_src": ["0", "50", "100"],
                            "sections": [
                                {"min": 0, "max": 60, "color": "#A6E3A1", "width": 4},
                                {"min": 60, "max": 100, "color": "#F38BA8", "width": 4},
                            ],
                        },
                    },
                    {
                        "id": "rich_text",
                        "kind": "spangroup",
                        "size": {"width": 260, "height": 40},
                        "data": {
                            "spans": [
                                {"text": "Status: ", "color": "#CDD6F4"},
                                {"text": "ONLINE", "color": "#A6E3A1", "font": "lg"},
                            ]
                        },
                    },
                    {
                        "id": "cal",
                        "kind": "calendar",
                        "size": {"width": 260, "height": 220},
                        "data": {
                            "day_names": ["S", "M", "T", "W", "T", "F", "S"],
                            "highlighted_dates": [
                                {"year": 2026, "month": 12, "day": 25},
                                {"year": 2026, "month": 12, "day": 31},
                            ],
                        },
                    },
                    {
                        "id": "actions_list",
                        "kind": "list",
                        "size": {"width": 200, "height": 140},
                        "data": {
                            "items": [
                                {"kind": "text", "text": "Actions"},
                                {"kind": "button", "text": "Open", "event": "on_list_open"},
                                {"kind": "button", "text": "Save"},
                            ]
                        },
                    },
                    {
                        "id": "app_menu",
                        "kind": "menu",
                        "size": {"width": 260, "height": 160},
                        "data": {
                            "mode_header": "top_fixed",
                            "mode_root_back_button": "disabled",
                            "pages": [
                                {
                                    "id": "root_pg",
                                    "title": "Main",
                                    "items": [
                                        {"text": "Audio", "link_page": "audio_pg"},
                                        {"text": "About", "event": "on_menu_about"},
                                    ],
                                },
                                {
                                    "id": "audio_pg",
                                    "title": "Audio",
                                    "items": [{"text": "Output"}],
                                },
                            ],
                        },
                    },
                    {
                        "id": "custom_kb",
                        "kind": "keyboard",
                        "size": {"width": 300, "height": 100},
                        "data": {
                            "mode": "number",
                            "map": [["7", "8", "9"], ["4", "5", "6"]],
                        },
                    },
                    {
                        "id": "dd_sym",
                        "kind": "dropdown",
                        "properties": {"options": "A\nB\nC"},
                        "data": {"symbol": "v"},
                    },
                ],
            },
        },
    }


def test_wave_b_lvgl_and_html_emission() -> None:
    doc = _wave_b_doc()
    lvgl = compile_json_text(json.dumps(doc), target="lvgl")
    assert lvgl.ok, lvgl.diagnostics
    h_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in lvgl.files if f.path == "ui_lvgl.c")

    assert "extern void on_list_open(lv_event_t *e);" in h_src
    assert "extern void on_menu_about(lv_event_t *e);" in h_src
    assert "lv_chart_set_point_count(ui_sales_chart, 5);" in c_src
    assert "lv_chart_set_series_ext_y_array(ui_sales_chart," in c_src
    assert "lv_line_set_points(ui_spark_line, ui_spark_line_pts, 4);" in c_src
    assert "lv_buttonmatrix_set_map(ui_keypad, ui_keypad_map);" in c_src
    assert "lv_buttonmatrix_set_ctrl_map(ui_keypad, ui_keypad_ctrl);" in c_src
    assert "lv_scale_set_text_src(ui_gauge_scale, ui_gauge_scale_txt);" in c_src
    assert "lv_scale_set_section_style_indicator(ui_gauge_scale," in c_src
    assert "lv_spangroup_add_span(ui_rich_text);" in c_src
    assert "lv_calendar_set_day_names(ui_cal, ui_cal_days);" in c_src
    assert "lv_calendar_set_highlighted_dates(ui_cal, ui_cal_hl, 2);" in c_src
    assert 'lv_list_add_text(ui_actions_list, "Actions");' in c_src
    assert "lv_menu_set_load_page_event(ui_app_menu," in c_src
    assert "lv_keyboard_set_map(ui_custom_kb, LV_KEYBOARD_MODE_NUMBER," in c_src
    assert 'lv_dropdown_set_symbol(ui_dd_sym, "v");' in c_src
    assert "LV_FONT_MONTSERRAT_18" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    index = next(f.content for f in html_res.files if f.path == "index.html")
    assert "<polyline" in index
    assert 'class="ss-btnm-key"' in index
    assert "ONLINE" in index
    assert "Actions" in index


def test_wave_b_validation_errors() -> None:
    wrong_kind = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {"id": "r", "kind": "label", "data": {"series": []}},
        },
    }
    res1 = compile_json_text(json.dumps(wrong_kind))
    assert not res1.ok
    assert any(d.code == "invalid-widget-data" for d in res1.diagnostics)

    bad_menu_link = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "m",
                "kind": "menu",
                "data": {
                    "pages": [
                        {
                            "id": "p1",
                            "items": [{"text": "Go", "link_page": "missing_pg"}],
                        }
                    ]
                },
            },
        },
    }
    res2 = compile_json_text(json.dumps(bad_menu_link))
    assert not res2.ok
    assert any("missing_pg" in d.message for d in res2.diagnostics)

    bad_ctrl = {
        "version": "1.0.0",
        "screen": {
            "id": "s",
            "root": {
                "id": "b",
                "kind": "buttonmatrix",
                "data": {"map": [["A", "B"]], "ctrl_map": [["none"]]},
            },
        },
    }
    res3 = compile_json_text(json.dumps(bad_ctrl))
    assert not res3.ok
    assert any(d.code == "invalid-widget-data" for d in res3.diagnostics)


def _compile_wave_b_doc(doc: dict[str, object], out_dir: Path, *, strict_deprec: bool) -> None:
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    out_dir.mkdir(parents=True, exist_ok=True)
    for emitted in res.files:
        (out_dir / emitted.path).write_text(emitted.content, encoding="utf-8")

    c_src = (out_dir / "ui_lvgl.c").read_text(encoding="utf-8")
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    for font_macro in sorted(set(re.findall(r"LV_FONT_MONTSERRAT_\d+", c_src))):
        conf = re.sub(rf"(#define\s+{font_macro}\s+)0\b", r"\g<1>1", conf)
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")

    flags = ["-std=c11", "-Wall", "-Wextra", "-Werror"]
    if not strict_deprec:
        flags.append("-Wno-error=deprecated-declarations")
    proc = subprocess.run(
        [
            "gcc",
            *flags,
            "-DLV_CONF_INCLUDE_SIMPLE",
            f"-I{out_dir}",
            f"-I{_LVGL_DIR}",
            "-c",
            str(out_dir / "ui_lvgl.c"),
            "-o",
            str(out_dir / "ui_lvgl.o"),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"gcc failed:\n{proc.stderr}"
    if not strict_deprec:
        unexpected = [
            line
            for line in proc.stderr.splitlines()
            if "deprecated" in line and "lv_list" not in line and "lv_menu" not in line
        ]
        assert unexpected == [], f"unexpected deprecated warnings:\n{unexpected}"


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_wave_b_generated_c_compiles_with_werror(tmp_path: Path) -> None:
    # Full 10-widget doc compiles cleanly; only LVGL v9.6.1's deprecated
    # lv_list and lv_menu widgets emit deprecation warnings.
    full_doc = _wave_b_doc()
    _compile_wave_b_doc(full_doc, tmp_path / "full", strict_deprec=False)

    # All 8 non-deprecated Wave B widgets compile with zero warnings under -Werror.
    screen = full_doc["screen"]
    assert isinstance(screen, dict)
    root = screen["root"]
    assert isinstance(root, dict)
    children = [c for c in root["children"] if c["kind"] not in {"list", "menu"}]
    strict_doc = {
        **full_doc,
        "screen": {**screen, "root": {**root, "children": children}},
    }
    _compile_wave_b_doc(strict_doc, tmp_path / "strict", strict_deprec=True)
