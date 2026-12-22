"""Strict JSON parser and normalizer producing canonical UI IR.

This module knows nothing about LVGL or any output target. It validates the
strict envelope, expands pure-JSON components, resolves ``$token`` references,
normalizes identifiers, assigns deterministic auto IDs, canonicalizes mapping
key order, and constructs :class:`UiDocument`.
"""

from __future__ import annotations

import copy
import json
import math
import re
from dataclasses import dataclass
from typing import Any

from pydantic import ValidationError

from shapeshifter_py.diagnostics import Diagnostic
from shapeshifter_py.ir.models import UiDocument

SUPPORTED_VERSION = "1.0.0"
MAX_TREE_DEPTH = 64

_IDENTIFIER_REPLACEMENT = re.compile(r"[^A-Za-z0-9_]")
_TOKEN_REF_RE = re.compile(r"^\$([A-Za-z_][A-Za-z0-9_.-]*)$")
_COMPONENT_NAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
_COMPONENT_PARAM_TYPES = frozenset({"json", "string", "int", "float", "bool", "color", "enum"})


@dataclass(frozen=True, slots=True)
class ParseResult:
    """Result of parsing a UI JSON document."""

    document: UiDocument | None
    diagnostics: tuple[Diagnostic, ...]

    @property
    def ok(self) -> bool:
        """Return True when parsing produced a document without errors."""
        return self.document is not None and not self.diagnostics


class _DuplicateKeyError(ValueError):
    def __init__(self, key: str) -> None:
        super().__init__(f"duplicate JSON object key '{key}'")
        self.key = key


def normalize_identifier(raw: str) -> str:
    """Normalize an identifier into a strict C/JSON-safe identifier.

    Non-alphanumeric/underscore runs become underscores and a leading digit is
    prefixed with an underscore. An empty or all-punctuation input yields an
    empty string, which callers must report as an error.
    """
    stripped = raw.strip()
    if not stripped:
        return ""
    normalized = _IDENTIFIER_REPLACEMENT.sub("_", stripped)
    normalized = re.sub(r"_+", "_", normalized).strip("_")
    if not normalized:
        return ""
    if normalized[0].isdigit():
        normalized = "_" + normalized
    return normalized


def _json_path(loc: tuple[Any, ...]) -> str:
    path = "$"
    for part in loc:
        if isinstance(part, int):
            path += f"[{part}]"
        else:
            path += f".{part}"
    return path


def _reject_constant(value: str) -> Any:
    raise ValueError(f"non-finite JSON number '{value}' is not allowed")


