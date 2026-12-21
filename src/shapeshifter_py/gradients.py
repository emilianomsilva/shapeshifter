"""Shared declarative background gradient constants and validators.

Single source of truth consumed by semantic validation, JSON Schema generation,
and both LVGL v9.6.1 C and HTML5/CSS3 emitters. Pure and I/O-free.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Any

_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")

GRAD_DIRS: tuple[str, ...] = ("ver", "hor", "linear", "radial", "conical")
COMPLEX_GRAD_DIRS: frozenset[str] = frozenset({"linear", "radial", "conical"})
GRAD_EXTENDS: dict[str, str] = {
    "pad": "LV_GRAD_EXTEND_PAD",
    "repeat": "LV_GRAD_EXTEND_REPEAT",
    "reflect": "LV_GRAD_EXTEND_REFLECT",
}


@dataclass(frozen=True, slots=True)
class GradStop:
    """Single color stop inside a declarative gradient."""

    color: str
    frac: int
    opa: int = 255


@dataclass(frozen=True, slots=True)
class GradSpec:
    """Validated declarative multi-stop background gradient."""

    dir: str
    stops: tuple[GradStop, ...]
    extend: str = "pad"
    from_x: int = 0
    from_y: int = 0
    to_x: int = 100
    to_y: int = 100
    start_angle: int = 0
    end_angle: int = 360


def parse_grad_spec(value: Any) -> tuple[GradSpec | None, str | None]:
    """Validate a raw JSON ``bg_grad`` object."""
    if not isinstance(value, dict):
        return None, "bg_grad must be an object with 'dir' and 'stops'"
    allowed = {
        "dir",
        "stops",
        "extend",
        "from_x",
        "from_y",
        "to_x",
        "to_y",
        "start_angle",
        "end_angle",
    }
    unknown = sorted(set(value) - allowed)
    if unknown:
        return None, f"unknown bg_grad field(s): {', '.join(unknown)}"
    direction = value.get("dir")
    if not isinstance(direction, str) or direction not in GRAD_DIRS:
        return None, f"invalid bg_grad.dir {direction!r}; expected one of {', '.join(GRAD_DIRS)}"
    raw_stops = value.get("stops")
    if not isinstance(raw_stops, list) or len(raw_stops) < 2:
        return None, "bg_grad.stops must be a list of at least 2 stop objects"
    stops: list[GradStop] = []
    for idx, item in enumerate(raw_stops):
        if not isinstance(item, dict):
            return None, f"bg_grad.stops[{idx}] must be an object"
        stop_unknown = sorted(set(item) - {"color", "frac", "opa"})
        if stop_unknown:
            return (
                None,
                f"unknown field(s) in bg_grad.stops[{idx}]: {', '.join(stop_unknown)}",
            )
        color = item.get("color")
        if not isinstance(color, str) or not _COLOR_RE.fullmatch(color):
            return None, f"bg_grad.stops[{idx}].color must be a '#rrggbb' hex string"
        default_frac = round(idx * 255 / (len(raw_stops) - 1))
        frac = item.get("frac", default_frac)
        if type(frac) is not int or not (0 <= frac <= 255):
            return None, f"bg_grad.stops[{idx}].frac must be an integer in [0, 255]"
        opa = item.get("opa", 255)
        if type(opa) is not int or not (0 <= opa <= 255):
            return None, f"bg_grad.stops[{idx}].opa must be an integer in [0, 255]"
        stops.append(GradStop(color=color, frac=frac, opa=opa))
    extend = value.get("extend", "pad")
    if not isinstance(extend, str) or extend not in GRAD_EXTENDS:
        return (
            None,
            f"invalid bg_grad.extend {extend!r}; expected one of {', '.join(GRAD_EXTENDS)}",
        )
    ints: dict[str, int] = {}
    defaults = {
        "from_x": 0,
        "from_y": 0,
        "to_x": 100,
        "to_y": 100,
        "start_angle": 0,
        "end_angle": 360,
    }
    for key, default in defaults.items():
        val = value.get(key, default)
        if type(val) is not int:
            return None, f"bg_grad.{key} must be an integer"
        ints[key] = val
    return (
        GradSpec(
            dir=direction,
            stops=tuple(stops),
            extend=extend,
            from_x=ints["from_x"],
            from_y=ints["from_y"],
            to_x=ints["to_x"],
            to_y=ints["to_y"],
            start_angle=ints["start_angle"],
            end_angle=ints["end_angle"],
        ),
        None,
    )


def _stop_to_css(stop: GradStop) -> str:
    pct = f"{round(stop.frac * 100 / 255, 1):g}%"
    if stop.opa >= 255:
        return f"{stop.color} {pct}"
    r = int(stop.color[1:3], 16)
    g = int(stop.color[3:5], 16)
    b = int(stop.color[5:7], 16)
    a = f"{stop.opa / 255.0:.3f}".rstrip("0").rstrip(".") or "0"
    return f"rgba({r}, {g}, {b}, {a}) {pct}"


def css_gradient_value(spec: GradSpec) -> str:
    """Format a :class:`GradSpec` as a CSS ``background-image`` gradient."""
    stops = ", ".join(_stop_to_css(s) for s in spec.stops)
    if spec.dir == "ver":
        return f"linear-gradient(to bottom, {stops})"
    if spec.dir == "hor":
        return f"linear-gradient(to right, {stops})"
    if spec.dir == "linear":
        return f"linear-gradient(135deg, {stops})"
    if spec.dir == "radial":
        return f"radial-gradient(circle, {stops})"
    return f"conic-gradient(from {spec.start_angle}deg, {stops})"


__all__ = [
    "COMPLEX_GRAD_DIRS",
    "GRAD_DIRS",
    "GRAD_EXTENDS",
    "GradSpec",
    "GradStop",
    "css_gradient_value",
    "parse_grad_spec",
]
