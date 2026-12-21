"""End-to-end tests for example UI JSON documents."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest
from tests.test_schema import _load_schema, _validate
from typer.testing import CliRunner

from shapeshifter_py.cli import app
from shapeshifter_py.imports import load_json_with_imports

_REPO_ROOT = Path(__file__).resolve().parents[1]
_EXAMPLES_DIR = _REPO_ROOT / "examples"
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
_EXAMPLE_FILES = sorted(
    [*_EXAMPLES_DIR.glob("*.json"), *_EXAMPLES_DIR.glob("*/app.json")],
    key=lambda p: p.relative_to(_EXAMPLES_DIR).as_posix(),
)

_EXTERN_HANDLER_RE = re.compile(r"^extern void ([A-Za-z_][A-Za-z0-9_]*)\(lv_event_t \*e\);$")
_EXTERN_ASSET_RE = re.compile(r"^extern const lv_image_dsc_t ([A-Za-z_][A-Za-z0-9_]*);$")

runner = CliRunner()


def _example_id(path: Path) -> str:
    return path.relative_to(_EXAMPLES_DIR).as_posix()


def test_examples_directory_is_populated() -> None:
    assert [_example_id(p) for p in _EXAMPLE_FILES] == [
        "dashboard.json",
        "filebadger/app.json",
        "settings.json",
        "showcase/app.json",
        "thermostat.json",
    ]


@pytest.mark.parametrize("example_path", _EXAMPLE_FILES, ids=_example_id)
def test_example_passes_schema_cli_validate_and_convert(example_path: Path, tmp_path: Path) -> None:
    loaded = load_json_with_imports(example_path)
    assert loaded.ok and loaded.data is not None, loaded.diagnostics
    raw = json.loads(example_path.read_text(encoding="utf-8"))
    # Authoring files using tokens/components/imports/themes validate against the
    # static schema after canonical expansion, matching the parser pipeline.
    if (
        not raw.get("tokens")
        and not raw.get("components")
        and not raw.get("imports")
        and not raw.get("themes")
    ):
        schema = _load_schema()
        assert _validate(raw, schema, schema) == []

    val_res = runner.invoke(app, ["validate", str(example_path)])
    assert val_res.exit_code == 0, val_res.stderr

    slug = _example_id(example_path).replace("/", "_").removesuffix(".json")
    out_dir = tmp_path / slug
    conv_res = runner.invoke(
        app, ["convert", str(example_path), "--to", "lvgl", "-o", str(out_dir)]
    )
    assert conv_res.exit_code == 0, conv_res.stderr
    assert (out_dir / "ui_lvgl.h").is_file()
    assert (out_dir / "ui_lvgl.c").is_file()

    # Deterministic re-run produces byte-identical output.
    out_dir_2 = tmp_path / f"{slug}_2"
    conv_res_2 = runner.invoke(
        app, ["convert", str(example_path), "--to", "lvgl", "-o", str(out_dir_2)]
    )
    assert conv_res_2.exit_code == 0, conv_res_2.stderr
    for path in sorted(out_dir.iterdir()):
        assert path.read_bytes() == (out_dir_2 / path.name).read_bytes()

    # Also verify the HTML/CSS preview target succeeds deterministically.
    html_dir = tmp_path / f"{slug}_html"
    html_res = runner.invoke(
        app, ["convert", str(example_path), "--to", "html", "-o", str(html_dir)]
    )
    assert html_res.exit_code == 0, html_res.stderr
    assert (html_dir / "index.html").is_file()
    assert (html_dir / "styles.css").is_file()


def test_filebadger_theme_override_latte(tmp_path: Path) -> None:
    app_json = _EXAMPLES_DIR / "filebadger" / "app.json"
    lvgl_dir = tmp_path / "latte_lvgl"
    res = runner.invoke(
        app,
        ["convert", str(app_json), "--to", "lvgl", "--theme", "latte", "-o", str(lvgl_dir)],
    )
    assert res.exit_code == 0, res.stderr
    c_src = (lvgl_dir / "ui_lvgl.c").read_text(encoding="utf-8")
    assert "/* Theme: latte */" in c_src
    assert "0xEFF1F5" in c_src

    html_dir = tmp_path / "latte_html"
    hres = runner.invoke(
        app,
        ["convert", str(app_json), "--to", "html", "--theme", "latte", "-o", str(html_dir)],
    )
    assert hres.exit_code == 0, hres.stderr
    assert 'data-theme="latte"' in (html_dir / "index.html").read_text(encoding="utf-8")
    css = (html_dir / "styles.css").read_text(encoding="utf-8")
    assert '[data-theme="mocha"]' in css
    assert '[data-theme="latte"]' in css


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
@pytest.mark.parametrize("example_path", _EXAMPLE_FILES, ids=_example_id)
def test_example_compiles_to_object_with_handler_and_asset_stubs(
    example_path: Path, tmp_path: Path
) -> None:
    slug = _example_id(example_path).replace("/", "_").removesuffix(".json")
    out_dir = tmp_path / slug
    conv_res = runner.invoke(
        app, ["convert", str(example_path), "--to", "lvgl", "-o", str(out_dir)]
    )
    assert conv_res.exit_code == 0, conv_res.stderr

    conf_text = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf_text = conf_text.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf_text = conf_text.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    c_src = (out_dir / "ui_lvgl.c").read_text(encoding="utf-8")
    enable_macros = set(re.findall(r"LV_FONT_MONTSERRAT_\d+", c_src))
    enable_macros.update(re.findall(r"LV_USE_[A-Z0-9_]+", c_src))
    for macro in sorted(enable_macros):
        conf_text = re.sub(rf"(#define\s+{macro}\s+)0\b", r"\g<1>1", conf_text)
    (out_dir / "lv_conf.h").write_text(conf_text, encoding="utf-8")

    header_lines = (out_dir / "ui_lvgl.h").read_text(encoding="utf-8").splitlines()
    handlers = [m.group(1) for line in header_lines if (m := _EXTERN_HANDLER_RE.match(line))]
    assets = [m.group(1) for line in header_lines if (m := _EXTERN_ASSET_RE.match(line))]

    stub_lines = ['#include "ui_lvgl.h"', ""]
    for asset in assets:
        stub_lines.append(f"const lv_image_dsc_t {asset} = {{0}};")
    for handler in handlers:
        stub_lines.append(f"void {handler}(lv_event_t *e) {{ (void)e; }}")
    stub_lines.append("")
    (out_dir / "ui_stubs.c").write_text("\n".join(stub_lines), encoding="utf-8")

    common_flags = [
        "gcc",
        "-std=c11",
        "-Wall",
        "-Wextra",
        "-DLV_CONF_INCLUDE_SIMPLE",
        f"-I{out_dir}",
        f"-I{_LVGL_DIR}",
    ]
    c_files = sorted(p.name for p in out_dir.glob("*.c"))
    for c_file in c_files:
        proc = subprocess.run(
            [*common_flags, "-c", str(out_dir / c_file), "-o", str(out_dir / f"{c_file}.o")],
            capture_output=True,
            text=True,
            check=False,
        )
        assert proc.returncode == 0, f"gcc failed for {c_file}:\n{proc.stderr}"
        unused = [line for line in proc.stderr.splitlines() if "unused-variable" in line]
        assert unused == [], f"unused variable warnings in {c_file}:\n{unused}"
        deprecated = [line for line in proc.stderr.splitlines() if "deprecated" in line]
        assert deprecated == [], f"deprecated warnings in {c_file}:\n{deprecated}"
        assert (out_dir / f"{c_file}.o").is_file()

    if shutil.which("nm") is not None:
        loaded = load_json_with_imports(example_path)
        assert loaded.ok and loaded.data is not None
        screen_fn = f"ui_create_screen_{loaded.data['screen']['id']}"
        nm_ui = subprocess.run(
            ["nm", "--defined-only", "-g", str(out_dir / "ui_lvgl.c.o")],
            capture_output=True,
            text=True,
            check=True,
        )
        assert screen_fn in nm_ui.stdout
        nm_stubs = subprocess.run(
            ["nm", "--defined-only", "-g", str(out_dir / "ui_stubs.c.o")],
            capture_output=True,
            text=True,
            check=True,
        )
        for sym in (*handlers, *assets):
            assert sym in nm_stubs.stdout