def _loads_strict(text: str) -> Any:
    def object_pairs_hook(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in pairs:
            if key in result:
                raise _DuplicateKeyError(key)
            result[key] = value
        return result

    return json.loads(
        text,
        object_pairs_hook=object_pairs_hook,
        parse_constant=_reject_constant,
    )


def _resolve_token_value(
    value: Any,
    tokens: dict[str, Any],
    path: str,
    diagnostics: list[Diagnostic],
    seen: frozenset[str] = frozenset(),
    *,
    theme_token_names: frozenset[str] = frozenset(),
    theme_bindings: dict[str, str] | None = None,
) -> Any:
    if isinstance(value, str):
        match = _TOKEN_REF_RE.fullmatch(value)
        if match:
            name = match.group(1)
            if name in seen:
                diagnostics.append(
                    Diagnostic.error(
                        "token-cycle",
                        path,
                        f"cyclic token reference '${name}'",
                    )
                )
                return value
            if name not in tokens:
                diagnostics.append(
                    Diagnostic.error(
                        "unknown-token",
                        path,
                        f"unknown design token '${name}'",
                    )
                )
                return value
            if not seen and theme_bindings is not None and name in theme_token_names:
                theme_bindings[path] = name
            return _resolve_token_value(
                copy.deepcopy(tokens[name]),
                tokens,
                path,
                diagnostics,
                seen | {name},
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
        return value
    if isinstance(value, list):
        return [
            _resolve_token_value(
                item,
                tokens,
                f"{path}[{idx}]",
                diagnostics,
                seen,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
            for idx, item in enumerate(value)
        ]
    if isinstance(value, dict):
        return {
            key: _resolve_token_value(
                item,
                tokens,
                f"{path}.{key}",
                diagnostics,
                seen,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
            for key, item in value.items()
        }
    return value


def _substitute_params(value: Any, params: dict[str, Any]) -> Any:
    if isinstance(value, str):
        match = _TOKEN_REF_RE.fullmatch(value)
        if match and match.group(1) in params:
            return copy.deepcopy(params[match.group(1)])
        return value
    if isinstance(value, list):
        return [_substitute_params(item, params) for item in value]
    if isinstance(value, dict):
        return {key: _substitute_params(item, params) for key, item in value.items()}
    return value


def _deep_merge_styles(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    merged = copy.deepcopy(base)
    for part, states in override.items():
        if isinstance(states, dict) and isinstance(merged.get(part), dict):
            for state_key, props in states.items():
                if isinstance(props, dict) and isinstance(merged[part].get(state_key), dict):
                    merged[part][state_key].update(copy.deepcopy(props))
                else:
                    merged[part][state_key] = copy.deepcopy(props)
        else:
            merged[part] = copy.deepcopy(states)
    return merged


def _deferred_component_value(value: Any) -> bool:
    """Return True when a component prop will be resolved later by the pipeline."""
    return isinstance(value, str) and ("${" in value or _TOKEN_REF_RE.fullmatch(value) is not None)


def _component_value_matches(spec: dict[str, Any], value: Any) -> bool:
    """Check a literal component prop against its declared parameter type."""
    if _deferred_component_value(value):
        return True
    value_type = spec.get("type", "json")
    if value_type == "json":
        return True
    if value_type == "string":
        return isinstance(value, str)
    if value_type == "int":
        return type(value) is int
    if value_type == "float":
        return (
            isinstance(value, (int, float))
            and not isinstance(value, bool)
            and math.isfinite(float(value))
        )
    if value_type == "bool":
        return type(value) is bool
    if value_type == "color":
        return isinstance(value, str) and _COLOR_RE.fullmatch(value) is not None
    if value_type == "enum":
        values = spec.get("values", [])
        return isinstance(values, list) and value in values
    return False


def _component_param_specs(
    comp_name: str,
    comp_def: dict[str, Any],
) -> dict[str, dict[str, Any]]:
    raw_params = comp_def.get("params", [])
    specs: dict[str, dict[str, Any]] = {}
    if isinstance(raw_params, list):
        for name in raw_params:
            if isinstance(name, str):
                specs[name] = {"type": "json", "has_default": False}
        return specs
    if isinstance(raw_params, dict):
        for name, raw_spec in raw_params.items():
            if not isinstance(name, str) or not isinstance(raw_spec, dict):
                continue
            spec = dict(raw_spec)
            spec.setdefault("type", "json")
            spec["has_default"] = "default" in raw_spec
            specs[name] = spec
    return specs


def _validate_component_slot_placeholders(
    node: Any,
    path: str,
    declared_slots: dict[str, Any],
    seen: set[str],
    diagnostics: list[Diagnostic],
    *,
    is_root: bool = False,
) -> None:
    if isinstance(node, list):
        for idx, child in enumerate(node):
            _validate_component_slot_placeholders(
                child, f"{path}[{idx}]", declared_slots, seen, diagnostics
            )
        return
    if not isinstance(node, dict):
        return
    if "component_slot" in node:
        slot_name = node["component_slot"]
        if not isinstance(slot_name, str) or not _COMPONENT_NAME_RE.fullmatch(slot_name):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-value",
                    f"{path}.component_slot",
                    "component_slot must be a valid slot identifier",
                )
            )
        elif slot_name not in declared_slots:
            diagnostics.append(
                Diagnostic.error(
                    "unknown-component-slot",
                    f"{path}.component_slot",
                    f"component does not declare slot '{slot_name}'",
                )
            )
        elif is_root:
            diagnostics.append(
                Diagnostic.error(
                    "invalid-component-slot",
                    path,
                    "a slot placeholder cannot be the component root",
                )
            )
        elif slot_name in seen:
            diagnostics.append(
                Diagnostic.error(
                    "duplicate-component-slot",
                    f"{path}.component_slot",
                    f"slot '{slot_name}' is placed more than once",
                )
            )
        else:
            seen.add(str(slot_name))
        extra = sorted(set(node) - {"component_slot", "children"})
        if extra:
            diagnostics.append(
                Diagnostic.error(
                    "invalid-component-slot",
                    path,
                    f"slot placeholder only accepts 'component_slot' and default 'children', "
                    f"got: {', '.join(extra)}",
                )
            )
        children = node.get("children", [])
        if not isinstance(children, list):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-type",
                    f"{path}.children",
                    "slot placeholder default children must be a list",
                )
            )
        else:
            for idx, child in enumerate(children):
                _validate_component_slot_placeholders(
                    child, f"{path}.children[{idx}]", declared_slots, seen, diagnostics
                )
        return
    children = node.get("children")
    if isinstance(children, list):
        for idx, child in enumerate(children):
            _validate_component_slot_placeholders(
                child, f"{path}.children[{idx}]", declared_slots, seen, diagnostics
            )


def _validate_component_definitions(
    components: dict[str, Any],
    diagnostics: list[Diagnostic],
) -> None:
    """Validate component API declarations and slot placeholders."""
    for comp_name in sorted(components):
        comp_def = components[comp_name]
        base = f"$.components.{comp_name}"
        if not isinstance(comp_def, dict) or not isinstance(comp_def.get("template"), dict):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-value",
                    base,
                    f"component '{comp_name}' must define a template object",
                )
            )
            continue
        raw_params = comp_def.get("params", [])
        if isinstance(raw_params, list):
            seen_params: set[str] = set()
            for idx, name in enumerate(raw_params):
                if not isinstance(name, str):
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-type",
                            f"{base}.params[{idx}]",
                            "component param name must be a string",
                        )
                    )
                elif name in seen_params:
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-value",
                            f"{base}.params[{idx}]",
                            f"duplicate component param '{name}'",
                        )
                    )
                else:
                    seen_params.add(name)
        elif isinstance(raw_params, dict):
            for param_name in sorted(raw_params):
                param_path = f"{base}.params.{param_name}"
                spec = raw_params[param_name]
                if not _COMPONENT_NAME_RE.fullmatch(param_name):
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-value",
                            param_path,
                            "component param name must be an identifier",
                        )
                    )
                if not isinstance(spec, dict):
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-type",
                            param_path,
                            "typed component param must be an object",
                        )
                    )
                    continue
                extra_fields = sorted(set(spec) - {"type", "default", "values"})
                if extra_fields:
                    diagnostics.append(
                        Diagnostic.error(
                            "unknown-field",
                            param_path,
                            f"unknown component param field(s): {', '.join(extra_fields)}",
                        )
                    )
                param_type = spec.get("type", "json")
                if param_type not in _COMPONENT_PARAM_TYPES:
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-value",
                            f"{param_path}.type",
                            f"unsupported component param type '{param_type}'; expected one of "
                            f"{', '.join(sorted(_COMPONENT_PARAM_TYPES))}",
                        )
                    )
                    continue
                values = spec.get("values")
                if param_type == "enum":
                    if (
                        not isinstance(values, list)
                        or not values
                        or any(not isinstance(v, str) or not v for v in values)
                        or len(set(values)) != len(values)
                    ):
                        diagnostics.append(
                            Diagnostic.error(
                                "invalid-value",
                                f"{param_path}.values",
                                "enum params require a non-empty list of unique non-empty strings",
                            )
                        )
                        continue
                elif values is not None:
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-value",
                            f"{param_path}.values",
                            "values is only valid for enum params",
                        )
                    )
                if "default" in spec:
                    normalized_spec = {**spec, "type": param_type}
                    if not _component_value_matches(normalized_spec, spec["default"]):
                        diagnostics.append(
                            Diagnostic.error(
                                "invalid-component-prop-default",
                                f"{param_path}.default",
                                f"default value does not match component param type '{param_type}'",
                            )
                        )
        elif "params" in comp_def:
            diagnostics.append(
                Diagnostic.error(
                    "invalid-type",
                    f"{base}.params",
                    "component params must be a list of names or a map of typed params",
                )
            )

        raw_slots = comp_def.get("slots", {})
        declared_slots: dict[str, Any] = {}
        if not isinstance(raw_slots, dict):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-type",
                    f"{base}.slots",
                    "component slots must be an object",
                )
            )
        else:
            for slot_name in sorted(raw_slots):
                slot_path = f"{base}.slots.{slot_name}"
                slot_spec = raw_slots[slot_name]
                if not _COMPONENT_NAME_RE.fullmatch(slot_name):
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-value", slot_path, "slot name must be a valid identifier"
                        )
                    )
                if not isinstance(slot_spec, dict):
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-type",
                            slot_path,
                            'slot definition must be an object (for example {"required": true})',
                        )
                    )
                    continue
                extra = sorted(set(slot_spec) - {"required"})
                if extra:
                    diagnostics.append(
                        Diagnostic.error(
                            "unknown-field",
                            slot_path,
                            f"unknown slot field(s): {', '.join(extra)}",
                        )
                    )
                if "required" in slot_spec and type(slot_spec["required"]) is not bool:
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-type",
                            f"{slot_path}.required",
                            "slot required flag must be a boolean",
                        )
                    )
                declared_slots[slot_name] = slot_spec
        _validate_component_slot_placeholders(
            comp_def.get("template"),
            f"{base}.template",
            declared_slots,
            set(),
            diagnostics,
            is_root=True,
        )


