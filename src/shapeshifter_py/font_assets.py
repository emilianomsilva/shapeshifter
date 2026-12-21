"""Pure-stdlib TrueType (TTF) validator, table stripper, and LVGL tiny_ttf packer.

Zero third-party dependencies. Core validation, stripping, and C rendering are
pure and operate on in-memory bytes; filesystem loading
(:func:`pack_fonts_from_disk`) lives strictly at the CLI/tool edge.
"""

from __future__ import annotations

import base64
import struct
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from shapeshifter_py.catalog import LVGL_VERSION
from shapeshifter_py.diagnostics import Diagnostic

_REQUIRED_TTF_TABLES = frozenset({"head", "hhea", "maxp", "cmap", "hmtx", "loca", "glyf"})
_STRIPPABLE_TABLES = frozenset({"DSIG", "hdmx", "meta", "MERG", "JSTF", "VORG", "VDMX"})
_VALID_SFNT_TAGS = (b"\x00\x01\x00\x00", b"true")
_FONTS_HEADER_GUARD = "SHAPESHIFTER_UI_FONTS_H"


@dataclass(frozen=True, slots=True)
class PackedFont:
    """Validated TTF font packed for LVGL v9.6.1 ``lv_tiny_ttf_create_data``."""

    symbol: str
    size: int
    data: bytes
    original_size: int
    mime_type: str
    raw_base64: str


def _calc_table_checksum(data: bytes) -> int:
    pad = (-len(data)) % 4
    padded = data + (b"\x00" * pad)
    total = 0
    for (word,) in struct.iter_unpack(">I", padded):
        total = (total + word) & 0xFFFFFFFF
    return total


def validate_ttf_bytes(raw_bytes: bytes) -> list[str]:
    """Validate TrueType sfnt header and table directory; return table tags."""
    if len(raw_bytes) < 12:
        raise ValueError("font file is too small to be a valid TTF")
    sfnt = raw_bytes[:4]
    if sfnt not in _VALID_SFNT_TAGS:
        raise ValueError("only TrueType (.ttf) fonts are supported by lv_tiny_ttf")
    num_tables = struct.unpack_from(">H", raw_bytes, 4)[0]
    if num_tables == 0 or 12 + num_tables * 16 > len(raw_bytes):
        raise ValueError("corrupt TTF table directory")
    tags: list[str] = []
    for idx in range(num_tables):
        tag_raw, _csum, offset, length = struct.unpack_from(">4sIII", raw_bytes, 12 + idx * 16)
        if offset + length > len(raw_bytes):
            raise ValueError(f"TTF table {tag_raw!r} extends past end of file")
        tags.append(tag_raw.decode("latin1"))
    missing = sorted(_REQUIRED_TTF_TABLES - set(tags))
    if missing:
        raise ValueError(f"TTF missing required table(s): {', '.join(missing)}")
    return tags


