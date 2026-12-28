"""Command-line interface for ``shapeshifter``."""

from __future__ import annotations

import json
import re
from enum import StrEnum
from pathlib import Path
from typing import Annotated

import typer

from shapeshifter_py import __version__
from shapeshifter_py.assets import pack_assets_from_disk
from shapeshifter_py.catalog import (
    EVENTS,
    FLAGS,
    LVGL_VERSION,
    PARTS,
    STATES,
    STYLE_PROPERTIES,
    WIDGETS,
)
from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.emitters.registry import list_targets
from shapeshifter_py.font_assets import pack_fonts_from_disk
from shapeshifter_py.fonts import FONT_SCALE
from shapeshifter_py.icons import (
    FRAMEWORK_ICON_LICENSES,
    ICON_SETS,
    icon_codepoint,
    icon_names_for_set,
    is_framework_icon_set,
)
from shapeshifter_py.imports import load_json_with_imports
from shapeshifter_py.pipeline import compile_data, validate_data
from shapeshifter_py.preview import PreviewError, run_live_preview
from shapeshifter_py.resources import get_resource_path, read_resource_text, starter_document
from shapeshifter_py.style_extras import EXTRA_STYLE_PROPS
from shapeshifter_py.validation import ValidationProfile
from shapeshifter_py.widgets_data import WIDGETS_WITH_DATA

_CLI_EPILOG = (
    "Examples:\n\n"
    '  shapeshifter init my_ui/app.json -s main -t "My App"\n'
    "  shapeshifter validate my_ui/app.json -p touch -f json\n"
    "  shapeshifter preview my_ui/app.json -H my_ui/handlers.c\n"
    "  shapeshifter convert my_ui/app.json -T lvgl -o build/lvgl\n\n"
    "Self-discovery (run from any directory):\n\n"
    "  shapeshifter targets -j\n"
    "  shapeshifter widgets -k chart -j\n"
    "  shapeshifter styles -p transition -j\n"
    "  shapeshifter icons -s lucide -j\n"
    "  shapeshifter guide            # print bundled llms.txt authoring guide\n"
    "  shapeshifter schema > ui_json_v1.schema.json\n\n"
    "Generated LVGL output (`convert -T lvgl`):\n\n"
    "  ui_lvgl.{h,c} plus optional ui_icons.{h,c}, ui_assets.{h,c}, and ui_fonts.{h,c}.\n\n"
    "Environment:\n\n"
    "  SHAPESHIFTER_LVGL_DIR  Path to LVGL v9.6.1 source tree for `preview`\n"
    "                         (defaults to vendored `vendor/lvgl` in editable installs).\n\n"
    "Exit codes: 0 success (warnings allowed), 1 compile/validation/runtime error, 2 usage error."
)

app = typer.Typer(
    name="shapeshifter",
    help="Catalog-driven UI compiler: strict JSON IR to LVGL v9.6.1 C.",
    epilog=_CLI_EPILOG,
    add_completion=False,
    no_args_is_help=True,
    context_settings={"help_option_names": ["-h", "--help"]},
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


def _echo_json(payload: object) -> None:
    typer.echo(json.dumps(payload, indent=2))


@app.callback()
def root(
    version: Annotated[
        bool,
        typer.Option(
            "--version",
            "-V",
            callback=_version_callback,
            is_eager=True,
            help="Show the shapeshifter version and exit.",
        ),
    ] = False,
) -> None:
    """Catalog-driven UI compiler for LVGL v9.6.1 C."""


@app.command()
def targets(
    as_json: Annotated[
        bool,
        typer.Option("--json", "-j", help="Emit target metadata as JSON."),
    ] = False,
) -> None:
    """List registered output targets.

    Examples:
      shapeshifter targets
      shapeshifter targets --json
    """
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
        _echo_json(payload)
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
        typer.Option("--format", "-f", help="Output format for diagnostics."),
    ] = OutputFormat.TEXT,
    profile: Annotated[
        CliProfile,
        typer.Option("--profile", "-p", help="Target interaction profile for checks."),
    ] = CliProfile.DESKTOP,
    theme: Annotated[
        str | None,
        typer.Option("--theme", "-t", help="Named theme override from the document's themes."),
    ] = None,
) -> None:
    """Validate a UI JSON document against the canonical schema and LVGL catalog.

    Resolves relative `imports`, expands `components`, resolves `$tokens` and
    named `themes`, and emits structured diagnostics (warnings exit 0, errors exit 1).

    Examples:
      shapeshifter validate app.json
      shapeshifter validate app.json --theme latte --profile touch --format json
    """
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
        typer.Option("--to", "-T", help="Output target id (e.g. 'lvgl')."),
    ] = "lvgl",
    output_dir: Annotated[
        Path,
        typer.Option("-o", "--output", help="Directory for generated files."),
    ] = Path("build/ui"),
    output_format: Annotated[
        OutputFormat,
        typer.Option("--format", "-f", help="Output format for diagnostics."),
    ] = OutputFormat.TEXT,
    profile: Annotated[
        CliProfile,
        typer.Option("--profile", "-p", help="Target interaction profile for checks."),
    ] = CliProfile.DESKTOP,
    theme: Annotated[
        str | None,
        typer.Option("--theme", "-t", help="Named theme override from the document's themes."),
    ] = None,
) -> None:
    """Compile a UI JSON document for a registered output target.

    Packs declared PNG/BMP `assets` and TrueType `.ttf` `fonts` (with optional
    metadata stripping and BMP glyph subsetting) at the CLI edge before emission.
    Writes `ui_lvgl.{h,c}` plus optional `ui_icons.{h,c}`, `ui_assets.{h,c}`,
    and `ui_fonts.{h,c}` into `-o/--output`.

    Examples:
      shapeshifter convert app.json -T lvgl -o build/lvgl
      shapeshifter convert app.json -t light -o build/ui -f json -p touch
    """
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


