"""Static target registry for output emitters."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from shapeshifter_py.emitters.base import EmitResult
from shapeshifter_py.emitters.html import emit_html
from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.ir.models import UiDocument

EmitterFn = Callable[[UiDocument], EmitResult]


@dataclass(frozen=True, slots=True)
class TargetInfo:
    """Metadata describing a registered output target."""

    id: str
    language: str
    description: str
    status: str


_TARGETS: tuple[TargetInfo, ...] = (
    TargetInfo(
        id="lvgl",
        language="C",
        description="LVGL v9.6.1 C emitter",
        status="implemented",
    ),
    TargetInfo(
        id="html",
        language="HTML/CSS",
        description="HTML5/CSS3 flexbox preview emitter",
        status="implemented",
    ),
)

_EMITTERS: dict[str, EmitterFn] = {
    "lvgl": emit_lvgl,
    "html": emit_html,
}


def list_targets() -> tuple[TargetInfo, ...]:
    """Return the statically registered output targets."""
    return _TARGETS


def get_target(target_id: str) -> TargetInfo | None:
    """Look up a target by its id."""
    for target in _TARGETS:
        if target.id == target_id:
            return target
    return None


def get_emitter(target_id: str) -> EmitterFn | None:
    """Look up an emitter callable by target id."""
    return _EMITTERS.get(target_id)
