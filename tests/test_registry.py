"""Static emitter registry tests."""

from __future__ import annotations

from shapeshifter_py.emitters.lvgl import emit_lvgl
from shapeshifter_py.emitters.registry import get_emitter, get_target, list_targets


def test_lvgl_target_is_registered() -> None:
    info = get_target("lvgl")
    assert info is not None
    assert info.id == "lvgl"
    assert info.language == "C"
    assert info.status == "implemented"


def test_get_emitter_returns_lvgl_callable() -> None:
    assert get_emitter("lvgl") is emit_lvgl
    assert get_emitter("missing") is None


def test_unknown_target_is_none() -> None:
    assert get_target("missing") is None


def test_targets_are_immutable_tuple() -> None:
    assert isinstance(list_targets(), tuple)
