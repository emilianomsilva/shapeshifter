"""Tests for the deterministic LVGL v9.6.1 C emitter."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.catalog import WIDGETS
from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.ir.models import UiDocument
from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data, parse_json_text
from shapeshifter_py.validation import validate_document

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
_GOLDENS_DIR = Path(__file__).resolve().parent / "goldens"


def _emit_from_dict(screen: dict[str, object]) -> dict[str, str]:
    parsed = parse_data({"version": SUPPORTED_VERSION, "screen": screen})
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    from shapeshifter_py.diagnostics import Severity

    val_diags = validate_document(parsed.document)
    assert not any(d.severity is Severity.ERROR for d in val_diags), val_diags
    result = emit_lvgl(parsed.document)
    assert result.ok, result.diagnostics
    return {f.path: f.content for f in result.files}


def _demo_screen() -> dict[str, object]:
    return {
        "id": "demo",
        "title": "Demo Screen */ safe",
        "width": 800,
        "height": 480,
        "direction": "ltr",
        "background_color": "#101820",
        "root": {
            "id": "root",
            "kind": "obj",
            "size": {"width": "100%", "height": "100%"},
            "layout": {
                "type": "flex",
                "flex": {
                    "flow": "column",
                    "main_place": "start",
                    "cross_place": "center",
                    "track_cross_place": "start",
                },
                "scroll": {
                    "direction": "ver",
                    "scrollbar_mode": "auto",
                },
            },
            "styles": {
                "main": {
                    "default": {
                        "bg_color": "#101820",
                        "pad_all": 16,
                    }
                }
            },
            "children": [
                {
                    "id": "top_label",
                    "kind": "label",
                    "position": {"x": 0, "y": 0, "z": 5},
                    "properties": {"text": 'Hello\n"LVGL"', "long_mode": "wrap"},
                },
                {
                    "id": "mid_a",
                    "kind": "button",
                    "position": {"x": 10, "y": 20, "z": 1},
                    "size": {"width": 160, "height": 44},
                    "styles": {
                        "main": {
                            "default": {"bg_color": "#2563eb", "radius": 8},
                            "pressed|checked": {"bg_color": "#1d4ed8"},
                        }
                    },
                    "flags": ["clickable"],
                    "states": ["focused"],
                    "events": {"clicked": "on_primary_clicked"},
                },
                {
                    "id": "mid_b",
                    "kind": "slider",
                    "position": {"x": 0, "y": 0, "z": 1},
                    "size": {"width": 200, "height": 12, "min_width": 100},
                    "layout": {"item": {"flex_grow": 1, "flex_in_new_track": True}},
                    "properties": {"min": 0, "max": 100, "value": 55},
                    "events": {"value_changed": "on_volume_changed"},
                },
            ],
        },
    }


def test_matches_golden_files() -> None:
    files = _emit_from_dict(_demo_screen())
    for name in ("ui_lvgl.h", "ui_lvgl.c"):
        golden_path = _GOLDENS_DIR / f"demo_{name}"
        assert golden_path.is_file(), f"missing golden file {golden_path}"
        assert files[name] == golden_path.read_text(encoding="utf-8")


def test_emission_is_deterministic_across_key_order() -> None:
    text_a = json.dumps(
        {
            "version": SUPPORTED_VERSION,
            "screen": {
                "id": "det",
                "root": {
                    "id": "root",
                    "kind": "obj",
                    "styles": {
                        "main": {
                            "pressed": {"radius": 4, "bg_color": "#111111"},
                            "default": {"radius": 2, "bg_color": "#222222"},
                        }
                    },
                    "events": {"value_changed": "on_b", "clicked": "on_a"},
                    "children": [
                        {
                            "id": "s",
                            "kind": "slider",
                            "properties": {"value": 5, "max": 10, "min": 0},
                        }
                    ],
                },
            },
        }
    )
    text_b = json.dumps(
        {
            "version": SUPPORTED_VERSION,
            "screen": {
                "id": "det",
                "root": {
                    "id": "root",
                    "kind": "obj",
                    "events": {"clicked": "on_a", "value_changed": "on_b"},
                    "styles": {
                        "main": {
                            "default": {"bg_color": "#222222", "radius": 2},
                            "pressed": {"bg_color": "#111111", "radius": 4},
                        }
                    },
                    "children": [
                        {
                            "id": "s",
                            "kind": "slider",
                            "properties": {"min": 0, "value": 5, "max": 10},
                        }
                    ],
                },
            },
        }
    )
    doc_a = parse_json_text(text_a).document
    doc_b = parse_json_text(text_b).document
    assert isinstance(doc_a, UiDocument)
    assert isinstance(doc_b, UiDocument)
    res_a = emit_lvgl(doc_a)
    res_b = emit_lvgl(doc_b)
    assert res_a.ok and res_b.ok
    assert res_a.files == res_b.files


def test_z_sibling_order_emits_stable_move_to_index_only_when_needed() -> None:
    same_z = _emit_from_dict(
        {
            "id": "z_same",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {"id": "a", "kind": "obj"},
                    {"id": "b", "kind": "obj"},
                ],
            },
        }
    )
    assert "lv_obj_move_to_index" not in same_z["ui_lvgl.c"]

    reordered = _emit_from_dict(
        {
            "id": "z_sort",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {"id": "front", "kind": "obj", "position": {"x": 0, "y": 0, "z": 5}},
                    {"id": "tie_first", "kind": "obj", "position": {"x": 0, "y": 0, "z": 1}},
                    {"id": "back", "kind": "obj", "position": {"x": 0, "y": 0, "z": -1}},
                    {"id": "tie_second", "kind": "obj", "position": {"x": 0, "y": 0, "z": 1}},
                ],
            },
        }
    )
    c = reordered["ui_lvgl.c"]
    assert "lv_obj_move_to_index(ui_back, 0);" in c
    assert "lv_obj_move_to_index(ui_tie_first, 1);" in c
    assert "lv_obj_move_to_index(ui_tie_second, 2);" in c
    assert "lv_obj_move_to_index(ui_front, 3);" in c


def test_deferred_node_ref_assets_grid_rlottie_and_bitmask() -> None:
    files = _emit_from_dict(
        {
            "id": "advanced",
            "root": {
                "id": "root",
                "kind": "obj",
                "layout": {
                    "type": "grid",
                    "grid": {
                        "columns": [100, "1fr", "content"],
                        "rows": ["fr:2", 40],
                        "column_align": "start",
                        "row_align": "center",
                    },
                },
                "children": [
                    {
                        "id": "kb",
                        "kind": "keyboard",
                        "properties": {"textarea": "@ta"},
                    },
                    {
                        "id": "ta",
                        "kind": "textarea",
                        "layout": {
                            "item": {
                                "grid_cell": {
                                    "column_align": "stretch",
                                    "column_pos": 0,
                                    "column_span": 2,
                                    "row_align": "stretch",
                                    "row_pos": 0,
                                    "row_span": 1,
                                }
                            }
                        },
                    },
                    {
                        "id": "img_sym",
                        "kind": "image",
                        "properties": {"src": "&my_logo"},
                    },
                    {
                        "id": "img_path",
                        "kind": "image",
                        "properties": {"src": "S:/assets/bg.png"},
                    },
                    {
                        "id": "bm",
                        "kind": "buttonmatrix",
                        "properties": {
                            "button_ctrl": {"btn_id": 0, "ctrl": ["disabled", "checked"]}
                        },
                    },
                    {
                        "id": "rl",
                        "kind": "rlottie",
                        "properties": {"width": 64, "height": 64, "path": "anim.json"},
                    },
                ],
            },
        }
    )
    h = files["ui_lvgl.h"]
    c = files["ui_lvgl.c"]
    assert "extern const lv_image_dsc_t my_logo;" in h
    expected_col = (
        "static const int32_t ui_root_col_dsc[] = "
        "{100, LV_GRID_FR(1), LV_GRID_CONTENT, LV_GRID_TEMPLATE_LAST};"
    )
    assert expected_col in c
    assert (
        "static const int32_t ui_root_row_dsc[] = {LV_GRID_FR(2), 40, LV_GRID_TEMPLATE_LAST};" in c
    )
    assert c.index("lv_obj_t *ui_ta = lv_textarea_create(") < c.index(
        "lv_keyboard_set_textarea(ui_kb, ui_ta);"
    )
    assert "lv_image_set_src(ui_img_sym, &my_logo);" in c
    assert 'lv_image_set_src(ui_img_path, "S:/assets/bg.png");' in c
    assert "LV_BUTTONMATRIX_CTRL_DISABLED | LV_BUTTONMATRIX_CTRL_CHECKED" in c
    assert 'lv_rlottie_create_from_file(ui_root, 64, 64, "anim.json");' in c
    assert "#if !defined(LV_USE_GRID) || !(LV_USE_GRID)" in c


def test_all_catalog_widgets_emit_creator_and_guard() -> None:
    for kind, widget in sorted(WIDGETS.items()):
        props: dict[str, object] = {}
        for param in widget.get("creation_params", []):
            vtype = param["value_type"]["kind"]
            if vtype == "int":
                props[param["name"]] = 64
            elif vtype == "string":
                props[param["name"]] = "sample.json"
        files = _emit_from_dict(
            {
                "id": f"w_{kind}",
                "root": {"id": "root", "kind": kind, "properties": props},
            }
        )
        creator = widget["creator"]["function"]
        assert f"{creator}(" in files["ui_lvgl.c"], kind


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_generated_c_syntax_checks_against_vendored_lvgl(tmp_path: Path) -> None:
    screen = _demo_screen()
    root = screen["root"]
    assert isinstance(root, dict)
    children = root["children"]
    assert isinstance(children, list)
    children.extend(
        [
            {
                "id": "grid_box",
                "kind": "obj",
                "layout": {
                    "type": "grid",
                    "grid": {"columns": [80, "1fr"], "rows": ["content"]},
                },
                "children": [
                    {
                        "id": "kb",
                        "kind": "keyboard",
                        "properties": {"textarea": "@ta"},
                    },
                    {
                        "id": "ta",
                        "kind": "textarea",
                        "layout": {
                            "item": {
                                "grid_cell": {
                                    "column_align": "stretch",
                                    "column_pos": 0,
                                    "column_span": 1,
                                    "row_align": "start",
                                    "row_pos": 0,
                                    "row_span": 1,
                                }
                            }
                        },
                    },
                ],
            },
            {
                "id": "arc_w",
                "kind": "arc",
                "properties": {"angles": {"start": 0, "end": 270}, "range": {"min": 0, "max": 100}},
            },
            {
                "id": "sw",
                "kind": "switch",
                "layout": {"align": "bottom_right", "offset": {"x": -8, "y": -8}},
            },
        ]
    )
    files = _emit_from_dict(screen)
    for name, content in files.items():
        (tmp_path / name).write_text(content, encoding="utf-8")

    # Minimal lv_conf.h derived from vendored template with #if 0 enabled and standard widgets on.
    conf_template = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf_text = conf_template.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf_text = conf_text.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    (tmp_path / "lv_conf.h").write_text(conf_text, encoding="utf-8")

    proc = subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-Wall",
            "-Wextra",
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


def test_range_merging_and_dependency_ordering() -> None:
    files = _emit_from_dict(
        {
            "id": "ordering",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "neg_slider",
                        "kind": "slider",
                        "properties": {"value": -75, "max": -50, "min": -100},
                    },
                    {
                        "id": "hi_bar",
                        "kind": "bar",
                        "properties": {
                            "value": 80,
                            "start_value": 20,
                            "max": 90,
                            "min": 10,
                            "mode": "range",
                        },
                    },
                    {
                        "id": "sb",
                        "kind": "spinbox",
                        "properties": {"value": 12, "min": -50, "max": 50},
                    },
                    {
                        "id": "dd",
                        "kind": "dropdown",
                        "properties": {"selected": 1, "options": "One\nTwo\nThree"},
                    },
                    {
                        "id": "tbl",
                        "kind": "table",
                        "properties": {
                            "cell_value": {"row": 0, "col": 0, "txt": "Hi"},
                            "row_count": 2,
                        },
                    },
                ],
            },
        }
    )
    c = files["ui_lvgl.c"]
    assert "lv_slider_set_range(ui_neg_slider, -100, -50);" in c
    assert c.index("lv_slider_set_range(ui_neg_slider, -100, -50);") < c.index(
        "lv_slider_set_value(ui_neg_slider, -75, LV_ANIM_OFF);"
    )
    assert c.index("lv_bar_set_mode(ui_hi_bar, LV_BAR_MODE_RANGE);") < c.index(
        "lv_bar_set_range(ui_hi_bar, 10, 90);"
    )
    assert c.index("lv_bar_set_range(ui_hi_bar, 10, 90);") < c.index(
        "lv_bar_set_start_value(ui_hi_bar, 20, LV_ANIM_OFF);"
    )
    assert c.index("lv_bar_set_start_value(ui_hi_bar, 20, LV_ANIM_OFF);") < c.index(
        "lv_bar_set_value(ui_hi_bar, 80, LV_ANIM_OFF);"
    )
    assert c.index("lv_spinbox_set_range(ui_sb, -50, 50);") < c.index(
        "lv_spinbox_set_value(ui_sb, 12);"
    )
    assert c.index('lv_dropdown_set_options(ui_dd, "One\\nTwo\\nThree");') < c.index(
        "lv_dropdown_set_selected(ui_dd, 1);"
    )
    assert c.index("lv_table_set_row_count(ui_tbl, 2);") < c.index(
        'lv_table_set_cell_value(ui_tbl, 0, 0, "Hi");'
    )


def _sample_catalog_value(value_type: dict[str, object], node_ref: str) -> object:
    from shapeshifter_py.catalog import ENUMS

    kind = value_type["kind"]
    if kind == "int":
        lo = int(value_type.get("min", 0))  # type: ignore[arg-type]
        hi = int(value_type.get("max", 10))  # type: ignore[arg-type]
        return max(lo, min(hi, 1))
    if kind in {"precise", "float"}:
        return 1.5
    if kind == "bool":
        return True
    if kind == "string":
        return "abc"
    if kind == "asset":
        return "&smoke_img"
    if kind == "color":
        return "#336699"
    if kind == "node_ref":
        return f"@{node_ref}"
    if kind == "enum":
        enum_name = str(value_type["enum"])
        return sorted(ENUMS[enum_name]["values"])[0]
    raise ValueError(f"unexpected value type {kind!r}")


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_all_compilable_widgets_and_styles_syntax_check_against_lvgl(tmp_path: Path) -> None:
    import re

    from shapeshifter_py.catalog import STYLE_PROPERTIES

    conf_text = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf_text = conf_text.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf_text = conf_text.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    enable_flags = (
        "LV_USE_FILE_EXPLORER",
        "LV_USE_IME_PINYIN",
        "LV_USE_GIF",
        "LV_USE_QRCODE",
        "LV_USE_BARCODE",
        "LV_USE_CALENDAR_CHINESE",
        "LV_USE_TRANSLATION",
        "LV_USE_FFMPEG",
        "LV_USE_GSTREAMER",
        "LV_USE_VECTOR_GRAPHIC",
        "LV_USE_THORVG",
        "LV_USE_MATRIX",
        "LV_USE_FLOAT",
        "LV_USE_LOTTIE",
        "LV_USE_RLOTTIE",
    )
    for flag in enable_flags:
        conf_text = re.sub(rf"(#define\s+{flag}\s+)0\b", r"\g<1>1", conf_text)
    (tmp_path / "lv_conf.h").write_text(conf_text, encoding="utf-8")

    # 3dtexture and gltf require LV_DRAW_HAS_3D_SUPPORT (external 3D backend).
    skip_3d = {"3dtexture", "gltf"}
    children: list[dict[str, object]] = [{"id": "ref_obj", "kind": "obj"}]
    for kind, widget in sorted(WIDGETS.items()):
        if kind in skip_3d:
            continue
        props: dict[str, object] = {}
        for prop_name, spec in sorted(widget["properties"].items()):
            if spec["classification"] == "unsupported":
                continue
            if prop_name == "range" and ("min_value" in props or "max_value" in props):
                continue
            if prop_name in {"min_value", "max_value"} and "range" in props:
                continue
            if spec["classification"] == "property":
                props[prop_name] = _sample_catalog_value(spec["params"][0]["value_type"], "ref_obj")
            elif spec["classification"] == "composite":
                props[prop_name] = {
                    param["name"]: _sample_catalog_value(param["value_type"], "ref_obj")
                    for param in spec["params"]
                }
        children.append({"id": f"w_{kind}", "kind": kind, "properties": props})

    style_props: dict[str, object] = {}
    for prop_name, spec in sorted(STYLE_PROPERTIES.items()):
        if spec["classification"] == "unsupported":
            continue
        if spec["classification"] == "property":
            style_props[prop_name] = _sample_catalog_value(spec["params"][0]["value_type"], "root")
        elif spec["classification"] == "composite":
            style_props[prop_name] = {
                param["name"]: _sample_catalog_value(param["value_type"], "root")
                for param in spec["params"]
            }

    files = _emit_from_dict(
        {
            "id": "all_widgets_and_styles",
            "root": {
                "id": "root",
                "kind": "obj",
                "styles": {"main": {"default": style_props}},
                "children": children,
            },
        }
    )
    for name, content in files.items():
        (tmp_path / name).write_text(content, encoding="utf-8")

    proc = subprocess.run(
        [
            "gcc",
            "-std=c11",
            "-Wall",
            "-Wextra",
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
    unused_warnings = [line for line in proc.stderr.splitlines() if "unused-variable" in line]
    assert unused_warnings == [], f"unexpected unused warnings:\n{unused_warnings}"