def strip_ttf_metadata(raw_bytes: bytes) -> bytes:
    """Drop non-rendering TTF metadata tables and rebuild valid sfnt checksums."""
    validate_ttf_bytes(raw_bytes)
    sfnt, num_tables = struct.unpack_from(">4sH", raw_bytes, 0)
    kept: list[tuple[bytes, bytes]] = []
    for idx in range(num_tables):
        tag_raw, _csum, offset, length = struct.unpack_from(">4sIII", raw_bytes, 12 + idx * 16)
        tag = tag_raw.decode("latin1")
        if tag in _STRIPPABLE_TABLES:
            continue
        tbl_data = raw_bytes[offset : offset + length]
        if tag == "head" and len(tbl_data) >= 12:
            tbl_data = tbl_data[:8] + b"\x00\x00\x00\x00" + tbl_data[12:]
        kept.append((tag_raw, tbl_data))
    kept.sort(key=lambda item: item[0])

    n = len(kept)
    entry_selector = 0
    max_pow = 1
    while max_pow * 2 <= n:
        max_pow *= 2
        entry_selector += 1
    search_range = max_pow * 16
    range_shift = n * 16 - search_range

    header = struct.pack(">4sHHHH", sfnt, n, search_range, entry_selector, range_shift)
    directory = bytearray()
    body = bytearray()
    cur_offset = 12 + n * 16
    head_body_offset: int | None = None
    for tag_raw, tbl_data in kept:
        if tag_raw == b"head":
            head_body_offset = cur_offset
        csum = _calc_table_checksum(tbl_data)
        directory.extend(struct.pack(">4sIII", tag_raw, csum, cur_offset, len(tbl_data)))
        body.extend(tbl_data)
        pad = (-len(tbl_data)) % 4
        if pad:
            body.extend(b"\x00" * pad)
        cur_offset += len(tbl_data) + pad

    combined = bytearray(header + directory + body)
    if head_body_offset is not None and head_body_offset + 12 <= len(combined):
        whole_sum = _calc_table_checksum(bytes(combined))
        adj = (0xB1B0AFBA - whole_sum) & 0xFFFFFFFF
        struct.pack_into(">I", combined, head_body_offset + 8, adj)
    return bytes(combined)


def _parse_cmap_format4(cmap: bytes) -> dict[int, int]:
    """Extract a ``codepoint -> glyph_id`` map from a TTF cmap format-4 subtable."""
    if len(cmap) < 4:
        raise ValueError("TTF cmap table is truncated")
    _version, num_tables = struct.unpack_from(">HH", cmap, 0)
    chosen_offset: int | None = None
    for idx in range(num_tables):
        off = 4 + idx * 8
        if off + 8 > len(cmap):
            break
        platform_id, encoding_id, sub_off = struct.unpack_from(">HHI", cmap, off)
        if sub_off + 2 > len(cmap):
            continue
        fmt = struct.unpack_from(">H", cmap, sub_off)[0]
        if fmt != 4:
            continue
        if (platform_id, encoding_id) == (3, 1):
            chosen_offset = sub_off
            break
        if chosen_offset is None and platform_id == 0:
            chosen_offset = sub_off
    if chosen_offset is None:
        raise ValueError("TTF cmap has no supported format-4 Unicode BMP subtable")
    sub = cmap[chosen_offset:]
    if len(sub) < 16:
        raise ValueError("TTF cmap format-4 subtable is truncated")
    seg_count_x2 = struct.unpack_from(">H", sub, 6)[0]
    seg_count = seg_count_x2 // 2
    end_off = 14
    start_off = end_off + seg_count_x2 + 2
    delta_off = start_off + seg_count_x2
    range_off = delta_off + seg_count_x2
    if range_off + seg_count_x2 > len(sub):
        raise ValueError("TTF cmap format-4 segments exceed table size")

    mapping: dict[int, int] = {}
    for i in range(seg_count):
        end_c = struct.unpack_from(">H", sub, end_off + i * 2)[0]
        start_c = struct.unpack_from(">H", sub, start_off + i * 2)[0]
        id_delta = struct.unpack_from(">h", sub, delta_off + i * 2)[0]
        id_range_pos = range_off + i * 2
        id_range = struct.unpack_from(">H", sub, id_range_pos)[0]
        if start_c == 0xFFFF and end_c == 0xFFFF:
            break
        for cp in range(start_c, end_c + 1):
            if id_range == 0:
                gid = (cp + id_delta) & 0xFFFF
            else:
                gid_pos = id_range_pos + id_range + (cp - start_c) * 2
                if gid_pos + 2 > len(sub):
                    continue
                raw_gid = struct.unpack_from(">H", sub, gid_pos)[0]
                gid = (raw_gid + id_delta) & 0xFFFF if raw_gid != 0 else 0
            if gid != 0:
                mapping[cp] = gid
    return mapping


