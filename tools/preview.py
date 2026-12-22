"""Native LVGL v9.6.1 + SDL2 preview CLI wrapper.

The implementation lives in :mod:`shapeshifter_py.preview` so both
``shapeshifter preview`` and this developer script share one builder.

Usage:
    python tools/preview.py examples/filebadger/app.json
    python tools/preview.py examples/filebadger/app.json --theme latte --build-only -o build/preview
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from shapeshifter_py.preview import (
    PreviewError,
    _write_lv_conf,
    _write_main_c,
    build_preview,
    run_live_preview,
)

__all__ = ["_write_lv_conf", "_write_main_c", "build_preview", "main"]


def main() -> None:
    parser = argparse.ArgumentParser(description="Build and run an LVGL SDL2 live preview.")
    parser.add_argument("input", type=Path, help="UI JSON document")
    parser.add_argument("-o", "--output", type=Path, default=Path("build/preview"))
    parser.add_argument("--theme", type=str, default=None, help="Named theme override")
    parser.add_argument(
        "--size",
        type=str,
        default=None,
        help="Optional explicit WxH override (defaults to detected usable display resolution).",
    )
    parser.add_argument("--handlers", action="append", default=[], help="Custom C handler source")
    parser.add_argument(
        "--no-watch", action="store_true", help="Build/launch once without watching"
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

    try:
        run_live_preview(
            args.input.resolve(),
            args.output.resolve(),
            theme=args.theme,
            size=explicit_size,
            maximize=not args.no_maximize,
            handlers=tuple(Path(h) for h in args.handlers),
            watch=not args.no_watch and not args.build_only,
            launch=not args.build_only,
        )
    except PreviewError as exc:
        for line in exc.lines:
            print(line, file=sys.stderr)
        raise SystemExit(1) from exc


if __name__ == "__main__":
    main()
