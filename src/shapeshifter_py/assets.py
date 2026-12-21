"""Pure-stdlib PNG/BMP image decoder and LVGL v9.6.1 C asset packer.

Zero third-party dependencies. Core decoding and C rendering are pure and
operate on in-memory bytes; filesystem loading (:func:`pack_assets_from_disk`)
lives strictly at the CLI/tool edge.
"""

from __future__ import annotations

import base64
import struct
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from shapeshifter_py.catalog import LVGL_VERSION
from shapeshifter_py.diagnostics import Diagnostic

ASSET_FORMATS: dict[str, str] = {
    "argb8888": "LV_COLOR_FORMAT_ARGB8888",
    "rgb565": "LV_COLOR_FORMAT_RGB565",
}

_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_ASSETS_HEADER_GUARD = "SHAPESHIFTER_UI_ASSETS_H"


@dataclass(frozen=True, slots=True)
class DecodedImage:
    """Decoded 8-bit RGBA image pixels in top-to-bottom row order."""

    width: int
    height: int
    rgba: bytes
    mime_type: str


@dataclass(frozen=True, slots=True)
class PackedAsset:
    """Image packed into LVGL v9.6.1 raw pixel bytes."""

    symbol: str
    width: int
    height: int
    stride: int
    color_format: str
    lvgl_cf: str
    data: bytes
    mime_type: str
    raw_base64: str


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter_png(raw: bytes, width: int, height: int, bpp: int) -> bytes:
    row_bytes = width * bpp
    expected = height * (1 + row_bytes)
    if len(raw) < expected:
        raise ValueError("truncated PNG scanline data")
    out = bytearray(height * row_bytes)
    pos = 0
    for y in range(height):
        flt = raw[pos]
        pos += 1
        row_start = y * row_bytes
        prev_start = (y - 1) * row_bytes
        for x in range(row_bytes):
            val = raw[pos]
            pos += 1
            left = out[row_start + x - bpp] if x >= bpp else 0
            up = out[prev_start + x] if y > 0 else 0
            up_left = out[prev_start + x - bpp] if (y > 0 and x >= bpp) else 0
            if flt == 0:
                recon = val
            elif flt == 1:
                recon = (val + left) & 0xFF
            elif flt == 2:
                recon = (val + up) & 0xFF
            elif flt == 3:
                recon = (val + ((left + up) >> 1)) & 0xFF
            elif flt == 4:
                recon = (val + _paeth(left, up, up_left)) & 0xFF
            else:
                raise ValueError(f"unsupported PNG filter type {flt}")
            out[row_start + x] = recon
    return bytes(out)


def decode_png(raw_bytes: bytes) -> DecodedImage:
    """Decode an 8-bit non-interlaced PNG image into RGBA8888 bytes."""
    if not raw_bytes.startswith(_PNG_SIGNATURE):
        raise ValueError("invalid PNG signature")
    pos = 8
    width = height = bit_depth = color_type = interlace = 0
    palette = b""
    trns = b""
    idat_parts: list[bytes] = []
    seen_ihdr = False
    while pos + 8 <= len(raw_bytes):
        length, ctype = struct.unpack_from(">I4s", raw_bytes, pos)
        pos += 8
        chunk = raw_bytes[pos : pos + length]
        pos += length + 4  # skip CRC
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _comp, _flt, interlace = struct.unpack(
                ">IIBBBBB", chunk
            )
            seen_ihdr = True
        elif ctype == b"PLTE":
            palette = chunk
        elif ctype == b"tRNS":
            trns = chunk
        elif ctype == b"IDAT":
            idat_parts.append(chunk)
        elif ctype == b"IEND":
            break
    if not seen_ihdr or width <= 0 or height <= 0:
        raise ValueError("PNG missing valid IHDR chunk")
    if bit_depth != 8:
        raise ValueError(f"unsupported PNG bit depth {bit_depth} (only 8-bit supported)")
    if interlace != 0:
        raise ValueError("interlaced PNG is not supported")
    bpp_map = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
    bpp = bpp_map.get(color_type)
    if bpp is None:
        raise ValueError(f"unsupported PNG color type {color_type}")
    decompressed = zlib.decompress(b"".join(idat_parts))
    pixels = _unfilter_png(decompressed, width, height, bpp)
    if color_type == 6:
        return DecodedImage(width=width, height=height, rgba=pixels, mime_type="image/png")
    rgba = bytearray(width * height * 4)
    count = width * height
    if color_type == 2:
        for i in range(count):
            rgba[i * 4] = pixels[i * 3]
            rgba[i * 4 + 1] = pixels[i * 3 + 1]
            rgba[i * 4 + 2] = pixels[i * 3 + 2]
            rgba[i * 4 + 3] = 255
    elif color_type == 0:
        for i in range(count):
            g = pixels[i]
            rgba[i * 4 : i * 4 + 4] = bytes((g, g, g, 255))
    elif color_type == 4:
        for i in range(count):
            g, a = pixels[i * 2], pixels[i * 2 + 1]
            rgba[i * 4 : i * 4 + 4] = bytes((g, g, g, a))
    else:  # color_type == 3 (indexed palette)
        if not palette:
            raise ValueError("indexed PNG missing PLTE chunk")
        for i in range(count):
            idx = pixels[i]
            r = palette[idx * 3]
            g = palette[idx * 3 + 1]
            b = palette[idx * 3 + 2]
            a = trns[idx] if idx < len(trns) else 255
            rgba[i * 4 : i * 4 + 4] = bytes((r, g, b, a))
    return DecodedImage(width=width, height=height, rgba=bytes(rgba), mime_type="image/png")


