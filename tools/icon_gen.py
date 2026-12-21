"""Pure-Python deterministic generator for Shapeshifter's 3 icon font sets.

Generates ``src/shapeshifter_py/icons/_data.py`` containing:
- ``outline``: crisp 1px-2px geometric stroke silhouettes (desktop default)
- ``solid``: filled high-contrast silhouettes (compact buttons / status)
- ``rounded``: soft rounded-corner/pill silhouettes (touch / consumer UIs)

All icon geometry is original and MIT-licensed with no external dependencies.
"""

from __future__ import annotations

import pprint
from collections.abc import Callable
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
OUTPUT_PATH = REPO_ROOT / "src" / "shapeshifter_py" / "icons" / "_data.py"

GRID = 16
CODEPOINT_START = 0xE000

ICON_SETS: tuple[str, ...] = ("outline", "solid", "rounded")
ICON_NAMES: tuple[str, ...] = (
    "home",
    "folder",
    "folder_open",
    "file",
    "search",
    "settings",
    "plus",
    "minus",
    "close",
    "check",
    "chevron_left",
    "chevron_right",
    "chevron_up",
    "chevron_down",
    "trash",
    "edit",
    "copy",
    "cut",
    "paste",
    "undo",
    "download",
    "refresh",
    "sliders",
    "command",
)


class _Canvas:
    """Minimal 16x16 1-bpp rasterizer for deterministic icon glyphs."""

    def __init__(self, size: int = GRID) -> None:
        self.size = size
        self.pixels = [[0] * size for _ in range(size)]

    def px(self, x: int, y: int) -> None:
        if 0 <= x < self.size and 0 <= y < self.size:
            self.pixels[y][x] = 1

    def clear_px(self, x: int, y: int) -> None:
        if 0 <= x < self.size and 0 <= y < self.size:
            self.pixels[y][x] = 0

    def line(self, x0: int, y0: int, x1: int, y1: int, thick: int = 1) -> None:
        dx = abs(x1 - x0)
        dy = -abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx + dy
        x, y = x0, y0
        while True:
            for oy in range(thick):
                for ox in range(thick):
                    self.px(x + ox, y + oy)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x += sx
            if e2 <= dx:
                err += dx
                y += sy

    def rect(
        self, x0: int, y0: int, x1: int, y1: int, *, fill: bool = False, cut_corners: bool = False
    ) -> None:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                if cut_corners and (x in (x0, x1) and y in (y0, y1)):
                    continue
                if fill or x in (x0, x1) or y in (y0, y1):
                    self.px(x, y)

    def circle(self, cx: int, cy: int, r: int, *, fill: bool = False) -> None:
        for y in range(self.size):
            for x in range(self.size):
                dist2 = (x - cx) ** 2 + (y - cy) ** 2
                if fill:
                    if dist2 <= r * r + r // 2:
                        self.px(x, y)
                elif abs(dist2 - r * r) <= r:
                    self.px(x, y)

    def to_bytes(self) -> tuple[int, ...]:
        data: list[int] = []
        for y in range(self.size):
            byte = 0
            bit = 0
            for x in range(self.size):
                byte = (byte << 1) | self.pixels[y][x]
                bit += 1
                if bit == 8:
                    data.append(byte)
                    byte = 0
                    bit = 0
        return tuple(data)


