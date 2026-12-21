"""Bundled agent/reference resources (``llms.txt``, JSON Schema, starter template)."""

from __future__ import annotations

from importlib import resources
from pathlib import Path
from typing import Any

_REPO_ROOT = Path(__file__).resolve().parents[2]
_FALLBACK_PATHS: dict[str, Path] = {
    "llms.txt": _REPO_ROOT / "llms.txt",
    "ui_json_v1.schema.json": _REPO_ROOT / "schemas" / "ui_json_v1.schema.json",
}


def get_resource_path(name: str) -> Path | None:
    """Return the filesystem path of a bundled resource when accessible."""
    fallback = _FALLBACK_PATHS.get(name)
    if fallback is not None and fallback.is_file():
        return fallback
    pkg_res = resources.files("shapeshifter_py").joinpath("_resources", name)
    if pkg_res.is_file():
        with resources.as_file(pkg_res) as resolved:
            return resolved
    return None


def read_resource_text(name: str) -> str:
    """Read a bundled reference file from repo checkout (editable) or wheel resources."""
    fallback = _FALLBACK_PATHS.get(name)
    if fallback is not None and fallback.is_file():
        return fallback.read_text(encoding="utf-8")
    pkg_res = resources.files("shapeshifter_py").joinpath("_resources", name)
    if pkg_res.is_file():
        return pkg_res.read_text(encoding="utf-8")
    raise FileNotFoundError(f"bundled resource '{name}' not found")


def starter_document(screen_id: str = "main", title: str = "Shapeshifter App") -> dict[str, Any]:
    """Return a clean, immediately-valid v1.0.0 starter UI document."""
    return {
        "version": "1.0.0",
        "icon_set": "outline",
        "theme": "dark",
        "themes": {
            "dark": {
                "bg_base": "#11111b",
                "bg_surface": "#1e1e2e",
                "fg_primary": "#cdd6f4",
                "accent": "#89b4fa",
                "accent_fg": "#11111b",
            },
            "light": {
                "bg_base": "#eff1f5",
                "bg_surface": "#e6e9ef",
                "fg_primary": "#4c4f69",
                "accent": "#1e66f5",
                "accent_fg": "#ffffff",
            },
        },
        "state": {
            "count": {"type": "int", "default": 0, "min": 0, "max": 100},
        },
        "style_classes": {
            "card": {
                "main": {
                    "default": {
                        "bg_color": "$bg_surface",
                        "radius": 10,
                        "pad_all": 16,
                        "pad_row": 12,
                    }
                }
            },
            "primary_btn": {
                "main": {
                    "default": {
                        "bg_color": "$accent",
                        "text_color": "$accent_fg",
                        "radius": 8,
                        "pad_hor": 14,
                        "pad_ver": 8,
                        "transition": {
                            "props": ["bg_color", "opa"],
                            "duration_ms": 140,
                            "easing": "ease_out",
                        },
                    },
                    "pressed": {"bg_opa": 200},
                }
            },
        },
        "screen": {
            "id": screen_id,
            "title": title,
            "width": 800,
            "height": 480,
            "background_color": "$bg_base",
            "root": {
                "id": "shell",
                "kind": "obj",
                "size": {"width": "100%", "height": "100%"},
                "layout": {
                    "type": "flex",
                    "flex": {
                        "flow": "column",
                        "main_place": "center",
                        "cross_place": "center",
                    },
                },
                "children": [
                    {
                        "id": "card",
                        "kind": "obj",
                        "classes": ["card"],
                        "size": {"width": 360, "height": "content"},
                        "layout": {
                            "type": "flex",
                            "flex": {"flow": "column", "cross_place": "center"},
                        },
                        "children": [
                            {
                                "id": "heading",
                                "kind": "label",
                                "properties": {"text": title},
                                "styles": {
                                    "main": {
                                        "default": {
                                            "text_font": "lg",
                                            "text_color": "#cdd6f4",
                                        }
                                    }
                                },
                            },
                            {
                                "id": "count_lbl",
                                "kind": "label",
                                "properties": {"text": "Value: 0"},
                                "bind": {"text": {"subject": "count", "fmt": "Value: %d"}},
                                "styles": {"main": {"default": {"text_color": "#a6adc8"}}},
                            },
                            {
                                "id": "count_slider",
                                "kind": "slider",
                                "size": {"width": "100%", "height": 12},
                                "properties": {"min_value": 0, "max_value": 100, "value": 0},
                                "bind": {"value": "count"},
                            },
                            {
                                "id": "action_btn",
                                "kind": "button",
                                "classes": ["primary_btn"],
                                "icon": "check",
                                "input": {"focusable": True, "shortcut": "ctrl+enter"},
                                "events": {"clicked": "on_action_clicked"},
                                "children": [{"kind": "label", "properties": {"text": "Apply"}}],
                            },
                        ],
                    }
                ],
            },
        },
    }


__all__ = ["get_resource_path", "read_resource_text", "starter_document"]
