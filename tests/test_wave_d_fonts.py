"""Tests for Extended Wave D pure-stdlib TTF font embedding (lv_tiny_ttf & @font-face)."""

from __future__ import annotations

import json
import shutil
import struct
import subprocess
from pathlib import Path

import pytest
from typer.testing import CliRunner

from shapeshifter_py.cli import app
from shapeshifter_py.font_assets import (
    pack_font_bytes,
    pack_fonts_from_disk,
    strip_ttf_metadata,
    subset_ttf_bytes,
    validate_ttf_bytes,
)
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
_SYSTEM_TTF = Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
runner = CliRunner()


def _whole_sfnt_checksum(data: bytes) -> int:
    pad = (-len(data)) % 4
    padded = data + (b"\x00" * pad)
    total = 0
    for (word,) in struct.iter_unpack(">I", padded):
        total = (total + word) & 0xFFFFFFFF
    return total


def test_validate_and_strip_ttf_metadata() -> None:
    if not _SYSTEM_TTF.is_file():
        pytest.skip("system DejaVuSans-Bold.ttf not available")
    raw = _SYSTEM_TTF.read_bytes()
    tags = validate_ttf_bytes(raw)
    assert "head" in tags and "glyf" in tags and "cmap" in tags

    stripped = strip_ttf_metadata(raw)
    assert len(stripped) <= len(raw)
    stripped_tags = validate_ttf_bytes(stripped)
    assert "DSIG" not in stripped_tags
    assert _whole_sfnt_checksum(stripped) == 0xB1B0AFBA

    # Idempotent stripping and positive size validation.
    assert strip_ttf_metadata(stripped) == stripped
    packed = pack_font_bytes("dejavu", raw, 18, strip_metadata=True)
    assert packed.mime_type == "font/ttf"
    assert packed.size == 18
    assert packed.data == stripped


def test_cli_pack_fonts_lvgl_html_and_gcc_werror(tmp_path: Path) -> None:
    if not _SYSTEM_TTF.is_file():
        pytest.skip("system DejaVuSans-Bold.ttf not available")
    fonts_dir = tmp_path / "fonts"
    fonts_dir.mkdir()
    shutil.copyfile(_SYSTEM_TTF, fonts_dir / "bold.ttf")

    app_json = tmp_path / "app.json"
    app_json.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "fonts": {
                    "my_bold": {"path": "fonts/bold.ttf", "size": 20},
                },
                "style_classes": {
                    "heading": {
                        "main": {
                            "default": {"text_font": "&my_bold"},
                        }
                    }
                },
                "screen": {
                    "id": "typo",
                    "root": {
                        "id": "root",
                        "kind": "obj",
                        "children": [
                            {
                                "id": "lbl_packed",
                                "kind": "label",
                                "classes": ["heading"],
                                "properties": {"text": "Hello TTF"},
                            },
                            {
                                "id": "lbl_inline",
                                "kind": "label",
                                "properties": {"text": "Inline"},
                                "styles": {"main": {"default": {"text_font": "&my_bold"}}},
                            },
                            {
                                "id": "lbl_ext",
                                "kind": "label",
                                "properties": {"text": "Extern"},
                                "styles": {"main": {"default": {"text_font": "&extern_font"}}},
                            },
                        ],
                    },
                },
            }
        ),
        encoding="utf-8",
    )

    out_lvgl = tmp_path / "lvgl"
    res = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_lvgl)])
    assert res.exit_code == 0, res.stderr
    assert (out_lvgl / "ui_fonts.h").is_file()
    assert (out_lvgl / "ui_fonts.c").is_file()

    h_src = (out_lvgl / "ui_lvgl.h").read_text(encoding="utf-8")
    c_src = (out_lvgl / "ui_lvgl.c").read_text(encoding="utf-8")
    fonts_c = (out_lvgl / "ui_fonts.c").read_text(encoding="utf-8")
    assert '#include "ui_fonts.h"' in h_src
    assert "extern const lv_font_t extern_font;" in h_src
    assert "extern const lv_font_t my_bold;" not in h_src
    assert "ui_get_font_my_bold()" in c_src
    assert "lv_tiny_ttf_create_data" in fonts_c
    assert "LV_USE_TINY_TTF" in fonts_c

    out_lvgl_2 = tmp_path / "lvgl_2"
    res2 = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_lvgl_2)])
    assert res2.exit_code == 0, res2.stderr
    assert (out_lvgl / "ui_fonts.c").read_bytes() == (out_lvgl_2 / "ui_fonts.c").read_bytes()

    out_html = tmp_path / "html"
    hres = runner.invoke(app, ["convert", str(app_json), "--to", "html", "-o", str(out_html)])
    assert hres.exit_code == 0, hres.stderr
    css_src = (out_html / "styles.css").read_text(encoding="utf-8")
    assert '@font-face { font-family: "ss-font-my_bold";' in css_src
    assert 'src: url("data:font/ttf;base64,' in css_src
    assert 'font-family: "ss-font-my_bold", system-ui, sans-serif; font-size: 20px;' in css_src

    if shutil.which("gcc") is not None:
        conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
        conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
        conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
        conf = conf.replace("#define LV_USE_TINY_TTF 0", "#define LV_USE_TINY_TTF 1", 1)
        (out_lvgl / "lv_conf.h").write_text(conf, encoding="utf-8")
        for c_file in ("ui_fonts.c", "ui_lvgl.c"):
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