def _draw_icon(name: str, style: str) -> tuple[int, ...]:
    c = _Canvas()
    thick = 2 if style in {"solid", "rounded"} else 1
    fill = style == "solid"
    round_c = style == "rounded"

    if name == "home":
        c.line(8, 2, 2, 7, thick=thick)
        c.line(8, 2, 13, 7, thick=thick)
        c.rect(3, 7, 12, 13, fill=fill, cut_corners=round_c)
        if fill:
            for y in range(9, 14):
                for x in range(6, 10):
                    c.clear_px(x, y)
        else:
            c.rect(6, 9, 9, 13)
    elif name == "folder":
        c.rect(2, 4, 6, 6, fill=fill, cut_corners=round_c)
        c.rect(2, 6, 13, 13, fill=fill, cut_corners=round_c)
    elif name == "folder_open":
        c.rect(2, 4, 6, 6, fill=fill, cut_corners=round_c)
        c.line(2, 6, 2, 12, thick=1)
        c.line(2, 12, 12, 12, thick=thick)
        c.line(4, 8, 14, 8, thick=thick)
        c.line(4, 8, 2, 12, thick=1)
        c.line(14, 8, 12, 12, thick=1)
        if fill:
            for y in range(9, 12):
                for x in range(4, 13):
                    c.px(x, y)
    elif name == "file":
        c.rect(3, 2, 12, 13, fill=fill, cut_corners=round_c)
        c.line(9, 2, 12, 5, thick=1)
        if fill:
            c.clear_px(6, 8)
            c.clear_px(7, 8)
            c.clear_px(8, 8)
            c.clear_px(9, 8)
            c.clear_px(6, 10)
            c.clear_px(7, 10)
            c.clear_px(8, 10)
            c.clear_px(9, 10)
        else:
            c.line(5, 8, 10, 8)
            c.line(5, 10, 10, 10)
    elif name == "search":
        c.circle(6, 6, 4, fill=fill)
        c.line(9, 9, 13, 13, thick=thick)
    elif name == "settings":
        c.circle(8, 8, 5, fill=fill)
        c.circle(8, 8, 2, fill=not fill)
        if fill:
            for y in range(7, 10):
                for x in range(7, 10):
                    c.clear_px(x, y)
        for dx, dy in ((0, -6), (0, 6), (-6, 0), (6, 0)):
            c.px(8 + dx, 8 + dy)
            if thick > 1:
                c.px(8 + dx + (1 if dx == 0 else 0), 8 + dy + (1 if dy == 0 else 0))
    elif name == "plus":
        c.line(8, 3, 8, 12, thick=thick)
        c.line(3, 8, 12, 8, thick=thick)
    elif name == "minus":
        c.line(3, 8, 12, 8, thick=thick)
    elif name == "close":
        c.line(4, 4, 11, 11, thick=thick)
        c.line(11, 4, 4, 11, thick=thick)
    elif name == "check":
        c.line(3, 8, 6, 11, thick=thick)
        c.line(6, 11, 12, 4, thick=thick)
    elif name == "chevron_left":
        c.line(10, 3, 5, 8, thick=thick)
        c.line(5, 8, 10, 13, thick=thick)
    elif name == "chevron_right":
        c.line(5, 3, 10, 8, thick=thick)
        c.line(10, 8, 5, 13, thick=thick)
    elif name == "chevron_up":
        c.line(3, 10, 8, 5, thick=thick)
        c.line(8, 5, 13, 10, thick=thick)
    elif name == "chevron_down":
        c.line(3, 5, 8, 10, thick=thick)
        c.line(8, 10, 13, 5, thick=thick)
    elif name == "trash":
        c.line(3, 4, 12, 4, thick=thick)
        c.line(6, 2, 9, 2, thick=1)
        c.rect(4, 5, 11, 13, fill=fill, cut_corners=round_c)
        if not fill:
            c.line(7, 7, 7, 11)
            c.line(9, 7, 9, 11)
        else:
            for y in range(7, 12):
                c.clear_px(6, y)
                c.clear_px(9, y)
    elif name == "edit":
        c.line(3, 12, 11, 4, thick=thick)
        c.line(10, 3, 12, 5, thick=1)
        c.line(2, 13, 5, 13, thick=1)
    elif name == "copy":
        c.rect(2, 2, 9, 10, fill=fill, cut_corners=round_c)
        c.rect(6, 5, 13, 13, fill=fill, cut_corners=round_c)
    elif name == "cut":
        c.circle(4, 11, 2, fill=fill)
        c.circle(11, 11, 2, fill=fill)
        c.line(5, 10, 11, 3, thick=1)
        c.line(10, 10, 4, 3, thick=1)
    elif name == "paste":
        c.rect(5, 2, 10, 4, fill=True, cut_corners=round_c)
        c.rect(3, 4, 12, 13, fill=fill, cut_corners=round_c)
    elif name == "undo":
        c.line(3, 6, 6, 3, thick=thick)
        c.line(3, 6, 6, 9, thick=thick)
        c.line(4, 6, 11, 6, thick=thick)
        c.line(11, 6, 11, 11, thick=1)
        c.line(7, 12, 11, 12, thick=1)
    elif name == "download":
        c.line(8, 2, 8, 9, thick=thick)
        c.line(5, 7, 8, 10, thick=thick)
        c.line(11, 7, 8, 10, thick=thick)
        c.line(3, 12, 12, 12, thick=thick)
    elif name == "refresh":
        c.circle(8, 8, 5, fill=False)
        for x in range(9, 14):
            c.clear_px(x, 8)
        c.line(10, 3, 13, 5, thick=thick)
        c.line(10, 7, 13, 5, thick=1)
    elif name == "sliders":
        c.line(2, 4, 13, 4, thick=1)
        c.line(2, 8, 13, 8, thick=1)
        c.line(2, 12, 13, 12, thick=1)
        c.rect(5, 3, 7, 5, fill=True, cut_corners=round_c)
        c.rect(9, 7, 11, 9, fill=True, cut_corners=round_c)
        c.rect(4, 11, 6, 13, fill=True, cut_corners=round_c)
    elif name == "command":
        c.rect(3, 3, 6, 6, fill=fill, cut_corners=round_c)
        c.rect(9, 3, 12, 6, fill=fill, cut_corners=round_c)
        c.rect(3, 9, 6, 12, fill=fill, cut_corners=round_c)
        c.rect(9, 9, 12, 12, fill=fill, cut_corners=round_c)
        c.rect(6, 6, 9, 9, fill=False)
    else:
        raise ValueError(f"unknown icon {name!r}")
    return c.to_bytes()


