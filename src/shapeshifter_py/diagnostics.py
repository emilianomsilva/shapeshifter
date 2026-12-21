"""Structured diagnostics shared by parsers, validators, and emitters."""

from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum


class Severity(StrEnum):
    """Diagnostic severity."""

    ERROR = "error"
    WARNING = "warning"


@dataclass(frozen=True, slots=True)
class Diagnostic:
    """A single parse, validation, or emission diagnostic."""

    severity: Severity
    code: str
    path: str
    message: str

    @classmethod
    def error(cls, code: str, path: str, message: str) -> Diagnostic:
        """Create an error diagnostic."""
        return cls(Severity.ERROR, code, path, message)

    @classmethod
    def warning(cls, code: str, path: str, message: str) -> Diagnostic:
        """Create a warning diagnostic."""
        return cls(Severity.WARNING, code, path, message)

    def format(self) -> str:
        """Render the diagnostic for CLI output."""
        location = f" {self.path}:" if self.path else ":"
        return f"{self.severity.value}[{self.code}]{location} {self.message}"

    def to_dict(self) -> dict[str, str]:
        """Serialize the diagnostic to a JSON-compatible dictionary."""
        return {
            "severity": self.severity.value,
            "code": self.code,
            "path": self.path,
            "message": self.message,
        }
