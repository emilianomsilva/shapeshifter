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


def test_discovery_commands_and_init_roundtrip(tmp_path: Path) -> None:
    help_res = runner.invoke(app, ["--help"])
    assert help_res.exit_code == 0
    for command in ("guide", "schema", "widgets", "styles", "icons", "init"):
        assert command in help_res.stdout
    assert "Examples:" in help_res.stdout

    guide_res = runner.invoke(app, ["guide"])
    assert guide_res.exit_code == 0
    assert "# Shapeshifter" in guide_res.stdout
    assert "shapeshifter widgets" in guide_res.stdout

    guide_path = runner.invoke(app, ["guide", "--path"])
    assert guide_path.exit_code == 0
    assert Path(guide_path.stdout.strip()).is_file()

    schema_res = runner.invoke(app, ["schema"])
    assert schema_res.exit_code == 0
    schema_obj = json.loads(schema_res.stdout)
    assert schema_obj["$schema"] == "https://json-schema.org/draft/2020-12/schema"

    schema_path = runner.invoke(app, ["schema", "--path"])
    assert schema_path.exit_code == 0
    assert Path(schema_path.stdout.strip()).is_file()

    widgets_json = runner.invoke(app, ["widgets", "--json"])
    assert widgets_json.exit_code == 0
    assert json.loads(widgets_json.stdout)["count"] == 46

    chart_res = runner.invoke(app, ["widgets", "--kind", "chart", "--json"])
    assert chart_res.exit_code == 0
    assert json.loads(chart_res.stdout)["supports_data"] is True

    bad_widget = runner.invoke(app, ["widgets", "--kind", "does_not_exist"])
    assert bad_widget.exit_code == 1
    assert "unknown-kind" in bad_widget.stderr

    styles_res = runner.invoke(app, ["styles", "--prop", "transition", "--json"])
    assert styles_res.exit_code == 0
    assert json.loads(styles_res.stdout)["supported"] is True

    icons_res = runner.invoke(app, ["icons", "--set", "solid", "--json"])
    assert icons_res.exit_code == 0
    icons_payload = json.loads(icons_res.stdout)
    assert icons_payload["sets"] == ["solid"]
    assert len(icons_payload["icons"]) == 24

    starter = tmp_path / "starter" / "app.json"
    init_res = runner.invoke(app, ["init", str(starter), "--screen-id", "home", "--title", "Home"])
    assert init_res.exit_code == 0
    assert starter.is_file()

    refuse_overwrite = runner.invoke(app, ["init", str(starter)])
    assert refuse_overwrite.exit_code == 1
    assert "file-exists" in refuse_overwrite.stderr

    val_res = runner.invoke(app, ["validate", str(starter)])
    assert val_res.exit_code == 0, val_res.stderr

    conv_res = runner.invoke(
        app, ["convert", str(starter), "--to", "lvgl", "-o", str(tmp_path / "out")]
    )
    assert conv_res.exit_code == 0, conv_res.stderr
    assert (tmp_path / "out" / "ui_lvgl.c").is_file()


def test_short_flags_across_commands(tmp_path: Path) -> None:
    help_root = runner.invoke(app, ["-h"])
    assert help_root.exit_code == 0
    assert "validate" in help_root.stdout
    assert "convert" in help_root.stdout

    ver = runner.invoke(app, ["-V"])
    assert ver.exit_code == 0
    assert ver.stdout.startswith("shapeshifter ")

    preview_help = runner.invoke(app, ["preview", "-h"])
    assert preview_help.exit_code == 0
    for flag in ("-o", "-t", "-s", "-H", "-w", "-m", "-b", "--no-watch", "--no-maximize"):
        assert flag in preview_help.stdout

    t_res = runner.invoke(app, ["targets", "-j"])
    assert t_res.exit_code == 0
    assert json.loads(t_res.stdout)["targets"][0]["id"] == "lvgl"

    assert runner.invoke(app, ["guide", "-p"]).exit_code == 0
    assert runner.invoke(app, ["schema", "-p"]).exit_code == 0

    w_res = runner.invoke(app, ["widgets", "-k", "chart", "-j"])
    assert w_res.exit_code == 0
    assert json.loads(w_res.stdout)["kind"] == "chart"

    st_res = runner.invoke(app, ["styles", "-p", "transition", "-j"])
    assert st_res.exit_code == 0
    assert json.loads(st_res.stdout)["property"] == "transition"

    ic_res = runner.invoke(app, ["icons", "-s", "solid", "-j"])
    assert ic_res.exit_code == 0
    assert json.loads(ic_res.stdout)["sets"] == ["solid"]

    starter = tmp_path / "app.json"
    init1 = runner.invoke(app, ["init", str(starter), "-s", "home", "-t", "Home"])
    assert init1.exit_code == 0, init1.stderr
    init2 = runner.invoke(app, ["init", str(starter), "-s", "home", "-t", "Home2", "-f"])
    assert init2.exit_code == 0, init2.stderr

    val_res = runner.invoke(app, ["validate", str(starter), "-f", "json", "-p", "touch"])
    assert val_res.exit_code == 0, val_res.stderr
    assert json.loads(val_res.stdout)["ok"] is True

    out_dir = tmp_path / "out_short"
    conv_res = runner.invoke(
        app,
        ["convert", str(starter), "-T", "lvgl", "-o", str(out_dir), "-f", "json", "-p", "touch"],
    )
    assert conv_res.exit_code == 0, conv_res.stderr
    assert json.loads(conv_res.stdout)["ok"] is True
    assert (out_dir / "ui_lvgl.c").is_file()
