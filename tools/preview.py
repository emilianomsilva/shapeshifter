"""Reusable LVGL v9.6.1 + SDL2 desktop preview builder and launcher.

Usage:
    python tools/preview.py examples/filebadger/app.json
    python tools/preview.py examples/filebadger/app.json --theme latte --build-only -o build/preview
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

from shapeshifter_py.assets import pack_assets_from_disk
from shapeshifter_py.font_assets import pack_fonts_from_disk
from shapeshifter_py.imports import load_json_with_imports
from shapeshifter_py.pipeline import compile_data

REPO_ROOT = Path(__file__).resolve().parents[1]
LVGL_DIR = REPO_ROOT / "vendor" / "lvgl"


def _write_lv_conf(out_dir: Path, *, enable_fonts: list[str]) -> None:
    conf = (LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = re.sub(r"(#define\s+LV_COLOR_DEPTH\s+)\d+", r"\g<1>32", conf)
    conf = re.sub(r"(#define\s+LV_MEM_SIZE\s+)\S+", r"\g<1>(2U * 1024U * 1024U)", conf)
    conf = re.sub(r"(#define\s+LV_USE_SDL\s+)0\b", r"\g<1>1", conf)
    conf = re.sub(r"(#define\s+LV_SDL_ACCELERATED\s+)1\b", r"\g<1>0", conf)
    for font_macro in enable_fonts:
        conf = re.sub(rf"(#define\s+{font_macro}\s+)0\b", r"\g<1>1", conf)
    (out_dir / "lv_conf.h").write_text(conf, encoding="utf-8")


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
    header = (out_dir / "ui_lvgl.h").read_text(encoding="utf-8")
    handlers = re.findall(r"^extern void ([A-Za-z_][A-Za-z0-9_]*)\(lv_event_t \*e\);", header, re.M)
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
    for a in assets:
        lines.append(f"const lv_image_dsc_t {a} = {{0}};")
    for f in fonts:
        lines.append(f"const lv_font_t {f} = {{0}};")
    for h in handlers:
        lines.append(
            f'void {h}(lv_event_t *e) {{ (void)e; printf("event: {h}\\n"); fflush(stdout); }}'
        )
    safe_title = title.replace('"', '\\"')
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
    (out_dir / "main.c").write_text("\n".join(lines), encoding="utf-8")


def build_preview(
    input_file: Path,
    out_dir: Path,
    *,
    theme: str | None = None,
    size: tuple[int, int] | None = None,
    maximize: bool = True,
) -> Path:
    loaded = load_json_with_imports(input_file)
    if not loaded.ok or loaded.data is None:
        for d in loaded.diagnostics:
            print(d.format(), file=sys.stderr)
        raise SystemExit(1)
    asset_diags = pack_assets_from_disk(loaded.data, input_file.parent)
    font_diags = pack_fonts_from_disk(loaded.data, input_file.parent)
    pack_diags = (*asset_diags, *font_diags)
    if pack_diags:
        for d in pack_diags:
            print(d.format(), file=sys.stderr)
        raise SystemExit(1)
    result = compile_data(loaded.data, target="lvgl", theme=theme)
    if not result.ok:
        for d in result.diagnostics:
            print(d.format(), file=sys.stderr)
        raise SystemExit(1)

    out_dir.mkdir(parents=True, exist_ok=True)
    for emitted in result.files:
        (out_dir / emitted.path).write_text(emitted.content, encoding="utf-8", newline="\n")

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
    _write_lv_conf(out_dir, enable_fonts=sorted(enable_macros))
    _write_main_c(
        out_dir,
        screen_id,
        width,
        height,
        title,
        maximize=maximize,
        auto_size=(size is None),
    )

    sdl_cflags = subprocess.check_output(["pkg-config", "--cflags", "sdl2"], text=True).split()
    sdl_libs = subprocess.check_output(["pkg-config", "--libs", "sdl2"], text=True).split()

    lvgl_src = LVGL_DIR / "src"
    srcs = sorted(
        p
        for p in lvgl_src.rglob("*.c")
        if "/libs/" not in str(p)
        and "/debugging/" not in str(p)
        and "/demos/" not in str(p)
        and "/examples/" not in str(p)
        and ("/drivers/" not in str(p) or "/drivers/sdl/" in str(p))
    )
    srcs.extend(out_dir / f.path for f in result.files if f.path.endswith(".c"))
    srcs.append(out_dir / "main.c")

    obj_dir = out_dir / "obj"
    obj_dir.mkdir(exist_ok=True)
    objs: list[Path] = []
    from concurrent.futures import ThreadPoolExecutor

    conf_mtime = (out_dir / "lv_conf.h").stat().st_mtime

    def _compile_one(src: Path) -> Path:
        digest = hashlib.sha256(str(src).encode("utf-8")).hexdigest()[:16]
        obj = obj_dir / f"{digest}.o"
        if (
            obj.exists()
            and obj.stat().st_mtime >= max(src.stat().st_mtime, conf_mtime)
            and src.parent != out_dir
        ):
            return obj
        subprocess.run(
            [
                "gcc",
                "-O1",
                "-std=c11",
                "-DLV_CONF_INCLUDE_SIMPLE",
                f"-I{out_dir}",
                f"-I{LVGL_DIR}",
                *sdl_cflags,
                "-c",
                str(src),
                "-o",
                str(obj),
            ],
            check=True,
        )
        return obj

    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        objs = list(pool.map(_compile_one, srcs))

    binary = out_dir / "preview"
    subprocess.run(
        ["gcc", *(str(o) for o in objs), *sdl_libs, "-lm", "-lpthread", "-o", str(binary)],
        check=True,
    )
    return binary


def main() -> None:
    parser = argparse.ArgumentParser(description="Build and run an LVGL SDL2 preview.")
    parser.add_argument("input", type=Path, help="UI JSON document")
    parser.add_argument("-o", "--output", type=Path, default=Path("build/preview"))
    parser.add_argument("--theme", type=str, default=None, help="Named theme override")
    parser.add_argument(
        "--size",
        type=str,
        default=None,
        help="Optional explicit WxH override (defaults to detected usable display resolution).",
    )
    parser.add_argument(
        "--no-maximize",
        action="store_true",
        help="Do not maximize the preview window on launch.",
    )
    parser.add_argument("--build-only", action="store_true", help="Compile without launching")
    args = parser.parse_args()

    explicit_size: tuple[int, int] | None = None
    if args.size is not None:
        m = re.fullmatch(r"(\d+)x(\d+)", args.size.strip())
        if not m:
            parser.error("--size must be formatted as WxH, e.g. 1280x720")
        explicit_size = (int(m.group(1)), int(m.group(2)))

    binary = build_preview(
        args.input.resolve(),
        args.output.resolve(),
        theme=args.theme,
        size=explicit_size,
        maximize=not args.no_maximize,
    )
    if args.build_only:
        print(f"built {binary}")
        return
    env = dict(os.environ)
    env.setdefault("DISPLAY", ":0")
    os.execvpe(str(binary), [str(binary)], env)


if __name__ == "__main__":
    main()
