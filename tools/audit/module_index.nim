## Canonical module index + directive parsing for the static audit (AUDIT IMP-02).
## Resolves `import` / `from` / `export` / `include` targets to repo-relative
## module paths using the same search roots as nim.cfg (`--path:src|tools|tests`),
## so layer rules cannot be bypassed by spelling (`extractor/x`, `wasm/x`,
## `golden_lib`) or by using `export`/`include` instead of `import`.

import std/[os, strutils, sets]

type
  ModuleIndex* = object
    ## Repo-relative module paths WITHOUT the `.nim` suffix ("src/core/i18n").
    modules*: HashSet[string]

const
  SearchRoots* = ["src", "tools", "tests", "pkgs/shapeshifter-lucide-icons/src"]

proc buildModuleIndex*(rootDir: string): ModuleIndex =
  for root in SearchRoots:
    let absRoot = rootDir / root
    if not dirExists(absRoot): continue
    for fullPath in walkDirRec(absRoot, yieldFilter = {pcFile}):
      if not fullPath.endsWith(".nim"): continue
      let rel = relativePath(fullPath, rootDir).replace("\\", "/")
      result.modules.incl(rel[0 ..< rel.len - 4])

proc resolveModule*(idx: ModuleIndex; target, relDir: string): string =
  ## Canonical repo-relative path for `target`, or "" when the target is a
  ## stdlib module or does not resolve to a file in this repo.
  let clean = target.replace("\\", "/").strip()
  if clean.len == 0 or clean.startsWith("std/"): return ""
  if clean.startsWith("."):
    var stack: seq[string] = @[]
    for part in relDir.split('/'):
      if part.len > 0: stack.add(part)
    for part in clean.split('/'):
      if part.len == 0 or part == ".": continue
      if part == "..":
        if stack.len == 0: return ""
        discard stack.pop()
      else:
        stack.add(part)
    let cand = stack.join("/")
    return if cand in idx.modules: cand else: ""
  for root in SearchRoots:
    let cand = root / clean
    if cand in idx.modules: return cand
  return ""

func splitTopLevel(text: string): seq[string] =
  ## Split on commas that are not inside `[...]`.
  var depth = 0
  var cur = ""
  for ch in text:
    if ch == '[':
      inc depth
      cur.add(ch)
    elif ch == ']':
      dec depth
      cur.add(ch)
    elif ch == ',' and depth == 0:
      result.add(cur)
      cur = ""
    else:
      cur.add(ch)
  result.add(cur)

func isDirectiveStart*(line: string): bool =
  let t = line.strip()
  t.startsWith("import ") or t.startsWith("include ") or
    t.startsWith("export ") or t.startsWith("from ")

func directiveNeedsContinuation*(text: string): bool =
  ## Unbalanced `[` or a trailing `,` means the directive spans more lines.
  var depth = 0
  for ch in text:
    if ch == '[': inc depth
    elif ch == ']': dec depth
  result = depth > 0 or text.strip().endsWith(",")

func directiveTargets*(directive: string): seq[string] =
  ## Module targets named by one complete import/from/export/include directive.
  let text = directive.strip()
  var body = ""
  if text.startsWith("import "): body = text[7 .. ^1]
  elif text.startsWith("include "): body = text[8 .. ^1]
  elif text.startsWith("export "): body = text[7 .. ^1]
  elif text.startsWith("from "):
    let idx = text.find(" import ")
    if idx <= 5: return
    body = text[5 ..< idx]
  else:
    return
  for part in splitTopLevel(body):
    let p = part.strip()
    if p.len == 0: continue
    let bOpen = p.find('[')
    if bOpen > 0:
      let prefix = p[0 ..< bOpen].strip()
      let bClose = p.rfind(']')
      if bClose > bOpen:
        for inner in splitTopLevel(p[bOpen + 1 ..< bClose]):
          let t = inner.strip().split(' ')[0]
          if t.len > 0: result.add(prefix & t)
    else:
      # `foo except a, b` / `foo as bar` keep only the module token.
      let t = p.split(' ')[0]
      if t.len > 0: result.add(t)

func directiveKind*(directive: string): string =
  let t = directive.strip()
  if t.startsWith("import ") or t.startsWith("from "): "import"
  elif t.startsWith("include "): "include"
  elif t.startsWith("export "): "export"
  else: ""

func exportModulePart*(target: string): string =
  ## `easing.solveCubicBezier` -> `easing`; `core/i18n` and bare names stay.
  let dot = target.find('.')
  if dot > 0 and '/' notin target: target[0 ..< dot] else: target

func lastSegment*(modulePath: string): string =
  let slash = modulePath.rfind('/')
  if slash >= 0: modulePath[slash + 1 .. ^1] else: modulePath
