"""Unit tests for ``tools/lvgl_scan.py`` header scanning helpers."""

from __future__ import annotations

import sys
from pathlib import Path

_TOOLS_DIR = str(Path(__file__).resolve().parents[1] / "tools")
if _TOOLS_DIR not in sys.path:
    sys.path.insert(0, _TOOLS_DIR)

import lvgl_scan  # noqa: E402


def test_parse_params_handles_pointers_arrays_and_void() -> None:
    assert lvgl_scan.parse_params("") == ()
    assert lvgl_scan.parse_params("void") == ()
    params = lvgl_scan.parse_params("lv_obj_t * obj, const int32_t col_dsc[], uint16_t count")
    assert [p.name for p in params] == ["obj", "col_dsc", "count"]
    assert params[0].type == "lv_obj_t *"
    assert not params[0].is_array
    assert params[1].is_array
    assert params[2].type == "uint16_t"


def test_scan_header_extracts_prototypes_enums_classes_and_guards(tmp_path: Path) -> None:
    header = tmp_path / "lv_sample.h"
    header.write_text(
        """
#ifndef LV_SAMPLE_H
#define LV_SAMPLE_H

#if LV_USE_SAMPLE

extern const lv_obj_class_t lv_sample_class;

typedef enum {
    LV_SAMPLE_MODE_NONE = 0,
    LV_SAMPLE_MODE_FAST = 1 << 0,
    LV_SAMPLE_MODE_SLOW = 1 << 1,
} lv_sample_mode_t;

typedef enum {
    LV_SAMPLE_ALIGN_LEFT = 0,
    LV_SAMPLE_ALIGN_RIGHT = 1,
} lv_sample_align_t;

LV_DEPRECATED("old") lv_obj_t * lv_sample_create(lv_obj_t * parent);
void lv_sample_set_value(lv_obj_t * obj, int32_t value);

static inline void lv_sample_ignored(lv_obj_t * obj) { (void)obj; }

#if LV_USE_EXTRA
void lv_sample_set_extra(lv_obj_t * obj, bool enabled);
#else
void lv_sample_fallback(lv_obj_t * obj);
#endif

#endif /* LV_USE_SAMPLE */
#endif /* LV_SAMPLE_H */
""",
        encoding="utf-8",
    )
    scan = lvgl_scan.scan_header(header, root=tmp_path)

    assert scan.classes == [("lv_sample_class", ("LV_USE_SAMPLE",))]

    enums_by_name = {enum.name: enum for enum in scan.enums}
    assert set(enums_by_name) == {"lv_sample_mode_t", "lv_sample_align_t"}
    assert enums_by_name["lv_sample_mode_t"].bitmask is True
    assert enums_by_name["lv_sample_align_t"].bitmask is False
    assert enums_by_name["lv_sample_mode_t"].constants == (
        "LV_SAMPLE_MODE_NONE",
        "LV_SAMPLE_MODE_FAST",
        "LV_SAMPLE_MODE_SLOW",
    )

    funcs = {fn.name: fn for fn in scan.functions}
    assert "lv_sample_ignored" not in funcs
    assert funcs["lv_sample_create"].deprecated is True
    assert funcs["lv_sample_create"].guards == ("LV_USE_SAMPLE",)
    assert funcs["lv_sample_set_value"].guards == ("LV_USE_SAMPLE",)
    assert funcs["lv_sample_set_extra"].guards == ("LV_USE_SAMPLE", "LV_USE_EXTRA")
    assert funcs["lv_sample_fallback"].guards == ("LV_USE_SAMPLE",)
