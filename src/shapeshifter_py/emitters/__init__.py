"""Output emitters and the static emitter registry."""

from shapeshifter_py.emitters.base import EmitResult, EmittedFile
from shapeshifter_py.emitters.registry import (
    EmitterFn,
    TargetInfo,
    get_emitter,
    get_target,
    list_targets,
)

__all__ = [
    "EmitResult",
    "EmittedFile",
    "EmitterFn",
    "TargetInfo",
    "get_emitter",
    "get_target",
    "list_targets",
]