_SVG_PATHS: dict[str, str] = {
    "home": '<path d="M3 9.5L12 2.5l9 7V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    "folder": (
        '<path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'
    ),
    "folder_open": '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h7a2 2 0 0 1 2 2H6l-3 7zm3 4h15l-2.5 8H4z"/>',
    "file": '<path d="M6 2h8l5 5v15H6zm8 0v5h5M9 13h6M9 17h6"/>',
    "search": '<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/>',
    "settings": '<circle cx="12" cy="12" r="3"/><circle cx="12" cy="12" r="7.5"/>',
    "plus": '<path d="M12 5v14M5 12h14"/>',
    "minus": '<path d="M5 12h14"/>',
    "close": '<path d="M6 6l12 12M18 6L6 18"/>',
    "check": '<path d="M4.5 12.5l5 5 10-11"/>',
    "chevron_left": '<path d="M15 5l-7 7 7 7"/>',
    "chevron_right": '<path d="M9 5l7 7-7 7"/>',
    "chevron_up": '<path d="M5 15l7-7 7 7"/>',
    "chevron_down": '<path d="M5 9l7 7 7-7"/>',
    "trash": '<path d="M4 7h16M9 4h6M6 7l1 13h10l1-13M10 11v6M14 11v6"/>',
    "edit": '<path d="M4 20h4l11-11-4-4L4 16z"/>',
    "copy": (
        '<rect x="8" y="8" width="12" height="12" rx="1.5"/>'
        '<path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/>'
    ),
    "cut": (
        '<circle cx="6" cy="18" r="2.5"/><circle cx="18" cy="18" r="2.5"/>'
        '<path d="M8 16L18 4M16 16L6 4"/>'
    ),
    "paste": (
        '<rect x="8" y="2" width="8" height="4" rx="1"/>'
        '<rect x="4" y="4" width="16" height="18" rx="2"/>'
    ),
    "undo": '<path d="M4 9l5-5M4 9l5 5M4 9h10a5 5 0 0 1 0 10h-3"/>',
    "download": '<path d="M12 3v12m0 0l-4-4m4 4l4-4M4 19h16"/>',
    "refresh": '<path d="M20 12a8 8 0 1 1-2.3-5.6L20 9m0-5v5h-5"/>',
    "sliders": (
        '<path d="M4 6h16M4 12h16M4 18h16"/>'
        '<circle cx="9" cy="6" r="2"/><circle cx="15" cy="12" r="2"/>'
        '<circle cx="8" cy="18" r="2"/>'
    ),
    "command": (
        '<rect x="4" y="4" width="5" height="5" rx="1"/>'
        '<rect x="15" y="4" width="5" height="5" rx="1"/>'
        '<rect x="4" y="15" width="5" height="5" rx="1"/>'
        '<rect x="15" y="15" width="5" height="5" rx="1"/>'
        '<rect x="9" y="9" width="6" height="6"/>'
    ),
}


def build_icon_data() -> dict[str, object]:
    codepoints = {name: CODEPOINT_START + idx for idx, name in enumerate(ICON_NAMES)}
    bitmaps: dict[str, dict[str, tuple[int, ...]]] = {}
    for icon_set in ICON_SETS:
        bitmaps[icon_set] = {name: _draw_icon(name, icon_set) for name in ICON_NAMES}
    return {
        "grid": GRID,
        "sets": ICON_SETS,
        "names": ICON_NAMES,
        "codepoints": codepoints,
        "bitmaps": bitmaps,
        "svg_paths": _SVG_PATHS,
    }


def main() -> None:
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    data = build_icon_data()
    _unused: Callable[..., object] | None = None
    _ = _unused
    rendered = (
        '"""Generated icon font data. Produced by ``tools/icon_gen.py``."""\n\n'
        "from __future__ import annotations\n\n"
        f"ICON_DATA: dict[str, object] = {pprint.pformat(data, width=96, sort_dicts=False)}\n"
    )
    OUTPUT_PATH.write_text(rendered, encoding="utf-8", newline="\n")
    print(f"wrote {OUTPUT_PATH.relative_to(REPO_ROOT)}")


if __name__ == "__main__":
    main()
