"""Icon font registry: 3 built-in geometric sets + 3 framework TTF icon sets.

Built-in 1-bpp bitmap sets (original, MIT, zero extra LVGL flags):
- ``outline``, ``solid``, ``rounded`` (24 glyphs, ``U+E000..U+E017``)

Proper framework TrueType icon font sets (subsetted TTFs under ``icons/fonts/``,
rendered via ``lv_tiny_ttf`` in LVGL C and ``@font-face`` in HTML5/CSS3):
- ``lucide`` (Lucide Icons — ISC license, 112 glyphs)
- ``tabler`` (Tabler Icons — MIT license, 70 glyphs)
- ``material`` (Material Icons — Apache-2.0 license, 70 glyphs)
"""

from __future__ import annotations

import base64
from pathlib import Path
from typing import cast

from shapeshifter_py.icons._data import ICON_DATA
from shapeshifter_py.icons._framework_data import FRAMEWORK_ICON_DATA

_FONTS_DIR = Path(__file__).resolve().parent / "fonts"

ICON_GRID: int = cast(int, ICON_DATA["grid"])
BUILTIN_ICON_SETS: tuple[str, ...] = cast(tuple[str, ...], ICON_DATA["sets"])
FRAMEWORK_ICON_SETS: tuple[str, ...] = cast(tuple[str, ...], FRAMEWORK_ICON_DATA["sets"])
ICON_SETS: tuple[str, ...] = (*BUILTIN_ICON_SETS, *FRAMEWORK_ICON_SETS)

ICON_NAMES: tuple[str, ...] = cast(tuple[str, ...], ICON_DATA["names"])
FRAMEWORK_ICON_NAMES: tuple[str, ...] = cast(tuple[str, ...], FRAMEWORK_ICON_DATA["names"])
ALL_ICON_NAMES: tuple[str, ...] = tuple(dict.fromkeys((*ICON_NAMES, *FRAMEWORK_ICON_NAMES)))

ICON_CODEPOINTS: dict[str, int] = cast(dict[str, int], ICON_DATA["codepoints"])
FRAMEWORK_ICON_CODEPOINTS: dict[str, dict[str, int]] = cast(
    dict[str, dict[str, int]], FRAMEWORK_ICON_DATA["codepoints"]
)
FRAMEWORK_ICON_LICENSES: dict[str, str] = cast(dict[str, str], FRAMEWORK_ICON_DATA["licenses"])
DEFAULT_FRAMEWORK_ICON_SIZE: int = 14
FRAMEWORK_ICON_FAMILIES: dict[str, str] = cast(dict[str, str], FRAMEWORK_ICON_DATA["font_families"])

ICON_BITMAPS: dict[str, dict[str, tuple[int, ...]]] = cast(
    dict[str, dict[str, tuple[int, ...]]], ICON_DATA["bitmaps"]
)
ICON_SVG_PATHS: dict[str, str] = cast(dict[str, str], ICON_DATA["svg_paths"])


def is_framework_icon_set(icon_set: str) -> bool:
    """Return ``True`` for TTF framework icon sets (``lucide``, ``tabler``, ``material``)."""
    return icon_set in FRAMEWORK_ICON_SETS


def icon_names_for_set(icon_set: str) -> tuple[str, ...]:
    """Return valid icon names for ``icon_set``."""
    if icon_set in FRAMEWORK_ICON_SETS:
        return tuple(FRAMEWORK_ICON_CODEPOINTS[icon_set])
    if icon_set in BUILTIN_ICON_SETS:
        return ICON_NAMES
    return ()


def resolve_icon(spec: str, default_set: str = "outline") -> tuple[str, str] | None:
    """Resolve ``"name"`` or ``"set:name"`` to ``(icon_set, icon_name)``."""
    if ":" in spec:
        icon_set, icon_name = spec.split(":", 1)
    else:
        icon_set, icon_name = default_set, spec
    if icon_set in FRAMEWORK_ICON_SETS:
        if icon_name in FRAMEWORK_ICON_CODEPOINTS[icon_set]:
            return icon_set, icon_name
        return None
    if icon_set in BUILTIN_ICON_SETS and icon_name in ICON_CODEPOINTS:
        return icon_set, icon_name
    return None