def _build_cmap_format4(codepoints_to_gid: dict[int, int]) -> bytes:
    """Build a minimal valid cmap table containing one format-4 (3, 1) subtable."""
    items = sorted((cp, gid) for cp, gid in codepoints_to_gid.items() if 0 <= cp < 0xFFFF)
    # Group contiguous codepoints whose (gid - cp) delta stays constant.
    segments: list[tuple[int, int, int]] = []
    for cp, gid in items:
        delta = (gid - cp) & 0xFFFF
        if segments and cp == segments[-1][1] + 1 and delta == segments[-1][2]:
            s0, _e0, d0 = segments[-1]
            segments[-1] = (s0, cp, d0)
        else:
            segments.append((cp, cp, delta))
    segments.append((0xFFFF, 0xFFFF, 1))
    seg_count = len(segments)
    seg_count_x2 = seg_count * 2
    max_pow = 1
    entry_selector = 0
    while max_pow * 2 <= seg_count:
        max_pow *= 2
        entry_selector += 1
    search_range = max_pow * 2
    range_shift = seg_count_x2 - search_range

    end_bytes = b"".join(struct.pack(">H", e) for _s, e, _d in segments)
    start_bytes = b"".join(struct.pack(">H", s) for s, _e, _d in segments)
    delta_bytes = b"".join(struct.pack(">H", d) for _s, _e, d in segments)
    range_bytes = b"\x00\x00" * seg_count
    sub_len = 14 + seg_count_x2 * 4 + 2
    sub = (
        struct.pack(
            ">HHHHHHH", 4, sub_len, 0, seg_count_x2, search_range, entry_selector, range_shift
        )
        + end_bytes
        + b"\x00\x00"
        + start_bytes
        + delta_bytes
        + range_bytes
    )
    return struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + sub


def _composite_component_positions(glyph: bytes) -> list[tuple[int, int]]:
    """Return ``(offset, glyph_index)`` pairs for all components of a composite glyph."""
    if len(glyph) < 10:
        return []
    num_contours = struct.unpack_from(">h", glyph, 0)[0]
    if num_contours >= 0:
        return []
    comps: list[tuple[int, int]] = []
    off = 10
    while off + 4 <= len(glyph):
        flags, gid = struct.unpack_from(">HH", glyph, off)
        comps.append((off + 2, gid))
        off += 4
        off += 4 if (flags & 0x0001) else 2  # ARG_1_AND_2_ARE_WORDS
        if flags & 0x0008:  # WE_HAVE_A_SCALE
            off += 2
        elif flags & 0x0040:  # WE_HAVE_AN_X_AND_Y_SCALE
            off += 4
        elif flags & 0x0080:  # WE_HAVE_A_TWO_BY_TWO
            off += 8
        if not (flags & 0x0020):  # MORE_COMPONENTS
            break
    return comps


def _assemble_sfnt(sfnt: bytes, tables: dict[bytes, bytes]) -> bytes:
    kept = sorted(tables.items(), key=lambda item: item[0])
    n = len(kept)
    entry_selector = 0
    max_pow = 1
    while max_pow * 2 <= n:
        max_pow *= 2
        entry_selector += 1
    search_range = max_pow * 16
    range_shift = n * 16 - search_range

    header = struct.pack(">4sHHHH", sfnt, n, search_range, entry_selector, range_shift)
    directory = bytearray()
    body = bytearray()
    cur_offset = 12 + n * 16
    head_body_offset: int | None = None
    for tag_raw, raw_tbl in kept:
        tbl_data = raw_tbl
        if tag_raw == b"head" and len(tbl_data) >= 12:
            tbl_data = tbl_data[:8] + b"\x00\x00\x00\x00" + tbl_data[12:]
            head_body_offset = cur_offset
        csum = _calc_table_checksum(tbl_data)
        directory.extend(struct.pack(">4sIII", tag_raw, csum, cur_offset, len(tbl_data)))
        body.extend(tbl_data)
        pad = (-len(tbl_data)) % 4
        if pad:
            body.extend(b"\x00" * pad)
        cur_offset += len(tbl_data) + pad

    combined = bytearray(header + directory + body)
    if head_body_offset is not None and head_body_offset + 12 <= len(combined):
        whole_sum = _calc_table_checksum(bytes(combined))
        adj = (0xB1B0AFBA - whole_sum) & 0xFFFFFFFF
        struct.pack_into(">I", combined, head_body_offset + 8, adj)
    return bytes(combined)


