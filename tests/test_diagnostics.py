"""Diagnostic helper tests."""

from __future__ import annotations

from shapeshifter_py.diagnostics import Diagnostic, Severity


def test_error_diagnostic_format() -> None:
    diagnostic = Diagnostic.error("invalid-value", "$.screen.width", "must be positive")
    assert diagnostic.severity is Severity.ERROR
    assert diagnostic.format() == "error[invalid-value] $.screen.width: must be positive"


def test_warning_without_path() -> None:
    diagnostic = Diagnostic.warning("deprecated-field", "", "use the new field")
    assert diagnostic.severity is Severity.WARNING
    assert diagnostic.format() == "warning[deprecated-field]: use the new field"


def test_diagnostic_to_dict() -> None:
    diagnostic = Diagnostic.error("unknown-kind", "$.screen.root.kind", "unknown widget")
    assert diagnostic.to_dict() == {
        "severity": "error",
        "code": "unknown-kind",
        "path": "$.screen.root.kind",
        "message": "unknown widget",
    }
