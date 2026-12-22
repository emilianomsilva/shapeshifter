"""Native LVGL v9.6.1 + SDL2 preview builder and live-reload runner."""

from __future__ import annotations

import contextlib
import hashlib
import os
import re
import shutil
import signal
import subprocess
import threading
from collections.abc import Callable, Iterator, Sequence
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

from shapeshifter_py.assets import pack_assets_from_disk
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.font_assets import pack_fonts_from_disk
from shapeshifter_py.imports import load_json_with_imports
from shapeshifter_py.pipeline import compile_data

_DEFAULT_IGNORED_DIRS = frozenset(
    {".git", ".hg", ".svn", ".venv", "node_modules", "__pycache__", ".pytest_cache"}
)
_WATCH_SUFFIXES = frozenset({".json", ".c", ".h", ".png", ".bmp", ".ttf"})


class PreviewError(Exception):
    """Preview load/validation/compile failure with user-facing messages."""

    def __init__(
        self, diagnostics: Sequence[Diagnostic] = (), messages: Sequence[str] = ()
    ) -> None:
        self.diagnostics = tuple(diagnostics)
        self.messages = tuple(messages)
        super().__init__("\n".join(self.lines))

    @property
    def lines(self) -> tuple[str, ...]:
        """Return formatted diagnostics and raw messages in display order."""
        return (
            *(d.format() for d in self.diagnostics),
            *self.messages,
        )


def default_lvgl_dir() -> Path:
    """Locate the pinned vendored LVGL checkout used for preview builds."""
    env = os.environ.get("SHAPESHIFTER_LVGL_DIR")
    if env:
        candidate = Path(env).expanduser().resolve()
    else:
        candidate = Path(__file__).resolve().parents[2] / "vendor" / "lvgl"
    if not (candidate / "src").is_dir() or not (candidate / "lv_conf_template.h").is_file():
        raise PreviewError(
            messages=(
                f"LVGL v9.6.1 reference tree not found at '{candidate}'. "
                "Run from the Shapeshifter repository or set SHAPESHIFTER_LVGL_DIR.",
            )
        )
    return candidate


def _write_if_changed(path: Path, content: str) -> None:
    if path.is_file() and path.read_text(encoding="utf-8") == content:
        return
    path.write_text(content, encoding="utf-8", newline="\n")


