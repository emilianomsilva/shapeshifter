"""Tests for 100% declarative lv_obj_* base API coverage."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.catalog import BASE_FUNCTIONS
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"


def _write_lv_conf(out_dir: Path, *, enable_macros: tuple[str, ...]) -> None:
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    for macro in enable_macros:
        conf = re.sub(rf"(#define\s+{macro}\s+)0\b", r"\g<1>1", conf)
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")


def test_base_functions_have_zero_unclassified_declarative_setters() -> None:
    for fn in (
        "lv_obj_set_name_static",
        "lv_obj_set_id",
        "lv_obj_set_user_data",
        "lv_obj_set_user_flag",
        "lv_obj_remove_style_all",
        "lv_obj_remove_theme",
        "lv_obj_scroll_to",
        "lv_obj_scroll_to_x",
        "lv_obj_scroll_to_y",
        "lv_obj_scroll_to_view",
        "lv_obj_add_delete_cb",
        "lv_obj_set_external_data",
        "lv_obj_fade_in",
        "lv_obj_fade_out",
        "lv_obj_set_ext_click_area",
        "lv_obj_set_ext_draw_size",
        "lv_obj_set_transform",
        "lv_obj_bind_style",
        "lv_obj_bind_style_prop",
    ):
        assert BASE_FUNCTIONS[fn]["classification"] == "property", fn

    for fn in (
        "lv_obj_create",
        "lv_obj_move_to_index",
        "lv_obj_add_style",
        "lv_obj_report_style_change",
        "lv_grid_fr",
        "lv_obj_add_screen_load_event",
        "lv_obj_add_play_timeline_event",
        "lv_obj_null_on_delete",
        "lv_obj_set_local_style_prop",
        "lv_obj_set_property",
        "lv_obj_set_properties",
        "lv_obj_reset_transform",
    ):
        assert BASE_FUNCTIONS[fn]["classification"] == "emitter", fn


def test_lv_obj_declarative_apis_emit_and_compile_werror(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "obj_full",
            "root": {
                "id": "root",
                "kind": "obj",
                "name": "main_root",
                "obj_id": "root_uid",
                "remove_style_all": True,
                "remove_theme": True,
                "user_data": "&root_ctx",
                "user_flags": [0, 3],
                "delete_cb": "on_root_deleted",
                "external_data": {"symbol": "&root_ext", "free_cb": "free_root_ext"},
                "initial_scroll": {"x": 10, "y": 24, "animated": False},
                "fade_in": {"duration_ms": 200, "delay_ms": 50},
                "children": [
                    {
                        "id": "c_x",
                        "kind": "obj",
                        "initial_scroll": {"x": 5, "animated": True},
                        "scroll_to_view": True,
                    },
                    {
                        "id": "c_y",
                        "kind": "obj",
                        "initial_scroll": {"y": 12},
                        "fade_out": {"duration_ms": 150},
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    h_src = next(f.content for f in res.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")

    assert "extern void *root_ctx;" in h_src
    assert "extern void *root_ext;" in h_src
    assert "extern void on_root_deleted(void *user_data);" in h_src
    assert "extern void free_root_ext(void *data);" in h_src

    assert "lv_obj_remove_style_all(ui_root);" in c_src
    assert "lv_obj_remove_theme(ui_root, LV_PART_MAIN | LV_STATE_DEFAULT);" in c_src
    assert 'lv_obj_set_name_static(ui_root, "main_root");' in c_src
    assert 'lv_obj_set_id(ui_root, (void *)"root_uid");' in c_src
    assert "lv_obj_set_user_data(ui_root, root_ctx);" in c_src
    assert "lv_obj_set_user_flag(ui_root, 0U, true);" in c_src
    assert "lv_obj_set_user_flag(ui_root, 3U, true);" in c_src
    assert "lv_obj_add_delete_cb(ui_root, on_root_deleted, NULL);" in c_src
    assert "lv_obj_set_external_data(ui_root, root_ext, free_root_ext);" in c_src
    assert "lv_obj_scroll_to(ui_root, 10, 24, LV_ANIM_OFF);" in c_src
    assert "lv_obj_scroll_to_x(ui_c_x, 5, LV_ANIM_ON);" in c_src
    assert "lv_obj_scroll_to_y(ui_c_y, 12, LV_ANIM_OFF);" in c_src
    assert "lv_obj_scroll_to_view(ui_c_x, LV_ANIM_OFF);" in c_src
    assert "lv_obj_fade_in(ui_root, 200U, 50U);" in c_src
    assert "lv_obj_fade_out(ui_c_y, 150U, 0U);" in c_src
    assert "#if !defined(LV_USE_OBJ_NAME) || !(LV_USE_OBJ_NAME)" in c_src
    assert "#if !defined(LV_USE_OBJ_ID) || !(LV_USE_OBJ_ID)" in c_src
    assert "#if !defined(LV_USE_EXT_DATA) || !(LV_USE_EXT_DATA)" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    html_files = {f.path: f.content for f in html_res.files}
    assert 'data-name="main_root"' in html_files["index.html"]
    assert 'data-obj-id="root_uid"' in html_files["index.html"]
    assert 'data-scroll-x="10"' in html_files["index.html"]
    assert 'data-fade-in="200,50"' in html_files["index.html"]
    assert "all: unset;" in html_files["styles.css"]

    if shutil.which("gcc") is not None:
        for f in res.files:
            (tmp_path / f.path).write_text(f.content, encoding="utf-8")
        _write_lv_conf(
            tmp_path,
            enable_macros=("LV_USE_OBJ_NAME", "LV_USE_OBJ_ID", "LV_USE_EXT_DATA"),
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


@pytest.mark.parametrize(
    "node_patch",
    [
        {"user_data": "no_amp"},
        {"user_flags": [4]},
        {"delete_cb": "1bad"},
        {"external_data": {"symbol": "bad"}},
        {"external_data": {"symbol": "&ok", "free_cb": "1bad"}},
        {"fade_in": {"duration_ms": -1}},
        {"fade_out": {"duration_ms": 100, "delay_ms": -5}},
        {"initial_scroll": {}},
    ],
)
def test_lv_obj_validation_rejects_invalid_values(node_patch: dict[str, object]) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {"id": "bad", "root": {"id": "r", "kind": "obj", **node_patch}},
    }
    res = compile_json_text(json.dumps(doc))
    assert not res.ok


def test_lv_obj_symbol_collisions_are_rejected() -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "sc",
            "root": {
                "id": "root",
                "kind": "obj",
                "user_data": "&ui_root",
                "delete_cb": "ui_create_screen_sc",
                "external_data": {"symbol": "&ui_root", "free_cb": "ui_create_screen_sc"},
            },
        },
    }
    res = compile_json_text(json.dumps(doc))
    assert not res.ok
    codes = {d.code for d in res.diagnostics}
    assert "emitter-symbol-collision" in codes