def icon_codepoint(name: str, icon_set: str = "outline") -> int:
    """Return the Unicode codepoint for ``name`` in ``icon_set``."""
    if icon_set in FRAMEWORK_ICON_SETS:
        return FRAMEWORK_ICON_CODEPOINTS[icon_set][name]
    return ICON_CODEPOINTS[name]


def icon_c_utf8_literal(name: str, icon_set: str = "outline") -> str:
    """Return a C string literal encoding ``name`` as UTF-8 bytes."""
    encoded = chr(icon_codepoint(name, icon_set)).encode("utf-8")
    return '"' + "".join(f"\\x{byte:02X}" for byte in encoded) + '"'


def icon_font_symbol(icon_set: str, size: int | None = None) -> str:
    """Return the generated LVGL ``lv_font_t`` C symbol or getter name for ``icon_set``."""
    if icon_set in FRAMEWORK_ICON_SETS:
        if size is not None and size != DEFAULT_FRAMEWORK_ICON_SIZE:
            return f"ui_get_icon_font_{icon_set}_{int(size)}"
        return f"ui_get_icon_font_{icon_set}"
    return f"ui_icon_font_{icon_set}"


def icon_font_expr(icon_set: str, size: int | None = None) -> str:
    """Return the LVGL C ``const lv_font_t *`` expression for ``icon_set``."""
    if icon_set in FRAMEWORK_ICON_SETS:
        return f"{icon_font_symbol(icon_set, size)}()"
    return f"&ui_icon_font_{icon_set}"


def framework_icon_ttf_bytes(icon_set: str) -> bytes:
    """Return raw subsetted TTF bytes for a framework icon font set."""
    if icon_set not in FRAMEWORK_ICON_SETS:
        raise ValueError(f"not a framework icon set: {icon_set!r}")
    return (_FONTS_DIR / f"{icon_set}.ttf").read_bytes()


def icon_svg(icon_set: str, name: str, size: int = 16) -> str:
    """Render an inline SVG icon matching built-in ``icon_set`` for the HTML emitter."""
    body = ICON_SVG_PATHS[name]
    if icon_set == "solid":
        attrs = (
            'fill="currentColor" stroke="currentColor" stroke-width="1.2" stroke-linejoin="miter"'
        )
    elif icon_set == "rounded":
        attrs = (
            'fill="none" stroke="currentColor" stroke-width="2.2" '
            'stroke-linecap="round" stroke-linejoin="round"'
        )
    else:
        attrs = (
            'fill="none" stroke="currentColor" stroke-width="1.7" '
            'stroke-linecap="square" stroke-linejoin="miter"'
        )
    return (
        f'<svg class="ss-icon ss-icon-{icon_set}" width="{size}" height="{size}" '
        f'viewBox="0 0 24 24" aria-hidden="true" {attrs}>{body}</svg>'
    )


def icon_html(icon_set: str, name: str, size: int = 16) -> str:
    """Render HTML markup for any built-in SVG or framework TTF icon."""
    if icon_set in FRAMEWORK_ICON_SETS:
        cp = FRAMEWORK_ICON_CODEPOINTS[icon_set][name]
        family = FRAMEWORK_ICON_FAMILIES[icon_set]
        return (
            f'<span class="ss-icon ss-icon-{icon_set}" '
            f"style=\"font-family:'{family}';font-size:{size}px;line-height:1;"
            f'display:inline-flex;align-items:center;justify-content:center;" '
            f'aria-hidden="true">&#x{cp:X};</span>'
        )
    return icon_svg(icon_set, name, size=size)


def render_html_icon_font_css(used_sets: tuple[str, ...]) -> list[str]:
    """Return ``@font-face`` CSS rules embedding used framework TTF icon fonts."""
    rules: list[str] = []
    for icon_set in sorted(used_sets):
        if icon_set not in FRAMEWORK_ICON_SETS:
            continue
        b64 = base64.b64encode(framework_icon_ttf_bytes(icon_set)).decode("ascii")
        family = FRAMEWORK_ICON_FAMILIES[icon_set]
        rules.append(
            f'@font-face {{ font-family: "{family}"; '
            f'src: url("data:font/ttf;base64,{b64}") format("truetype"); '
            "font-weight: normal; font-style: normal; font-display: block; }"
        )
    return rules