def _replace_component_slots(node: Any, provided: dict[str, Any]) -> Any:
    """Replace component_slot placeholder nodes with caller-provided children."""
    if not isinstance(node, dict):
        return node
    children = node.get("children")
    if not isinstance(children, list):
        return node
    replaced: list[Any] = []
    for child in children:
        if isinstance(child, dict) and "component_slot" in child:
            slot_name = child.get("component_slot")
            replacement = provided.get(slot_name) if isinstance(slot_name, str) else None
            if replacement is None:
                replacement = child.get("children", [])
            if isinstance(replacement, list):
                replaced.extend(copy.deepcopy(replacement))
            continue
        replaced.append(_replace_component_slots(child, provided))
    node["children"] = replaced
    return node


def _expand_node_components(
    node: Any,
    components: dict[str, Any],
    path: str,
    diagnostics: list[Diagnostic],
    stack: frozenset[str] = frozenset(),
    depth: int = 1,
) -> Any:
    if not isinstance(node, dict):
        return node
    if depth > MAX_TREE_DEPTH:
        diagnostics.append(
            Diagnostic.error(
                "max-depth-exceeded",
                path,
                f"widget tree depth exceeds limit {MAX_TREE_DEPTH}",
            )
        )
        return node

    if "component" in node:
        comp_name = node["component"]
        if not isinstance(comp_name, str) or comp_name not in components:
            diagnostics.append(
                Diagnostic.error(
                    "unknown-component",
                    f"{path}.component",
                    f"unknown component '{comp_name}'",
                )
            )
            return node
        if comp_name in stack:
            diagnostics.append(
                Diagnostic.error(
                    "component-cycle",
                    f"{path}.component",
                    f"cyclic component reference '{comp_name}'",
                )
            )
            return node
        comp_def = components[comp_name]
        if not isinstance(comp_def, dict) or not isinstance(comp_def.get("template"), dict):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-value",
                    f"$.components.{comp_name}",
                    f"component '{comp_name}' must define a template object",
                )
            )
            return node
        param_specs = _component_param_specs(comp_name, comp_def)
        raw_props = node.get("props", {})
        if not isinstance(raw_props, dict):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-type",
                    f"{path}.props",
                    "component props must be a JSON object",
                )
            )
            return node
        before_errors = len([d for d in diagnostics if d.severity.value == "error"])
        resolved_props: dict[str, Any] = {}
        for key in sorted(raw_props):
            if key not in param_specs:
                diagnostics.append(
                    Diagnostic.error(
                        "unknown-component-prop",
                        f"{path}.props.{key}",
                        f"component '{comp_name}' has no param '{key}'",
                    )
                )
                continue
            if not _component_value_matches(param_specs[key], raw_props[key]):
                diagnostics.append(
                    Diagnostic.error(
                        "invalid-component-prop-value",
                        f"{path}.props.{key}",
                        f"prop '{key}' does not match component param type "
                        f"'{param_specs[key].get('type', 'json')}'",
                    )
                )
                continue
            resolved_props[key] = copy.deepcopy(raw_props[key])
        for key in sorted(param_specs):
            if key in raw_props:
                continue
            spec = param_specs[key]
            if spec.get("has_default"):
                resolved_props[key] = copy.deepcopy(spec.get("default"))
            else:
                diagnostics.append(
                    Diagnostic.error(
                        "missing-component-prop",
                        f"{path}.props.{key}",
                        f"component '{comp_name}' requires param '{key}'",
                    )
                )

        declared_slots = comp_def.get("slots", {})
        if not isinstance(declared_slots, dict):
            declared_slots = {}
        raw_slots = node.get("slots", {})
        if not isinstance(raw_slots, dict):
            diagnostics.append(
                Diagnostic.error(
                    "invalid-type",
                    f"{path}.slots",
                    "component slots must be an object mapping slot names to node lists",
                )
            )
            raw_slots = {}
        for slot_name in sorted(raw_slots):
            slot_val = raw_slots[slot_name]
            if slot_name not in declared_slots:
                diagnostics.append(
                    Diagnostic.error(
                        "unknown-component-slot",
                        f"{path}.slots.{slot_name}",
                        f"component '{comp_name}' has no slot '{slot_name}'",
                    )
                )
            elif not isinstance(slot_val, list):
                diagnostics.append(
                    Diagnostic.error(
                        "invalid-type",
                        f"{path}.slots.{slot_name}",
                        "slot content must be a list of widget nodes",
                    )
                )
        for slot_name in sorted(declared_slots):
            slot_spec = declared_slots[slot_name]
            required = isinstance(slot_spec, dict) and slot_spec.get("required") is True
            provided = raw_slots.get(slot_name)
            if required and (not isinstance(provided, list) or not provided):
                diagnostics.append(
                    Diagnostic.error(
                        "missing-component-slot",
                        f"{path}.slots.{slot_name}",
                        f"component '{comp_name}' requires slot '{slot_name}'",
                    )
                )
        if len([d for d in diagnostics if d.severity.value == "error"]) > before_errors:
            return node

        expanded = _replace_component_slots(copy.deepcopy(comp_def["template"]), raw_slots)
        if not isinstance(expanded, dict):
            return node
        expanded = _substitute_params(expanded, resolved_props)
        if not isinstance(expanded, dict):
            return node
        # Merge explicit instance overrides onto the expanded template.
        for key, value in node.items():
            if key in {"component", "props", "slots"}:
                continue
            if (
                key == "styles"
                and isinstance(value, dict)
                and isinstance(expanded.get("styles"), dict)
            ):
                expanded["styles"] = _deep_merge_styles(expanded["styles"], value)
            elif (
                key == "events"
                and isinstance(value, dict)
                and isinstance(expanded.get("events"), dict)
            ):
                expanded["events"] = {**expanded["events"], **copy.deepcopy(value)}
            elif (
                key in {"properties", "input", "layout"}
                and isinstance(value, dict)
                and isinstance(expanded.get(key), dict)
            ):
                expanded[key] = {**expanded[key], **copy.deepcopy(value)}
            elif (
                key == "classes"
                and isinstance(value, list)
                and isinstance(expanded.get("classes"), list)
            ):
                expanded["classes"] = [*expanded["classes"], *copy.deepcopy(value)]
            else:
                expanded[key] = copy.deepcopy(value)
        return _expand_node_components(
            expanded,
            components,
            path,
            diagnostics,
            stack | {comp_name},
            depth + 1,
        )

    children = node.get("children")
    if isinstance(children, list):
        node["children"] = [
            _expand_node_components(
                child,
                components,
                f"{path}.children[{idx}]",
                diagnostics,
                stack,
                depth + 1,
            )
            for idx, child in enumerate(children)
        ]
    return node


