"""CLI tests for ``shapeshifter``."""

from __future__ import annotations

import json
from pathlib import Path

from typer.testing import CliRunner

from shapeshifter_py import __version__
from shapeshifter_py.cli import app

runner = CliRunner()

_VALID_DOC = {
    "version": "1.0.0",
    "screen": {
        "id": "demo",
        "title": "Demo Screen",
        "width": 320,
        "height": 240,
        "root": {
            "id": "root",
            "kind": "obj",
            "children": [
                {
                    "id": "greeting",
                    "kind": "label",
                    "properties": {"text": "Hello"},
                }
            ],
        },
    },
}


def test_version() -> None:
    result = runner.invoke(app, ["--version"])
    assert result.exit_code == 0
    assert result.stdout.strip() == f"shapeshifter {__version__}"


def test_help_lists_commands() -> None:
    result = runner.invoke(app, ["--help"])
    assert result.exit_code == 0
    for command in ("validate", "convert", "targets"):
        assert command in result.stdout


def test_targets_text() -> None:
    result = runner.invoke(app, ["targets"])
    assert result.exit_code == 0
    assert result.stdout.strip().splitlines() == [
        "lvgl\tC\timplemented\tLVGL v9.6.1 C emitter",
        "html\tHTML/CSS\timplemented\tHTML5/CSS3 flexbox preview emitter",
    ]


def test_targets_json() -> None:
    result = runner.invoke(app, ["targets", "--json"])
    assert result.exit_code == 0
    payload = json.loads(result.stdout)
    assert payload == {
        "targets": [
            {
                "id": "lvgl",
                "language": "C",
                "description": "LVGL v9.6.1 C emitter",
                "status": "implemented",
            },
            {
                "id": "html",
                "language": "HTML/CSS",
                "description": "HTML5/CSS3 flexbox preview emitter",
                "status": "implemented",
            },
        ]
    }


def test_validate_command_valid_and_invalid(tmp_path: Path) -> None:
    valid_path = tmp_path / "valid.json"
    valid_path.write_text(json.dumps(_VALID_DOC), encoding="utf-8")
    ok = runner.invoke(app, ["validate", str(valid_path)])
    assert ok.exit_code == 0
    assert ok.stdout == ""

    invalid_path = tmp_path / "invalid.json"
    invalid_path.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "screen": {"id": "demo", "root": {"kind": "no_such_widget"}},
            }
        ),
        encoding="utf-8",
    )
    bad = runner.invoke(app, ["validate", str(invalid_path)])
    assert bad.exit_code == 1
    assert "unknown-kind" in bad.stderr


def test_convert_command_writes_files_and_rejects_bad_target(tmp_path: Path) -> None:
    input_path = tmp_path / "demo.json"
    input_path.write_text(json.dumps(_VALID_DOC), encoding="utf-8")
    out_dir = tmp_path / "out"

    ok = runner.invoke(app, ["convert", str(input_path), "--to", "lvgl", "-o", str(out_dir)])
    assert ok.exit_code == 0
    header = out_dir / "ui_lvgl.h"
    source = out_dir / "ui_lvgl.c"
    assert header.is_file()
    assert source.is_file()
    assert "void ui_create_screen_demo(lv_obj_t *parent);" in header.read_text(encoding="utf-8")
    assert 'lv_label_set_text(ui_greeting, "Hello");' in source.read_text(encoding="utf-8")

    bad_target = runner.invoke(
        app, ["convert", str(input_path), "--to", "unknown", "-o", str(tmp_path / "out2")]
    )
    assert bad_target.exit_code == 1
    assert "unknown-target" in bad_target.stderr
    assert not (tmp_path / "out2").exists()


def test_validate_and_convert_json_format(tmp_path: Path) -> None:
    valid_path = tmp_path / "valid.json"
    valid_path.write_text(json.dumps(_VALID_DOC), encoding="utf-8")
    invalid_path = tmp_path / "invalid.json"
    invalid_path.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "screen": {"id": "demo", "root": {"kind": "no_such_widget"}},
            }
        ),
        encoding="utf-8",
    )

    val_ok = runner.invoke(app, ["validate", str(valid_path), "--format", "json"])
    assert val_ok.exit_code == 0
    assert json.loads(val_ok.stdout) == {"ok": True, "diagnostics": []}

    val_bad = runner.invoke(app, ["validate", str(invalid_path), "--format", "json"])
    assert val_bad.exit_code == 1
    bad_payload = json.loads(val_bad.stdout)
    assert bad_payload["ok"] is False
    assert bad_payload["diagnostics"][0]["code"] == "unknown-kind"
    assert bad_payload["diagnostics"][0]["severity"] == "error"

    out_dir = tmp_path / "out_json"
    conv_ok = runner.invoke(
        app,
        ["convert", str(valid_path), "--to", "lvgl", "-o", str(out_dir), "--format", "json"],
    )
    assert conv_ok.exit_code == 0
    assert json.loads(conv_ok.stdout) == {
        "ok": True,
        "target": "lvgl",
        "files": ["ui_lvgl.h", "ui_lvgl.c"],
        "diagnostics": [],
    }

    conv_bad = runner.invoke(
        app,
        [
            "convert",
            str(valid_path),
            "--to",
            "missing",
            "-o",
            str(tmp_path / "out_bad"),
            "--format",
            "json",
        ],
    )
    assert conv_bad.exit_code == 1
    conv_bad_payload = json.loads(conv_bad.stdout)
    assert conv_bad_payload["ok"] is False
    assert conv_bad_payload["target"] == "missing"
    assert conv_bad_payload["files"] == []
    assert conv_bad_payload["diagnostics"][0]["code"] == "unknown-target"

    bad_format = runner.invoke(app, ["validate", str(valid_path), "--format", "xml"])
    assert bad_format.exit_code == 2