@app.command()
def preview(
    input_file: Annotated[
        Path,
        typer.Argument(
            exists=True,
            dir_okay=False,
            readable=True,
            help="UI JSON document to render and live-preview.",
        ),
    ],
    output_dir: Annotated[
        Path,
        typer.Option("-o", "--output", help="Directory for generated preview files and binary."),
    ] = Path("build/preview"),
    theme: Annotated[
        str | None,
        typer.Option("--theme", "-t", help="Named theme override from the document's themes."),
    ] = None,
    size: Annotated[
        str | None,
        typer.Option("--size", "-s", help="Explicit preview WxH, e.g. 1280x720."),
    ] = None,
    handlers: Annotated[
        list[Path] | None,
        typer.Option(
            "--handlers",
            "-H",
            help="Custom C handler source compiled into the preview (repeatable).",
        ),
    ] = None,
    watch: Annotated[
        bool,
        typer.Option(
            "--watch/--no-watch",
            "-w",
            help="Rebuild and relaunch when project files change.",
        ),
    ] = True,
    maximize: Annotated[
        bool,
        typer.Option(
            "--maximize/--no-maximize",
            "-m",
            help="Maximize the preview window on launch.",
        ),
    ] = True,
    build_only: Annotated[
        bool,
        typer.Option(
            "--build-only",
            "-b",
            help="Compile the preview without launching or watching.",
        ),
    ] = False,
) -> None:
    """Compile and live-preview a UI document as native LVGL/SDL2 C.

    Requires `gcc`, `pkg-config`, SDL2 development headers (`libsdl2-dev`), and
    an LVGL v9.6.1 tree (`vendor/lvgl` in editable installs or SHAPESHIFTER_LVGL_DIR).
    Watches the document's directory (imports, assets, fonts, and handler C
    sources), rebuilds incrementally, and relaunches the preview window on
    successful builds. Failed builds keep the last successful window alive and
    print diagnostics to stderr.

    Examples:
      shapeshifter preview frontend/app.json -H frontend/handlers.c
      shapeshifter preview app.json -t catppuccin_mocha -s 1280x800
      shapeshifter preview app.json -b -o build/preview
    """
    explicit_size: tuple[int, int] | None = None
    if size is not None:
        match = re.fullmatch(r"(\d+)x(\d+)", size.strip())
        if not match:
            typer.echo(
                "error[invalid-size]: --size must be formatted as WxH, e.g. 1280x720", err=True
            )
            raise typer.Exit(code=2)
        explicit_size = (int(match.group(1)), int(match.group(2)))
    handler_paths = tuple(p.resolve() for p in (handlers or ()))
    try:
        run_live_preview(
            input_file.resolve(),
            output_dir.resolve(),
            theme=theme,
            size=explicit_size,
            maximize=maximize,
            handlers=handler_paths,
            watch=watch and not build_only,
            launch=not build_only,
            echo=typer.echo,
        )
    except PreviewError as exc:
        for line in exc.lines:
            typer.echo(line, err=True)
        raise typer.Exit(code=1) from exc


@app.command()
def guide(
    path_only: Annotated[
        bool,
        typer.Option("--path", "-p", help="Print the filesystem path of the bundled llms.txt."),
    ] = False,
) -> None:
    """Print the bundled LLM/agent authoring guide (llms.txt).

    Examples:
      shapeshifter guide
      shapeshifter guide --path
    """
    if path_only:
        path = get_resource_path("llms.txt")
        if path is None:
            typer.echo("error[missing-resource] $: bundled llms.txt not found", err=True)
            raise typer.Exit(code=1)
        typer.echo(str(path))
        return
    typer.echo(read_resource_text("llms.txt"), nl=False)