def subset_ttf_bytes(raw_bytes: bytes, chars: str) -> bytes:
    """Subset a TrueType font to ``.notdef`` plus glyphs for ``chars`` (BMP Unicode)."""
    validate_ttf_bytes(raw_bytes)
    sfnt, num_tables = struct.unpack_from(">4sH", raw_bytes, 0)
    tables: dict[bytes, bytes] = {}
    for idx in range(num_tables):
        tag_raw, _csum, offset, length = struct.unpack_from(">4sIII", raw_bytes, 12 + idx * 16)
        tables[tag_raw] = raw_bytes[offset : offset + length]

    head = bytearray(tables[b"head"])
    hhea = bytearray(tables[b"hhea"])
    maxp = bytearray(tables[b"maxp"])
    loca = tables[b"loca"]
    glyf = tables[b"glyf"]
    hmtx = tables[b"hmtx"]
    cmap = tables[b"cmap"]

    loca_fmt = struct.unpack_from(">h", head, 50)[0]
    num_glyphs = struct.unpack_from(">H", maxp, 4)[0]
    num_hmetrics = struct.unpack_from(">H", hhea, 34)[0]

    offsets: list[int] = []
    if loca_fmt == 0:
        for i in range(num_glyphs + 1):
            offsets.append(struct.unpack_from(">H", loca, i * 2)[0] * 2)
    else:
        for i in range(num_glyphs + 1):
            offsets.append(struct.unpack_from(">I", loca, i * 4)[0])

    # Extract horizontal metrics per glyph.
    metrics: list[tuple[int, int]] = []
    last_adv = 0
    for gid in range(num_glyphs):
        if gid < num_hmetrics and (gid + 1) * 4 <= len(hmtx):
            adv, lsb = struct.unpack_from(">Hh", hmtx, gid * 4)
            last_adv = adv
        else:
            lsb_off = num_hmetrics * 4 + (gid - num_hmetrics) * 2
            lsb = struct.unpack_from(">h", hmtx, lsb_off)[0] if lsb_off + 2 <= len(hmtx) else 0
            adv = last_adv
        metrics.append((adv, lsb))

    cp_to_old = _parse_cmap_format4(cmap)
    keep: set[int] = {0}
    queue: list[int] = []
    requested_cps: list[int] = []
    for ch in sorted(set(chars)):
        cp = ord(ch)
        if cp in cp_to_old:
            old_gid = cp_to_old[cp]
            if 0 <= old_gid < num_glyphs:
                requested_cps.append(cp)
                if old_gid not in keep:
                    keep.add(old_gid)
                    queue.append(old_gid)

    # Close transitively over composite glyph components.
    while queue:
        gid = queue.pop()
        gdata = glyf[offsets[gid] : offsets[gid + 1]]
        for _pos, comp_gid in _composite_component_positions(gdata):
            if 0 <= comp_gid < num_glyphs and comp_gid not in keep:
                keep.add(comp_gid)
                queue.append(comp_gid)

    kept_sorted = sorted(keep)
    old_to_new = {old_gid: new_gid for new_gid, old_gid in enumerate(kept_sorted)}

    new_glyf = bytearray()
    new_offsets: list[int] = [0]
    new_hmtx = bytearray()
    for old_gid in kept_sorted:
        gbuf = bytearray(glyf[offsets[old_gid] : offsets[old_gid + 1]])
        for pos, comp_gid in _composite_component_positions(bytes(gbuf)):
            struct.pack_into(">H", gbuf, pos, old_to_new[comp_gid])
        new_glyf.extend(gbuf)
        pad = (-len(gbuf)) % 4
        if pad:
            new_glyf.extend(b"\x00" * pad)
        new_offsets.append(len(new_glyf))
        adv, lsb = metrics[old_gid]
        new_hmtx.extend(struct.pack(">Hh", adv, lsb))

    new_num = len(kept_sorted)
    struct.pack_into(">h", head, 50, 1)  # long loca format
    struct.pack_into(">H", hhea, 34, new_num)
    struct.pack_into(">H", maxp, 4, new_num)
    new_loca = b"".join(struct.pack(">I", o) for o in new_offsets)
    new_cp_to_gid = {cp: old_to_new[cp_to_old[cp]] for cp in requested_cps}

    out_tables: dict[bytes, bytes] = {
        b"head": bytes(head),
        b"hhea": bytes(hhea),
        b"maxp": bytes(maxp),
        b"hmtx": bytes(new_hmtx),
        b"loca": new_loca,
        b"glyf": bytes(new_glyf),
        b"cmap": _build_cmap_format4(new_cp_to_gid),
    }
    for safe_tag in (b"OS/2", b"name", b"cvt ", b"fpgm", b"prep"):
        if safe_tag in tables:
            out_tables[safe_tag] = tables[safe_tag]
    if b"post" in tables and len(tables[b"post"]) >= 32:
        out_tables[b"post"] = b"\x00\x03\x00\x00" + tables[b"post"][4:32]
    else:
        out_tables[b"post"] = b"\x00\x03\x00\x00" + (b"\x00" * 28)

    return _assemble_sfnt(sfnt, out_tables)


