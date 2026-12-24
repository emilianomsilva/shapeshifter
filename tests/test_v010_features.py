"""Tests for v0.1.0 features: tokens, classes, fonts, icons, input, components, HTML."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from shapeshifter_py.diagnostics import Severity
from shapeshifter_py.emitters.html import emit_html
from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.icons import ICON_NAMES, ICON_SETS
from shapeshifter_py.parser import parse_data
from shapeshifter_py.pipeline import compile_json_text, validate_json_text
from shapeshifter_py.validation import validate_document

_LVGL_DIR = Path(__file__).resolve().parents[1] / "vendor" / "lvgl"


def test_tokens_style_classes_components_icons_fonts_multiscreen_and_focus() -> None:
    raw = {
        "version": "1.0.0",
        "icon_set": "rounded",
        "tokens": {
            "bg": "#111827",
            "fg": "#F9FAFB",
            "accent": "#38BDF8",
            "pad": 12,
        },
        "style_classes": {
            "card": {
                "main": {
                    "default": {
                        "bg_color": "$bg",
                        "pad_all": "$pad",
                        "radius": 8,
                        "text_color": "$fg",
                        "text_font": "md",
                    }
                }
            }
        },
        "components": {
            "IconBtn": {
                "params": ["label", "icon", "target"],
                "template": {
                    "kind": "button",
                    "size": {"width": "content", "height": 44},
                    "icon": "$icon",
                    "navigate_to": "$target",
                    "input": {
                        "focusable": True,
                        "accessible_label": "$label",
                        "shortcut": "Enter",
                    },
                    "children": [{"kind": "label", "properties": {"text": "$label"}}],
                },
            }
        },
        "screen": {
            "id": "home",
            "title": "Home",
            "width": 800,
            "height": 480,
            "background_color": "$bg",
            "root": {
                "id": "root",
                "kind": "obj",
                "classes": ["card"],
                "children": [
                    {
                        "id": "go_settings",
                        "component": "IconBtn",
                        "props": {
                            "label": "Settings",
                            "icon": "outline:settings",
                            "target": "settings",
                        },
                        "input": {"tab_index": 0},
                    },
                    {
                        "id": "solid_badge",
                        "kind": "obj",
                        "icon": "solid:home",
                        "icon_color": "$accent",
                    },
                    {
                        "id": "round_icon",
                        "kind": "obj",
                        "icon": "folder",
                    },
                ],
            },
        },
        "screens": [
            {
                "id": "settings",
                "title": "Settings",
                "background_color": "$bg",
                "root": {
                    "id": "s_root",
                    "kind": "obj",
                    "children": [
                        {
                            "id": "back_home",
                            "component": "IconBtn",
                            "props": {
                                "label": "Back",
                                "icon": "chevron_left",
                                "target": "home",
                            },
                        }
                    ],
                },
            }
        ],
    }
    text = json.dumps(raw)
    lvgl_res = compile_json_text(text, target="lvgl")
    assert lvgl_res.ok, lvgl_res.diagnostics
    files = {f.path: f.content for f in lvgl_res.files}
    assert set(files) == {"ui_lvgl.h", "ui_lvgl.c", "ui_icons.h", "ui_icons.c"}
    assert "ui_init_styles();" in files["ui_lvgl.c"]
    assert "static lv_style_t ui_style_card_main_default;" in files["ui_lvgl.c"]
    assert "void ui_apply_style_class(lv_obj_t *obj, const char *class_name);" in files["ui_lvgl.h"]
    assert (
        "void ui_remove_style_class(lv_obj_t *obj, const char *class_name);" in files["ui_lvgl.h"]
    )
    assert 'strcmp(class_name, "card") == 0' in files["ui_lvgl.c"]
    assert "LV_FONT_MONTSERRAT_16" in files["ui_lvgl.c"]
    assert "ui_get_focus_group_home" in files["ui_lvgl.h"]
    assert "ui_create_screen_settings" in files["ui_lvgl.h"]
    assert "ui_nav_to_settings" in files["ui_lvgl.c"]
    assert "ui_nav_to_home" in files["ui_lvgl.c"]
    assert "ui_icon_font_outline" in files["ui_icons.c"]
    assert "ui_icon_font_solid" in files["ui_icons.c"]
    assert "ui_icon_font_rounded" in files["ui_icons.c"]
    # accessible_label is exposed on the LVGL object name for runtime
    # accessibility metadata and hover tooltips.
    assert 'lv_obj_set_name_static(ui_go_settings, "Settings");' in files["ui_lvgl.c"]
    assert 'lv_obj_set_name_static(ui_back_home, "Back");' in files["ui_lvgl.c"]
    assert "#if !defined(LV_USE_OBJ_NAME) || !(LV_USE_OBJ_NAME)" in files["ui_lvgl.c"]

    html_res = compile_json_text(text, target="html")
    assert html_res.ok, html_res.diagnostics
    hfiles = {f.path: f.content for f in html_res.files}
    assert set(hfiles) == {"index.html", "styles.css"}
    assert "--tok-bg: #111827;" in hfiles["styles.css"]
    assert "ss-icon-outline" in hfiles["index.html"]
    assert "ss-icon-solid" in hfiles["index.html"]
    assert "ss-icon-rounded" in hfiles["index.html"]
    assert 'data-navigate-to="settings"' in hfiles["index.html"]
    assert 'aria-label="Settings"' in hfiles["index.html"]
    assert len(ICON_SETS) == 6
    assert len(ICON_NAMES) == 24


def test_token_component_and_icon_diagnostics() -> None:
    bad_tokens = parse_data(
        {
            "version": "1.0.0",
            "tokens": {"a": "$b", "b": "$a"},
            "screen": {
                "id": "s",
                "background_color": "$a",
                "root": {"kind": "obj", "styles": {"main": {"default": {"bg_color": "$missing"}}}},
            },
        }
    )
    assert not bad_tokens.ok
    codes = {d.code for d in bad_tokens.diagnostics}
    assert "token-cycle" in codes
    assert "unknown-token" in codes

    bad_comp = parse_data(
        {
            "version": "1.0.0",
            "components": {"Box": {"params": ["text"], "template": {"kind": "label"}}},
            "screen": {
                "id": "s",
                "root": {"component": "Box", "props": {"extra": 1}},
            },
        }
    )
    assert not bad_comp.ok
    comp_codes = {d.code for d in bad_comp.diagnostics}
    assert "unknown-component-prop" in comp_codes
    assert "missing-component-prop" in comp_codes

    bad_icon = validate_json_text(
        json.dumps(
            {
                "version": "1.0.0",
                "icon_set": "neon",
                "screen": {
                    "id": "s",
                    "root": {
                        "id": "r",
                        "kind": "obj",
                        "icon": "nope",
                        "classes": ["no_cls"],
                        "navigate_to": "no_screen",
                    },
                },
            }
        )
    )
    assert not bad_icon.ok
    icon_codes = {d.code for d in bad_icon.diagnostics}
    assert {
        "unknown-icon-set",
        "unknown-icon",
        "unknown-style-class",
        "unknown-screen-reference",
    } <= icon_codes


def test_accessibility_and_touch_profile_warnings() -> None:
    text = json.dumps(
        {
            "version": "1.0.0",
            "screen": {
                "id": "a11y",
                "root": {
                    "id": "r",
                    "kind": "obj",
                    "children": [
                        {
                            "id": "tiny_btn",
                            "kind": "button",
                            "size": {"width": 24, "height": 24},
                            "icon": "plus",
                            "styles": {
                                "main": {
                                    "default": {
                                        "bg_color": "#777777",
                                        "text_color": "#888888",
                                    }
                                }
                            },
                        }
                    ],
                },
            },
        }
    )
    desktop = validate_json_text(text, profile="desktop")
    assert desktop.ok
    d_codes = {d.code for d in desktop.diagnostics if d.severity is Severity.WARNING}
    assert "missing-accessible-label" in d_codes
    assert "low-contrast" in d_codes
    assert "small-touch-target" not in d_codes

    touch = validate_json_text(text, profile="touch")
    assert touch.ok
    t_codes = {d.code for d in touch.diagnostics if d.severity is Severity.WARNING}
    assert "small-touch-target" in t_codes


def test_html_emitter_is_deterministic_and_pure() -> None:
    parsed = parse_data(
        {
            "version": "1.0.0",
            "screen": {
                "id": "h",
                "root": {"id": "r", "kind": "label", "properties": {"text": "<b>hi</b>"}},
            },
        }
    )
    assert parsed.document is not None
    assert validate_document(parsed.document) == ()
    a = emit_html(parsed.document)
    b = emit_html(parsed.document)
    assert a.ok and a.files == b.files
    assert "&lt;b&gt;hi&lt;/b&gt;" in a.files[0].content


@pytest.mark.skipif(shutil.which("gcc") is None, reason="gcc not available")
def test_v010_lvgl_output_compiles_cleanly_with_zero_warnings(tmp_path: Path) -> None:
    parsed = parse_data(
        {
            "version": "1.0.0",
            "tokens": {"bg": "#111827", "fg": "#F8FAFC"},
            "style_classes": {
                "panel": {
                    "main": {
                        "default": {
                            "bg_color": "$bg",
                            "text_color": "$fg",
                            "text_font": "md",
                            "pad_all": 8,
                        }
                    }
                }
            },
            "screen": {
                "id": "main",
                "background_color": "$bg",
                "root": {
                    "id": "root",
                    "kind": "obj",
                    "classes": ["panel"],
                    "children": [
                        {
                            "id": "btn",
                            "kind": "button",
                            "icon": "outline:home",
                            "navigate_to": "second",
                            "input": {"focusable": True, "tab_index": 0},
                        },
                        {
                            "id": "lbl",
                            "kind": "label",
                            "properties": {"text": "Custom font"},
                            "styles": {"main": {"default": {"text_font": "&custom_font"}}},
                        },
                    ],
                },
            },
            "screens": [
                {
                    "id": "second",
                    "root": {
                        "id": "s_root",
                        "kind": "obj",
                        "icon": "solid:check",
                    },
                }
            ],
        }
    )
    assert parsed.ok and parsed.document is not None
    res = emit_lvgl(parsed.document)
    assert res.ok, res.diagnostics
    for f in res.files:
        (tmp_path / f.path).write_text(f.content, encoding="utf-8")

    conf = (_LVGL_DIR / "lv_conf_template.h").read_text(encoding="utf-8")
    conf = conf.replace('#if 0 /* Set this to "1" to enable content */', "#if 1", 1)
    conf = conf.replace('#if 0 /*Set it to "1" to enable content*/', "#if 1", 1)
    conf = re.sub(r"(#define\s+LV_FONT_MONTSERRAT_16\s+)0\b", r"\g<1>1", conf)
    (tmp_path / "lv_conf.h").write_text(conf, encoding="utf-8")

    for src in [f.path for f in res.files if f.path.endswith(".c")]:
        proc = subprocess.run(
            [
                "gcc",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-DLV_CONF_INCLUDE_SIMPLE",
                f"-I{tmp_path}",
                f"-I{_LVGL_DIR}",
                "-c",
                str(tmp_path / src),
                "-o",
                str(tmp_path / f"{src}.o"),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        assert proc.returncode == 0, f"gcc -Werror failed on {src}:\n{proc.stderr}"
