"""Tests for the native SDL2 preview builder and live-reload controller."""

from __future__ import annotations

import threading
import time
from pathlib import Path

import pytest

from shapeshifter_py import preview as preview_mod
from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data
from shapeshifter_py.preview import PreviewError, _write_preview_stubs, run_live_preview
from shapeshifter_py.validation import validate_document


class _FakeProc:
    def __init__(self, binary: Path) -> None:
        self.binary = binary

    def poll(self) -> None:
        return None


def _wait_for(predicate: object, timeout: float = 5.0) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if callable(predicate) and predicate():
            return
        time.sleep(0.02)
    raise AssertionError("condition was not met before timeout")


def test_preview_build_only_cli_returns_nonzero_on_invalid_document(tmp_path: Path) -> None:
    from typer.testing import CliRunner

    from shapeshifter_py.cli import app

    bad = tmp_path / "bad.json"
    bad.write_text('{"version":"1.0.0","screen":{}}', encoding="utf-8")
    res = CliRunner().invoke(app, ["preview", str(bad), "--build-only"])
    assert res.exit_code == 1
    assert "missing-field" in res.stderr or "missing-field" in res.output


def test_preview_stubs_are_weak_and_cover_dispatchers(tmp_path: Path) -> None:
    (tmp_path / "ui_lvgl.h").write_text(
        "\n".join(
            [
                "extern void on_click(lv_event_t *e);",
                "extern void renderer_dispatch(char *handler, lv_event_t *e);",
                "",
            ]
        ),
        encoding="utf-8",
    )
    _write_preview_stubs(tmp_path)
    stubs = (tmp_path / "preview_stubs.c").read_text(encoding="utf-8")
    assert "SS_PREVIEW_WEAK void on_click(lv_event_t *e)" in stubs
    assert "SS_PREVIEW_WEAK void renderer_dispatch(char *handler, lv_event_t *e)" in stubs
    assert 'printf("event: on_click\\n");' in stubs
    assert 'printf("event: %s\\n", handler ? handler : "{null}");' in stubs