@app.command()
def schema(
    path_only: Annotated[
        bool,
        typer.Option("--path", "-p", help="Print the filesystem path of the bundled JSON Schema."),
    ] = False,
) -> None:
    """Print the bundled Draft 2020-12 JSON Schema (ui_json_v1.schema.json).

    Examples:
      shapeshifter schema > ui_json_v1.schema.json
      shapeshifter schema --path
    """
    if path_only:
        path = get_resource_path("ui_json_v1.schema.json")
        if path is None:
            typer.echo("error[missing-resource] $: bundled schema not found", err=True)
            raise typer.Exit(code=1)
        typer.echo(str(path))
        return
    typer.echo(read_resource_text("ui_json_v1.schema.json"), nl=False)


@app.command()
def widgets(
    kind: Annotated[
        str | None,
        typer.Option("--kind", "-k", help="Inspect one widget kind in detail."),
    ] = None,
    as_json: Annotated[
        bool,
        typer.Option("--json", "-j", help="Emit widget catalog metadata as JSON."),
    ] = False,
) -> None:
    """List LVGL v9.6.1 widget kinds, properties, guards, and structured data support.

    Examples:
      shapeshifter widgets
      shapeshifter widgets --kind chart --json
      shapeshifter widgets -k slider
    """
    if kind is not None:
        widget = WIDGETS.get(kind)
        if widget is None:
            diag = Diagnostic.error("unknown-kind", "$.kind", f"unknown widget kind '{kind}'")
            if as_json:
                _echo_json({"ok": False, "diagnostics": [diag.to_dict()]})
            else:
                typer.echo(diag.format(), err=True)
            raise typer.Exit(code=1)
        props = {
            pname: pspec.get("classification", "property")
            for pname, pspec in sorted(widget["properties"].items())
        }
        detail = {
            "kind": kind,
            "lvgl_version": LVGL_VERSION,
            "creator": widget.get("creator", {}).get("function"),
            "guards": list(widget.get("guards", [])),
            "creation_params": [p["name"] for p in widget.get("creation_params", [])],
            "supports_data": kind in WIDGETS_WITH_DATA,
            "properties": props,
            "aliases": dict(sorted(widget.get("aliases", {}).items())),
            "unsupported_properties": dict(
                sorted(widget.get("unsupported_properties", {}).items())
            ),
        }
        if as_json:
            _echo_json(detail)
            return
        typer.echo(f"{kind}  (creator: {detail['creator']})")
        if detail["guards"]:
            typer.echo(f"  guards: {', '.join(detail['guards'])}")
        if detail["creation_params"]:
            typer.echo(f"  creation_params: {', '.join(detail['creation_params'])}")
        typer.echo(f"  supports_data: {detail['supports_data']}")
        typer.echo(f"  properties ({len(props)}): {', '.join(props) or '(none)'}")
        if detail["aliases"]:
            pairs = ", ".join(f"{a}->{c}" for a, c in detail["aliases"].items())
            typer.echo(f"  aliases: {pairs}")
        return

    if as_json:
        _echo_json(
            {
                "lvgl_version": LVGL_VERSION,
                "count": len(WIDGETS),
                "parts": sorted(PARTS["values"]),
                "states": sorted(STATES["values"]),
                "flags": sorted(FLAGS["values"]),
                "events": sorted(EVENTS["values"]),
                "widgets": [
                    {
                        "kind": wk,
                        "guards": list(WIDGETS[wk].get("guards", [])),
                        "property_count": len(WIDGETS[wk]["properties"]),
                        "supports_data": wk in WIDGETS_WITH_DATA,
                    }
                    for wk in sorted(WIDGETS)
                ],
            }
        )
        return
    for wk in sorted(WIDGETS):
        guards = ",".join(WIDGETS[wk].get("guards", [])) or "-"
        data_tag = "data" if wk in WIDGETS_WITH_DATA else "-"
        typer.echo(f"{wk}\t{len(WIDGETS[wk]['properties'])} props\t{data_tag}\t{guards}")


