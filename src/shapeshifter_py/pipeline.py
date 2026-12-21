"""Compiler pipeline orchestration.

Pure in-memory orchestration connecting strict input parsing, semantic
validation, target lookup, capability checking, and code emission.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from shapeshifter_py.diagnostics import Diagnostic, Severity
from shapeshifter_py.emitters.base import EmittedFile
from shapeshifter_py.emitters.registry import get_emitter
from shapeshifter_py.ir.models import UiDocument
from shapeshifter_py.parser import parse_data, parse_json_text
from shapeshifter_py.validation import ValidationProfile, validate_document


def _has_errors(diagnostics: tuple[Diagnostic, ...]) -> bool:
    return any(d.severity is Severity.ERROR for d in diagnostics)


@dataclass(frozen=True, slots=True)
class ValidationResult:
    """Result of parsing and semantically validating a UI JSON document."""

    document: UiDocument | None
    diagnostics: tuple[Diagnostic, ...]

    @property
    def ok(self) -> bool:
        """Return True when validation produced a document without errors."""
        return self.document is not None and not _has_errors(self.diagnostics)


@dataclass(frozen=True, slots=True)
class CompileResult:
    """Result of compiling a UI JSON document for a registered target."""

    target: str
    files: tuple[EmittedFile, ...]
    diagnostics: tuple[Diagnostic, ...]

    @property
    def ok(self) -> bool:
        """Return True when compilation produced files without errors."""
        return not _has_errors(self.diagnostics)


def validate_data(
    data: Any,
    *,
    profile: ValidationProfile = "desktop",
    theme: str | None = None,
) -> ValidationResult:
    """Parse already-decoded JSON data and run catalog-driven semantic validation."""
    parsed = parse_data(data, theme=theme)
    if not parsed.ok or parsed.document is None:
        return ValidationResult(document=None, diagnostics=parsed.diagnostics)
    diagnostics = validate_document(parsed.document, profile=profile)
    return ValidationResult(document=parsed.document, diagnostics=diagnostics)


def validate_json_text(
    text: str,
    *,
    profile: ValidationProfile = "desktop",
    theme: str | None = None,
) -> ValidationResult:
    """Strictly parse JSON text and run catalog-driven semantic validation."""
    parsed = parse_json_text(text, theme=theme)
    if not parsed.ok or parsed.document is None:
        return ValidationResult(document=None, diagnostics=parsed.diagnostics)
    diagnostics = validate_document(parsed.document, profile=profile)
    return ValidationResult(document=parsed.document, diagnostics=diagnostics)


def compile_document(
    document: UiDocument,
    target: str = "lvgl",
    *,
    profile: ValidationProfile = "desktop",
) -> CompileResult:
    """Validate and emit code for a canonical ``UiDocument``."""
    validation_diagnostics = validate_document(document, profile=profile)
    if _has_errors(validation_diagnostics):
        return CompileResult(
            target=target,
            files=(),
            diagnostics=validation_diagnostics,
        )
    emitter = get_emitter(target)
    if emitter is None:
        return CompileResult(
            target=target,
            files=(),
            diagnostics=(
                *validation_diagnostics,
                Diagnostic.error(
                    "unknown-target",
                    "$",
                    f"unknown output target '{target}'",
                ),
            ),
        )
    emitted = emitter(document)
    return CompileResult(
        target=target,
        files=emitted.files,
        diagnostics=(*validation_diagnostics, *emitted.diagnostics),
    )


def compile_data(
    data: Any,
    target: str = "lvgl",
    *,
    profile: ValidationProfile = "desktop",
    theme: str | None = None,
) -> CompileResult:
    """Parse, validate, check capabilities, and emit code for already-decoded data."""
    validated = validate_data(data, profile=profile, theme=theme)
    if not validated.ok or validated.document is None:
        return CompileResult(
            target=target,
            files=(),
            diagnostics=validated.diagnostics,
        )
    emitter = get_emitter(target)
    if emitter is None:
        return CompileResult(
            target=target,
            files=(),
            diagnostics=(
                *validated.diagnostics,
                Diagnostic.error(
                    "unknown-target",
                    "$",
                    f"unknown output target '{target}'",
                ),
            ),
        )
    emitted = emitter(validated.document)
    return CompileResult(
        target=target,
        files=emitted.files,
        diagnostics=(*validated.diagnostics, *emitted.diagnostics),
    )


def compile_json_text(
    text: str,
    target: str = "lvgl",
    *,
    profile: ValidationProfile = "desktop",
    theme: str | None = None,
) -> CompileResult:
    """Parse, validate, check capabilities, and emit code for ``target``."""
    validated = validate_json_text(text, profile=profile, theme=theme)
    if not validated.ok or validated.document is None:
        return CompileResult(
            target=target,
            files=(),
            diagnostics=validated.diagnostics,
        )
    emitter = get_emitter(target)
    if emitter is None:
        return CompileResult(
            target=target,
            files=(),
            diagnostics=(
                *validated.diagnostics,
                Diagnostic.error(
                    "unknown-target",
                    "$",
                    f"unknown output target '{target}'",
                ),
            ),
        )
    emitted = emitter(validated.document)
    return CompileResult(
        target=target,
        files=emitted.files,
        diagnostics=(*validated.diagnostics, *emitted.diagnostics),
    )


__all__ = [
    "CompileResult",
    "ValidationResult",
    "compile_data",
    "compile_document",
    "compile_json_text",
    "validate_data",
    "validate_json_text",
]