def decode_bmp(raw_bytes: bytes) -> DecodedImage:
    """Decode an uncompressed 24-bit or 32-bit BMP image into RGBA8888 bytes."""
    if len(raw_bytes) < 54 or raw_bytes[:2] != b"BM":
        raise ValueError("invalid BMP header")
    pixel_offset = struct.unpack_from("<I", raw_bytes, 10)[0]
    width, raw_height = struct.unpack_from("<ii", raw_bytes, 18)
    bpp = struct.unpack_from("<H", raw_bytes, 28)[0]
    compression = struct.unpack_from("<I", raw_bytes, 30)[0]
    if compression != 0 or bpp not in {24, 32}:
        raise ValueError(f"unsupported BMP format (bpp={bpp}, compression={compression})")
    top_down = raw_height < 0
    height = abs(raw_height)
    if width <= 0 or height <= 0:
        raise ValueError("invalid BMP dimensions")
    bytes_per_px = bpp // 8
    row_stride = ((width * bytes_per_px + 3) // 4) * 4
    rgba = bytearray(width * height * 4)
    for y in range(height):
        src_y = y if top_down else (height - 1 - y)
        row_start = pixel_offset + src_y * row_stride
        for x in range(width):
            p = row_start + x * bytes_per_px
            b, g, r = raw_bytes[p], raw_bytes[p + 1], raw_bytes[p + 2]
            a = raw_bytes[p + 3] if bytes_per_px == 4 else 255
            dst = (y * width + x) * 4
            rgba[dst : dst + 4] = bytes((r, g, b, a))
    return DecodedImage(width=width, height=height, rgba=bytes(rgba), mime_type="image/bmp")


def decode_image_bytes(raw_bytes: bytes) -> DecodedImage:
    """Decode PNG or BMP bytes into RGBA8888."""
    if raw_bytes.startswith(_PNG_SIGNATURE):
        return decode_png(raw_bytes)
    if raw_bytes.startswith(b"BM"):
        return decode_bmp(raw_bytes)
    raise ValueError("unsupported image format; expected PNG or uncompressed BMP")


def pack_image_bytes(
    symbol: str,
    raw_bytes: bytes,
    color_format: str = "argb8888",
) -> PackedAsset:
    """Decode ``raw_bytes`` and pack pixels into an LVGL v9.6.1 format."""
    if color_format not in ASSET_FORMATS:
        valid = ", ".join(sorted(ASSET_FORMATS))
        raise ValueError(f"unsupported asset format '{color_format}'; expected one of {valid}")
    img = decode_image_bytes(raw_bytes)
    count = img.width * img.height
    if color_format == "argb8888":
        buf = bytearray(count * 4)
        for i in range(count):
            r, g, b, a = img.rgba[i * 4 : i * 4 + 4]
            buf[i * 4 : i * 4 + 4] = bytes((b, g, r, a))
        stride = img.width * 4
    else:  # rgb565
        buf = bytearray(count * 2)
        for i in range(count):
            r, g, b = img.rgba[i * 4 : i * 4 + 3]
            px = ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)
            struct.pack_into("<H", buf, i * 2, px)
        stride = img.width * 2
    return PackedAsset(
        symbol=symbol,
        width=img.width,
        height=img.height,
        stride=stride,
        color_format=color_format,
        lvgl_cf=ASSET_FORMATS[color_format],
        data=bytes(buf),
        mime_type=img.mime_type,
        raw_base64=base64.b64encode(raw_bytes).decode("ascii"),
    )