@app.command()
def styles(
    prop: Annotated[
        str | None,
        typer.Option("--prop", "-p", help="Inspect one style property in detail."),
    ] = None,
    as_json: Annotated[
        bool,
        typer.Option("--json", "-j", help="Emit style property metadata as JSON."),
    ] = False,
) -> None:
    """List supported style properties, parts, states, and typography scale.

    Examples:
      shapeshifter styles
      shapeshifter styles --prop transition --json
    """
    special = {k for k, v in STYLE_PROPERTIES.items() if v.get("handled_via") is not None} | {
        "text_font",
        "transition",
        "bg_grad",
        *EXTRA_STYLE_PROPS,
    }
    supported = sorted(
        k
        for k, v in STYLE_PROPERTIES.items()
        if v.get("classification") != "unsupported" or k in special
    )
    if prop is not None:
        spec = STYLE_PROPERTIES.get(prop)
        if spec is None and prop not in special:
            diag = Diagnostic.error(
                "unknown-style-property", "$.styles", f"unknown style property '{prop}'"
            )
            if as_json:
                _echo_json({"ok": False, "diagnostics": [diag.to_dict()]})
            else:
                typer.echo(diag.format(), err=True)
            raise typer.Exit(code=1)
        payload = {
            "property": prop,
            "supported": prop in supported,
            "pipeline": "dedicated" if prop in special else "catalog",
            "setter": spec.get("setter") if spec else None,
            "classification": spec.get("classification") if spec else "dedicated",
        }
        if as_json:
            _echo_json(payload)
            return
        typer.echo(
            f"{prop}\t{payload['pipeline']}\t{payload['setter'] or '-'}\t"
            f"supported={payload['supported']}"
        )
        return
    if as_json:
        _echo_json(
            {
                "count": len(supported),
                "parts": sorted(PARTS["values"]),
                "states": sorted(STATES["values"]),
                "font_scale": sorted(FONT_SCALE),
                "properties": supported,
            }
        )
        return
    typer.echo(f"parts: {', '.join(sorted(PARTS['values']))}")
    typer.echo(f"states: {', '.join(sorted(STATES['values']))}")
    typer.echo(f"font_scale: {', '.join(sorted(FONT_SCALE))}")
    for name in supported:
        tag = "dedicated" if name in special else "catalog"
        typer.echo(f"{name}\t{tag}")


@app.command()
def icons(
    icon_set: Annotated[
        str | None,
        typer.Option(
            "--set",
            "-s",
            help=(
                "Filter to one icon set ('outline', 'solid', 'rounded', "
                "'lucide', 'tabler', 'material')."
            ),
        ),
    ] = None,
    as_json: Annotated[
        bool,
        typer.Option("--json", "-j", help="Emit icon registry metadata as JSON."),
    ] = False,
) -> None:
    """List built-in and framework icon sets (Lucide, Tabler, Material) and glyph names.

    Examples:
      shapeshifter icons
      shapeshifter icons --set lucide --json
    """
    if icon_set is not None and icon_set not in ICON_SETS:
        diag = Diagnostic.error(
            "unknown-icon-set",
            "$.icon_set",
            f"unknown icon set '{icon_set}'; expected {', '.join(ICON_SETS)}",
        )
        if as_json:
            _echo_json({"ok": False, "diagnostics": [diag.to_dict()]})
        else:
            typer.echo(diag.format(), err=True)
        raise typer.Exit(code=1)
    sets = [icon_set] if icon_set is not None else list(ICON_SETS)
    ref_set = icon_set if icon_set is not None else "outline"
    names = icon_names_for_set(ref_set)
    if as_json:
        payload: dict[str, object] = {
            "sets": sets,
            "licenses": FRAMEWORK_ICON_LICENSES,
            "icons": [
                {"name": name, "codepoint": f"U+{icon_codepoint(name, ref_set):04X}"}
                for name in names
            ],
        }
        _echo_json(payload)
        return
    typer.echo(f"sets: {', '.join(sets)}")
    if is_framework_icon_set(ref_set):
        typer.echo(f"license: {FRAMEWORK_ICON_LICENSES[ref_set]}")
    for name in names:
        typer.echo(f"{name}\tU+{icon_codepoint(name, ref_set):04X}")


@app.command()
def init(
    output: Annotated[
        Path,
        typer.Argument(help="Target JSON file path to create."),
    ] = Path("app.json"),
    screen_id: Annotated[
        str,
        typer.Option("--screen-id", "-s", help="Root screen identifier (C identifier)."),
    ] = "main",
    title: Annotated[
        str,
        typer.Option("--title", "-t", help="Screen title."),
    ] = "Shapeshifter App",
    force: Annotated[
        bool,
        typer.Option("--force", "-f", help="Overwrite the output file if it already exists."),
    ] = False,
) -> None:
    """Scaffold a minimal, immediately-valid starter UI JSON document.

    Examples:
      shapeshifter init app.json
      shapeshifter init ui/dashboard.json --screen-id dashboard --title "Dashboard" --force
    """
    if output.exists() and not force:
        diag = Diagnostic.error(
            "file-exists",
            str(output),
            f"'{output}' already exists (pass --force to overwrite)",
        )
        typer.echo(diag.format(), err=True)
        raise typer.Exit(code=1)
    output.parent.mkdir(parents=True, exist_ok=True)
    doc = starter_document(screen_id=screen_id, title=title)
    output.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8", newline="\n")
    typer.echo(f"created {output}")


def main() -> None:
    """Console entry point."""
    app()
