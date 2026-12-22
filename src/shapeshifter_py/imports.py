"""Pure-JSON multi-file import resolution with cycle, conflict, and provenance checks.

Core resolution (:func:`resolve_imports`) is pure and operates on an in-memory
loader callback so parsers, validators, and emitters stay I/O-free.
Filesystem loading (:func:`load_json_with_imports`) lives at the CLI/tool edge.
"""

from __future__ import annotations

import copy
import json
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path, PurePosixPath
from typing import Any

from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.parser import _DuplicateKeyError, _loads_strict

ImportLoader = Callable[[str], dict[str, Any]]

_DICT_SECTIONS = (
    "assets",
    "fonts",
    "state",
    "tokens",
    "themes",
    "translations",
    "style_classes",
    "components",
    "templates",
)


@dataclass(frozen=True, slots=True)
class ImportResult:
    """Result of resolving top-level ``imports`` for a UI JSON document."""

    data: dict[str, Any] | None
    diagnostics: tuple[Diagnostic, ...]

    @property
    def ok(self) -> bool:
        """Return True when import resolution succeeded without errors."""
        return self.data is not None and not self.diagnostics


def _normalize_import_path(base_file: str, rel_ref: str) -> str | None:
    """Normalize ``rel_ref`` relative to ``base_file`` inside the project root."""
    if not rel_ref or rel_ref.startswith("/") or "\\" in rel_ref:
        return None
    base_dir = PurePosixPath(base_file).parent
    combined = base_dir / PurePosixPath(rel_ref)
    parts: list[str] = []
    for part in combined.parts:
        if part in ("", "."):
            continue
        if part == "..":
            if not parts:
                return None
            parts.pop()
            continue
        parts.append(part)
    if not parts:
        return None
    return "/".join(parts)


