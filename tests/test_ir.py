"""Scaffold tests for the strict IR base models."""

from __future__ import annotations

import pytest
from pydantic import ValidationError

from shapeshifter_py.ir.models import UiPosition


def test_position_defaults_to_origin() -> None:
    position = UiPosition()
    assert (position.x, position.y, position.z) == (0, 0, 0)


def test_position_accepts_coordinates() -> None:
    position = UiPosition(x=10, y=-5, z=3)
    assert (position.x, position.y, position.z) == (10, -5, 3)


def test_position_rejects_unknown_fields() -> None:
    with pytest.raises(ValidationError):
        UiPosition.model_validate({"x": 0, "unknown": 1})


def test_position_rejects_string_coercion() -> None:
    with pytest.raises(ValidationError):
        UiPosition.model_validate({"x": "10"})