def _canonicalize_styles_map(styles: Any) -> Any:
    if not isinstance(styles, dict):
        return styles
    canonical_styles: dict[str, Any] = {}
    for part in sorted(styles):
        part_styles = styles[part]
        if isinstance(part_styles, dict):
            canonical_part: dict[str, Any] = {}
            for state in sorted(part_styles):
                state_props = part_styles[state]
                if isinstance(state_props, dict):
                    canonical_part[state] = {
                        prop: state_props[prop] for prop in sorted(state_props)
                    }
                else:
                    canonical_part[state] = state_props
            canonical_styles[part] = canonical_part
        else:
            canonical_styles[part] = part_styles
    return canonical_styles


def _canonicalize_mappings(node: Any) -> None:
    """Sort mapping keys deterministically while preserving child order."""
    if not isinstance(node, dict):
        return
    for field in ("properties", "events"):
        mapping = node.get(field)
        if isinstance(mapping, dict):
            node[field] = {key: mapping[key] for key in sorted(mapping)}
    if "styles" in node:
        node["styles"] = _canonicalize_styles_map(node["styles"])
    children = node.get("children")
    if isinstance(children, list):
        for child in children:
            _canonicalize_mappings(child)


def _normalize_screen_ids(
    screen: dict[str, Any],
    base_path: str,
    diagnostics: list[Diagnostic],
) -> None:
    raw_screen_id = screen.get("id")
    if isinstance(raw_screen_id, str):
        normalized_screen_id = normalize_identifier(raw_screen_id)
        if not normalized_screen_id:
            diagnostics.append(
                Diagnostic.error("invalid-id", f"{base_path}.id", "screen id must not be empty")
            )
        else:
            screen["id"] = normalized_screen_id
    root = screen.get("root")
    if not isinstance(root, dict):
        return

    explicit_ids: set[str] = set()
    node_records: list[tuple[dict[str, Any], str]] = []
    # Iterative DFS preserving preorder and input order.
    stack: list[tuple[dict[str, Any], str, int]] = [(root, f"{base_path}.root", 1)]
    while stack:
        node, path, depth = stack.pop()
        if depth > MAX_TREE_DEPTH:
            diagnostics.append(
                Diagnostic.error(
                    "max-depth-exceeded",
                    path,
                    f"widget tree depth exceeds limit {MAX_TREE_DEPTH}",
                )
            )
            continue
        node_records.append((node, path))
        raw_id = node.get("id")
        if raw_id is not None:
            if not isinstance(raw_id, str):
                diagnostics.append(
                    Diagnostic.error("invalid-id", f"{path}.id", "id must be a string")
                )
            else:
                normalized = normalize_identifier(raw_id)
                if not normalized:
                    diagnostics.append(
                        Diagnostic.error(
                            "invalid-id",
                            f"{path}.id",
                            "id must contain at least one alphanumeric character",
                        )
                    )
                else:
                    node["id"] = normalized
                    if normalized in explicit_ids:
                        diagnostics.append(
                            Diagnostic.error(
                                "duplicate-id",
                                f"{path}.id",
                                f"duplicate widget id '{normalized}'",
                            )
                        )
                    else:
                        explicit_ids.add(normalized)
        children = node.get("children")
        if isinstance(children, list):
            for index in range(len(children) - 1, -1, -1):
                child = children[index]
                child_path = f"{path}.children[{index}]"
                if isinstance(child, dict):
                    stack.append((child, child_path, depth + 1))
                elif isinstance(child, list) or not isinstance(
                    child, (str, int, float, bool, type(None))
                ):
                    # Leave detailed type errors to Pydantic validation.
                    continue

    counter = 0
    for node, _path in node_records:
        if "id" not in node or node.get("id") is None:
            while f"node_{counter}" in explicit_ids:
                counter += 1
            auto_id = f"node_{counter}"
            explicit_ids.add(auto_id)
            node["id"] = auto_id
            counter += 1