def render_lvgl_assets_h(assets: tuple[PackedAsset, ...]) -> str:
    """Render deterministic ``ui_assets.h`` declaring packed ``lv_image_dsc_t`` symbols."""
    lines = [
        f"/* Generated by shapeshifter (LVGL v{LVGL_VERSION}). Do not edit. */",
        f"#ifndef {_ASSETS_HEADER_GUARD}",
        f"#define {_ASSETS_HEADER_GUARD}",
        "",
        '#include "lvgl.h"',
        "",
        "#ifdef __cplusplus",
        'extern "C" {',
        "#endif",
        "",
    ]
    for asset in assets:
        lines.append(f"extern const lv_image_dsc_t {asset.symbol};")
    lines.extend(
        [
            "",
            "#ifdef __cplusplus",
            '} /* extern "C" */',
            "#endif",
            "",
            f"#endif /* {_ASSETS_HEADER_GUARD} */",
            "",
        ]
    )
    return "\n".join(lines)


def render_lvgl_assets_c(assets: tuple[PackedAsset, ...]) -> str:
    """Render deterministic ``ui_assets.c`` containing packed LVGL image byte arrays."""
    lines = [
        f"/* Generated by shapeshifter (LVGL v{LVGL_VERSION}). Do not edit. */",
        '#include "ui_assets.h"',
        "",
    ]
    for asset in assets:
        arr_name = f"ui_asset_{asset.symbol}_map"
        lines.append(f"static const uint8_t {arr_name}[] = {{")
        hex_bytes = [f"0x{b:02X}" for b in asset.data]
        for i in range(0, len(hex_bytes), 16):
            lines.append("    " + ", ".join(hex_bytes[i : i + 16]) + ",")
        lines.extend(
            [
                "};",
                "",
                f"const lv_image_dsc_t {asset.symbol} = {{",
                "    .header = {",
                "        .magic = LV_IMAGE_HEADER_MAGIC,",
                f"        .cf = {asset.lvgl_cf},",
                "        .flags = 0,",
                f"        .w = {asset.width},",
                f"        .h = {asset.height},",
                f"        .stride = {asset.stride},",
                "        .reserved_2 = 0,",
                "    },",
                f"    .data_size = sizeof({arr_name}),",
                f"    .data = {arr_name},",
                "    .reserved = NULL,",
                "    .reserved_2 = NULL,",
                "};",
                "",
            ]
        )
    return "\n".join(lines)


def pack_assets_from_disk(data: dict[str, Any], base_dir: Path) -> tuple[Diagnostic, ...]:
    """Resolve relative ``assets.<sym>.path`` entries into base64 in-memory payloads.

    Lives at the CLI/tool edge so compilation layers remain I/O-free.
    """
    raw_assets = data.get("assets")
    if not isinstance(raw_assets, dict) or not raw_assets:
        return ()
    root = base_dir.resolve()
    diags: list[Diagnostic] = []
    for sym in sorted(raw_assets):
        entry = raw_assets[sym]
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
                    "invalid-asset-path",
                    f"$.assets.{sym}.path",
                    f"asset path '{rel_path}' escapes '{root}'",
                )
            )
            continue
        if not target.is_file():
            diags.append(
                Diagnostic.error(
                    "missing-asset",
                    f"$.assets.{sym}.path",
                    f"asset file '{rel_path}' was not found",
                )
            )
            continue
        raw_bytes = target.read_bytes()
        try:
            img = decode_image_bytes(raw_bytes)
        except ValueError as exc:
            diags.append(Diagnostic.error("invalid-asset", f"$.assets.{sym}.path", str(exc)))
            continue
        entry["mime_type"] = img.mime_type
        entry["data_base64"] = base64.b64encode(raw_bytes).decode("ascii")
    return tuple(diags)


__all__ = [
    "ASSET_FORMATS",
    "DecodedImage",
    "PackedAsset",
    "decode_bmp",
    "decode_image_bytes",
    "decode_png",
    "pack_assets_from_disk",
    "pack_image_bytes",
    "render_lvgl_assets_c",
    "render_lvgl_assets_h",
]
