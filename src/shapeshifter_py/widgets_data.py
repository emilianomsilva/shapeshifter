"""Strict validation helpers for Wave B composite widget ``data`` payloads.

Pure and I/O-free. Shared by semantic validation, LVGL capability checks,
JSON Schema generation, and both LVGL C and HTML5/CSS3 emitters.
"""

from __future__ import annotations

import math
import re
from typing import Any

from shapeshifter_py.catalog import ENUMS
from shapeshifter_py.fonts import resolve_font

_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

WIDGETS_WITH_DATA: frozenset[str] = frozenset(
    {
        "animimg",
        "buttonmatrix",
        "calendar",
        "canvas",
        "chart",
        "dropdown",
        "file_explorer",
        "keyboard",
        "line",
        "list",
        "menu",
        "scale",
        "spangroup",
    }
)

_CANVAS_FORMATS = {
    "argb8888": "LV_COLOR_FORMAT_ARGB8888",
    "rgb565": "LV_COLOR_FORMAT_RGB565",
    "xrgb8888": "LV_COLOR_FORMAT_XRGB8888",
}

_FILE_EXPLORER_SORTS = {
    "none": "LV_EXPLORER_SORT_NONE",
    "kind": "LV_EXPLORER_SORT_KIND",
}

_FILE_EXPLORER_DIRS = {
    "home": "LV_EXPLORER_HOME_DIR",
    "music": "LV_EXPLORER_MUSIC_DIR",
    "pictures": "LV_EXPLORER_PICTURES_DIR",
    "video": "LV_EXPLORER_VIDEO_DIR",
    "docs": "LV_EXPLORER_DOCS_DIR",
    "fs": "LV_EXPLORER_FS_DIR",
}

_CHART_AXES = {
    "primary_y": "LV_CHART_AXIS_PRIMARY_Y",
    "secondary_y": "LV_CHART_AXIS_SECONDARY_Y",
}

_MENU_HEADER_MODES = {
    "top_fixed": "LV_MENU_HEADER_TOP_FIXED",
    "top_unfixed": "LV_MENU_HEADER_TOP_UNFIXED",
    "bottom_fixed": "LV_MENU_HEADER_BOTTOM_FIXED",
}

_MENU_BACK_MODES = {
    "disabled": "LV_MENU_ROOT_BACK_BUTTON_DISABLED",
    "enabled": "LV_MENU_ROOT_BACK_BUTTON_ENABLED",
}


def _check_keys(
    obj: dict[str, Any], allowed: set[str], path: str, errors: list[tuple[str, str]]
) -> None:
    for key in sorted(obj):
        if key not in allowed:
            errors.append((f"{path}.{key}", f"unknown field '{key}'"))


def _validate_btnm_map(
    raw_map: Any, raw_ctrl: Any, path: str, errors: list[tuple[str, str]]
) -> None:
    if not isinstance(raw_map, list) or not raw_map:
        errors.append((f"{path}.map", "map must be a non-empty list of rows"))
        return
    row_lengths: list[int] = []
    for r_idx, row in enumerate(raw_map):
        if not isinstance(row, list) or not row or not all(isinstance(c, str) for c in row):
            errors.append(
                (f"{path}.map[{r_idx}]", "each map row must be a non-empty list of strings")
            )
            row_lengths.append(0)
        else:
            row_lengths.append(len(row))
    if raw_ctrl is None:
        return
    if not isinstance(raw_ctrl, list) or len(raw_ctrl) != len(raw_map):
        errors.append((f"{path}.ctrl_map", "ctrl_map must match map row count"))
        return
    valid_ctrl = ENUMS["lv_buttonmatrix_ctrl_t"]["values"]
    for r_idx, crow in enumerate(raw_ctrl):
        if not isinstance(crow, list) or len(crow) != row_lengths[r_idx]:
            errors.append(
                (f"{path}.ctrl_map[{r_idx}]", "ctrl_map row length must match map row length")
            )
            continue
        for c_idx, cell in enumerate(crow):
            cpath = f"{path}.ctrl_map[{r_idx}][{c_idx}]"
            if type(cell) is int:
                continue
            if isinstance(cell, str):
                if cell not in valid_ctrl:
                    errors.append((cpath, f"invalid buttonmatrix ctrl '{cell}'"))
                continue
            if isinstance(cell, list) and cell:
                for item in cell:
                    if not isinstance(item, str) or item not in valid_ctrl:
                        errors.append((cpath, f"invalid buttonmatrix ctrl {item!r}"))
                continue
            errors.append((cpath, "ctrl_map entry must be int, ctrl string, or non-empty list"))


