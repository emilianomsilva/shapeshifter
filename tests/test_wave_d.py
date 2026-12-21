"""Tests for Wave D pure-stdlib PNG/BMP asset packing and LVGL/HTML emission."""

from __future__ import annotations

import json
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

from typer.testing import CliRunner

from shapeshifter_py.assets import decode_bmp, decode_png, pack_assets_from_disk, pack_image_bytes
from shapeshifter_py.cli import app
from shapeshifter_py.pipeline import compile_json_text

_REPO_ROOT = Path(__file__).resolve().parents[1]
_LVGL_DIR = _REPO_ROOT / "vendor" / "lvgl"
runner = CliRunner()


def _make_png_rgba(width: int, height: int, pixels: list[tuple[int, int, int, int]]) -> bytes:
    def _chunk(ctype: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type None
        for x in range(width):
            raw.extend(pixels[y * width + x])
    idat = zlib.compress(bytes(raw))
    return (
        b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", idat) + _chunk(b"IEND", b"")
    )


def _make_bmp_24(width: int, height: int, rgb_pixels: list[tuple[int, int, int]]) -> bytes:
    row_stride = ((width * 3 + 3) // 4) * 4
    pixel_data = bytearray()
    # BMP bottom-up row order
    for y in range(height - 1, -1, -1):
        row = bytearray()
        for x in range(width):
            r, g, b = rgb_pixels[y * width + x]
            row.extend((b, g, r))
        row.extend(b"\x00" * (row_stride - len(row)))
        pixel_data.extend(row)
    pixel_offset = 54
    file_size = pixel_offset + len(pixel_data)
    file_hdr = struct.pack("<2sIHHI", b"BM", file_size, 0, 0, pixel_offset)
    dib_hdr = struct.pack("<IiiHHIIiiII", 40, width, height, 1, 24, 0, len(pixel_data), 0, 0, 0, 0)
    return file_hdr + dib_hdr + bytes(pixel_data)


def test_decode_and_pack_png_and_bmp() -> None:
    png_bytes = _make_png_rgba(2, 1, [(255, 0, 0, 255), (0, 255, 0, 128)])
    img = decode_png(png_bytes)
    assert (img.width, img.height, img.mime_type) == (2, 1, "image/png")

    packed_argb = pack_image_bytes("logo", png_bytes, "argb8888")
    assert packed_argb.lvgl_cf == "LV_COLOR_FORMAT_ARGB8888"
    assert packed_argb.stride == 8
    # Little-endian BGRA
    assert list(packed_argb.data[:4]) == [0, 0, 255, 255]
    assert list(packed_argb.data[4:8]) == [0, 255, 0, 128]

    bmp_bytes = _make_bmp_24(2, 1, [(255, 0, 0), (0, 0, 255)])
    bmp_img = decode_bmp(bmp_bytes)
    assert (bmp_img.width, bmp_img.height, bmp_img.mime_type) == (2, 1, "image/bmp")

    packed_565 = pack_image_bytes("icon565", bmp_bytes, "rgb565")
    assert packed_565.lvgl_cf == "LV_COLOR_FORMAT_RGB565"
    assert packed_565.stride == 4
    px0, px1 = struct.unpack("<HH", packed_565.data)
    assert px0 == 0xF800  # pure red
    assert px1 == 0x001F  # pure blue


def test_cli_pack_assets_lvgl_html_and_gcc_werror(tmp_path: Path) -> None:
    assets_dir = tmp_path / "assets"
    assets_dir.mkdir()
    (assets_dir / "logo.png").write_bytes(
        _make_png_rgba(
            2,
            2,
            [
                (137, 180, 250, 255),
                (166, 227, 161, 255),
                (249, 226, 175, 255),
                (243, 139, 168, 255),
            ],
        )
    )
    app_json = tmp_path / "app.json"
    app_json.write_text(
        json.dumps(
            {
                "version": "1.0.0",
                "assets": {
                    "brand_logo": {"path": "assets/logo.png", "format": "argb8888"},
                },
                "screen": {
                    "id": "splash",
                    "root": {
                        "id": "root",
                        "kind": "obj",
                        "children": [
                            {
                                "id": "img_logo",
                                "kind": "image",
                                "properties": {"src": "&brand_logo"},
                            },
                            {
                                "id": "img_ext",
                                "kind": "image",
                                "properties": {"src": "&external_banner"},
                            },
                        ],
                    },
                },
            }
        ),
        encoding="utf-8",
    )

    out_lvgl = tmp_path / "lvgl"
    res = runner.invoke(app, ["convert", str(app_json), "--to", "lvgl", "-o", str(out_lvgl)])
    assert res.exit_code == 0, res.stderr
    assert (out_lvgl / "ui_assets.h").is_file()
    assert (out_lvgl / "ui_assets.c").is_file()
    h_src = (out_lvgl / "ui_lvgl.h").read_text(encoding="utf-8")
    assert '#include "ui_assets.h"' in h_src
    assert "extern const lv_image_dsc_t external_banner;" in h_src
    assert "extern const lv_image_dsc_t brand_logo;" not in h_src
    assert "LV_IMAGE_HEADER_MAGIC" in (out_lvgl / "ui_assets.c").read_text(encoding="utf-8")

    out_html = tmp_path / "html"
    hres = runner.invoke(app, ["convert", str(app_json), "--to", "html", "-o", str(out_html)])
    assert hres.exit_code == 0, hres.stderr
    assert 'src="data:image/png;base64,' in (out_html / "index.html").read_text(encoding="utf-8")

    if shutil.which("gcc") is not None:
        conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
        conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
        conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
        (out_lvgl / "lv_conf.h").write_text(conf, encoding="utf-8")
        for c_file in ("ui_assets.c", "ui_lvgl.c"):
            proc = subprocess.run(
                [
                    "gcc",
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-DLV_CONF_INCLUDE_SIMPLE",
                    f"-I{out_lvgl}",
                    f"-I{_LVGL_DIR}",
                    "-c",
                    str(out_lvgl / c_file),
                    "-o",
                    str(out_lvgl / f"{c_file}.o"),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            assert proc.returncode == 0, f"gcc failed for {c_file}:\n{proc.stderr}"


def test_asset_validation_and_traversal_checks(tmp_path: Path) -> None:
    diags = pack_assets_from_disk(
        {"assets": {"evil": {"path": "../secret.png", "format": "argb8888"}}},
        tmp_path,
    )
    assert any(d.code == "invalid-asset-path" for d in diags)

    diags_miss = pack_assets_from_disk(
        {"assets": {"missing": {"path": "nope.png", "format": "argb8888"}}},
        tmp_path,
    )
    assert any(d.code == "missing-asset" for d in diags_miss)

    bad_fmt = compile_json_text(
        json.dumps(
            {
                "version": "1.0.0",
                "assets": {"x": {"path": "x.png", "format": "webp"}},
                "screen": {"id": "s", "root": {"id": "r", "kind": "obj"}},
            }
        )
    )
    assert not bad_fmt.ok
    assert any(d.code == "invalid-asset-format" for d in bad_fmt.diagnostics)
