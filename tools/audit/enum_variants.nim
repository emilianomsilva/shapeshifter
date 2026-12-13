## Enum variant derivation + nested `case` tracking for the static audit
## (AUDIT IMP-04). Variant names are parsed from the enum declarations in
## `src/contracts/` and `src/widgets/` instead of relying on a hand-maintained
## list, and `case` frames are tracked on a stack so an inner `case` no longer
## clobbers the outer frame's "is this a core enum" state.

import std/[os, strutils, sets]
import ./drift_checks

const
  EnumSourceDirs* = ["src/contracts", "src/widgets"]
  CoreEnumHints* = [
    "kind", "keyAction", "overflowPolicy", "textAlign", "textVAlign",
    "cursor", "direction", "targetLang", "transitionProperty", "fillMode",
    "overlayKind", "layoutMode", "flexDirection", "flexWrap", "justifyContent",
    "alignItems", "gridTrackKind", "a11yRole", "fileDialogKind", "menuItemKind",
    "bindAttr", "dockZone", "blend", "geometry", "align",
    "mainAlign", "crossAlign", "variant"
  ]
  EnumStopTokens = [
    "enum", "type", "object", "ref", "ptr", "tuple", "distinct", "const",
    "proc", "func", "method", "iterator", "template", "macro", "converter"
  ]

type
  CaseFrame* = object
    indent*: int
    coreEnum*: bool

func leadingIndent(line: string): int =
  line.len - line.strip(leading = true, trailing = false).len

func firstIdent(text: string): string =
  let toks = tokenizeIdents(text)
  if toks.len > 0: toks[0] else: ""

proc addEnumBlockLines(lines: seq[string]; startIdx, enumIndent: int;
                       variants: var HashSet[string]) =
  var i = startIdx
  while i < lines.len:
    let line = lines[i]
    let stripped = line.strip()
    if stripped.len == 0 or stripped.startsWith("#"):
      inc i
      continue
    if leadingIndent(line) <= enumIndent: break
    let head = stripped.split("##")[0].split('=')[0]
    let tok = firstIdent(head)
    if tok.len > 0 and tok notin EnumStopTokens and tok notin variants:
      variants.incl(tok)
    inc i

proc collectEnumVariants*(rootDir: string): HashSet[string] =
  ## Every enum variant declared in the contract + widget layers.
  for rel in EnumSourceDirs:
    let dir = rootDir / rel
    if not dirExists(dir): continue
    for fullPath in walkDirRec(dir, yieldFilter = {pcFile}):
      if not fullPath.endsWith(".nim"): continue
      let lines = splitLines(readFile(fullPath))
      for idx, line in lines:
        let stripped = line.strip()
        if "= enum" notin stripped or stripped.startsWith("#"): continue
        let enumIndent = leadingIndent(line)
        let after = stripped[(stripped.find("= enum") + 6) .. ^1].strip()
        if after.len > 0 and not after.startsWith("{") and not after.startsWith("#"):
          for tok in tokenizeIdents(after.split("##")[0].split('=')[0]):
            if tok notin EnumStopTokens: result.incl(tok)
        addEnumBlockLines(lines, idx + 1, enumIndent, result)

proc caseLineCheck*(stack: var seq[CaseFrame]; loc, trimmed: string;
                    indent: int; variants: HashSet[string];
                    errors: var seq[string]) =
  ## Feed one stripped code line; reports `else:` on a core-enum `case`.
  # A line indented less than a frame's `case` line ends that frame (an inner
  # case can no longer hide an outer `else:` branch).
  while stack.len > 0 and indent < stack[^1].indent:
    discard stack.pop()
  # At the frame's own indent only `of`/`elif`/`else` lines belong to it.
  while stack.len > 0 and indent == stack[^1].indent and
        not (trimmed.startsWith("of ") or trimmed.startsWith("elif ") or
             trimmed.startsWith("else:")):
    discard stack.pop()
  if trimmed.startsWith("case "):
    var core = false
    for hint in CoreEnumHints:
      if hint in trimmed:
        core = true
        break
    stack.add(CaseFrame(indent: indent, coreEnum: core))
  elif stack.len > 0 and indent == stack[^1].indent:
    if trimmed.startsWith("of "):
      let colonIdx = trimmed.find(':')
      let patPart = if colonIdx > 3: trimmed[3 ..< colonIdx] else: trimmed
      for tok in tokenizeIdents(patPart):
        if tok in variants:
          stack[^1].coreEnum = true
          break
    elif trimmed.startsWith("else:") and stack[^1].coreEnum:
      errors.add(loc & ": `else:` branch forbidden on core enum `case` statement")
