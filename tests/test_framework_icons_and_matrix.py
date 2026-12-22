"""Tests for framework TTF icon fonts (Lucide, Tabler, Material), transforms, and 100% parity."""

from __future__ import annotations

import json
import re
import shutil
import struct
import subprocess
from pathlib import Path

import pytest
from typer.testing import CliRunner

from shapeshifter_py.catalog import BASE_FUNCTIONS, WIDGETS
from shapeshifter_py.cli import app
from shapeshifter_py.font_assets import validate_ttf_bytes
from shapeshifter_py.icons import (
    BUILTIN_ICON_SETS,
    FRAMEWORK_ICON_CODEPOINTS,
    FRAMEWORK_ICON_NAMES,
    FRAMEWORK_ICON_SETS,
    ICON_SETS,
    framework_icon_ttf_bytes,
    resolve_icon,
)
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
runner = CliRunner()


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


def test_framework_icon_sets_are_valid_subsetted_ttfs_with_licenses() -> None:
    assert BUILTIN_ICON_SETS == ("outline", "solid", "rounded")
    assert FRAMEWORK_ICON_SETS == ("lucide", "tabler", "material")
    assert (*BUILTIN_ICON_SETS, *FRAMEWORK_ICON_SETS) == ICON_SETS
    assert len(FRAMEWORK_ICON_NAMES) >= 70
    # Covers LVGL built-in replacements plus all original 24 names.
    for required in ("home", "settings", "wifi", "bluetooth", "battery_full", "play", "usb"):
        assert required in FRAMEWORK_ICON_NAMES
        for fset in FRAMEWORK_ICON_SETS:
            assert resolve_icon(f"{fset}:{required}") == (fset, required)
            assert required in FRAMEWORK_ICON_CODEPOINTS[fset]

    fonts_dir = _REPO_ROOT / "src" / "shapeshifter_py" / "icons" / "fonts"
    for fset in FRAMEWORK_ICON_SETS:
        raw = framework_icon_ttf_bytes(fset)
        tags = validate_ttf_bytes(raw)
        assert "glyf" in tags
        assert "cmap" in tags
        assert (fonts_dir / f"{fset}.LICENSE").is_file()

    cli_res = runner.invoke(app, ["icons", "--set", "lucide", "--json"])
    assert cli_res.exit_code == 0, cli_res.stderr
    payload = json.loads(cli_res.stdout)
    assert payload["sets"] == ["lucide"]
    assert len(payload["icons"]) == len(FRAMEWORK_ICON_CODEPOINTS["lucide"])


def test_lucide_ttf_glyphs_have_outlines_and_em_advance() -> None:
    """All Lucide codepoints map to non-empty vector outlines with 1024-unit advances."""
    raw = framework_icon_ttf_bytes("lucide")
    validate_ttf_bytes(raw)
    _sfnt, num_tables = struct.unpack_from(">4sH", raw, 0)
    tables: dict[bytes, bytes] = {}
    for idx in range(num_tables):
        tag, _csum, offset, length = struct.unpack_from(">4sIII", raw, 12 + idx * 16)
        tables[tag] = raw[offset : offset + length]
    from shapeshifter_py.font_assets import _parse_cmap_format4

    cmap = _parse_cmap_format4(tables[b"cmap"])
    head = tables[b"head"]
    maxp = tables[b"maxp"]
    hhea = tables[b"hhea"]
    hmtx = tables[b"hmtx"]
    loca = tables[b"loca"]
    glyf = tables[b"glyf"]
    num_glyphs = struct.unpack_from(">H", maxp, 4)[0]
    num_hmetrics = struct.unpack_from(">H", hhea, 34)[0]
    loca_fmt = struct.unpack_from(">h", head, 50)[0]
    offsets: list[int] = []
    if loca_fmt == 0:
        offsets = [struct.unpack_from(">H", loca, i * 2)[0] * 2 for i in range(num_glyphs + 1)]
    else:
        offsets = [struct.unpack_from(">I", loca, i * 4)[0] for i in range(num_glyphs + 1)]
    codepoints = FRAMEWORK_ICON_CODEPOINTS["lucide"]
    assert len(codepoints) == 112
    for name, cp in codepoints.items():
        gid = cmap.get(cp)
        assert gid is not None, f"Lucide {name} U+{cp:04X} missing from cmap"
        assert offsets[gid + 1] > offsets[gid], f"Lucide {name} has empty outline"
        adv = struct.unpack_from(">H", hmtx, min(gid, num_hmetrics - 1) * 4)[0]
        assert adv == 1024, f"Lucide {name} advance {adv} != 1024"


def test_100_percent_non_deprecated_widget_setter_coverage() -> None:
    uncovered: list[str] = []
    for kind, w in sorted(WIDGETS.items()):
        for pname in sorted(w["unsupported_properties"]):
            fn = w["functions"].get(f"lv_{kind}_set_{pname}", {})
            reason = str(fn.get("reason", "")).lower()
            if (
                fn.get("handled_via") is not None
                or fn.get("deprecated")
                or "variadic" in reason
                or "va_list" in reason
                or pname.endswith("_cb")
            ):
                continue
            uncovered.append(f"{kind}.{pname}")
    assert uncovered == [], f"uncovered non-deprecated setters: {uncovered}"
    assert BASE_FUNCTIONS["lv_obj_set_transform"]["classification"] == "property"


