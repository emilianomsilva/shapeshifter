"""Tests for Wave E specialized widgets and the 4 remaining style properties."""

from __future__ import annotations

import json
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

from typer.testing import CliRunner

from shapeshifter_py.cli import app
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
runner = CliRunner()


def _make_png(color: tuple[int, int, int, int]) -> bytes:
    def chunk(ctype: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", 2, 2, 8, 6, 0, 0, 0)
    raw = b"".join(b"\x00" + bytes(color) * 2 for _ in range(2))
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


def _write_lv_conf(out_dir: Path, *, enable_macros: list[str]) -> None:
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    for macro in enable_macros:
        conf = conf.replace(f"#define {macro} 0", f"#define {macro} 1")
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")


def test_wave_e_widgets_and_extra_styles_compile_werror(tmp_path: Path) -> None:
    assets_dir = tmp_path / "assets"
    assets_dir.mkdir()
    (assets_dir / "f0.png").write_bytes(_make_png((255, 0, 0, 255)))
    (assets_dir / "f1.png").write_bytes(_make_png((0, 0, 255, 255)))
    (assets_dir / "mask.png").write_bytes(_make_png((255, 255, 255, 255)))

    doc = {
        "version": "1.0.0",
        "assets": {
            "f0": {"path": "assets/f0.png", "format": "argb8888"},
            "f1": {"path": "assets/f1.png", "format": "argb8888"},
            "mask_img": {"path": "assets/mask.png", "format": "argb8888"},
        },
        "style_classes": {
            "styled_extra": {
                "main": {
                    "default": {
                        "image_colorkey": {"low": "#00FF00", "high": "#05FF05"},
                        "color_filter_dsc": "my_darken_filter",
                        "bitmap_mask_src": "&mask_img",
                        "anim": {
                            "duration_ms": 300,
                            "delay_ms": 20,
                            "repeat_count": 2,
                            "reverse_duration_ms": 150,
                            "easing": "ease_in_out",
                        },
                    }
                }
            }
        },
        "screen": {
            "id": "wave_e",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "cv",
                        "kind": "canvas",
                        "classes": ["styled_extra"],
                        "size": {"width": 160, "height": 100},
                        "data": {
                            "width": 160,
                            "height": 100,
                            "format": "argb8888",
                            "fill": {"color": "#1E1E2E", "opa": 255},
                            "ops": [
                                {
                                    "type": "rect",
                                    "x": 5,
                                    "y": 5,
                                    "w": 60,
                                    "h": 40,
                                    "bg_color": "#89B4FA",
                                    "radius": 6,
                                    "border_color": "#CDD6F4",
                                    "border_width": 2,
                                },
                                {
                                    "type": "line",
                                    "x1": 5,
                                    "y1": 60,
                                    "x2": 150,
                                    "y2": 60,
                                    "color": "#F38BA8",
                                    "width": 2,
                                },
                                {
                                    "type": "arc",
                                    "cx": 120,
                                    "cy": 35,
                                    "r": 18,
                                    "start_angle": 0,
                                    "end_angle": 270,
                                    "color": "#A6E3A1",
                                    "width": 4,
                                    "rounded": True,
                                },
                                {
                                    "type": "text",
                                    "x": 10,
                                    "y": 14,
                                    "w": 50,
                                    "h": 20,
                                    "text": "OK",
                                    "color": "#11111B",
                                },
                            ],
                        },
                    },
                    {
                        "id": "anim",
                        "kind": "animimg",
                        "data": {
                            "src": ["&f0", "&f1"],
                            "src_reverse": ["&f1", "&f0"],
                            "duration": 500,
                            "repeat_count": 0,
                            "auto_start": True,
                        },
                    },
                    {
                        "id": "ch",
                        "kind": "chart",
                        "data": {
                            "series": [
                                {
                                    "color": "#89B4FA",
                                    "values": [10, 20, 30, 25],
                                    "x_start_point": 1,
                                }
                            ],
                            "cursors": [
                                {"color": "#F38BA8", "dir": "all", "series": 0, "point": 2},
                                {"color": "#A6E3A1", "dir": "ver", "x": 40, "y": 20},
                            ],
                        },
                    },
                ],
            },
        },
    }
    app_json = tmp_path / "app.json"
    app_json.write_text(json.dumps(doc), encoding="utf-8")

    out_lvgl = tmp_path / "lvgl"
    res = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_lvgl)])
    assert res.exit_code == 0, res.stderr
    c_src = (out_lvgl / "ui_lvgl.c").read_text(encoding="utf-8")
    h_src = (out_lvgl / "ui_lvgl.h").read_text(encoding="utf-8")
    assert "lv_style_set_image_colorkey" in c_src
    assert "lv_style_set_color_filter_dsc" in c_src
    assert "lv_style_set_bitmap_mask_src" in c_src
    assert "lv_style_set_anim" in c_src
    assert "extern lv_color_t my_darken_filter(" in h_src
    assert "LV_DRAW_BUF_DEFINE_STATIC" in c_src
    assert "LV_DRAW_BUF_INIT_STATIC" in c_src
    assert "lv_animimg_set_src_reverse" in c_src
    assert "lv_chart_set_x_start_point" in c_src
    assert "lv_chart_add_cursor" in c_src

    out_html = tmp_path / "html"
    hres = runner.invoke(app, ["convert", str(app_json), "--to", "html", "-o", str(out_html)])
    assert hres.exit_code == 0, hres.stderr
    html_src = (out_html / "index.html").read_text(encoding="utf-8")
    assert 'viewBox="0 0 160 100"' in html_src
    assert 'data-animimg-frames="&amp;f0,&amp;f1"' in html_src

    if shutil.which("gcc") is not None:
        _write_lv_conf(
            out_lvgl,
            enable_macros=["LV_USE_CANVAS", "LV_USE_ANIMIMG", "LV_USE_CHART"],
        )
        for c_file in ("ui_assets.c", "ui_lvgl.c"):
            proc = subprocess.run(
                [
                    "gcc",
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-DLV_CONF_INCLUDE_SIMPLE",
                    f"-I{out_lvgl}",
                    f"-I{_LVGL_DIR}",
                    "-c",
                    str(out_lvgl / c_file),
                    "-o",
                    str(out_lvgl / f"{c_file}.o"),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            assert proc.returncode == 0, f"gcc failed for {c_file}:\n{proc.stderr}"


def test_file_explorer_builder_and_validation(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "fe_scr",
            "root": {
                "id": "root",
                "kind": "obj",
                "children": [
                    {
                        "id": "fe",
                        "kind": "file_explorer",
                        "data": {
                            "sort": "kind",
                            "quick_access_path": {"home": "A:/home", "docs": "A:/docs"},
                        },
                    }
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc))
    assert res.ok, res.diagnostics
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert "lv_file_explorer_set_sort" in c_src
    assert "LV_FILE_EXPLORER_QUICK_ACCESS" in c_src

    if shutil.which("gcc") is not None:
        for f in res.files:
            (tmp_path / f.path).write_text(f.content, encoding="utf-8")
        _write_lv_conf(tmp_path, enable_macros=["LV_USE_FILE_EXPLORER"])
        proc = subprocess.run(
            [
                "gcc",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-Wno-error=deprecated-declarations",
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
        assert proc.returncode == 0, proc.stderr

    # Invalid extra style values fail loudly.
    bad = compile_json_text(
        json.dumps(
            {
                "version": "1.0.0",
                "screen": {
                    "id": "bad",
                    "root": {
                        "id": "r",
                        "kind": "obj",
                        "styles": {
                            "main": {
                                "default": {
                                    "image_colorkey": {"low": "nope", "high": "#FFFFFF"},
                                    "bitmap_mask_src": "not_an_asset_ref",
                                    "anim": {"duration_ms": -1},
                                }
                            }
                        },
                    },
                },
            }
        )
    )
    assert not bad.ok
    assert len(bad.diagnostics) >= 3