def _normalize_tree_ids(data: dict[str, Any], diagnostics: list[Diagnostic]) -> None:
    screen = data.get("screen")
    if isinstance(screen, dict):
        _normalize_screen_ids(screen, "$.screen", diagnostics)
    screens = data.get("screens")
    if isinstance(screens, list):
        for idx, extra_screen in enumerate(screens):
            if isinstance(extra_screen, dict):
                _normalize_screen_ids(extra_screen, f"$.screens[{idx}]", diagnostics)
    overlays = data.get("overlays")
    if isinstance(overlays, list):
        for idx, overlay in enumerate(overlays):
            if isinstance(overlay, dict):
                _normalize_screen_ids(overlay, f"$.overlays[{idx}]", diagnostics)
    templates = data.get("templates")
    if isinstance(templates, dict):
        for name, template in templates.items():
            if isinstance(template, dict) and isinstance(template.get("root"), dict):
                _normalize_screen_ids(
                    {"root": template["root"]}, f"$.templates.{name}", diagnostics
                )


def _validation_diagnostics(exc: ValidationError) -> list[Diagnostic]:
    diagnostics: list[Diagnostic] = []
    for error in exc.errors():
        loc = tuple(error.get("loc", ()))
        path = _json_path(loc)
        error_type = str(error.get("type", "validation-error"))
        message = str(error.get("msg", "invalid value"))
        if error_type == "extra_forbidden":
            code = "unknown-field"
        elif error_type == "missing":
            code = "missing-field"
        elif error_type.endswith("_type") or "type" in error_type:
            code = "invalid-type"
        else:
            code = "invalid-value"
        diagnostics.append(Diagnostic.error(code, path, message))
    return diagnostics