def resolve_imports(
    entry_id: str,
    entry_data: dict[str, Any],
    loader: ImportLoader,
) -> ImportResult:
    """Recursively resolve and merge ``imports`` using an in-memory ``loader``."""
    diagnostics: list[Diagnostic] = []
    cache: dict[str, dict[str, Any]] = {entry_id: copy.deepcopy(entry_data)}
    provenance: dict[tuple[str, str], str] = {}

    def _visit(file_id: str, chain: tuple[str, ...]) -> dict[str, Any]:
        if file_id in cache:
            doc = copy.deepcopy(cache[file_id])
        else:
            try:
                loaded = loader(file_id)
            except FileNotFoundError:
                diagnostics.append(
                    Diagnostic.error(
                        "missing-import",
                        f"{chain[-1]}:$.imports",
                        f"imported file '{file_id}' was not found",
                    )
                )
                return {}
            except (ValueError, _DuplicateKeyError, json.JSONDecodeError) as exc:
                diagnostics.append(
                    Diagnostic.error(
                        "invalid-import",
                        f"{file_id}:$",
                        str(exc),
                    )
                )
                return {}
            if not isinstance(loaded, dict):
                diagnostics.append(
                    Diagnostic.error(
                        "invalid-import",
                        f"{file_id}:$",
                        "imported JSON document must be an object",
                    )
                )
                return {}
            cache[file_id] = copy.deepcopy(loaded)
            doc = copy.deepcopy(loaded)

        raw_imports = doc.pop("imports", None)
        if raw_imports is None:
            return doc
        if not isinstance(raw_imports, list) or not all(isinstance(p, str) for p in raw_imports):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-import",
                    f"{file_id}:$.imports",
                    "imports must be a list of relative JSON file paths",
                )
            )
            return doc

        merged: dict[str, Any] = {}
        merged_provenance: dict[tuple[str, str], str] = {}
        merged_screens: list[Any] = []
        merged_overlays: list[Any] = []
        merged_screen: Any = None
        merged_screen_src: str | None = None

        for idx, raw_ref in enumerate(raw_imports):
            target = _normalize_import_path(file_id, raw_ref)
            if target is None:
                diagnostics.append(
                    Diagnostic.error(
                        "invalid-import-path",
                        f"{file_id}:$.imports[{idx}]",
                        f"import path '{raw_ref}' escapes the project root or is invalid",
                    )
                )
                continue
            if target in chain:
                cycle = " -> ".join([*chain, target])
                diagnostics.append(
                    Diagnostic.error(
                        "import-cycle",
                        f"{file_id}:$.imports[{idx}]",
                        f"cyclic import detected: {cycle}",
                    )
                )
                continue
            child = _visit(target, (*chain, target))
            for section in _DICT_SECTIONS:
                child_map = child.get(section)
                if not isinstance(child_map, dict):
                    continue
                target_map = merged.setdefault(section, {})
                for key, value in child_map.items():
                    prov_key = (section, key)
                    if (
                        section in {"themes", "translations"}
                        and isinstance(value, dict)
                        and isinstance(target_map.get(key), dict)
                    ):
                        # Merge individual keys inside the same theme/language name.
                        for tok_key, tok_val in value.items():
                            tok_prov = (f"{section}.{key}", tok_key)
                            if tok_prov in merged_provenance:
                                diagnostics.append(
                                    Diagnostic.error(
                                        "import-conflict",
                                        f"{target}:$.themes.{key}.{tok_key}",
                                        f"conflicts with definition from "
                                        f"{merged_provenance[tok_prov]}",
                                    )
                                )
                            else:
                                target_map[key][tok_key] = copy.deepcopy(tok_val)
                                merged_provenance[tok_prov] = target
                        continue
                    if prov_key in merged_provenance:
                        diagnostics.append(
                            Diagnostic.error(
                                "import-conflict",
                                f"{target}:$.{section}.{key}",
                                f"conflicts with definition from {merged_provenance[prov_key]}",
                            )
                        )
                    else:
                        target_map[key] = copy.deepcopy(value)
                        merged_provenance[prov_key] = target
                        if section == "themes" and isinstance(value, dict):
                            for tok_key in value:
                                merged_provenance[(f"themes.{key}", tok_key)] = target
            if "screen" in child:
                if merged_screen is not None:
                    diagnostics.append(
                        Diagnostic.error(
                            "import-conflict",
                            f"{target}:$.screen",
                            f"conflicts with screen defined in {merged_screen_src}",
                        )
                    )
                else:
                    merged_screen = copy.deepcopy(child["screen"])
                    merged_screen_src = target
            if isinstance(child.get("screens"), list):
                merged_screens.extend(copy.deepcopy(child["screens"]))
            if isinstance(child.get("overlays"), list):
                merged_overlays.extend(copy.deepcopy(child["overlays"]))
            for scalar_key in (
                "version",
                "icon_set",
                "event_dispatch",
                "theme",
                "default_language",
            ):
                if scalar_key in child and scalar_key not in merged:
                    merged[scalar_key] = child[scalar_key]

        # Local definitions in `doc` cleanly override imported keys.
        result = copy.deepcopy(merged)
        for section in _DICT_SECTIONS:
            local_map = doc.get(section)
            if not isinstance(local_map, dict):
                continue
            target_map = result.setdefault(section, {})
            for key, value in local_map.items():
                if (
                    section == "themes"
                    and isinstance(value, dict)
                    and isinstance(target_map.get(key), dict)
                ):
                    target_map[key] = {**target_map[key], **copy.deepcopy(value)}
                else:
                    target_map[key] = copy.deepcopy(value)
                provenance[(section, key)] = file_id

        if "screen" in doc:
            result["screen"] = copy.deepcopy(doc["screen"])
        elif merged_screen is not None:
            result["screen"] = merged_screen

        local_screens = doc.get("screens")
        combined_screens = list(merged_screens)
        if isinstance(local_screens, list):
            combined_screens.extend(copy.deepcopy(local_screens))
        if combined_screens:
            result["screens"] = combined_screens

        local_overlays = doc.get("overlays")
        combined_overlays = list(merged_overlays)
        if isinstance(local_overlays, list):
            combined_overlays.extend(copy.deepcopy(local_overlays))
        if combined_overlays:
            result["overlays"] = combined_overlays

        for key, value in doc.items():
            if key in {*_DICT_SECTIONS, "screen", "screens", "overlays"}:
                continue
            result[key] = copy.deepcopy(value)

        return result

    resolved = _visit(entry_id, (entry_id,))
    if diagnostics:
        return ImportResult(data=None, diagnostics=tuple(diagnostics))
    return ImportResult(data=resolved, diagnostics=())


def load_json_with_imports(entry_path: Path) -> ImportResult:
    """Read ``entry_path`` and resolve any relative ``imports`` from disk."""
    resolved_entry = entry_path.resolve()
    root_dir = resolved_entry.parent
    entry_name = resolved_entry.name

    try:
        entry_raw = _loads_strict(resolved_entry.read_text(encoding="utf-8"))
    except _DuplicateKeyError as exc:
        return ImportResult(
            data=None,
            diagnostics=(Diagnostic.error("duplicate-key", f"{entry_name}:$", str(exc)),),
        )
    except (json.JSONDecodeError, ValueError) as exc:
        return ImportResult(
            data=None,
            diagnostics=(Diagnostic.error("invalid-json", f"{entry_name}:$", str(exc)),),
        )
    if not isinstance(entry_raw, dict):
        return ImportResult(
            data=None,
            diagnostics=(
                Diagnostic.error(
                    "invalid-type",
                    f"{entry_name}:$",
                    "UI document must be a JSON object",
                ),
            ),
        )

    def _loader(rel_path: str) -> dict[str, Any]:
        target = (root_dir / rel_path).resolve()
        if root_dir not in target.parents:
            raise ValueError(f"import path '{rel_path}' escapes '{root_dir}'")
        if not target.is_file():
            raise FileNotFoundError(rel_path)
        decoded = _loads_strict(target.read_text(encoding="utf-8"))
        if not isinstance(decoded, dict):
            raise ValueError(f"imported file '{rel_path}' must be a JSON object")
        return decoded

    return resolve_imports(entry_name, entry_raw, _loader)


__all__ = ["ImportLoader", "ImportResult", "load_json_with_imports", "resolve_imports"]