def pack_font_bytes(
    symbol: str,
    raw_bytes: bytes,
    size: int,
    *,
    strip_metadata: bool = True,
    subset_chars: str | None = None,
) -> PackedFont:
    """Validate, optionally subset, and optionally strip ``raw_bytes`` for ``lv_tiny_ttf``."""
    if type(size) is not int or size <= 0:
        raise ValueError("font size must be a positive integer")
    validate_ttf_bytes(raw_bytes)
    packed = raw_bytes
    if subset_chars:
        packed = subset_ttf_bytes(packed, subset_chars)
    elif strip_metadata:
        packed = strip_ttf_metadata(packed)
    return PackedFont(
        symbol=symbol,
        size=size,
        data=packed,
        original_size=len(raw_bytes),
        mime_type="font/ttf",
        raw_base64=base64.b64encode(packed).decode("ascii"),
    )


def render_lvgl_fonts_h(fonts: tuple[PackedFont, ...]) -> str:
    """Render deterministic ``ui_fonts.h`` declaring embedded TTF accessors."""
    lines = [
        f"/* Generated by shapeshifter (LVGL v{LVGL_VERSION}). Do not edit. */",
        f"#ifndef {_FONTS_HEADER_GUARD}",
        f"#define {_FONTS_HEADER_GUARD}",
        "",
        '#include "lvgl.h"',
        "",
        "#ifdef __cplusplus",
        'extern "C" {',
        "#endif",
        "",
        "void ui_init_fonts(void);",
    ]
    for font in fonts:
        lines.append(f"const lv_font_t *ui_get_font_{font.symbol}(void);")
    lines.extend(
        [
            "",
            "#ifdef __cplusplus",
            '} /* extern "C" */',
            "#endif",
            "",
            f"#endif /* {_FONTS_HEADER_GUARD} */",
            "",
        ]
    )
    return "\n".join(lines)


