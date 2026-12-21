"""Shared Wave C animation property metadata and keyboard shortcut parsing.

Pure and I/O-free. Consumed by validation, schema generation, and both
LVGL v9.6.1 C and HTML5/CSS3 emitters.
"""

from __future__ import annotations

import re

ANIM_TRIGGERS: tuple[str, ...] = ("on_load", "on_hover", "on_click", "on_focus")

ANIM_TRIGGER_LVGL_EVENT: dict[str, str] = {
    "on_hover": "LV_EVENT_HOVER_OVER",
    "on_click": "LV_EVENT_CLICKED",
    "on_focus": "LV_EVENT_FOCUSED",
}

# Maps animation property name -> C exec callback body using `(obj, val)`.
ANIM_PROP_LVGL_EXEC: dict[str, str] = {
    "opa": "lv_obj_set_style_opa((lv_obj_t *)obj, (lv_opa_t)val, LV_PART_MAIN | LV_STATE_DEFAULT);",
    "translate_x": (
        "lv_obj_set_style_translate_x((lv_obj_t *)obj, val, LV_PART_MAIN | LV_STATE_DEFAULT);"
    ),
    "translate_y": (
        "lv_obj_set_style_translate_y((lv_obj_t *)obj, val, LV_PART_MAIN | LV_STATE_DEFAULT);"
    ),
    "x": "lv_obj_set_x((lv_obj_t *)obj, val);",
    "y": "lv_obj_set_y((lv_obj_t *)obj, val);",
    "width": "lv_obj_set_width((lv_obj_t *)obj, val);",
    "height": "lv_obj_set_height((lv_obj_t *)obj, val);",
    "transform_scale": (
        "lv_obj_set_style_transform_scale((lv_obj_t *)obj, val, LV_PART_MAIN | LV_STATE_DEFAULT);"
    ),
    "transform_rotation": (
        "lv_obj_set_style_transform_rotation((lv_obj_t *)obj, val, "
        "LV_PART_MAIN | LV_STATE_DEFAULT);"
    ),
}

ANIM_PROPS: tuple[str, ...] = tuple(ANIM_PROP_LVGL_EXEC)

_SPECIAL_KEYS: dict[str, str] = {
    "escape": "LV_KEY_ESC",
    "esc": "LV_KEY_ESC",
    "enter": "LV_KEY_ENTER",
    "return": "LV_KEY_ENTER",
    "tab": "LV_KEY_NEXT",
    "left": "LV_KEY_LEFT",
    "right": "LV_KEY_RIGHT",
    "up": "LV_KEY_UP",
    "down": "LV_KEY_DOWN",
    "backspace": "LV_KEY_BACKSPACE",
    "delete": "LV_KEY_DEL",
    "del": "LV_KEY_DEL",
    "home": "LV_KEY_HOME",
    "end": "LV_KEY_END",
}

_MOD_FLAGS = {
    "ctrl": 1,
    "control": 1,
    "shift": 2,
    "alt": 4,
}


def parse_shortcut(shortcut: str) -> tuple[int, str] | None:
    """Parse a shortcut string like ``'Ctrl+K'`` into ``(mod_mask, c_key_expr)``.

    Returns ``None`` for key names without a portable LVGL key constant
    (such as function keys ``F5``).
    """
    parts = [p.strip() for p in shortcut.split("+") if p.strip()]
    if not parts:
        return None
    mods = 0
    for mod in parts[:-1]:
        flag = _MOD_FLAGS.get(mod.lower())
        if flag is None:
            return None
        mods |= flag
    key_raw = parts[-1]
    special = _SPECIAL_KEYS.get(key_raw.lower())
    if special is not None:
        return mods, special
    if len(key_raw) == 1 and 32 <= ord(key_raw) <= 126:
        ch = key_raw.lower()
        if ch in {"'", "\\"}:
            return mods, f"'\\{ch}'"
        return mods, f"'{ch}'"
    return None


def css_anim_transform(prop: str, value: int) -> tuple[str, str]:
    """Return a CSS ``(property, value)`` pair for a keyframe step."""
    if prop == "opa":
        return "opacity", f"{max(0.0, min(1.0, value / 255.0)):.3f}".rstrip("0").rstrip(".") or "0"
    if prop == "translate_x":
        return "transform", f"translateX({value}px)"
    if prop == "translate_y":
        return "transform", f"translateY({value}px)"
    if prop == "transform_scale":
        return "transform", f"scale({value / 256.0:.3f})"
    if prop == "transform_rotation":
        return "transform", f"rotate({value / 10.0:.1f}deg)"
    if prop == "x":
        return "left", f"{value}px"
    if prop == "y":
        return "top", f"{value}px"
    if prop == "width":
        return "width", f"{value}px"
    if prop == "height":
        return "height", f"{value}px"
    return prop, str(value)


def is_translation_ref(text: object) -> str | None:
    """Return the translation key if ``text`` has the form ``'t:<key>'``."""
    if isinstance(text, str) and text.startswith("t:") and len(text) > 2:
        key = text[2:]
        if re.fullmatch(r"[A-Za-z0-9_.-]+", key):
            return key
    return None


__all__ = [
    "ANIM_PROPS",
    "ANIM_PROP_LVGL_EXEC",
    "ANIM_TRIGGERS",
    "ANIM_TRIGGER_LVGL_EVENT",
    "css_anim_transform",
    "is_translation_ref",
    "parse_shortcut",
]