def test_font_validation_and_error_paths(tmp_path: Path) -> None:
    with pytest.raises(ValueError, match="too small"):
        validate_ttf_bytes(b"short")
    with pytest.raises(ValueError, match="TrueType"):
        validate_ttf_bytes(b"OTTO" + b"\x00" * 16)

    bad_ttf = tmp_path / "bad.ttf"
    bad_ttf.write_bytes(b"not a real font file")
    diags_bad = pack_fonts_from_disk(
        {"fonts": {"broken": {"path": "bad.ttf", "size": 16}}},
        tmp_path,
    )
    assert any(d.code == "invalid-font-file" for d in diags_bad)

    diags_trav = pack_fonts_from_disk(
        {"fonts": {"evil": {"path": "../secret.ttf", "size": 16}}},
        tmp_path,
    )
    assert any(d.code == "invalid-font-path" for d in diags_trav)

    diags_miss = pack_fonts_from_disk(
        {"fonts": {"missing": {"path": "nope.ttf", "size": 16}}},
        tmp_path,
    )
    assert any(d.code == "missing-font" for d in diags_miss)

    bad_size = compile_json_text(
        json.dumps(
            {
                "version": "1.0.0",
                "fonts": {"x": {"path": "x.ttf", "size": 0}},
                "screen": {"id": "s", "root": {"id": "r", "kind": "obj"}},
            }
        )
    )
    assert not bad_size.ok
    assert any(d.code == "invalid-value" for d in bad_size.diagnostics)


def test_ttf_glyph_subsetting_and_lvgl_werror(tmp_path: Path) -> None:
    if not _SYSTEM_TTF.is_file():
        pytest.skip("system DejaVuSans-Bold.ttf not available")
    raw = _SYSTEM_TTF.read_bytes()
    chars = "Shapeshifter 0123456789éàü!.,:/-"
    sub = subset_ttf_bytes(raw, chars)
    assert len(sub) < len(raw) * 0.2
    assert _whole_sfnt_checksum(sub) == 0xB1B0AFBA
    assert subset_ttf_bytes(sub, chars) == sub
    validate_ttf_bytes(sub)

    fonts_dir = tmp_path / "fonts"
    fonts_dir.mkdir()
    shutil.copyfile(_SYSTEM_TTF, fonts_dir / "bold.ttf")
    app_json = tmp_path / "app.json"
    app_json.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "fonts": {
                    "mini_bold": {
                        "path": "fonts/bold.ttf",
                        "size": 18,
                        "subset_chars": chars,
                    }
                },
                "screen": {
                    "id": "sub_scr",
                    "root": {
                        "id": "root",
                        "kind": "obj",
                        "children": [
                            {
                                "id": "lbl",
                                "kind": "label",
                                "properties": {"text": "Shapeshifter 2026"},
                                "styles": {"main": {"default": {"text_font": "&mini_bold"}}},
                            }
                        ],
                    },
                },
            }
        ),
        encoding="utf-8",
    )
    out_dir = tmp_path / "lvgl"
    res = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_dir)])
    assert res.exit_code == 0, res.stderr
    fonts_c = (out_dir / "ui_fonts.c").read_text(encoding="utf-8")
    assert f"({len(sub)} bytes packed" in fonts_c

    if shutil.which("gcc") is not None:
        conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
        conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
        conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
        conf = conf.replace("#define LV_USE_TINY_TTF 0", "#define LV_USE_TINY_TTF 1", 1)
        (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")
        for c_file in ("ui_fonts.c", "ui_lvgl.c"):
            proc = subprocess.run(
                [
                    "gcc",
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-DLV_CONF_INCLUDE_SIMPLE",
                    f"-I{out_dir}",
                    f"-I{_LVGL_DIR}",
                    "-c",
                    str(out_dir / c_file),
                    "-o",
                    str(out_dir / f"{c_file}.o"),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            assert proc.returncode == 0, f"gcc failed for {c_file}:\n{proc.stderr}"
