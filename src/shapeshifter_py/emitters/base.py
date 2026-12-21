"""Shared emitter result types."""

from __future__ import annotations

from dataclasses import dataclass

from shapeshifter_py.diagnostics import Diagnostic, Severity


@dataclass(frozen=True, slots=True)
class EmittedFile:
    """One generated output file, identified by its relative path."""

    path: str
    content: str


@dataclass(frozen=True, slots=True)
class EmitResult:
    """Result of running an emitter on a canonical document."""

    files: tuple[EmittedFile, ...]
    diagnostics: tuple[Diagnostic, ...]

    @property
    def ok(self) -> bool:
        """Return True when emission succeeded without error diagnostics."""
        return not any(d.severity is Severity.ERROR for d in self.diagnostics)


__all__ = ["EmitResult", "EmittedFile"]