def test_live_preview_rebuilds_relaunches_and_keeps_last_good_on_error(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    input_file = tmp_path / "app.json"
    input_file.write_text('{"version":"1.0.0"}', encoding="utf-8")
    out_dir = tmp_path / "out"
    builds: list[int] = []
    launched: list[_FakeProc] = []
    stopped: list[_FakeProc | None] = []
    lines: list[str] = []
    fail_next = {"value": True}

    def fake_build(*_args: object, **_kwargs: object) -> Path:
        builds.append(len(builds) + 1)
        if len(builds) == 2 and fail_next["value"]:
            fail_next["value"] = False
            raise PreviewError(messages=("broken json",))
        return out_dir / f"preview-{len(builds)}"

    def fake_launch(binary: Path) -> _FakeProc:
        proc = _FakeProc(binary)
        launched.append(proc)
        return proc

    def fake_stop(proc: _FakeProc | None) -> None:
        stopped.append(proc)

    monkeypatch.setattr(preview_mod, "build_preview", fake_build)
    watcher_ready = threading.Event()
    import watchfiles.main as watchfiles_main

    real_rust_notify = watchfiles_main.RustNotify

    class _ReadyRustNotify:
        def __init__(self, *args: object, **kwargs: object) -> None:
            self._inner = real_rust_notify(*args, **kwargs)  # type: ignore[arg-type]

        def __enter__(self) -> object:
            watcher = self._inner.__enter__()
            watcher_ready.set()
            return watcher

        def __exit__(self, *args: object) -> object:
            return self._inner.__exit__(*args)  # type: ignore[arg-type]

    monkeypatch.setattr(watchfiles_main, "RustNotify", _ReadyRustNotify)
    stop_event = threading.Event()
    errors: list[BaseException] = []

    def runner() -> None:
        try:
            run_live_preview(
                input_file,
                out_dir,
                watch=True,
                launch=True,
                echo=lines.append,
                launch_fn=fake_launch,  # type: ignore[arg-type]
                stop_fn=fake_stop,  # type: ignore[arg-type]
                stop_event=stop_event,
                debounce_ms=50,
            )
        except BaseException as exc:  # pragma: no cover - surfaced by assertion below
            errors.append(exc)

    thread = threading.Thread(target=runner, daemon=True)
    thread.start()
    try:
        _wait_for(lambda: len(builds) >= 1 and len(launched) == 1)
        assert watcher_ready.wait(timeout=5.0), "file watcher did not start in time"
        first_proc = launched[0]

        input_file.write_text('{"version":"1.0.0","x":1}', encoding="utf-8")
        _wait_for(lambda: len(builds) >= 2)
        # Failed rebuild: previous process is not stopped and no new launch occurs.
        assert launched == [first_proc]
        assert stopped == []
        assert any("broken json" in line for line in lines)

        input_file.write_text('{"version":"1.0.0","x":2}', encoding="utf-8")
        _wait_for(lambda: len(builds) >= 3 and len(launched) >= 2)
        assert stopped[0] is first_proc
        assert launched[1] is not first_proc
        assert any("preview updated" in line for line in lines)
    finally:
        stop_event.set()
        thread.join(timeout=5)
    assert not thread.is_alive()
    assert not errors
    assert stopped[-1] is launched[-1]


def test_live_preview_without_watch_surfaces_build_errors(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    input_file = tmp_path / "app.json"
    input_file.write_text("{}", encoding="utf-8")

    def fake_build(*_args: object, **_kwargs: object) -> Path:
        raise PreviewError(messages=("build failed",))

    monkeypatch.setattr(preview_mod, "build_preview", fake_build)
    lines: list[str] = []
    with pytest.raises(PreviewError, match="build failed"):
        run_live_preview(
            input_file,
            tmp_path / "out",
            watch=False,
            launch=False,
            echo=lines.append,
        )
    assert lines[-1] == "build failed; waiting for changes"


def test_granular_class_padding_is_not_reset_by_container_defaults() -> None:
    parsed = parse_data(
        {
            "version": SUPPORTED_VERSION,
            "style_classes": {
                "bar": {
                    "main": {
                        "default": {"pad_hor": 8, "pad_ver": 4},
                    }
                }
            },
            "screen": {
                "id": "main",
                "root": {
                    "id": "root",
                    "kind": "obj",
                    "children": [{"id": "bar", "kind": "obj", "classes": ["bar"]}],
                },
            },
        }
    )
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    assert not validate_document(parsed.document)
    from shapeshifter_py.emitters.lvgl import emit_lvgl

    res = emit_lvgl(parsed.document)
    assert res.ok, res.diagnostics
    c_src = {f.path: f.content for f in res.files}["ui_lvgl.c"]
    assert "lv_obj_add_style(ui_bar, &ui_style_bar_main_default" in c_src
    assert "lv_obj_set_style_pad_all(ui_bar, 0" not in c_src
    assert "lv_style_set_pad_hor(&ui_style_bar_main_default, 8);" in c_src
    assert "lv_style_set_pad_ver(&ui_style_bar_main_default, 4);" in c_src


def test_preview_main_c_detects_screen_resolution_and_starts_maximized(tmp_path: Path) -> None:
    (tmp_path / "ui_lvgl.h").write_text("void ui_create_screen_app(lv_obj_t *parent);\n")
    preview_mod._write_main_c(tmp_path, "app", 800, 480, "My App", maximize=True, auto_size=True)
    main_c = (tmp_path / "main.c").read_text(encoding="utf-8")
    assert "#include <SDL2/SDL.h>" in main_c
    assert "SDL_GetDisplayUsableBounds(0, &usable)" in main_c
    assert "SDL_GetDesktopDisplayMode(0, &dm)" in main_c
    assert "SDL_MaximizeWindow(sdl_win)" in main_c
    assert "lv_sdl_window_set_resizeable(disp, true)" in main_c
    assert "lv_sdl_window_set_size(disp, actual_w, actual_h)" in main_c
    assert "lv_obj_set_size(scr, lv_pct(100), lv_pct(100))" in main_c

    preview_mod._write_main_c(tmp_path, "app", 1280, 720, "My App", maximize=False, auto_size=False)
    fixed_c = (tmp_path / "main.c").read_text(encoding="utf-8")
    assert "int win_w = 1280;" in fixed_c
    assert "int win_h = 720;" in fixed_c
    assert "SDL_MaximizeWindow" not in fixed_c
