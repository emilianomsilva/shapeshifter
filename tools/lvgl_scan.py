"""Read-only scanner for the vendored LVGL v9.6.1 public headers.

The scanner is used by the catalog generator and by coverage tests. It parses
public C prototypes, their optional-module guards, deprecation markers, and
public enum definitions directly from ``vendor/lvgl/include/lvgl``. It never
writes to or imports from the vendored checkout.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

LVGL_INCLUDE = Path("vendor/lvgl/include/lvgl")

_COMMENT_BLOCK_RE = re.compile(r"/\*.*?\*/", re.DOTALL)
_COMMENT_LINE_RE = re.compile(r"//[^\n]*")
_LV_USE_RE = re.compile(r"\b(LV_USE_[A-Z0-9_]+)\b")
_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_ENUM_RE = re.compile(
    r"\btypedef\s+enum\b[^{]*\{(.*?)\}\s*([A-Za-z_][A-Za-z0-9_]*)\s*;",
    re.DOTALL,
)


@dataclass(frozen=True, slots=True)
class Param:
    """A parsed C function parameter."""

    name: str
    type: str
    raw: str
    is_array: bool = False
    is_variadic: bool = False


@dataclass(frozen=True, slots=True)
class Function:
    """A parsed public C function prototype."""

    name: str
    return_type: str
    params: tuple[Param, ...]
    header: str
    guards: tuple[str, ...] = ()
    deprecated: bool = False
    variadic: bool = False
    raw: str = ""


@dataclass(frozen=True, slots=True)
class EnumDef:
    """A parsed public C enum."""

    name: str
    header: str
    constants: tuple[str, ...]
    bitmask: bool = False


@dataclass(slots=True)
class HeaderScan:
    """Everything extracted from one header."""

    path: str
    functions: list[Function] = field(default_factory=list)
    enums: list[EnumDef] = field(default_factory=list)
    classes: list[tuple[str, tuple[str, ...]]] = field(default_factory=list)


def strip_comments(text: str) -> str:
    """Remove C block and line comments while preserving newlines."""
    text = _COMMENT_BLOCK_RE.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    return _COMMENT_LINE_RE.sub("", text)


def _positive_guard_tokens(expr: str) -> list[str]:
    """Return ``LV_USE_*`` tokens that are positively required by ``expr``.

    Header guards are simple conjunctions of ``LV_USE_*`` conditions. Negated
    or disjunctive conditions are not capability requirements, so those parts
    are ignored rather than falsely marking a declaration as optional.
    """
    tokens: list[str] = []
    if not expr:
        return tokens
    if "||" in expr:
        return tokens
    for part in expr.split("&&"):
        stripped = part.strip().strip("()")
        if stripped.startswith("!"):
            continue
        for token in _LV_USE_RE.findall(stripped):
            if token not in tokens:
                tokens.append(token)
    return tokens


def _guards_for_text(text: str) -> list[tuple[str, str | None]]:
    """Return the active ``LV_USE_*`` conditions for each line of ``text``.

    Each entry is ``(condition, else_condition)`` where the first item is the
    active positive requirement joined with ``" && "`` or an empty string.
    """
    lines = text.splitlines()
    result: list[tuple[str, str | None]] = []
    # Each frame is the positive tokens required by the active branch.
    stack: list[list[str]] = []
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("#"):
            directive = stripped[1:].strip()
            keyword = directive.split(None, 1)[0] if directive else ""
            rest = directive[len(keyword) :].strip()
            if keyword in {"if", "ifdef", "ifndef"}:
                if keyword == "ifdef":
                    tokens = _positive_guard_tokens(rest)
                elif keyword == "ifndef":
                    tokens = []
                else:
                    tokens = _positive_guard_tokens(rest)
                stack.append(tokens)
            elif keyword == "elif" and stack:
                stack[-1] = _positive_guard_tokens(rest)
            elif keyword == "else" and stack:
                # An else branch of a positive LV_USE guard is not a
                # positive requirement.
                stack[-1] = []
            elif keyword == "endif" and stack:
                stack.pop()
        active: list[str] = []
        for frame in stack:
            for token in frame:
                if token not in active:
                    active.append(token)
        result.append((" && ".join(active), None))
    return result


def _split_top_level(text: str, delimiter: str = ",") -> list[str]:
    parts: list[str] = []
    start = 0
    paren = 0
    bracket = 0
    brace = 0
    for i, ch in enumerate(text):
        if ch == "(":
            paren += 1
        elif ch == ")":
            paren -= 1
        elif ch == "[":
            bracket += 1
        elif ch == "]":
            bracket -= 1
        elif ch == "{":
            brace += 1
        elif ch == "}":
            brace -= 1
        elif ch == delimiter and paren == 0 and bracket == 0 and brace == 0:
            parts.append(text[start:i].strip())
            start = i + 1
    tail = text[start:].strip()
    if tail:
        parts.append(tail)
    return parts


def _parse_param(raw: str) -> Param:
    raw = " ".join(raw.split())
    if raw == "void" or raw == "":
        return Param(name="", type="void", raw=raw)
    if raw == "...":
        return Param(name="", type="...", raw=raw, is_variadic=True)
    # Function pointer parameter: ret (* name)(args)
    fp_match = re.search(r"\(\s*\*\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)", raw)
    if fp_match:
        return Param(
            name=fp_match.group(1),
            type=raw.replace(fp_match.group(0), "(*)"),
            raw=raw,
        )
    is_array = False
    working = raw
    while True:
        arr_match = re.search(r"\[\s*[A-Za-z0-9_]*\s*\]\s*$", working)
        if not arr_match:
            break
        is_array = True
        working = working[: arr_match.start()].rstrip()
    tokens = working.split()
    name = ""
    type_text = working
    keywords = {
        "const",
        "volatile",
        "unsigned",
        "signed",
        "long",
        "short",
        "int",
        "char",
        "void",
        "float",
        "double",
        "bool",
    }
    if len(tokens) >= 2 and _IDENT_RE.match(tokens[-1]) and tokens[-1] not in keywords:
        name = tokens[-1]
        working = " ".join(tokens[:-1])
    type_text = working if len(tokens) == 1 else re.sub(r"\s*\*\s*", " *", working).strip()
    return Param(name=name, type=type_text, raw=raw, is_array=is_array)


def parse_params(param_text: str) -> tuple[Param, ...]:
    """Parse a C parameter list."""
    text = param_text.strip()
    if not text or text == "void":
        return ()
    params: list[Param] = []
    for part in _split_top_level(text):
        param = _parse_param(part)
        if param.type != "void":
            params.append(param)
    return tuple(params)


def _strip_leading_macros(stmt: str) -> tuple[str, bool]:
    """Strip leading ``LV_DEPRECATED(...)``/attribute macros from a statement."""
    deprecated = False
    working = stmt.strip()
    while True:
        working = working.strip()
        if working.startswith("LV_DEPRECATED"):
            deprecated = True
            idx = working.find("(")
            if idx == -1:
                working = (working[len("LV_DEPRECATED") :]).lstrip()
                continue
            depth = 0
            end = idx
            for i in range(idx, len(working)):
                if working[i] == "(":
                    depth += 1
                elif working[i] == ")":
                    depth -= 1
                    if depth == 0:
                        end = i
                        break
            working = working[end + 1 :].lstrip()
            continue
        macro = re.match(r"^[A-Z][A-Z0-9_]*\s*", working)
        if macro and macro.group(0).strip() in {
            "LV_ATTRIBUTE_EXTERN_DATA",
            "LV_EXPORT_CONST_INT",
            "LV_FORMAT_ATTRIBUTE",
        }:
            working = working[macro.end() :]
            continue
        break
    return working, deprecated


def _parse_prototype(
    stmt: str,
    header: str,
    guards: tuple[str, ...],
) -> Function | None:
    raw = " ".join(stmt.split())
    body = raw.rstrip(";").strip()
    body, deprecated = _strip_leading_macros(body)
    if not body or body.startswith(("typedef", "enum", "struct", "union", "extern", "#")):
        return None
    body = re.sub(r"\s*LV_FORMAT_ATTRIBUTE\s*\([^)]*\)\s*$", "", body).strip()
    open_idx = -1
    for i, ch in enumerate(body):
        if ch == "(":
            open_idx = i
            break
    if open_idx <= 0:
        return None
    before = body[:open_idx].rstrip()
    name_match = re.search(r"([A-Za-z_][A-Za-z0-9_]*)$", before)
    if not name_match:
        return None
    name = name_match.group(1)
    return_type = before[: name_match.start()].strip()
    if not return_type:
        return None
    if "*" in return_type and return_type.endswith(")") and "(*" in return_type:
        return None
    depth = 0
    close_idx = -1
    for i in range(open_idx, len(body)):
        if body[i] == "(":
            depth += 1
        elif body[i] == ")":
            depth -= 1
            if depth == 0:
                close_idx = i
                break
    if close_idx == -1:
        return None
    tail = body[close_idx + 1 :].strip()
    if tail and not tail.startswith(("LV_ATTRIBUTE", "LV_FORMAT_ATTRIBUTE")):
        return None
    param_text = body[open_idx + 1 : close_idx]
    params = parse_params(param_text)
    variadic = any(p.is_variadic for p in params)
    return Function(
        name=name,
        return_type=" ".join(return_type.split()),
        params=params,
        header=header,
        guards=guards,
        deprecated=deprecated,
        variadic=variadic,
        raw=raw,
    )


def _strip_directive_lines(text: str) -> str:
    return "\n".join("" if line.strip().startswith("#") else line for line in text.splitlines())


def _parse_enums_from_clean(text: str, header: str) -> list[EnumDef]:
    enums: list[EnumDef] = []
    no_directives = _strip_directive_lines(text)
    for match in _ENUM_RE.finditer(no_directives):
        body, name = match.group(1), match.group(2)
        constants: list[str] = []
        for entry in _split_top_level(body):
            entry = entry.strip()
            if not entry:
                continue
            head = entry.split("=", 1)[0].strip()
            ident_match = re.match(r"([A-Za-z_][A-Za-z0-9_]*)", head)
            if not ident_match:
                continue
            constant = ident_match.group(1)
            if constant.startswith("_"):
                # Private/internal enum constants are not public values.
                continue
            if constant not in constants:
                constants.append(constant)
        bitmask = any(re.search(r"<<|\|", line) for line in body.splitlines() if "=" in line)
        enums.append(
            EnumDef(
                name=name,
                header=header,
                constants=tuple(constants),
                bitmask=bitmask,
            )
        )
    return enums


def _is_definition_buffer(buffer: list[str]) -> bool:
    joined = " ".join(" ".join(buffer).split())
    return joined.startswith(("typedef", "struct", "union", "enum"))


def scan_header(path: Path, root: Path = Path(".")) -> HeaderScan:
    """Scan one header file."""
    rel = path.relative_to(root).as_posix() if path.is_absolute() else path.as_posix()
    raw = path.read_text(encoding="utf-8")
    clean = strip_comments(raw)
    guards_per_line = _guards_for_text(clean)
    no_directives = _strip_directive_lines(clean)
    lines = no_directives.splitlines()
    scan = HeaderScan(path=rel)
    scan.enums = _parse_enums_from_clean(clean, rel)

    buffer: list[str] = []
    start_line = 0
    brace_depth = 0
    paren_depth = 0
    bracket_depth = 0

    def finish_prototype() -> None:
        nonlocal buffer
        if not buffer:
            return
        stmt = " ".join(" ".join(buffer).split())
        guard_tokens = (
            guards_per_line[min(start_line - 1, len(guards_per_line) - 1)][0]
            if guards_per_line
            else ""
        )
        guards = tuple(tok for tok in guard_tokens.split(" && ") if tok)
        buffer = []
        if "(" not in stmt:
            return
        func = _parse_prototype(stmt, rel, guards)
        if func is not None:
            scan.functions.append(func)

    for lineno, line in enumerate(lines, start=1):
        class_match = re.search(
            r"\bextern\s+const\s+lv_obj_class_t\s+"
            r"([A-Za-z_][A-Za-z0-9_]*)\s*;",
            line,
        )
        if class_match:
            guard_tokens = (
                guards_per_line[min(lineno - 1, len(guards_per_line) - 1)][0]
                if guards_per_line
                else ""
            )
            guards = tuple(tok for tok in guard_tokens.split(" && ") if tok)
            scan.classes.append((class_match.group(1), guards))
        stripped = line.strip()
        if not buffer and (
            not stripped or stripped in {"}", 'extern "C" {', 'extern "C"', 'extern "C" }'}
        ):
            continue
        if not buffer:
            start_line = lineno
        buffer.append(line)
        start_brace = brace_depth
        for ch in line:
            if ch == "{":
                brace_depth += 1
            elif ch == "}":
                brace_depth -= 1
            elif ch == "(":
                paren_depth += 1
            elif ch == ")":
                paren_depth -= 1
            elif ch == "[":
                bracket_depth += 1
            elif ch == "]":
                bracket_depth -= 1

        if ";" in line and brace_depth == 0 and paren_depth == 0 and bracket_depth == 0:
            finish_prototype()
            brace_depth = paren_depth = bracket_depth = 0
        elif (
            "{" in line
            and start_brace == 0
            and brace_depth > 0
            and not _is_definition_buffer(buffer)
        ):
            # A function body started; it will be discarded when it closes.
            pass
        elif start_brace > 0 and brace_depth == 0:
            # Closed a brace block. If it was a function definition (not a
            # typedef/struct/enum opening a declaration), discard it.
            if not _is_definition_buffer(buffer):
                buffer = []
                paren_depth = bracket_depth = 0
            elif ";" in line:
                # Completed typedef/struct declaration ending on this line.
                finish_prototype()
                brace_depth = paren_depth = bracket_depth = 0
    return scan


def scan_tree(root: Path | None = None) -> list[HeaderScan]:
    """Scan all public headers in deterministic order."""
    base = root or Path(".")
    include = base / "vendor/lvgl/include/lvgl"
    paths = sorted(include.rglob("*.h"))
    return [scan_header(path, root=base) for path in paths]


def widget_header_paths(root: Path | None = None) -> list[Path]:
    """Return widget headers in deterministic order."""
    base = root or Path(".")
    include = base / "vendor/lvgl/include/lvgl"
    paths = sorted((include / "widgets").glob("*.h"))
    fe = include / "others/file_explorer/lv_file_explorer.h"
    if fe.exists():
        paths.append(fe)
    return paths


def function_prefix_from_name(name: str) -> str:
    """Best-effort widget prefix from ``lv_<prefix>_...``."""
    if not name.startswith("lv_"):
        return ""
    rest = name[3:]
    return rest.split("_", 1)[0]