def validate_widget_data(kind: str, data: Any, path: str) -> list[tuple[str, str]]:
    """Validate ``node.data`` for ``kind`` and return ``(subpath, message)`` errors."""
    errors: list[tuple[str, str]] = []
    if kind not in WIDGETS_WITH_DATA:
        errors.append((path, f"widget kind '{kind}' does not support structured 'data'"))
        return errors
    if not isinstance(data, dict):
        errors.append((path, "widget 'data' must be a JSON object"))
        return errors

    if kind == "chart":
        _check_keys(data, {"series", "cursors"}, path, errors)
        series = data.get("series")
        if not isinstance(series, list) or not series:
            errors.append((f"{path}.series", "chart.data.series must be a non-empty list"))
            return errors
        for idx, ser in enumerate(series):
            sp = f"{path}.series[{idx}]"
            if not isinstance(ser, dict):
                errors.append((sp, "series entry must be an object"))
                continue
            _check_keys(ser, {"color", "axis", "values", "x_start_point"}, sp, errors)
            color = ser.get("color")
            if not isinstance(color, str) or not _COLOR_RE.fullmatch(color):
                errors.append((f"{sp}.color", "color must be a '#rrggbb' hex string"))
            axis = ser.get("axis", "primary_y")
            if not isinstance(axis, str) or axis not in _CHART_AXES:
                errors.append((f"{sp}.axis", "axis must be 'primary_y' or 'secondary_y'"))
            vals = ser.get("values")
            if not isinstance(vals, list) or not vals or not all(type(v) is int for v in vals):
                errors.append((f"{sp}.values", "values must be a non-empty list of integers"))
            xsp = ser.get("x_start_point")
            if xsp is not None and (type(xsp) is not int or xsp < 0):
                errors.append((f"{sp}.x_start_point", "x_start_point must be a non-negative int"))
        cursors = data.get("cursors")
        if cursors is not None:
            if not isinstance(cursors, list):
                errors.append((f"{path}.cursors", "chart.data.cursors must be a list"))
            else:
                valid_dirs = ENUMS["lv_dir_t"]["values"]
                for idx, cur in enumerate(cursors):
                    cp = f"{path}.cursors[{idx}]"
                    if not isinstance(cur, dict):
                        errors.append((cp, "cursor entry must be an object"))
                        continue
                    _check_keys(cur, {"color", "dir", "series", "point", "x", "y"}, cp, errors)
                    color = cur.get("color")
                    if not isinstance(color, str) or not _COLOR_RE.fullmatch(color):
                        errors.append((f"{cp}.color", "color must be a '#rrggbb' hex string"))
                    cdir = cur.get("dir", "all")
                    if not isinstance(cdir, str) or cdir not in valid_dirs:
                        errors.append((f"{cp}.dir", f"invalid lv_dir_t value '{cdir}'"))
                    has_sp = "series" in cur or "point" in cur
                    has_xy = "x" in cur or "y" in cur
                    if has_sp:
                        s_idx = cur.get("series")
                        p_idx = cur.get("point")
                        if type(s_idx) is not int or not (0 <= s_idx < len(series)):
                            errors.append(
                                (f"{cp}.series", "series index must be valid for chart.data.series")
                            )
                        if type(p_idx) is not int or p_idx < 0:
                            errors.append((f"{cp}.point", "point index must be a non-negative int"))
                    elif has_xy and (
                        type(cur.get("x")) is not int or type(cur.get("y")) is not int
                    ):
                        errors.append((cp, "cursor x and y must both be integers"))
        return errors

    if kind == "line":
        _check_keys(data, {"points"}, path, errors)
        pts = data.get("points")
        if not isinstance(pts, list) or len(pts) < 2:
            errors.append((f"{path}.points", "line.data.points must have at least 2 [x, y] pairs"))
            return errors
        for idx, pt in enumerate(pts):
            pp = f"{path}.points[{idx}]"
            if (
                not isinstance(pt, list)
                or len(pt) != 2
                or any(type(v) not in (int, float) or not math.isfinite(float(v)) for v in pt)
            ):
                errors.append((pp, "point must be a finite [x, y] numeric pair"))
        return errors

    if kind == "buttonmatrix":
        _check_keys(data, {"map", "ctrl_map"}, path, errors)
        _validate_btnm_map(data.get("map"), data.get("ctrl_map"), path, errors)
        return errors

    if kind == "keyboard":
        _check_keys(data, {"mode", "map", "ctrl_map"}, path, errors)
        mode = data.get("mode", "text_lower")
        valid_modes = ENUMS["lv_keyboard_mode_t"]["values"]
        if not isinstance(mode, str) or mode not in valid_modes:
            errors.append((f"{path}.mode", f"invalid keyboard mode '{mode}'"))
        _validate_btnm_map(data.get("map"), data.get("ctrl_map"), path, errors)
        return errors

    if kind == "scale":
        _check_keys(data, {"sections", "text_src"}, path, errors)
        sections = data.get("sections")
        if sections is not None:
            if not isinstance(sections, list):
                errors.append((f"{path}.sections", "sections must be a list"))
            else:
                for idx, sec in enumerate(sections):
                    sp = f"{path}.sections[{idx}]"
                    if not isinstance(sec, dict):
                        errors.append((sp, "section entry must be an object"))
                        continue
                    _check_keys(sec, {"min", "max", "color", "width"}, sp, errors)
                    if type(sec.get("min")) is not int or type(sec.get("max")) is not int:
                        errors.append((sp, "section requires integer 'min' and 'max'"))
                    color = sec.get("color")
                    if color is not None and (
                        not isinstance(color, str) or not _COLOR_RE.fullmatch(color)
                    ):
                        errors.append((f"{sp}.color", "color must be a '#rrggbb' hex string"))
                    width = sec.get("width")
                    if width is not None and (type(width) is not int or width < 0):
                        errors.append((f"{sp}.width", "width must be a non-negative integer"))
        text_src = data.get("text_src")
        if text_src is not None and (
            not isinstance(text_src, list)
            or not text_src
            or not all(isinstance(t, str) for t in text_src)
        ):
            errors.append((f"{path}.text_src", "text_src must be a non-empty list of strings"))
        return errors

    if kind == "spangroup":
        _check_keys(data, {"spans"}, path, errors)
        spans = data.get("spans")
        if not isinstance(spans, list) or not spans:
            errors.append((f"{path}.spans", "spangroup.data.spans must be a non-empty list"))
            return errors
        for idx, span in enumerate(spans):
            sp = f"{path}.spans[{idx}]"
            if not isinstance(span, dict):
                errors.append((sp, "span entry must be an object"))
                continue
            _check_keys(span, {"text", "color", "font"}, sp, errors)
            if not isinstance(span.get("text"), str):
                errors.append((f"{sp}.text", "span text must be a string"))
            color = span.get("color")
            if color is not None and (not isinstance(color, str) or not _COLOR_RE.fullmatch(color)):
                errors.append((f"{sp}.color", "color must be a '#rrggbb' hex string"))
            font = span.get("font")
            if font is not None and resolve_font(font) is None:
                errors.append((f"{sp}.font", f"invalid font '{font}'"))
        return errors

    if kind == "calendar":
        _check_keys(data, {"day_names", "highlighted_dates"}, path, errors)
        day_names = data.get("day_names")
        if day_names is not None and (
            not isinstance(day_names, list)
            or len(day_names) != 7
            or not all(isinstance(d, str) for d in day_names)
        ):
            errors.append((f"{path}.day_names", "day_names must be a list of exactly 7 strings"))
        hl = data.get("highlighted_dates")
        if hl is not None:
            if not isinstance(hl, list):
                errors.append((f"{path}.highlighted_dates", "highlighted_dates must be a list"))
            else:
                for idx, entry in enumerate(hl):
                    ep = f"{path}.highlighted_dates[{idx}]"
                    if not isinstance(entry, dict):
                        errors.append((ep, "highlighted date must be an object"))
                        continue
                    _check_keys(entry, {"year", "month", "day"}, ep, errors)
                    if (
                        type(entry.get("year")) is not int
                        or type(entry.get("month")) is not int
                        or type(entry.get("day")) is not int
                    ):
                        errors.append((ep, "year, month, and day must be integers"))
                    elif not (1 <= int(entry["month"]) <= 12 and 1 <= int(entry["day"]) <= 31):
                        errors.append((ep, "month must be 1..12 and day must be 1..31"))
        return errors

    if kind == "list":
        _check_keys(data, {"items"}, path, errors)
        items = data.get("items")
        if not isinstance(items, list) or not items:
            errors.append((f"{path}.items", "list.data.items must be a non-empty list"))
            return errors
        for idx, item in enumerate(items):
            ip = f"{path}.items[{idx}]"
            if not isinstance(item, dict):
                errors.append((ip, "list item must be an object"))
                continue
            _check_keys(item, {"kind", "text", "event"}, ip, errors)
            ikind = item.get("kind", "button")
            if ikind not in {"text", "button"}:
                errors.append((f"{ip}.kind", "item kind must be 'text' or 'button'"))
            if not isinstance(item.get("text"), str):
                errors.append((f"{ip}.text", "item text must be a string"))
            ev = item.get("event")
            if ev is not None and (not isinstance(ev, str) or not _IDENT_RE.fullmatch(ev)):
                errors.append((f"{ip}.event", "event handler must be a valid C identifier"))
        return errors

    if kind == "menu":
        _check_keys(data, {"mode_header", "mode_root_back_button", "pages"}, path, errors)
        mh = data.get("mode_header")
        if mh is not None and (not isinstance(mh, str) or mh not in _MENU_HEADER_MODES):
            errors.append(
                (f"{path}.mode_header", f"expected one of {', '.join(_MENU_HEADER_MODES)}")
            )
        mb = data.get("mode_root_back_button")
        if mb is not None and (not isinstance(mb, str) or mb not in _MENU_BACK_MODES):
            errors.append(
                (f"{path}.mode_root_back_button", f"expected one of {', '.join(_MENU_BACK_MODES)}")
            )
        pages = data.get("pages")
        if not isinstance(pages, list) or not pages:
            errors.append((f"{path}.pages", "menu.data.pages must be a non-empty list"))
            return errors
        page_ids: set[str] = set()
        for idx, page in enumerate(pages):
            pp = f"{path}.pages[{idx}]"
            if not isinstance(page, dict):
                errors.append((pp, "menu page must be an object"))
                continue
            _check_keys(page, {"id", "title", "items"}, pp, errors)
            pid = page.get("id")
            if not isinstance(pid, str) or not _IDENT_RE.fullmatch(pid):
                errors.append((f"{pp}.id", "menu page id must be a valid C identifier"))
            elif pid in page_ids:
                errors.append((f"{pp}.id", f"duplicate menu page id '{pid}'"))
            else:
                page_ids.add(pid)
        for idx, page in enumerate(pages):
            if not isinstance(page, dict):
                continue
            items = page.get("items", [])
            if not isinstance(items, list):
                errors.append((f"{path}.pages[{idx}].items", "items must be a list"))
                continue
            for j, item in enumerate(items):
                ip = f"{path}.pages[{idx}].items[{j}]"
                if not isinstance(item, dict):
                    errors.append((ip, "menu item must be an object"))
                    continue
                _check_keys(item, {"text", "link_page", "event"}, ip, errors)
                if not isinstance(item.get("text"), str):
                    errors.append((f"{ip}.text", "menu item text must be a string"))
                lp = item.get("link_page")
                if lp is not None and (not isinstance(lp, str) or lp not in page_ids):
                    errors.append((f"{ip}.link_page", f"unknown menu page '{lp}'"))
                ev = item.get("event")
                if ev is not None and (not isinstance(ev, str) or not _IDENT_RE.fullmatch(ev)):
                    errors.append((f"{ip}.event", "event handler must be a valid C identifier"))
        return errors

    if kind == "dropdown":
        _check_keys(data, {"symbol"}, path, errors)
        sym = data.get("symbol")
        if sym is not None and not isinstance(sym, str):
            errors.append((f"{path}.symbol", "dropdown symbol must be a string or null"))
        return errors

    if kind == "canvas":
        _check_keys(data, {"width", "height", "format", "fill", "ops"}, path, errors)
        w = data.get("width")
        h = data.get("height")
        if type(w) is not int or w <= 0:
            errors.append((f"{path}.width", "canvas width must be a positive integer"))
        if type(h) is not int or h <= 0:
            errors.append((f"{path}.height", "canvas height must be a positive integer"))
        fmt = data.get("format", "argb8888")
        if not isinstance(fmt, str) or fmt not in _CANVAS_FORMATS:
            errors.append(
                (f"{path}.format", f"expected one of {', '.join(sorted(_CANVAS_FORMATS))}")
            )
        fill = data.get("fill")
        if fill is not None:
            if not isinstance(fill, dict):
                errors.append((f"{path}.fill", "canvas fill must be an object"))
            else:
                _check_keys(fill, {"color", "opa"}, f"{path}.fill", errors)
                fc = fill.get("color")
                if not isinstance(fc, str) or not _COLOR_RE.fullmatch(fc):
                    errors.append((f"{path}.fill.color", "color must be a '#rrggbb' hex string"))
                fopa = fill.get("opa", 255)
                if type(fopa) is not int or not (0 <= fopa <= 255):
                    errors.append((f"{path}.fill.opa", "opa must be an integer in [0, 255]"))
        ops = data.get("ops", [])
        if not isinstance(ops, list):
            errors.append((f"{path}.ops", "canvas ops must be a list"))
        else:
            for idx, op in enumerate(ops):
                op_path = f"{path}.ops[{idx}]"
                if not isinstance(op, dict):
                    errors.append((op_path, "canvas op must be an object"))
                    continue
                op_type = op.get("type")
                if op_type == "rect":
                    _check_keys(
                        op,
                        {
                            "type",
                            "x",
                            "y",
                            "w",
                            "h",
                            "bg_color",
                            "radius",
                            "opa",
                            "border_color",
                            "border_width",
                        },
                        op_path,
                        errors,
                    )
                    for fk in ("x", "y", "w", "h"):
                        if type(op.get(fk)) is not int:
                            errors.append((f"{op_path}.{fk}", f"rect {fk} must be an integer"))
                    if not isinstance(op.get("bg_color"), str) or not _COLOR_RE.fullmatch(
                        str(op.get("bg_color"))
                    ):
                        errors.append(
                            (f"{op_path}.bg_color", "color must be a '#rrggbb' hex string")
                        )
                    bc = op.get("border_color")
                    if bc is not None and (not isinstance(bc, str) or not _COLOR_RE.fullmatch(bc)):
                        errors.append(
                            (f"{op_path}.border_color", "color must be a '#rrggbb' hex string")
                        )
                elif op_type == "line":
                    _check_keys(
                        op,
                        {"type", "x1", "y1", "x2", "y2", "color", "width", "opa"},
                        op_path,
                        errors,
                    )
                    for fk in ("x1", "y1", "x2", "y2"):
                        if type(op.get(fk)) is not int:
                            errors.append((f"{op_path}.{fk}", f"line {fk} must be an integer"))
                    if not isinstance(op.get("color"), str) or not _COLOR_RE.fullmatch(
                        str(op.get("color"))
                    ):
                        errors.append((f"{op_path}.color", "color must be a '#rrggbb' hex string"))
                elif op_type == "arc":
                    _check_keys(
                        op,
                        {
                            "type",
                            "cx",
                            "cy",
                            "r",
                            "start_angle",
                            "end_angle",
                            "color",
                            "width",
                            "opa",
                            "rounded",
                        },
                        op_path,
                        errors,
                    )
                    for fk in ("cx", "cy", "r", "start_angle", "end_angle"):
                        if type(op.get(fk)) is not int:
                            errors.append((f"{op_path}.{fk}", f"arc {fk} must be an integer"))
                    if not isinstance(op.get("color"), str) or not _COLOR_RE.fullmatch(
                        str(op.get("color"))
                    ):
                        errors.append((f"{op_path}.color", "color must be a '#rrggbb' hex string"))
                elif op_type == "text":
                    _check_keys(
                        op, {"type", "x", "y", "w", "h", "text", "color", "opa"}, op_path, errors
                    )
                    for fk in ("x", "y", "w", "h"):
                        if type(op.get(fk)) is not int:
                            errors.append((f"{op_path}.{fk}", f"text {fk} must be an integer"))
                    if not isinstance(op.get("text"), str):
                        errors.append((f"{op_path}.text", "text op requires a string 'text'"))
                    if not isinstance(op.get("color"), str) or not _COLOR_RE.fullmatch(
                        str(op.get("color"))
                    ):
                        errors.append((f"{op_path}.color", "color must be a '#rrggbb' hex string"))
                else:
                    errors.append(
                        (
                            f"{op_path}.type",
                            "canvas op type must be 'rect', 'line', 'arc', or 'text'",
                        )
                    )
        return errors

    if kind == "animimg":
        _check_keys(
            data, {"src", "src_reverse", "duration", "repeat_count", "auto_start"}, path, errors
        )
        for field in ("src", "src_reverse"):
            frames = data.get(field)
            if frames is None:
                if field == "src":
                    errors.append((f"{path}.src", "animimg requires a non-empty 'src' frame list"))
                continue
            if not isinstance(frames, list) or not frames:
                errors.append((f"{path}.{field}", f"{field} must be a non-empty list of '&symbol'"))
                continue
            for idx, frame in enumerate(frames):
                if (
                    not isinstance(frame, str)
                    or not frame.startswith("&")
                    or not _IDENT_RE.fullmatch(frame[1:])
                ):
                    errors.append(
                        (f"{path}.{field}[{idx}]", "frame must be an asset reference '&c_symbol'")
                    )
        dur = data.get("duration")
        if dur is not None and (type(dur) is not int or dur < 0):
            errors.append((f"{path}.duration", "duration must be a non-negative integer"))
        rep = data.get("repeat_count")
        if rep is not None and (type(rep) is not int or rep < 0):
            errors.append((f"{path}.repeat_count", "repeat_count must be a non-negative integer"))
        return errors

    if kind == "file_explorer":
        _check_keys(data, {"sort", "quick_access_path"}, path, errors)
        sort_val = data.get("sort")
        if sort_val is not None and (
            not isinstance(sort_val, str) or sort_val not in _FILE_EXPLORER_SORTS
        ):
            errors.append(
                (f"{path}.sort", f"expected one of {', '.join(sorted(_FILE_EXPLORER_SORTS))}")
            )
        qa = data.get("quick_access_path")
        if qa is not None:
            if not isinstance(qa, dict):
                errors.append((f"{path}.quick_access_path", "quick_access_path must be an object"))
            else:
                for dir_key, dir_path in sorted(qa.items()):
                    if dir_key not in _FILE_EXPLORER_DIRS:
                        errors.append(
                            (
                                f"{path}.quick_access_path.{dir_key}",
                                f"expected one of {', '.join(sorted(_FILE_EXPLORER_DIRS))}",
                            )
                        )
                    if not isinstance(dir_path, str) or not dir_path:
                        errors.append(
                            (
                                f"{path}.quick_access_path.{dir_key}",
                                "quick access path must be a non-empty string",
                            )
                        )
        return errors

    return errors


__all__ = [
    "WIDGETS_WITH_DATA",
    "_CANVAS_FORMATS",
    "_CHART_AXES",
    "_FILE_EXPLORER_DIRS",
    "_FILE_EXPLORER_SORTS",
    "_MENU_BACK_MODES",
    "_MENU_HEADER_MODES",
    "validate_widget_data",
]