def parse_data(data: Any, *, theme: str | None = None) -> ParseResult:
    """Parse an already-decoded JSON value into canonical IR."""
    data = copy.deepcopy(data)
    diagnostics: list[Diagnostic] = []
    if not isinstance(data, dict):
        return ParseResult(
            document=None,
            diagnostics=(
                Diagnostic.error("invalid-type", "$", "UI document must be a JSON object"),
            ),
        )

    version = data.get("version")
    if isinstance(version, str) and version != SUPPORTED_VERSION:
        diagnostics.append(
            Diagnostic.error(
                "unsupported-version",
                "$.version",
                f"unsupported schema version '{version}'; expected '{SUPPORTED_VERSION}'",
            )
        )

    components = data.get("components")
    if isinstance(components, dict):
        _validate_component_definitions(components, diagnostics)
        screen = data.get("screen")
        if isinstance(screen, dict) and isinstance(screen.get("root"), dict):
            screen["root"] = _expand_node_components(
                screen["root"], components, "$.screen.root", diagnostics
            )
        screens = data.get("screens")
        if isinstance(screens, list):
            for idx, extra_screen in enumerate(screens):
                if isinstance(extra_screen, dict) and isinstance(extra_screen.get("root"), dict):
                    extra_screen["root"] = _expand_node_components(
                        extra_screen["root"],
                        components,
                        f"$.screens[{idx}].root",
                        diagnostics,
                    )
        overlays = data.get("overlays")
        if isinstance(overlays, list):
            for idx, overlay in enumerate(overlays):
                if isinstance(overlay, dict) and isinstance(overlay.get("root"), dict):
                    overlay["root"] = _expand_node_components(
                        overlay["root"],
                        components,
                        f"$.overlays[{idx}].root",
                        diagnostics,
                    )
        templates = data.get("templates")
        if isinstance(templates, dict):
            for name, template in templates.items():
                if isinstance(template, dict) and isinstance(template.get("root"), dict):
                    template["root"] = _expand_node_components(
                        template["root"],
                        components,
                        f"$.templates.{name}.root",
                        diagnostics,
                    )

    raw_themes = data.get("themes")
    raw_theme = data.get("theme")
    if isinstance(raw_themes, dict) and all(
        isinstance(k, str) and isinstance(v, dict) for k, v in raw_themes.items()
    ):
        data["themes"] = {
            tname: {tk: tv for tk, tv in sorted(raw_themes[tname].items())}
            for tname in sorted(raw_themes)
        }
        raw_themes = data["themes"]

    active_theme: str | None = None
    if theme is not None:
        active_theme = theme
    elif isinstance(raw_theme, str):
        active_theme = raw_theme
    elif raw_theme is None and isinstance(raw_themes, dict) and raw_themes:
        active_theme = sorted(str(k) for k in raw_themes)[0]

    effective_tokens: dict[str, Any] = {}
    if isinstance(raw_themes, dict) and raw_themes:
        if active_theme is not None:
            if active_theme not in raw_themes:
                available = ", ".join(sorted(str(k) for k in raw_themes))
                diagnostics.append(
                    Diagnostic.error(
                        "unknown-theme",
                        "$.theme",
                        f"unknown theme '{active_theme}'; available: {available}",
                    )
                )
            else:
                theme_tokens = raw_themes[active_theme]
                if isinstance(theme_tokens, dict):
                    effective_tokens.update(theme_tokens)
                    data["theme"] = active_theme
    elif active_theme is not None:
        diagnostics.append(
            Diagnostic.error(
                "unknown-theme",
                "$.theme",
                f"unknown theme '{active_theme}'; document defines no themes",
            )
        )

    explicit_tokens = data.get("tokens")
    explicit_keys: set[str] = set()
    if isinstance(explicit_tokens, dict) and explicit_tokens:
        explicit_keys.update(explicit_tokens.keys())
        effective_tokens.update(explicit_tokens)
    theme_token_names = frozenset(k for k in effective_tokens if k not in explicit_keys)
    theme_bindings: dict[str, str] = {}
    if effective_tokens:
        if isinstance(data.get("style_classes"), dict):
            data["style_classes"] = _resolve_token_value(
                data["style_classes"],
                effective_tokens,
                "$.style_classes",
                diagnostics,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
        if isinstance(data.get("screen"), dict):
            data["screen"] = _resolve_token_value(
                data["screen"],
                effective_tokens,
                "$.screen",
                diagnostics,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
        if isinstance(data.get("screens"), list):
            data["screens"] = _resolve_token_value(
                data["screens"],
                effective_tokens,
                "$.screens",
                diagnostics,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
        if isinstance(data.get("overlays"), list):
            data["overlays"] = _resolve_token_value(
                data["overlays"],
                effective_tokens,
                "$.overlays",
                diagnostics,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )
        if isinstance(data.get("templates"), dict):
            data["templates"] = _resolve_token_value(
                data["templates"],
                effective_tokens,
                "$.templates",
                diagnostics,
                theme_token_names=theme_token_names,
                theme_bindings=theme_bindings,
            )

    if theme_bindings and isinstance(raw_themes, dict) and len(raw_themes) >= 2:
        data["theme_bindings"] = {k: theme_bindings[k] for k in sorted(theme_bindings)}

    _normalize_tree_ids(data, diagnostics)

    if not diagnostics:
        if isinstance(data.get("assets"), dict):
            data["assets"] = {k: data["assets"][k] for k in sorted(data["assets"])}
        if isinstance(data.get("fonts"), dict):
            data["fonts"] = {k: data["fonts"][k] for k in sorted(data["fonts"])}
        if isinstance(data.get("state"), dict):
            data["state"] = {k: data["state"][k] for k in sorted(data["state"])}
        if isinstance(data.get("templates"), dict):
            normalized_templates: dict[str, Any] = {}
            for tname in sorted(data["templates"]):
                tdef = data["templates"][tname]
                if isinstance(tdef, dict):
                    tdef = copy.deepcopy(tdef)
                    if isinstance(tdef.get("params"), dict):
                        tdef["params"] = {
                            pname: tdef["params"][pname] for pname in sorted(tdef["params"])
                        }
                    normalized_templates[tname] = tdef
                else:
                    normalized_templates[tname] = tdef
            data["templates"] = normalized_templates
        raw_trans = data.get("translations")
        if isinstance(raw_trans, dict) and all(
            isinstance(k, str) and isinstance(v, dict) for k, v in raw_trans.items()
        ):
            data["translations"] = {
                lang: {tk: raw_trans[lang][tk] for tk in sorted(raw_trans[lang])}
                for lang in sorted(raw_trans)
            }
            if data["translations"] and data.get("default_language") is None:
                data["default_language"] = sorted(data["translations"])[0]
        if isinstance(data.get("style_classes"), dict):
            data["style_classes"] = {
                cls_name: _canonicalize_styles_map(cls_styles)
                for cls_name, cls_styles in sorted(data["style_classes"].items())
            }
        screen = data.get("screen")
        if isinstance(screen, dict) and isinstance(screen.get("root"), dict):
            _canonicalize_mappings(screen["root"])
        screens = data.get("screens")
        if isinstance(screens, list):
            for extra_screen in screens:
                if isinstance(extra_screen, dict) and isinstance(extra_screen.get("root"), dict):
                    _canonicalize_mappings(extra_screen["root"])
        overlays = data.get("overlays")
        if isinstance(overlays, list):
            for overlay in overlays:
                if isinstance(overlay, dict) and isinstance(overlay.get("root"), dict):
                    _canonicalize_mappings(overlay["root"])
        templates = data.get("templates")
        if isinstance(templates, dict):
            for template in templates.values():
                if isinstance(template, dict) and isinstance(template.get("root"), dict):
                    _canonicalize_mappings(template["root"])

    if diagnostics:
        return ParseResult(document=None, diagnostics=tuple(diagnostics))

    try:
        document = UiDocument.model_validate(data)
    except ValidationError as exc:
        diagnostics.extend(_validation_diagnostics(exc))
        return ParseResult(document=None, diagnostics=tuple(diagnostics))

    if document.version != SUPPORTED_VERSION:
        diagnostics.append(
            Diagnostic.error(
                "unsupported-version",
                "$.version",
                f"unsupported schema version '{document.version}'; expected '{SUPPORTED_VERSION}'",
            )
        )
        return ParseResult(document=None, diagnostics=tuple(diagnostics))
    return ParseResult(document=document, diagnostics=())


def parse_json_text(text: str, *, theme: str | None = None) -> ParseResult:
    """Strictly decode JSON text and parse it into canonical IR."""
    try:
        data = _loads_strict(text)
    except _DuplicateKeyError as exc:
        return ParseResult(
            document=None,
            diagnostics=(Diagnostic.error("duplicate-key", "$", str(exc)),),
        )
    except (json.JSONDecodeError, ValueError) as exc:
        return ParseResult(
            document=None,
            diagnostics=(Diagnostic.error("invalid-json", "$", str(exc)),),
        )
    return parse_data(data, theme=theme)


__all__ = [
    "MAX_TREE_DEPTH",
    "SUPPORTED_VERSION",
    "ParseResult",
    "normalize_identifier",
    "parse_data",
    "parse_json_text",
]