def _write_lv_conf(lvgl_dir: Path, out_dir: Path, *, enable_fonts: list[str]) -> None:
    conf = (lvgl_dir / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set this to "1" to enable content*/', "#if 1", 1)
    conf = re.sub(r"(#define\s+LV_COLOR_DEPTH\s+)\d+", r"\g<1>32", conf)
    conf = re.sub(r"(#define\s+LV_MEM_SIZE\s+)\S+", r"\g<1>(2U * 1024U * 1024U)", conf)
    conf = re.sub(r"(#define\s+LV_USE_SDL\s+)0\b", r"\g<1>1", conf)
    conf = re.sub(r"(#define\s+LV_SDL_ACCELERATED\s+)1\b", r"\g<1>0", conf)
    for font_macro in enable_fonts:
        conf = re.sub(rf"(#define\s+{font_macro}\s+)0\b", r"\g<1>1", conf)
    target = out_dir / "lv_conf.h"
    if not target.is_file() or target.read_text(encoding="utf-8") != conf:
        target.write_text(conf, encoding="utf-8")


def _write_main_c(
    out_dir: Path,
    screen_id: str,
    width: int,
    height: int,
    title: str,
    *,
    maximize: bool = True,
    auto_size: bool = True,
) -> None:
    """Write the SDL/LVGL bootstrap. Event handler stubs live in preview_stubs.c."""
    header = (out_dir / "ui_lvgl.h").read_text(encoding="utf-8")
    assets = re.findall(r"^extern const lv_image_dsc_t ([A-Za-z_][A-Za-z0-9_]*);", header, re.M)
    fonts = re.findall(r"^extern const lv_font_t ([A-Za-z_][A-Za-z0-9_]*);", header, re.M)
    group_fns = re.findall(
        r"^lv_group_t \*(ui_get_focus_group_[A-Za-z0-9_]+)\(void\);", header, re.M
    )

    lines = [
        "#define _DEFAULT_SOURCE",
        "#include <stdio.h>",
        "#include <unistd.h>",
        "#include <SDL2/SDL.h>",
        '#include "lvgl.h"',
        '#include "ui_lvgl.h"',
        "",
    ]
    for asset in assets:
        lines.append(f"const lv_image_dsc_t {asset} = {{0}};")
    for font in fonts:
        lines.append(f"const lv_font_t {font} = {{0}};")
    safe_title = title.replace("\\", "\\\\").replace('"', '\\"')
    if group_fns:
        lines += [
            "",
            "static lv_group_t *find_screen_group(lv_obj_t *obj) {",
            "    if (!obj) return NULL;",
            "    lv_group_t *g = lv_obj_get_group(obj);",
            "    if (g) return g;",
            "    uint32_t count = lv_obj_get_child_count(obj);",
            "    for (uint32_t i = 0; i < count; i++) {",
            "        g = find_screen_group(lv_obj_get_child(obj, (int32_t)i));",
            "        if (g) return g;",
            "    }",
            "    return NULL;",
            "}",
        ]
    lines += [
        "",
        "int main(void) {",
        "    lv_init();",
        f"    int win_w = {width};",
        f"    int win_h = {height};",
    ]
    if auto_size:
        lines += [
            "    if (SDL_InitSubSystem(SDL_INIT_VIDEO) == 0) {",
            "        SDL_Rect usable;",
            "        SDL_DisplayMode dm;",
            "        if (SDL_GetDisplayUsableBounds(0, &usable) == 0 "
            "&& usable.w > 0 && usable.h > 0) {",
            "            win_w = usable.w;",
            "            win_h = usable.h;",
            "        } else if (SDL_GetDesktopDisplayMode(0, &dm) == 0 && dm.w > 0 && dm.h > 0) {",
            "            win_w = dm.w;",
            "            win_h = dm.h;",
            "        }",
            "    }",
        ]
    lines += [
        "    lv_display_t *disp = lv_sdl_window_create(win_w, win_h);",
        '    if (!disp) { fprintf(stderr, "failed to create SDL window\\n"); return 1; }',
        f'    lv_sdl_window_set_title(disp, "{safe_title}");',
        "    lv_sdl_window_set_resizeable(disp, true);",
    ]
    if maximize:
        lines += [
            "    struct SDL_Window *sdl_win = lv_sdl_window_get_window(disp);",
            "    if (sdl_win) {",
            "        SDL_MaximizeWindow(sdl_win);",
            "        int actual_w = win_w;",
            "        int actual_h = win_h;",
            "        SDL_GetWindowSize(sdl_win, &actual_w, &actual_h);",
            "        if (actual_w > 0 && actual_h > 0) {",
            "            lv_sdl_window_set_size(disp, actual_w, actual_h);",
            "        }",
            "    }",
        ]
    lines += [
        "    lv_sdl_mouse_create();",
        "    lv_sdl_mousewheel_create();",
        "    lv_indev_t *kb = lv_sdl_keyboard_create();",
        "",
        "    lv_obj_t *scr = lv_screen_active();",
        "    lv_obj_set_size(scr, lv_pct(100), lv_pct(100));",
        "    lv_obj_set_style_pad_all(scr, 0, LV_PART_MAIN);",
        "    lv_obj_set_style_border_width(scr, 0, LV_PART_MAIN);",
        f"    ui_create_screen_{screen_id}(scr);",
    ]
    if group_fns:
        lines += [
            f"    if (kb) lv_indev_set_group(kb, {group_fns[0]}());",
            "    lv_obj_t *last_scr = scr;",
        ]
    else:
        lines.append("    (void)kb;")
    lines.append("")
    lines.append("    while (1) {")
    if group_fns:
        lines += [
            "        lv_obj_t *cur = lv_display_get_screen_active(disp);",
            "        if (cur && cur != last_scr) {",
            "            last_scr = cur;",
            "            if (kb) {",
            "                lv_group_t *g = find_screen_group(cur);",
            "                if (g) lv_indev_set_group(kb, g);",
            "            }",
            "        }",
        ]
    lines += [
        "        uint32_t delay_ms = lv_timer_handler();",
        "        if (delay_ms > 50) delay_ms = 50;",
        "        if (delay_ms < 1) delay_ms = 1;",
        "        usleep(delay_ms * 1000);",
        "    }",
        "    return 0;",
        "}",
        "",
    ]
    _write_if_changed(out_dir / "main.c", "\n".join(lines))


def _write_preview_stubs(out_dir: Path) -> None:
    """Write weak event-handler stubs overridden by user handler sources at link time."""
    header = (out_dir / "ui_lvgl.h").read_text(encoding="utf-8")
    handlers = re.findall(r"^extern void ([A-Za-z_][A-Za-z0-9_]*)\(lv_event_t \*e\);", header, re.M)
    dispatchers = re.findall(
        r"^extern void ([A-Za-z_][A-Za-z0-9_]*)\(char \*handler, lv_event_t \*e\);",
        header,
        re.M,
    )
    lines = [
        "/* Generated preview stubs. Strong user handler definitions override these. */",
        "#include <stdio.h>",
        '#include "lvgl.h"',
        '#include "ui_lvgl.h"',
        "",
        "#if defined(__GNUC__) || defined(__clang__)",
        "#define SS_PREVIEW_WEAK __attribute__((weak))",
        "#else",
        "#define SS_PREVIEW_WEAK",
        "#endif",
        "",
    ]
    for handler in handlers:
        lines += [
            f"SS_PREVIEW_WEAK void {handler}(lv_event_t *e)",
            "{",
            "    (void)e;",
            f'    printf("event: {handler}\\n");',
            "    fflush(stdout);",
            "}",
            "",
        ]
    for dispatcher in dispatchers:
        lines += [
            f"SS_PREVIEW_WEAK void {dispatcher}(char *handler, lv_event_t *e)",
            "{",
            "    (void)e;",
            '    printf("event: %s\\n", handler ? handler : "{null}");',
            "    fflush(stdout);",
            "}",
            "",
        ]
    _write_if_changed(out_dir / "preview_stubs.c", "\n".join(lines))


def _compile_one(
    src: Path,
    obj_dir: Path,
    out_dir: Path,
    lvgl_dir: Path,
    cflags: list[str],
    dep_mtime: float,
    *,
    cacheable: bool,
) -> Path:
    digest = hashlib.sha256(str(src).encode("utf-8")).hexdigest()[:16]
    obj = obj_dir / f"{digest}.o"
    if cacheable and obj.exists() and obj.stat().st_mtime >= max(src.stat().st_mtime, dep_mtime):
        return obj
    proc = subprocess.run(
        [
            "gcc",
            "-O1",
            "-std=c11",
            "-DLV_CONF_INCLUDE_SIMPLE",
            f"-I{out_dir}",
            f"-I{lvgl_dir}",
            f"-I{src.parent}",
            *cflags,
            "-c",
            str(src),
            "-o",
            str(obj),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        rel = src.name
        raise PreviewError(messages=(f"gcc failed for {rel}:\n{proc.stderr.strip()}",))
    return obj


def _sdl_flags() -> tuple[list[str], list[str]]:
    try:
        cflags = subprocess.check_output(["pkg-config", "--cflags", "sdl2"], text=True).split()
        libs = subprocess.check_output(["pkg-config", "--libs", "sdl2"], text=True).split()
    except (OSError, subprocess.CalledProcessError) as exc:
        raise PreviewError(
            messages=("SDL2 development files not found; install libsdl2-dev/pkg-config.", str(exc))
        ) from exc
    return cflags, libs


def build_preview(
    input_file: Path,
    out_dir: Path,
    *,
    theme: str | None = None,
    size: tuple[int, int] | None = None,
    maximize: bool = True,
    handlers: Sequence[Path] = (),
    lvgl_dir: Path | None = None,
) -> Path:
    """Emit, compile, and link a native LVGL SDL2 preview binary.

    User ``handlers`` are compiled as strong symbols over weak preview stubs.
    Raises :class:`PreviewError` with structured diagnostics on failure.
    """
    input_file = input_file.resolve()
    out_dir = out_dir.resolve()
    lvgl_root = lvgl_dir.resolve() if lvgl_dir is not None else default_lvgl_dir()
    handler_paths = tuple(Path(h).resolve() for h in handlers)
    for handler in handler_paths:
        if not handler.is_file():
            raise PreviewError(messages=(f"handler source not found: '{handler}'",))

    loaded = load_json_with_imports(input_file)
    if not loaded.ok or loaded.data is None:
        raise PreviewError(loaded.diagnostics)
    asset_diags = pack_assets_from_disk(loaded.data, input_file.parent)
    font_diags = pack_fonts_from_disk(loaded.data, input_file.parent)
    pack_diags = (*asset_diags, *font_diags)
    if pack_diags:
        raise PreviewError(pack_diags)
    result = compile_data(loaded.data, target="lvgl", theme=theme)
    if not result.ok:
        raise PreviewError(result.diagnostics)

    out_dir.mkdir(parents=True, exist_ok=True)
    for emitted in result.files:
        _write_if_changed(out_dir / emitted.path, emitted.content)

    raw = loaded.data
    screen = raw["screen"]
    screen_id = str(screen["id"])
    width = size[0] if size is not None else int(screen.get("width") or 800)
    height = size[1] if size is not None else int(screen.get("height") or 600)
    title = f"{screen.get('title') or screen_id} - Shapeshifter LVGL Preview"

    c_src = (out_dir / "ui_lvgl.c").read_text(encoding="utf-8")
    enable_macros = set(re.findall(r"LV_FONT_MONTSERRAT_\d+", c_src))
    enable_macros.update(re.findall(r"LV_USE_[A-Z0-9_]+", c_src))
    if (out_dir / "ui_fonts.c").is_file():
        enable_macros.add("LV_USE_TINY_TTF")
    _write_lv_conf(lvgl_root, out_dir, enable_fonts=sorted(enable_macros))
    _write_main_c(
        out_dir,
        screen_id,
        width,
        height,
        title,
        maximize=maximize,
        auto_size=(size is None),
    )
    _write_preview_stubs(out_dir)

    if shutil.which("gcc") is None:
        raise PreviewError(messages=("gcc not found on PATH",))
    sdl_cflags, sdl_libs = _sdl_flags()

    lvgl_src = lvgl_root / "src"
    lvgl_sources = sorted(
        p
        for p in lvgl_src.rglob("*.c")
        if "/libs/" not in str(p)
        and "/debugging/" not in str(p)
        and "/demos/" not in str(p)
        and "/examples/" not in str(p)
        and ("/drivers/" not in str(p) or "/drivers/sdl/" in str(p))
    )
    generated_c = [out_dir / f.path for f in result.files if f.path.endswith(".c")]
    preview_only = [out_dir / "main.c", out_dir / "preview_stubs.c"]
    sources = [*lvgl_sources, *generated_c, *handler_paths, *preview_only]
    conf_mtime = (out_dir / "lv_conf.h").stat().st_mtime
    generated_headers = [
        out_dir / name
        for name in ("ui_lvgl.h", "ui_assets.h", "ui_fonts.h", "ui_icons.h")
        if (out_dir / name).is_file()
    ]
    ui_dep_mtime = max((p.stat().st_mtime for p in generated_headers), default=conf_mtime)
    ui_dep_mtime = max(ui_dep_mtime, conf_mtime)
    obj_dir = out_dir / "obj"
    obj_dir.mkdir(exist_ok=True)
    lvgl_source_set = set(lvgl_sources)

    def compile_source(src: Path) -> Path:
        is_lvgl = src in lvgl_source_set
        return _compile_one(
            src,
            obj_dir,
            out_dir,
            lvgl_root,
            sdl_cflags,
            conf_mtime if is_lvgl else ui_dep_mtime,
            cacheable=True,
        )

    try:
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            objs = list(pool.map(compile_source, sources))
    except PreviewError:
        raise
    except Exception as exc:  # pragma: no cover - unexpected worker failure
        raise PreviewError(messages=(f"compilation failed: {exc}",)) from exc

    binary = out_dir / "preview"
    tmp_binary = out_dir / "preview.new"
    link = subprocess.run(
        ["gcc", *(str(o) for o in objs), *sdl_libs, "-lm", "-lpthread", "-o", str(tmp_binary)],
        capture_output=True,
        text=True,
        check=False,
    )
    if link.returncode != 0:
        raise PreviewError(messages=(f"link failed:\n{link.stderr.strip()}",))
    os.replace(tmp_binary, binary)
    return binary


def _launch_preview(binary: Path) -> subprocess.Popen[bytes]:
    env = dict(os.environ)
    env.setdefault("DISPLAY", ":0")
    return subprocess.Popen([str(binary)], env=env)


def _stop_preview(proc: subprocess.Popen[bytes] | None) -> None:
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait(timeout=3)


def watch_preview_changes(
    root: Path,
    *,
    out_dir: Path | None = None,
    stop_event: threading.Event | None = None,
    debounce_ms: int = 150,
) -> Iterator[set[Path]]:
    """Yield coalesced source/asset/handler changes under ``root``."""
    from watchfiles import watch

    resolved_root = root.resolve()
    resolved_out = out_dir.resolve() if out_dir is not None else None

    def _filter(_change: int, path: str) -> bool:
        candidate = Path(path).resolve()
        if resolved_out is not None and (
            candidate == resolved_out or resolved_out in candidate.parents
        ):
            return False
        if any(part in _DEFAULT_IGNORED_DIRS for part in candidate.parts):
            return False
        if resolved_root in candidate.parents or candidate == resolved_root:
            return candidate.suffix.lower() in _WATCH_SUFFIXES
        return False

    for changes in watch(
        resolved_root,
        watch_filter=_filter,
        debounce=debounce_ms,
        stop_event=stop_event,
    ):
        yield {Path(path) for _, path in changes}


def run_live_preview(
    input_file: Path,
    out_dir: Path,
    *,
    theme: str | None = None,
    size: tuple[int, int] | None = None,
    maximize: bool = True,
    handlers: Sequence[Path] = (),
    lvgl_dir: Path | None = None,
    watch: bool = True,
    launch: bool = True,
    echo: Callable[[str], None] | None = None,
    launch_fn: Callable[[Path], subprocess.Popen[bytes]] | None = None,
    stop_fn: Callable[[subprocess.Popen[bytes] | None], None] | None = None,
    stop_event: threading.Event | None = None,
    debounce_ms: int = 150,
) -> None:
    """Build the preview and, when ``watch`` is set, rebuild/relaunch on changes.

    Failed rebuilds keep the last successful preview process alive.
    """
    print_line = echo or (lambda msg: print(msg, flush=True))
    do_launch = launch_fn or _launch_preview
    do_stop = stop_fn or _stop_preview
    resolved_input = input_file.resolve()
    resolved_out = out_dir.resolve()
    current: subprocess.Popen[bytes] | None = None
    last_binary: Path | None = None
    last_error: PreviewError | None = None

    def rebuild() -> bool:
        nonlocal current, last_binary, last_error
        try:
            binary = build_preview(
                resolved_input,
                resolved_out,
                theme=theme,
                size=size,
                maximize=maximize,
                handlers=handlers,
                lvgl_dir=lvgl_dir,
            )
        except PreviewError as exc:
            last_error = exc
            for line in exc.lines:
                print_line(line)
            if last_binary is not None:
                print_line("build failed; keeping last good preview")
            else:
                print_line("build failed; waiting for changes")
            return False
        last_binary = binary
        last_error = None
        print_line(f"built {binary}")
        if launch:
            if current is not None:
                do_stop(current)
            current = do_launch(binary)
            print_line("preview updated")
        else:
            print_line("build-only complete")
        return True

    previous_handlers: list[tuple[Any, Any]] = []
    if threading.current_thread() is threading.main_thread():

        def _handle_stop_signal(_signum: int, _frame: object) -> None:
            raise KeyboardInterrupt

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                previous_handlers.append((sig, signal.getsignal(sig)))
                signal.signal(sig, _handle_stop_signal)
            except (OSError, ValueError):
                continue

    try:
        if not watch:
            if not rebuild():
                assert last_error is not None
                raise last_error
            if launch and current is not None:
                with contextlib.suppress(KeyboardInterrupt):
                    current.wait()
            return
        rebuild()
        print_line(f"watching {resolved_input.parent} for changes (Ctrl-C to stop)")
        for _changes in watch_preview_changes(
            resolved_input.parent,
            out_dir=resolved_out,
            stop_event=stop_event,
            debounce_ms=debounce_ms,
        ):
            print_line("change detected; rebuilding...")
            rebuild()
    except KeyboardInterrupt:
        pass
    finally:
        if launch and current is not None:
            do_stop(current)
        for sig, previous in previous_handlers:
            signal.signal(sig, previous)


__all__ = [
    "PreviewError",
    "build_preview",
    "default_lvgl_dir",
    "run_live_preview",
    "watch_preview_changes",
]