def test_framework_icons_matrix_transform_and_data_compile_werror(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "icon_set": "lucide",
        "screen": {
            "id": "fw_icons_and_matrix",
            "root": {
                "id": "root",
                "kind": "obj",
                "transform": {
                    "translate_x": 10.0,
                    "translate_y": -4.5,
                    "rotate": 15.0,
                    "skew_x": 2.0,
                    "scale_x": 1.25,
                    "scale_y": 0.9,
                },
                "children": [
                    {"id": "ic_lucide", "kind": "button", "icon": "wifi"},
                    {"id": "ic_lucide_lg", "kind": "button", "icon": "wifi", "icon_size": 20},
                    {"id": "ic_tabler", "kind": "button", "icon": "tabler:battery_full"},
                    {"id": "ic_material", "kind": "button", "icon": "material:bluetooth"},
                    {"id": "ic_outline", "kind": "button", "icon": "outline:home"},
                    {
                        "id": "tbl",
                        "kind": "table",
                        "properties": {"row_count": 2, "column_count": 2},
                        "data": {
                            "cell_user_data": [{"row": 0, "col": 1, "symbol": "&cell_meta_0"}]
                        },
                    },
                ],
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    files = {f.path: f.content for f in res.files}
    assert {"ui_lvgl.h", "ui_lvgl.c", "ui_icons.h", "ui_icons.c"} <= set(files)
    c_src = files["ui_lvgl.c"]
    h_src = files["ui_lvgl.h"]
    ic_c = files["ui_icons.c"]
    assert "ui_get_icon_font_lucide()" in c_src
    assert "ui_get_icon_font_lucide_20()" in c_src
    assert "ui_get_icon_font_tabler()" in c_src
    assert "ui_get_icon_font_material()" in c_src
    assert "&ui_icon_font_outline" in c_src
    assert "lv_tiny_ttf_create_data" in ic_c
    assert "sizeof(ui_icon_ttf_lucide_data), 20)" in ic_c
    assert "lv_matrix_identity(" in c_src
    assert "lv_matrix_translate(" in c_src
    assert "lv_matrix_rotate(" in c_src
    assert "lv_matrix_skew(" in c_src
    assert "lv_matrix_scale(" in c_src
    assert "lv_obj_set_transform(ui_root," in c_src
    assert "extern void *cell_meta_0;" in h_src
    assert "lv_table_set_cell_user_data(ui_tbl, 0U, 1U, cell_meta_0);" in c_src
    assert "#if !defined(LV_USE_TINY_TTF) || !(LV_USE_TINY_TTF)" in c_src
    assert "#if !defined(LV_USE_MATRIX) || !(LV_USE_MATRIX)" in c_src

    html_res = compile_json_text(json.dumps(doc), target="html")
    assert html_res.ok, html_res.diagnostics
    html_files = {f.path: f.content for f in html_res.files}
    assert '@font-face { font-family: "ss-icon-lucide";' in html_files["styles.css"]
    assert '@font-face { font-family: "ss-icon-tabler";' in html_files["styles.css"]
    assert '@font-face { font-family: "ss-icon-material";' in html_files["styles.css"]
    assert (
        "transform: translate(10px, -4.5px) rotate(15deg) skew(2deg, 0deg) scale(1.25, 0.9);"
        in (html_files["styles.css"])
    )
    assert "ss-icon-lucide" in html_files["index.html"]
    assert "font-size:20px" in html_files["index.html"]
    assert "ss-icon-tabler" in html_files["index.html"]
    assert "ss-icon-material" in html_files["index.html"]
    assert "ss-icon-outline" in html_files["index.html"]

    if shutil.which("gcc") is not None:
        for name, content in files.items():
            (tmp_path / name).write_text(content, encoding="utf-8")
        _write_lv_conf(
            tmp_path,
            enable_macros=("LV_USE_TINY_TTF", "LV_USE_MATRIX", "LV_USE_FLOAT"),
        )
        for c_name in ("ui_icons.c", "ui_lvgl.c"):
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
                    str(tmp_path / c_name),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            assert proc.returncode == 0, f"gcc failed on {c_name}:\n{proc.stderr}"


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_gltf_data_environment_compiles_werror(tmp_path: Path) -> None:
    doc = {
        "version": "1.0.0",
        "screen": {
            "id": "gltf_env",
            "root": {
                "id": "scene",
                "kind": "gltf",
                "data": {"environment": "&studio_env"},
            },
        },
    }
    res = compile_json_text(json.dumps(doc), target="lvgl")
    assert res.ok, res.diagnostics
    h_src = next(f.content for f in res.files if f.path == "ui_lvgl.h")
    c_src = next(f.content for f in res.files if f.path == "ui_lvgl.c")
    assert "extern lv_gltf_environment_t studio_env;" in h_src
    assert "lv_gltf_set_environment(ui_scene, &studio_env);" in c_src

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
    assert proc.returncode == 0, f"gcc failed:\n{proc.stderr}"