def render_lvgl_icon_fonts_h(
    used_sets: tuple[str, ...],
    icon_sizes: dict[str, tuple[int, ...]] | None = None,
) -> str:
    """Render ``ui_icons.h`` declaring only the icon fonts used by a document."""
    lines = [
        "/* Generated by shapeshifter icon generator. Do not edit. */",
        "#ifndef SHAPESHIFTER_UI_ICONS_H",
        "#define SHAPESHIFTER_UI_ICONS_H",
        "",
        '#include "lvgl.h"',
        "",
        "#ifdef __cplusplus",
        'extern "C" {',
        "#endif",
        "",
    ]
    for icon_set in sorted(used_sets):
        if icon_set in FRAMEWORK_ICON_SETS:
            lines.append(f"/* {icon_set}: {FRAMEWORK_ICON_LICENSES[icon_set]} */")
            sizes = sorted({DEFAULT_FRAMEWORK_ICON_SIZE, *(icon_sizes or {}).get(icon_set, ())})
            for size in sizes:
                lines.append(f"const lv_font_t *{icon_font_symbol(icon_set, size)}(void);")
        else:
            lines.append(f"extern const lv_font_t {icon_font_symbol(icon_set)};")
    lines.extend(
        [
            "",
            "#ifdef __cplusplus",
            '} /* extern "C" */',
            "#endif",
            "",
            "#endif /* SHAPESHIFTER_UI_ICONS_H */",
            "",
        ]
    )
    return "\n".join(lines)


