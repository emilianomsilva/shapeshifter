"""Integration checks for the Shapeshifter-authored renderer frontend."""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path

import pytest
from typer.testing import CliRunner

from shapeshifter_py.cli import app

_REPO_ROOT = Path(__file__).resolve().parents[1]
_FRONTEND = _REPO_ROOT / "frontend" / "app.json"
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
_HANDLERS = _REPO_ROOT / "frontend" / "handlers.c"

runner = CliRunner()


def test_frontend_validates_and_emits_renderer_bundle(tmp_path: Path) -> None:
    res = runner.invoke(app, ["validate", str(_FRONTEND)])
    assert res.exit_code == 0, res.stderr
    out = tmp_path / "renderer"
    conv = runner.invoke(app, ["convert", str(_FRONTEND), "--to", "lvgl", "-o", str(out)])
    assert conv.exit_code == 0, conv.stderr
    assert (out / "ui_lvgl.c").is_file()
    assert (out / "ui_assets.c").is_file()
    assert (out / "ui_fonts.c").is_file()
    c_src = (out / "ui_lvgl.c").read_text(encoding="utf-8")
    h_src = (out / "ui_lvgl.h").read_text(encoding="utf-8")
    # All eight palettes from the reference Qt theme pack.
    for enum_name in (
        "UI_THEME_CATPPUCCIN_LATTE",
        "UI_THEME_CATPPUCCIN_MOCHA",
        "UI_THEME_DRACULA",
        "UI_THEME_GRUVBOX",
        "UI_THEME_NORD",
        "UI_THEME_ROSE_PINE",
        "UI_THEME_SOLARIZED_LIGHT",
        "UI_THEME_TOKYO_NIGHT",
    ):
        assert enum_name in h_src
    assert "void renderer_dispatch(char *handler, lv_event_t *e);" in h_src
    assert "lv_subject_t *ui_get_subject_active_tab(void);" in h_src
    assert "lv_subject_t *ui_get_subject_active_theme(void);" in h_src
    # Theme-coherent image icon recoloring and exact Qt icon assets.
    assert "lv_style_set_image_recolor(&ui_style_r_image_icon_btn_main_default" in c_src
    assert "lv_style_set_image_recolor(&ui_style_r_img_accent_main_default" in c_src
    assert "lv_image_set_src(ui_" in c_src
    assert "qt_palette_16" in c_src
    assert "ui_style_r_status_bar_main_default" in c_src
    # No inline pad reset may erase status/app bar padding from classes.
    assert re.search(r"lv_obj_set_style_pad_all\(ui_status_bar,\s*0", c_src) is None
    # Declarative actions and page visibility bindings are emitted.
    assert "ui_action_renderer_tab_1_clicked" in c_src
    assert "lv_obj_set_hidden" in c_src
    assert "lv_subject_bind_style" not in c_src
    assert "lv_obj_bind_style" in c_src


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_frontend_c_and_handlers_compile_against_vendored_lvgl(tmp_path: Path) -> None:
    out = tmp_path / "renderer"
    conv = runner.invoke(app, ["convert", str(_FRONTEND), "--to", "lvgl", "-o", str(out)])
    assert conv.exit_code == 0, conv.stderr
    c_src = (out / "ui_lvgl.c").read_text(encoding="utf-8")
    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    enable_macros = set(re.findall(r"LV_FONT_MONTSERRAT_\d+", c_src))
    enable_macros.update(re.findall(r"LV_USE_[A-Z0-9_]+", c_src))
    conf = re.sub(r"#define\s+LV_USE_FLOAT\s+0\b", "#define LV_USE_FLOAT 1", conf)
    for macro in sorted(enable_macros):
        conf = re.sub(rf"(#define\s+{macro}\s+)0\b", r"\g<1>1", conf)
    (out / "lv_conf.h").write_text(conf, encoding="utf-8")
    for src in (out / "ui_lvgl.c", _HANDLERS):
        proc = subprocess.run(
            [
                "gcc",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-fsyntax-only",
                "-DLV_CONF_INCLUDE_SIMPLE",
                f"-I{out}",
                f"-I{_LVGL_DIR}",
                str(src),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert proc.returncode == 0, f"{src.name} failed:\n{proc.stderr}"