def render_lvgl_fonts_c(fonts: tuple[PackedFont, ...]) -> str:
    """Render deterministic ``ui_fonts.c`` embedding TTF byte arrays for ``lv_tiny_ttf``."""
    lines = [
        f"/* Generated by shapeshifter (LVGL v{LVGL_VERSION}). Do not edit. */",
        '#include "ui_fonts.h"',
        "",
        "#if !defined(LV_USE_TINY_TTF) || !(LV_USE_TINY_TTF)",
        '#error "embedded TTF fonts require LV_USE_TINY_TTF"',
        "#endif",
        "",
    ]
    for font in fonts:
        arr_name = f"ui_font_{font.symbol}_data"
        lines.append(
            f"/* {font.symbol}: {font.size}px "
            f"({len(font.data)} bytes packed from {font.original_size} bytes) */"
        )
        lines.append(f"static const uint8_t {arr_name}[] = {{")
        hex_bytes = [f"0x{b:02X}" for b in font.data]
        for i in range(0, len(hex_bytes), 16):
            lines.append("    " + ", ".join(hex_bytes[i : i + 16]) + ",")
        lines.extend(
            [
                "};",
                f"static lv_font_t *ui_font_{font.symbol} = NULL;",
                "",
            ]
        )
    lines.extend(
        [
            "static bool ui_fonts_initialized = false;",
            "void ui_init_fonts(void)",
            "{",
            "    if (ui_fonts_initialized) return;",
            "    ui_fonts_initialized = true;",
        ]
    )
    for font in fonts:
        arr_name = f"ui_font_{font.symbol}_data"
        lines.append(
            f"    ui_font_{font.symbol} = lv_tiny_ttf_create_data("
            f"{arr_name}, sizeof({arr_name}), {font.size});"
        )
    lines.append("}")
    for font in fonts:
        lines.extend(
            [
                "",
                f"const lv_font_t *ui_get_font_{font.symbol}(void)",
                "{",
                "    ui_init_fonts();",
                f"    return ui_font_{font.symbol};",
                "}",
            ]
        )
    lines.append("")
    return "\n".join(lines)


def pack_fonts_from_disk(data: dict[str, Any], base_dir: Path) -> tuple[Diagnostic, ...]:
    """Resolve relative ``fonts.<sym>.path`` entries into base64 in-memory payloads.

    Lives at the CLI/tool edge so compilation layers remain I/O-free.
    """
    raw_fonts = data.get("fonts")
    if not isinstance(raw_fonts, dict) or not raw_fonts:
        return ()
    root = base_dir.resolve()
    diags: list[Diagnostic] = []
    for sym in sorted(raw_fonts):
        entry = raw_fonts[sym]
        if not isinstance(entry, dict):
            continue
        if entry.get("data_base64") is not None:
            continue
        rel_path = entry.get("path")
        if not isinstance(rel_path, str) or not rel_path:
            continue
        target = (root / rel_path).resolve()
        if root not in target.parents:
            diags.append(
                Diagnostic.error(
                    "invalid-font-path",
                    f"$.fonts.{sym}.path",
                    f"font path '{rel_path}' escapes '{root}'",
                )
            )
            continue
        if not target.is_file():
            diags.append(
                Diagnostic.error(
                    "missing-font",
                    f"$.fonts.{sym}.path",
                    f"font file '{rel_path}' was not found",
                )
            )
            continue
        raw_bytes = target.read_bytes()
        strip = bool(entry.get("strip_metadata", True))
        subset_chars = entry.get("subset_chars")
        try:
            validate_ttf_bytes(raw_bytes)
            if isinstance(subset_chars, str) and subset_chars:
                packed = subset_ttf_bytes(raw_bytes, subset_chars)
            elif strip:
                packed = strip_ttf_metadata(raw_bytes)
            else:
                packed = raw_bytes
        except ValueError as exc:
            diags.append(Diagnostic.error("invalid-font-file", f"$.fonts.{sym}.path", str(exc)))
            continue
        entry["mime_type"] = "font/ttf"
        entry["data_base64"] = base64.b64encode(packed).decode("ascii")
    return tuple(diags)


__all__ = [
    "PackedFont",
    "pack_font_bytes",
    "pack_fonts_from_disk",
    "render_lvgl_fonts_c",
    "render_lvgl_fonts_h",
    "strip_ttf_metadata",
    "subset_ttf_bytes",
    "validate_ttf_bytes",
]