def render_lvgl_icon_fonts_c(
    used_sets: tuple[str, ...],
    icon_sizes: dict[str, tuple[int, ...]] | None = None,
) -> str:
    """Render ``ui_icons.c`` defining built-in 1-bpp and framework tiny_ttf icon fonts."""
    lines = [
        "/* Generated by shapeshifter icon generator. Do not edit. */",
        '#include "ui_icons.h"',
        "",
    ]
    has_fw = any(s in FRAMEWORK_ICON_SETS for s in used_sets)
    if has_fw:
        lines.extend(
            [
                "#if !defined(LV_USE_TINY_TTF) || !(LV_USE_TINY_TTF)",
                '#error "Framework icon fonts (lucide/tabler/material) require LV_USE_TINY_TTF"',
                "#endif",
                "",
            ]
        )

    first_cp = min(ICON_CODEPOINTS.values())
    count = len(ICON_NAMES)
    adv_w = ICON_GRID * 16  # 8.4 fixed-point format

    for icon_set in sorted(used_sets):
        if icon_set in FRAMEWORK_ICON_SETS:
            raw = framework_icon_ttf_bytes(icon_set)
            data_sym = f"ui_icon_ttf_{icon_set}_data"
            lines.append(
                f"/* Framework icon font: {icon_set} ({FRAMEWORK_ICON_LICENSES[icon_set]}, "
                f"{len(raw)} bytes) */"
            )
            lines.append(f"static const uint8_t {data_sym}[] = {{")
            for start in range(0, len(raw), 16):
                chunk = ", ".join(f"0x{b:02X}" for b in raw[start : start + 16])
                lines.append(f"    {chunk},")
            lines.append("};")
            sizes = sorted({DEFAULT_FRAMEWORK_ICON_SIZE, *(icon_sizes or {}).get(icon_set, ())})
            for size in sizes:
                suffix = "" if size == DEFAULT_FRAMEWORK_ICON_SIZE else f"_{size}"
                inst_sym = f"ui_icon_ttf_{icon_set}_font{suffix}"
                getter = icon_font_symbol(icon_set, size)
                lines.append(f"static lv_font_t *{inst_sym} = NULL;")
                lines.append(f"const lv_font_t *{getter}(void)")
                lines.append("{")
                lines.append(f"    if ({inst_sym} == NULL) {{")
                lines.append(
                    f"        {inst_sym} = lv_tiny_ttf_create_data("
                    f"{data_sym}, sizeof({data_sym}), {size});"
                )
                lines.append("    }")
                lines.append(f"    return {inst_sym};")
                lines.append("}")
            lines.append("")
            continue

        sym = icon_font_symbol(icon_set)
        bitmaps = ICON_BITMAPS[icon_set]
        lines.append(f"/* Icon font set: {icon_set} ({ICON_GRID}x{ICON_GRID}, 1-bpp) */")
        lines.append(f"static const uint8_t {sym}_bitmap[] = {{")
        for idx, name in enumerate(ICON_NAMES):
            raw_glyph = bitmaps[name]
            hex_bytes = ", ".join(f"0x{b:02X}" for b in raw_glyph)
            lines.append(f"    /* {name} (U+{ICON_CODEPOINTS[name]:04X}) */")
            lines.append(f"    {hex_bytes},")
            _ = idx
        lines.append("};")
        lines.append("")
        lines.append(f"static const lv_font_fmt_txt_glyph_dsc_t {sym}_glyph_dsc[] = {{")
        lines.append(
            "    {.bitmap_index = 0, .adv_w = 0, .box_w = 0, .box_h = 0, .ofs_x = 0, .ofs_y = 0},"
        )
        offset = 0
        for name in ICON_NAMES:
            lines.append(
                f"    {{.bitmap_index = {offset}, .adv_w = {adv_w}, "
                f".box_w = {ICON_GRID}, .box_h = {ICON_GRID}, .ofs_x = 0, .ofs_y = 0}},"
            )
            offset += len(bitmaps[name])
        lines.append("};")
        lines.append("")
        lines.append(f"static const lv_font_fmt_txt_cmap_t {sym}_cmaps[] = {{")
        lines.append(
            f"    {{.range_start = 0x{first_cp:04X}, .range_length = {count}, "
            ".glyph_id_start = 1, .unicode_list = NULL, .glyph_id_ofs_list = NULL, "
            ".list_length = 0, .type = LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY},"
        )
        lines.append("};")
        lines.append("")
        lines.append(f"static const lv_font_fmt_txt_dsc_t {sym}_dsc = {{")
        lines.append(f"    .glyph_bitmap = {sym}_bitmap,")
        lines.append(f"    .glyph_dsc = {sym}_glyph_dsc,")
        lines.append(f"    .cmaps = {sym}_cmaps,")
        lines.append("    .kern_dsc = NULL,")
        lines.append("    .kern_scale = 0,")
        lines.append("    .cmap_num = 1,")
        lines.append("    .bpp = 1,")
        lines.append("    .kern_classes = 0,")
        lines.append("    .bitmap_format = LV_FONT_FMT_TXT_PLAIN,")
        lines.append("    .stride = 0,")
        lines.append("    .are_glyphs_dynamic_loaded = false,")
        lines.append(f"    .glyph_bitmap_len = sizeof({sym}_bitmap),")
        lines.append("};")
        lines.append("")
        lines.append(f"const lv_font_t {sym} = {{")
        lines.append("    .get_glyph_dsc = lv_font_get_glyph_dsc_fmt_txt,")
        lines.append("    .get_glyph_bitmap = lv_font_get_bitmap_fmt_txt,")
        lines.append("    .release_glyph = NULL,")
        lines.append(f"    .line_height = {ICON_GRID},")
        lines.append("    .base_line = 0,")
        lines.append(f"    .cap_height = {ICON_GRID},")
        lines.append(f"    .x_height = {ICON_GRID // 2},")
        lines.append("    .subpx = LV_FONT_SUBPX_NONE,")
        lines.append("    .kerning = LV_FONT_KERNING_NORMAL,")
        lines.append("    .static_bitmap = 1,")
        lines.append("    .underline_position = -2,")
        lines.append("    .underline_thickness = 1,")
        lines.append(f"    .dsc = &{sym}_dsc,")
        lines.append("    .fallback = NULL,")
        lines.append("    .user_data = NULL,")
        lines.append("};")
        lines.append("")
    return "\n".join(lines)


__all__ = [
    "ALL_ICON_NAMES",
    "BUILTIN_ICON_SETS",
    "FRAMEWORK_ICON_CODEPOINTS",
    "FRAMEWORK_ICON_FAMILIES",
    "FRAMEWORK_ICON_LICENSES",
    "FRAMEWORK_ICON_NAMES",
    "FRAMEWORK_ICON_SETS",
    "ICON_BITMAPS",
    "ICON_CODEPOINTS",
    "ICON_GRID",
    "ICON_NAMES",
    "ICON_SETS",
    "ICON_SVG_PATHS",
    "framework_icon_ttf_bytes",
    "icon_c_utf8_literal",
    "icon_codepoint",
    "DEFAULT_FRAMEWORK_ICON_SIZE",
    "icon_font_expr",
    "icon_font_symbol",
    "icon_html",
    "icon_svg",
    "is_framework_icon_set",
    "render_html_icon_font_css",
    "render_lvgl_icon_fonts_c",
    "render_lvgl_icon_fonts_h",
    "resolve_icon",
]
