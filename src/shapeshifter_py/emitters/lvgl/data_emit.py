"""LVGL v9.6.1 C emission helpers for Wave B composite widget ``data`` payloads."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

from shapeshifter_py.catalog import ENUMS
from shapeshifter_py.ir.models import UiNode
from shapeshifter_py.widgets_data import (
    _CANVAS_FORMATS,
    _CHART_AXES,
    _FILE_EXPLORER_DIRS,
    _FILE_EXPLORER_SORTS,
    _MENU_BACK_MODES,
    _MENU_HEADER_MODES,
)


def _format_ctrl_cell(cell: Any) -> str:
    if type(cell) is int:
        return str(cell)
    mapping = ENUMS["lv_buttonmatrix_ctrl_t"]["values"]
    if isinstance(cell, str):
        return str(mapping[cell])
    if isinstance(cell, list) and cell:
        parts = [str(mapping[item]) for item in cell]
        return parts[0] if len(parts) == 1 else "(" + " | ".join(parts) + ")"
    return "0"


def emit_lvgl_widget_data(
    node: UiNode,
    var: str,
    prefix: str,
    *,
    data_decls: list[str],
    style_decls: list[str],
    style_inits: list[str],
    body_lines: list[str],
    handlers: set[str],
    escape_str: Callable[[str], str],
    format_color: Callable[[str], str],
    format_font: Callable[[Any], str],
    asset_symbols: set[str] | None = None,
    extra_externs: set[str] | None = None,
    guards: dict[str, str] | None = None,
    slot_vars: dict[str, str] | None = None,
) -> None:
    """Emit static data arrays and builder calls for ``node.data``."""
    data = node.data
    if not data:
        return
    kind = node.kind
    sym_prefix = f"ui_{prefix}{node.id}"

    if kind == "chart":
        series = data["series"]
        assert isinstance(series, list)
        max_len = max(len(s["values"]) for s in series if isinstance(s, dict))  # type: ignore[arg-type]
        body_lines.append(f"    lv_chart_set_point_count({var}, {max_len});")
        for idx, ser in enumerate(series):
            assert isinstance(ser, dict)
            arr_name = f"{sym_prefix}_ser_{idx}_y"
            vals = ser["values"]
            assert isinstance(vals, list)
            vals_str = ", ".join(str(int(v)) for v in vals if type(v) is int)
            data_decls.append(f"static int32_t {arr_name}[] = {{{vals_str}}};")
            color_expr = format_color(str(ser["color"]))
            axis_const = _CHART_AXES[str(ser.get("axis", "primary_y"))]
            ser_var = f"{var}_ser_{idx}"
            body_lines.append(
                f"    lv_chart_series_t *{ser_var} = "
                f"lv_chart_add_series({var}, {color_expr}, {axis_const});"
            )
            body_lines.append(f"    lv_chart_set_series_ext_y_array({var}, {ser_var}, {arr_name});")
            x_vals = ser.get("x_values")
            if isinstance(x_vals, list) and x_vals:
                x_arr_name = f"{sym_prefix}_ser_{idx}_x"
                x_vals_str = ", ".join(str(int(v)) for v in x_vals if type(v) is int)
                data_decls.append(f"static int32_t {x_arr_name}[] = {{{x_vals_str}}};")
                body_lines.append(
                    f"    lv_chart_set_series_ext_x_array({var}, {ser_var}, {x_arr_name});"
                )
            xsp = ser.get("x_start_point")
            if type(xsp) is int:
                body_lines.append(f"    lv_chart_set_x_start_point({var}, {ser_var}, {xsp});")
        cursors = data.get("cursors")
        if isinstance(cursors, list):
            for c_idx, cur in enumerate(cursors):
                assert isinstance(cur, dict)
                c_color = format_color(str(cur["color"]))
                c_dir = ENUMS["lv_dir_t"]["values"][str(cur.get("dir", "all"))]
                c_var = f"{var}_cur_{c_idx}"
                body_lines.append(
                    f"    lv_chart_cursor_t *{c_var} = "
                    f"lv_chart_add_cursor({var}, {c_color}, {c_dir});"
                )
                if "series" in cur and "point" in cur:
                    s_idx = int(cur["series"])  # type: ignore[arg-type]
                    p_idx = int(cur["point"])  # type: ignore[arg-type]
                    body_lines.append(
                        f"    lv_chart_set_cursor_point("
                        f"{var}, {c_var}, {var}_ser_{s_idx}, {p_idx});"
                    )
                elif "x" in cur and "y" in cur:
                    px = int(cur["x"])  # type: ignore[arg-type]
                    py = int(cur["y"])  # type: ignore[arg-type]
                    body_lines.append(
                        f"    {{ lv_point_t pt = {{{px}, {py}}}; "
                        f"lv_chart_set_cursor_pos({var}, {c_var}, &pt); }}"
                    )
        return

    if kind == "line":
        pts = data["points"]
        assert isinstance(pts, list)
        arr_name = f"{sym_prefix}_pts"
        pt_items = [f"{{{pt[0]}, {pt[1]}}}" for pt in pts if isinstance(pt, list) and len(pt) == 2]
        data_decls.append(
            f"static const lv_point_precise_t {arr_name}[] = {{{', '.join(pt_items)}}};"
        )
        body_lines.append(f"    lv_line_set_points({var}, {arr_name}, {len(pt_items)});")
        return

    if kind in {"buttonmatrix", "keyboard"}:
        raw_map = data["map"]
        assert isinstance(raw_map, list)
        flat_map: list[str] = []
        for r_idx, row in enumerate(raw_map):
            assert isinstance(row, list)
            for label in row:
                flat_map.append(escape_str(str(label)))
            if r_idx < len(raw_map) - 1:
                flat_map.append('"\\n"')
        flat_map.append('""')
        map_name = f"{sym_prefix}_map"
        data_decls.append(f"static const char * const {map_name}[] = {{{', '.join(flat_map)}}};")

        ctrl_name = "NULL"
        raw_ctrl = data.get("ctrl_map")
        if isinstance(raw_ctrl, list):
            flat_ctrl: list[str] = []
            for crow in raw_ctrl:
                assert isinstance(crow, list)
                for cell in crow:
                    flat_ctrl.append(_format_ctrl_cell(cell))
            ctrl_name = f"{sym_prefix}_ctrl"
            data_decls.append(
                f"static const lv_buttonmatrix_ctrl_t {ctrl_name}[] = {{{', '.join(flat_ctrl)}}};"
            )

        if kind == "buttonmatrix":
            body_lines.append(f"    lv_buttonmatrix_set_map({var}, {map_name});")
            if ctrl_name != "NULL":
                body_lines.append(f"    lv_buttonmatrix_set_ctrl_map({var}, {ctrl_name});")
        else:
            mode_key = str(data.get("mode", "text_lower"))
            mode_const = ENUMS["lv_keyboard_mode_t"]["values"][mode_key]
            body_lines.append(
                f"    lv_keyboard_set_map({var}, {mode_const}, {map_name}, {ctrl_name});"
            )
        return

    if kind == "scale":
        text_src = data.get("text_src")
        if isinstance(text_src, list):
            txt_name = f"{sym_prefix}_txt"
            items = [*(escape_str(str(t)) for t in text_src), "NULL"]
            data_decls.append(f"static const char *{txt_name}[] = {{{', '.join(items)}}};")
            body_lines.append(f"    lv_scale_set_text_src({var}, {txt_name});")
        sections = data.get("sections")
        if isinstance(sections, list):
            for idx, sec in enumerate(sections):
                assert isinstance(sec, dict)
                sec_var = f"{var}_sec_{idx}"
                lo = int(sec["min"])  # type: ignore[arg-type]
                hi = int(sec["max"])  # type: ignore[arg-type]
                body_lines.append(
                    f"    lv_scale_section_t *{sec_var} = lv_scale_add_section({var});"
                )
                body_lines.append(f"    lv_scale_set_section_range({var}, {sec_var}, {lo}, {hi});")
                if "color" in sec or "width" in sec:
                    svar = f"{sym_prefix}_sec_{idx}_style"
                    style_decls.append(f"static lv_style_t {svar};")
                    style_inits.append(f"    lv_style_init(&{svar});")
                    if "color" in sec:
                        col = format_color(str(sec["color"]))
                        style_inits.append(f"    lv_style_set_arc_color(&{svar}, {col});")
                        style_inits.append(f"    lv_style_set_line_color(&{svar}, {col});")
                    if "width" in sec:
                        style_inits.append(
                            f"    lv_style_set_arc_width(&{svar}, {int(sec['width'])});"  # type: ignore[arg-type]
                        )
                        style_inits.append(
                            f"    lv_style_set_line_width(&{svar}, {int(sec['width'])});"  # type: ignore[arg-type]
                        )
                    body_lines.append(
                        f"    lv_scale_set_section_style_main({var}, {sec_var}, &{svar});"
                    )
                    body_lines.append(
                        f"    lv_scale_set_section_style_indicator({var}, {sec_var}, &{svar});"
                    )
                    body_lines.append(
                        f"    lv_scale_set_section_style_items({var}, {sec_var}, &{svar});"
                    )
        return

    if kind == "spangroup":
        spans = data["spans"]
        assert isinstance(spans, list)
        for idx, span in enumerate(spans):
            assert isinstance(span, dict)
            svar = f"{var}_span_{idx}"
            body_lines.append(f"    lv_span_t *{svar} = lv_spangroup_add_span({var});")
            body_lines.append(f"    lv_span_set_text({svar}, {escape_str(str(span['text']))});")
            if "color" in span:
                body_lines.append(
                    f"    lv_style_set_text_color(lv_span_get_style({svar}), "
                    f"{format_color(str(span['color']))});"
                )
            if "font" in span:
                font_expr = format_font(span["font"])
                body_lines.append(
                    f"    lv_style_set_text_font(lv_span_get_style({svar}), {font_expr});"
                )
        return

    if kind == "calendar":
        day_names = data.get("day_names")
        if isinstance(day_names, list):
            arr_name = f"{sym_prefix}_days"
            items_days = ", ".join(escape_str(str(d)) for d in day_names)
            data_decls.append(f"static const char *{arr_name}[7] = {{{items_days}}};")
            body_lines.append(f"    lv_calendar_set_day_names({var}, {arr_name});")
        hl = data.get("highlighted_dates")
        if isinstance(hl, list) and hl:
            hl_name = f"{sym_prefix}_hl"
            items_hl = ", ".join(
                f"{{{int(e['year'])}, {int(e['month'])}, {int(e['day'])}}}"  # type: ignore[arg-type]
                for e in hl
                if isinstance(e, dict)
            )
            data_decls.append(f"static lv_calendar_date_t {hl_name}[] = {{{items_hl}}};")
            body_lines.append(
                f"    lv_calendar_set_highlighted_dates({var}, {hl_name}, {len(hl)});"
            )
        return

    if kind == "list":
        items_list = data["items"]
        assert isinstance(items_list, list)
        for idx, item in enumerate(items_list):
            assert isinstance(item, dict)
            ikind = str(item.get("kind", "button"))
            text_lit = escape_str(str(item["text"]))
            if ikind == "text":
                body_lines.append(f"    lv_list_add_text({var}, {text_lit});")
            else:
                ev = item.get("event")
                if isinstance(ev, str):
                    handlers.add(ev)
                    ivar = f"{var}_item_{idx}"
                    body_lines.append(
                        f"    lv_obj_t *{ivar} = lv_list_add_button({var}, NULL, {text_lit});"
                    )
                    body_lines.append(
                        f"    lv_obj_add_event_cb({ivar}, {ev}, LV_EVENT_CLICKED, NULL);"
                    )
                else:
                    body_lines.append(f"    lv_list_add_button({var}, NULL, {text_lit});")
        return

    if kind == "menu":
        mh = data.get("mode_header")
        if isinstance(mh, str):
            body_lines.append(f"    lv_menu_set_mode_header({var}, {_MENU_HEADER_MODES[mh]});")
        mb = data.get("mode_root_back_button")
        if isinstance(mb, str):
            body_lines.append(
                f"    lv_menu_set_mode_root_back_button({var}, {_MENU_BACK_MODES[mb]});"
            )
        pages = data["pages"]
        assert isinstance(pages, list)
        page_vars: dict[str, str] = {}
        for page in pages:
            assert isinstance(page, dict)
            pid = str(page["id"])
            pvar = f"{var}_page_{pid}"
            page_vars[pid] = pvar
            title_val = page.get("title")
            title_expr = escape_str(str(title_val)) if isinstance(title_val, str) else "NULL"
            body_lines.append(f"    lv_obj_t *{pvar} = lv_menu_page_create({var}, {title_expr});")
        for page in pages:
            assert isinstance(page, dict)
            pvar = page_vars[str(page["id"])]
            page_items = page.get("items", [])
            assert isinstance(page_items, list)
            for j, item in enumerate(page_items):
                assert isinstance(item, dict)
                cvar = f"{pvar}_item_{j}"
                lvar = f"{pvar}_lbl_{j}"
                body_lines.append(f"    lv_obj_t *{cvar} = lv_menu_cont_create({pvar});")
                body_lines.append(f"    lv_obj_t *{lvar} = lv_label_create({cvar});")
                body_lines.append(
                    f"    lv_label_set_text({lvar}, {escape_str(str(item['text']))});"
                )
                lp = item.get("link_page")
                if isinstance(lp, str):
                    body_lines.append(
                        f"    lv_menu_set_load_page_event({var}, {cvar}, {page_vars[lp]});"
                    )
                ev = item.get("event")
                if isinstance(ev, str):
                    handlers.add(ev)
                    body_lines.append(
                        f"    lv_obj_add_event_cb({cvar}, {ev}, LV_EVENT_CLICKED, NULL);"
                    )
        first_page = pages[0]
        assert isinstance(first_page, dict)
        first_pid = str(first_page["id"])
        body_lines.append(f"    lv_menu_set_page({var}, {page_vars[first_pid]});")
        return

    if kind == "dropdown":
        sym = data.get("symbol")
        sym_expr = "NULL" if sym is None else escape_str(str(sym))
        body_lines.append(f"    lv_dropdown_set_symbol({var}, {sym_expr});")
        return

    if kind == "canvas":
        cw = int(data["width"])  # type: ignore[arg-type]
        ch = int(data["height"])  # type: ignore[arg-type]
        cf = _CANVAS_FORMATS[str(data.get("format", "argb8888"))]
        buf_name = f"{sym_prefix}_draw_buf"
        data_decls.append(f"LV_DRAW_BUF_DEFINE_STATIC({buf_name}, {cw}, {ch}, {cf});")
        body_lines.append(f"    LV_DRAW_BUF_INIT_STATIC({buf_name});")
        body_lines.append(f"    lv_canvas_set_draw_buf({var}, &{buf_name});")
        fill = data.get("fill")
        if isinstance(fill, dict):
            fc = format_color(str(fill["color"]))
            fopa = int(fill.get("opa", 255))  # type: ignore[arg-type]
            body_lines.append(f"    lv_canvas_fill_bg({var}, {fc}, {fopa});")
        palette = data.get("palette")
        if isinstance(palette, list):
            for entry in palette:
                assert isinstance(entry, dict)
                pidx = int(entry["index"])  # type: ignore[arg-type]
                pcol = str(entry["color"])
                pr = int(pcol[1:3], 16)
                pg = int(pcol[3:5], 16)
                pb = int(pcol[5:7], 16)
                pa = int(entry.get("opa", 255))  # type: ignore[arg-type]
                body_lines.append(
                    f"    lv_canvas_set_palette({var}, {pidx}U, "
                    f"lv_color32_make({pr}, {pg}, {pb}, {pa}));"
                )
        ops = data.get("ops", [])
        if isinstance(ops, list) and ops:
            layer_var = f"{var}_layer"
            body_lines.append(f"    lv_layer_t {layer_var};")
            body_lines.append(f"    lv_canvas_init_layer({var}, &{layer_var});")
            for idx, op in enumerate(ops):
                assert isinstance(op, dict)
                ot = str(op["type"])
                if ot == "rect":
                    x = int(op["x"])  # type: ignore[arg-type]
                    y = int(op["y"])  # type: ignore[arg-type]
                    w = int(op["w"])  # type: ignore[arg-type]
                    h = int(op["h"])  # type: ignore[arg-type]
                    dsc = f"r_{idx}"
                    body_lines.extend(
                        [
                            f"    {{ lv_draw_rect_dsc_t {dsc};",
                            f"      lv_draw_rect_dsc_init(&{dsc});",
                            f"      {dsc}.bg_color = {format_color(str(op['bg_color']))};",
                            f"      {dsc}.bg_opa = {int(op.get('opa', 255))};",  # type: ignore[arg-type]
                            f"      {dsc}.radius = {int(op.get('radius', 0))};",  # type: ignore[arg-type]
                        ]
                    )
                    if "border_color" in op:
                        body_lines.append(
                            f"      {dsc}.border_color = {format_color(str(op['border_color']))};"
                        )
                        body_lines.append(
                            f"      {dsc}.border_width = {int(op.get('border_width', 1))};"  # type: ignore[arg-type]
                        )
                        body_lines.append(f"      {dsc}.border_opa = 255;")
                    body_lines.append(
                        f"      lv_area_t area = {{{x}, {y}, {x + w - 1}, {y + h - 1}}};"
                    )
                    body_lines.append(f"      lv_draw_rect(&{layer_var}, &{dsc}, &area); }}")
                elif ot == "line":
                    dsc = f"l_{idx}"
                    body_lines.extend(
                        [
                            f"    {{ lv_draw_line_dsc_t {dsc};",
                            f"      lv_draw_line_dsc_init(&{dsc});",
                            f"      {dsc}.p1.x = {int(op['x1'])}; {dsc}.p1.y = {int(op['y1'])};",  # type: ignore[arg-type]
                            f"      {dsc}.p2.x = {int(op['x2'])}; {dsc}.p2.y = {int(op['y2'])};",  # type: ignore[arg-type]
                            f"      {dsc}.color = {format_color(str(op['color']))};",
                            f"      {dsc}.width = {int(op.get('width', 1))};",  # type: ignore[arg-type]
                            f"      {dsc}.opa = {int(op.get('opa', 255))};",  # type: ignore[arg-type]
                            f"      lv_draw_line(&{layer_var}, &{dsc}); }}",
                        ]
                    )
                elif ot == "arc":
                    dsc = f"a_{idx}"
                    rounded = 1 if op.get("rounded") else 0
                    body_lines.extend(
                        [
                            f"    {{ lv_draw_arc_dsc_t {dsc};",
                            f"      lv_draw_arc_dsc_init(&{dsc});",
                            f"      {dsc}.center.x = {int(op['cx'])};",  # type: ignore[arg-type]
                            f"      {dsc}.center.y = {int(op['cy'])};",  # type: ignore[arg-type]
                            f"      {dsc}.radius = (uint16_t){int(op['r'])};",  # type: ignore[arg-type]
                            f"      {dsc}.start_angle = {int(op['start_angle'])};",  # type: ignore[arg-type]
                            f"      {dsc}.end_angle = {int(op['end_angle'])};",  # type: ignore[arg-type]
                            f"      {dsc}.color = {format_color(str(op['color']))};",
                            f"      {dsc}.width = {int(op.get('width', 2))};",  # type: ignore[arg-type]
                            f"      {dsc}.opa = {int(op.get('opa', 255))};",  # type: ignore[arg-type]
                            f"      {dsc}.rounded = {rounded};",
                            f"      lv_draw_arc(&{layer_var}, &{dsc}); }}",
                        ]
                    )
                elif ot == "text":
                    x = int(op["x"])  # type: ignore[arg-type]
                    y = int(op["y"])  # type: ignore[arg-type]
                    w = int(op["w"])  # type: ignore[arg-type]
                    h = int(op["h"])  # type: ignore[arg-type]
                    dsc = f"t_{idx}"
                    body_lines.extend(
                        [
                            f"    {{ lv_draw_label_dsc_t {dsc};",
                            f"      lv_draw_label_dsc_init(&{dsc});",
                            f"      {dsc}.text = {escape_str(str(op['text']))};",
                            f"      {dsc}.color = {format_color(str(op['color']))};",
                            f"      {dsc}.opa = {int(op.get('opa', 255))};",  # type: ignore[arg-type]
                            f"      lv_area_t area = {{{x}, {y}, {x + w - 1}, {y + h - 1}}};",
                            f"      lv_draw_label(&{layer_var}, &{dsc}, &area); }}",
                        ]
                    )
            body_lines.append(f"    lv_canvas_finish_layer({var}, &{layer_var});")
        return

    if kind == "animimg":
        frames = data["src"]
        assert isinstance(frames, list)
        frame_refs: list[str] = []
        for frame in frames:
            sym = str(frame)[1:]
            if asset_symbols is not None:
                asset_symbols.add(sym)
            frame_refs.append(f"&{sym}")
        arr_name = f"{sym_prefix}_frames"
        data_decls.append(f"static const void *{arr_name}[] = {{{', '.join(frame_refs)}}};")
        body_lines.append(f"    lv_animimg_set_src({var}, {arr_name}, {len(frame_refs)});")
        rev_frames = data.get("src_reverse")
        if isinstance(rev_frames, list) and rev_frames:
            rev_refs: list[str] = []
            for frame in rev_frames:
                sym = str(frame)[1:]
                if asset_symbols is not None:
                    asset_symbols.add(sym)
                rev_refs.append(f"&{sym}")
            rev_name = f"{sym_prefix}_frames_rev"
            data_decls.append(f"static const void *{rev_name}[] = {{{', '.join(rev_refs)}}};")
            body_lines.append(
                f"    lv_animimg_set_src_reverse({var}, {rev_name}, {len(rev_refs)});"
            )
        dur = data.get("duration")
        if type(dur) is int:
            body_lines.append(f"    lv_animimg_set_duration({var}, {dur}U);")
        rep = data.get("repeat_count")
        if type(rep) is int:
            rep_expr = "LV_ANIM_REPEAT_INFINITE" if rep == 0 else f"{rep}U"
            body_lines.append(f"    lv_animimg_set_repeat_count({var}, {rep_expr});")
        if data.get("auto_start", True):
            body_lines.append(f"    lv_animimg_start({var});")
        return

    if kind == "file_explorer":
        sort_val = data.get("sort")
        if isinstance(sort_val, str):
            body_lines.append(
                f"    lv_file_explorer_set_sort({var}, {_FILE_EXPLORER_SORTS[sort_val]});"
            )
        qa = data.get("quick_access_path")
        if isinstance(qa, dict) and qa:
            body_lines.append("#if LV_FILE_EXPLORER_QUICK_ACCESS")
            for dir_key in sorted(qa):
                dconst = _FILE_EXPLORER_DIRS[dir_key]
                body_lines.append(
                    f"    lv_file_explorer_set_quick_access_path("
                    f"{var}, {dconst}, {escape_str(str(qa[dir_key]))});"
                )
            body_lines.append("#endif")
        return

    if kind == "ime_pinyin":
        dict_ref = data.get("dict")
        if isinstance(dict_ref, str) and dict_ref.startswith("&"):
            sym = dict_ref[1:]
            if extra_externs is not None:
                extra_externs.add(f"extern lv_pinyin_dict_t {sym};")
            body_lines.append(f"    lv_ime_pinyin_set_dict({var}, &{sym});")
        return

    if kind == "lottie":
        lw = int(data["width"])  # type: ignore[arg-type]
        lh = int(data["height"])  # type: ignore[arg-type]
        buf_name = f"{sym_prefix}_draw_buf"
        data_decls.append(
            f"LV_DRAW_BUF_DEFINE_STATIC({buf_name}, {lw}, {lh}, LV_COLOR_FORMAT_ARGB8888);"
        )
        body_lines.append(f"    LV_DRAW_BUF_INIT_STATIC({buf_name});")
        body_lines.append(f"    lv_lottie_set_draw_buf({var}, &{buf_name});")
        src_data = data.get("src_data")
        src_file = data.get("src_file")
        if isinstance(src_data, str) and src_data.startswith("&"):
            sym = src_data[1:]
            if extra_externs is not None:
                extra_externs.add(f"extern const uint8_t {sym}[];")
                extra_externs.add(f"extern const size_t {sym}_size;")
            body_lines.append(f"    lv_lottie_set_src_data({var}, {sym}, {sym}_size);")
        elif isinstance(src_file, str):
            body_lines.append(f"    lv_lottie_set_src_file({var}, {escape_str(src_file)});")
        return

    if kind == "tabview":
        tabs = data["tabs"]
        assert isinstance(tabs, list)
        for idx, tab in enumerate(tabs):
            assert isinstance(tab, dict)
            tag = tab.get("translation_tag")
            if isinstance(tag, str):
                if guards is not None:
                    guards.setdefault(
                        "LV_USE_TRANSLATION",
                        "tabview translation_tag requires LV_USE_TRANSLATION",
                    )
                tvar = f"{var}_tab_{idx}"
                body_lines.append(
                    f"    lv_obj_t *{tvar} = "
                    f"lv_tabview_set_tab_translation_tag({var}, {escape_str(tag)});"
                )
            else:
                tname = str(tab["name"])
                tvar = f"{var}_tab_{idx}"
                body_lines.append(
                    f"    lv_obj_t *{tvar} = lv_tabview_add_tab({var}, {escape_str(tname)});"
                )
            ev = tab.get("event")
            if isinstance(ev, str):
                handlers.add(ev)
                body_lines.append(f"    lv_obj_add_event_cb({tvar}, {ev}, LV_EVENT_CLICKED, NULL);")
            else:
                body_lines.append(f"    (void){tvar};")
            tid = tab.get("id")
            if slot_vars is not None and isinstance(tid, str):
                slot_vars[tid] = tvar
        active = data.get("active")
        if type(active) is int:
            body_lines.append(f"    lv_tabview_set_active({var}, {active}U, LV_ANIM_OFF);")
        return

    if kind == "tileview":
        tiles = data["tiles"]
        assert isinstance(tiles, list)
        dir_map = ENUMS["lv_dir_t"]["values"]
        for idx, tile in enumerate(tiles):
            assert isinstance(tile, dict)
            t_col = int(tile["col"])  # type: ignore[arg-type]
            t_row = int(tile["row"])  # type: ignore[arg-type]
            tdir = tile.get("dir", "all")
            if isinstance(tdir, list):
                dir_expr = " | ".join(str(dir_map[str(item)]) for item in tdir)
            else:
                dir_expr = str(dir_map[str(tdir)])
            tvar = f"{var}_tile_{idx}"
            body_lines.append(
                f"    lv_obj_t *{tvar} = "
                f"lv_tileview_add_tile({var}, {t_col}U, {t_row}U, {dir_expr});"
            )
            body_lines.append(f"    (void){tvar};")
            tid = tile.get("id")
            if slot_vars is not None and isinstance(tid, str):
                slot_vars[tid] = tvar
        active = data.get("active")
        if isinstance(active, dict):
            acol = int(active["col"])  # type: ignore[arg-type]
            arow = int(active["row"])  # type: ignore[arg-type]
            body_lines.append(
                f"    lv_tileview_set_tile_by_index({var}, {acol}U, {arow}U, LV_ANIM_OFF);"
            )
        return

    if kind == "msgbox":
        title = data.get("title")
        if isinstance(title, str):
            body_lines.append(f"    lv_msgbox_add_title({var}, {escape_str(title)});")
        text = data.get("text")
        if isinstance(text, str):
            body_lines.append(f"    lv_msgbox_add_text({var}, {escape_str(text)});")
        if data.get("close_button"):
            body_lines.append(f"    lv_msgbox_add_close_button({var});")
        header_btns = data.get("header_buttons")
        if isinstance(header_btns, list):
            for idx, btn in enumerate(header_btns):
                assert isinstance(btn, dict)
                icon = btn.get("icon")
                if isinstance(icon, str) and icon.startswith("&"):
                    sym = icon[1:]
                    if asset_symbols is not None:
                        asset_symbols.add(sym)
                    icon_expr = f"&{sym}"
                else:
                    icon_expr = "NULL"
                ev = btn.get("event")
                if isinstance(ev, str):
                    handlers.add(ev)
                    hvar = f"{var}_hdr_btn_{idx}"
                    body_lines.append(
                        f"    lv_obj_t *{hvar} = lv_msgbox_add_header_button({var}, {icon_expr});"
                    )
                    body_lines.append(
                        f"    lv_obj_add_event_cb({hvar}, {ev}, LV_EVENT_CLICKED, NULL);"
                    )
                else:
                    body_lines.append(f"    lv_msgbox_add_header_button({var}, {icon_expr});")
        footer_btns = data.get("footer_buttons")
        if isinstance(footer_btns, list):
            for idx, btn in enumerate(footer_btns):
                assert isinstance(btn, dict)
                btext = escape_str(str(btn["text"]))
                ev = btn.get("event")
                if isinstance(ev, str):
                    handlers.add(ev)
                    fvar = f"{var}_ftr_btn_{idx}"
                    body_lines.append(
                        f"    lv_obj_t *{fvar} = lv_msgbox_add_footer_button({var}, {btext});"
                    )
                    body_lines.append(
                        f"    lv_obj_add_event_cb({fvar}, {ev}, LV_EVENT_CLICKED, NULL);"
                    )
                else:
                    body_lines.append(f"    lv_msgbox_add_footer_button({var}, {btext});")
        return

    if kind == "win":
        title = data.get("title")
        if isinstance(title, str):
            body_lines.append(f"    lv_win_add_title({var}, {escape_str(title)});")
        buttons = data.get("buttons")
        if isinstance(buttons, list):
            for idx, btn in enumerate(buttons):
                assert isinstance(btn, dict)
                icon = btn.get("icon")
                if isinstance(icon, str) and icon.startswith("&"):
                    sym = icon[1:]
                    if asset_symbols is not None:
                        asset_symbols.add(sym)
                    icon_expr = f"&{sym}"
                else:
                    icon_expr = "NULL"
                bw = int(btn.get("width", 40))  # type: ignore[arg-type]
                ev = btn.get("event")
                if isinstance(ev, str):
                    handlers.add(ev)
                    wvar = f"{var}_win_btn_{idx}"
                    body_lines.append(
                        f"    lv_obj_t *{wvar} = lv_win_add_button({var}, {icon_expr}, {bw});"
                    )
                    body_lines.append(
                        f"    lv_obj_add_event_cb({wvar}, {ev}, LV_EVENT_CLICKED, NULL);"
                    )
                else:
                    body_lines.append(f"    lv_win_add_button({var}, {icon_expr}, {bw});")
        return

    if kind == "gltf":
        env = data.get("environment")
        if isinstance(env, str) and env.startswith("&"):
            sym = env[1:]
            if extra_externs is not None:
                extra_externs.add(f"extern lv_gltf_environment_t {sym};")
            body_lines.append(f"    lv_gltf_set_environment({var}, &{sym});")
        return

    if kind == "table":
        cud = data.get("cell_user_data")
        if isinstance(cud, list):
            for entry in cud:
                assert isinstance(entry, dict)
                row_i = int(entry["row"])  # type: ignore[arg-type]
                col_i = int(entry["col"])  # type: ignore[arg-type]
                sym = str(entry["symbol"])[1:]
                if extra_externs is not None:
                    extra_externs.add(f"extern void *{sym};")
                body_lines.append(
                    f"    lv_table_set_cell_user_data({var}, {row_i}U, {col_i}U, {sym});"
                )
        return


__all__ = ["emit_lvgl_widget_data"]
