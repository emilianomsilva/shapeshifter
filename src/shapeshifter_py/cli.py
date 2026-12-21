"""Command-line interface for ``shapeshifter``."""

from __future__ import annotations

import json
from enum import StrEnum
from pathlib import Path
from typing import Annotated

import typer

from shapeshifter_py import __version__
from shapeshifter_py.assets import pack_assets_from_disk
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.emitters.registry import list_targets
from shapeshifter_py.font_assets import pack_fonts_from_disk
from shapeshifter_py.imports import load_json_with_imports
from shapeshifter_py.pipeline import compile_data, validate_data
from shapeshifter_py.validation import ValidationProfile

app = typer.Typer(
    name="shapeshifter",
    help="Catalog-driven UI compiler: JSON to LVGL C (and future targets).",
    add_completion=False,
    no_args_is_help=True,
)


def _version_callback(value: bool) -> None:
    if value:
        typer.echo(f"shapeshifter {__version__}")
        raise typer.Exit()


class OutputFormat(StrEnum):
    """Diagnostic output format for CLI commands."""

    TEXT = "text"
    JSON = "json"


class CliProfile(StrEnum):
    """Target interaction profile for accessibility/ergonomics checks."""

    DESKTOP = "desktop"
    TOUCH = "touch"
    EMBEDDED = "embedded"


def _emit_diagnostics(diagnostics: tuple[Diagnostic, ...]) -> None:
    for diagnostic in diagnostics:
        typer.echo(diagnostic.format(), err=True)


def _echo_json(payload: dict[str, object]) -> None:
    typer.echo(json.dumps(payload, indent=2))


@app.callback()
def root(
    version: Annotated[
        bool,
        typer.Option(
            "--version",
            callback=_version_callback,
            is_eager=True,
            help="Show the shapeshifter version and exit.",
        ),
    ] = False,
) -> None:
    """Catalog-driven UI compiler."""


@app.command()
def targets(
    as_json: Annotated[
        bool,
        typer.Option("--json", help="Emit target metadata as JSON."),
    ] = False,
) -> None:
    """List registered output targets."""
    infos = list_targets()
    if as_json:
        payload = {
            "targets": [
                {
                    "id": info.id,
                    "language": info.language,
                    "description": info.description,
                    "status": info.status,
                }
                for info in infos
            ]
        }
        typer.echo(json.dumps(payload, indent=2))
        return
    for info in infos:
        typer.echo(f"{info.id}\t{info.language}\t{info.status}\t{info.description}")


@app.command()
def validate(
    input_file: Annotated[
        Path,
        typer.Argument(
            exists=True,
            dir_okay=False,
            readable=True,
            help="UI JSON document to validate.",
        ),
    ],
    output_format: Annotated[
        OutputFormat,
        typer.Option("--format", help="Output format for diagnostics."),
    ] = OutputFormat.TEXT,
    profile: Annotated[
        CliProfile,
        typer.Option("--profile", help="Target interaction profile for checks."),
    ] = CliProfile.DESKTOP,
    theme: Annotated[
        str | None,
        typer.Option("--theme", help="Named theme override from the document's themes."),
    ] = None,
) -> None:
    """Validate a UI JSON document against the canonical schema and catalog."""
    loaded = load_json_with_imports(input_file)
    if not loaded.ok or loaded.data is None:
        if output_format is OutputFormat.JSON:
            _echo_json(
                {
                    "ok": False,
                    "diagnostics": [d.to_dict() for d in loaded.diagnostics],
                }
            )
        else:
            _emit_diagnostics(loaded.diagnostics)
        raise typer.Exit(code=1)
    val_profile: ValidationProfile = profile.value
    result = validate_data(loaded.data, profile=val_profile, theme=theme)
    if output_format is OutputFormat.JSON:
        _echo_json(
            {
                "ok": result.ok,
                "diagnostics": [d.to_dict() for d in result.diagnostics],
            }
        )
        if not result.ok:
            raise typer.Exit(code=1)
        return
    if result.diagnostics:
        _emit_diagnostics(result.diagnostics)
    if not result.ok:
        raise typer.Exit(code=1)


@app.command()
def convert(
    input_file: Annotated[
        Path,
        typer.Argument(
            exists=True,
            dir_okay=False,
            readable=True,
            help="UI JSON document to compile.",
        ),
    ],
    target: Annotated[
        str,
        typer.Option("--to", help="Output target id."),
    ] = "lvgl",
    output_dir: Annotated[
        Path,
        typer.Option("-o", "--output", help="Directory for generated files."),
    ] = Path("build/ui"),
    output_format: Annotated[
        OutputFormat,
        typer.Option("--format", help="Output format for diagnostics."),
    ] = OutputFormat.TEXT,
    profile: Annotated[
        CliProfile,
        typer.Option("--profile", help="Target interaction profile for checks."),
    ] = CliProfile.DESKTOP,
    theme: Annotated[
        str | None,
        typer.Option("--theme", help="Named theme override from the document's themes."),
    ] = None,
) -> None:
    """Compile a UI JSON document for a registered output target."""
    loaded = load_json_with_imports(input_file)
    if not loaded.ok or loaded.data is None:
        if output_format is OutputFormat.JSON:
            _echo_json(
                {
                    "ok": False,
                    "target": target,
                    "files": [],
                    "diagnostics": [d.to_dict() for d in loaded.diagnostics],
                }
            )
        else:
            _emit_diagnostics(loaded.diagnostics)
        raise typer.Exit(code=1)
    asset_diags = pack_assets_from_disk(loaded.data, input_file.parent)
    font_diags = pack_fonts_from_disk(loaded.data, input_file.parent)
    pack_diags = (*asset_diags, *font_diags)
    if pack_diags:
        if output_format is OutputFormat.JSON:
            _echo_json(
                {
                    "ok": False,
                    "target": target,
                    "files": [],
                    "diagnostics": [d.to_dict() for d in pack_diags],
                }
            )
        else:
            _emit_diagnostics(pack_diags)
        raise typer.Exit(code=1)
    val_profile: ValidationProfile = profile.value
    result = compile_data(loaded.data, target=target, profile=val_profile, theme=theme)
    if not result.ok:
        if output_format is OutputFormat.JSON:
            _echo_json(
                {
                    "ok": False,
                    "target": target,
                    "files": [],
                    "diagnostics": [d.to_dict() for d in result.diagnostics],
                }
            )
        else:
            _emit_diagnostics(result.diagnostics)
        raise typer.Exit(code=1)
    resolved_dir = output_dir.resolve()
    resolved_dir.mkdir(parents=True, exist_ok=True)
    written: list[str] = []
    for emitted in result.files:
        destination = (resolved_dir / emitted.path).resolve()
        if resolved_dir not in destination.parents:
            diag = Diagnostic.error(
                "invalid-output-path",
                "",
                f"refused to write outside '{output_dir}'",
            )
            if output_format is OutputFormat.JSON:
                _echo_json(
                    {
                        "ok": False,
                        "target": target,
                        "files": written,
                        "diagnostics": [diag.to_dict()],
                    }
                )
            else:
                typer.echo(diag.format(), err=True)
            raise typer.Exit(code=1)
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(emitted.content, encoding="utf-8", newline="\n")
        written.append(emitted.path)
    if output_format is OutputFormat.JSON:
        _echo_json(
            {
                "ok": True,
                "target": target,
                "files": written,
                "diagnostics": [d.to_dict() for d in result.diagnostics],
            }
        )
    elif result.diagnostics:
        _emit_diagnostics(result.diagnostics)


def main() -> None:
    """Console entry point."""
    app()
