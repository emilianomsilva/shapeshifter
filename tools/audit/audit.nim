## Static architecture & quality gate for shapeshifter (docs/03_STRICT_COMPILATION_AND_QUALITY.md).
## Enforces layer isolation (allowlists over a canonical module index, covering
## import/from/export/include), zero Node/Python, pragma containment, no bare
## except, exhaustive core enum case statements (variants derived from the enum
## declarations), file line limits, and no --hints:off bypasses.

import std/[os, strutils, sets, tables]
import ./drift_checks
import ./drift_guards
import ./[module_index, layer_rules, enum_variants, cfg_checks]

const
  SoftLineLimit = 350
  HardLineLimit = 450
  ForbiddenRepoFiles = [
    "package.json", "package-lock.json", "pnpm-lock.yaml",
    "requirements.txt", "pyproject.toml"
  ]
  ForbiddenRepoExts = [".mjs", ".cjs", ".py", ".zip", ".sh", ".bat", ".cmd", ".ts", ".tsx"]
  PureStdlibAllowlist = [
    "std/unicode", "std/json", "std/tables", "std/strutils", "std/math",
    "std/algorithm", "std/sequtils", "std/sets", "std/hashes", "std/options",
    "std/parseutils", "std/strformat", "std/bitops", "std/endians", "std/base64"
  ]
  AppForbiddenFfiTokens = ["importc", "passc", "passl", "emit"]

func hasForbiddenLayerToken(code: string): string =
  for tok in tokenizeIdents(code):
    let low = tok.toLowerAscii()
    if low in ["importc", "passl", "passc", "emit", "compile",
               "sdl", "sdl2", "opengl", "gl", "stb", "stbtt"]:
      return tok
    if low.startsWith("sdl") or low.startsWith("opengl") or low.startsWith("stbtt") or
       (tok.len > 2 and tok[0].toLowerAscii() == 'g' and tok[1].toLowerAscii() == 'l' and tok[2] in {'A'..'Z', '_'}):
      return tok
  result = ""

func stdRuleViolation(layer: LayerKind; rawStd: string): string =
  ## "" when the stdlib import is allowed in `layer`, else the error text.
  case layer
  of lkContracts:
    if rawStd != "std/tables" and rawStd != "std/options":
      result = "forbidden import in src/contracts/: " & rawStd
  of lkCore, lkWidgets, lkWasmEngine, lkWasmSerialize:
    if rawStd notin PureStdlibAllowlist:
      result = "forbidden import in " & layerLabel(layer) & ": " & rawStd & " (not in pure stdlib allowlist)"
  else:
    result = ""

proc checkModuleTarget(layer: LayerKind; kind, target, resolved, loc: string;
                       errors: var seq[string]) =
  if resolved.len == 0:
    if target.len > 0 and not target.startsWith("std/"):
      if kind == "include":
        if layer != lkNone:
          errors.add(loc & ": unresolved module include in " & layerLabel(layer) & ": " & target)
        else:
          errors.add(loc & ": unresolved module include: " & target)
      elif kind == "import" and layer != lkNone:
        errors.add(loc & ": unresolved module import in " & layerLabel(layer) & ": " & target)
    return
  if layer == lkNone: return
  if isAllowedModule(layer, resolved): return
  if layer == lkCli and resolved.startsWith("src/core/"):
    errors.add(loc & ": src/cli/ may import only src/core/ir_loader* from src/core/: " & target)
  else:
    errors.add(loc & ": forbidden " & kind & " in " & layerLabel(layer) & ": " & target &
      " (resolves to " & resolved & ")")

proc auditNimFile(relPath: string; lines: seq[string]; idx: ModuleIndex;
                  variants: HashSet[string]; errors, notes: var seq[string];
                  outIncludes: var seq[string]) =
  let layer = layerOf(relPath)
  let inBackends = relPath.startsWith("src/backends/")
  let strictFile = relPath.startsWith("src/") or relPath.startsWith("tools/") or
                   relPath.startsWith("scripts/") or relPath.startsWith("templates/")
  let pureLayer = layer in {lkContracts, lkCore, lkWidgets, lkWasmEngine, lkWasmSerialize}
  if strictFile:
    if lines.len > HardLineLimit:
      errors.add(relPath & ": exceeds hard " & $HardLineLimit & "-line limit (" & $lines.len & " lines)")
    elif lines.len > SoftLineLimit:
      notes.add(relPath & ": exceeds soft " & $SoftLineLimit & "-line guideline (" & $lines.len & " lines)")
  elif relPath.startsWith("tests/") and lines.len > HardLineLimit:
    # Tests carry a hard cap only (soft 350 guideline applies to src/tools);
    # documented in AGENTS.md invariant 10 (post-audit clarification).
    errors.add(relPath & ": exceeds hard " & $HardLineLimit & "-line limit (" & $lines.len & " lines)")

  let relDir = (let slashIdx = relPath.rfind('/'); if slashIdx >= 0: relPath[0 ..< slashIdx] else: "")
  var inBlock = false
  var caseStack: seq[CaseFrame] = @[]
  var pendDir = ""
  var importedModules: seq[string] = @[]
  var pendingExports: seq[tuple[target, loc: string]] = @[]

  template processDirective(directive: string; loc: string) =
    let kind = directiveKind(directive)
    for target in directiveTargets(directive):
      let rawStd = target.replace("\\", "/")
      if rawStd.startsWith("std/"):
        let stdErr = stdRuleViolation(layer, rawStd)
        if stdErr.len > 0: errors.add(loc & ": " & stdErr)
        continue
      let resolved = resolveModule(idx, target, relDir)
      if kind == "include" and resolved.len > 0:
        outIncludes.add(resolved & ".nim")
      if kind == "export":
        pendingExports.add((target, loc))
        continue
      if resolved.len > 0 and kind == "import": importedModules.add(resolved)
      checkModuleTarget(layer, kind, target, resolved, loc, errors)

  for idxLine, rawLine in lines:
    let loc = relPath & ":" & $(idxLine + 1)
    var blockImport = inBlock
    let importLine = stripCommentAndStrings(rawLine, blockImport, stripStrings = false).strip()
    let code = stripCommentAndStrings(rawLine, inBlock, stripStrings = true)
    let trimmed = code.strip()
    if trimmed.len == 0 and importLine.len == 0: continue

    if strictFile and trimmed.len > 0:
      caseLineCheck(caseStack, loc, trimmed, code.len - code.strip(leading = true, trailing = false).len,
                    variants, errors)

    if trimmed.len > 0:
      let lowTrim = trimmed.toLowerAscii()
      if ("warning[" in lowTrim or "hint[" in lowTrim) and (": off" in lowTrim or ":off" in lowTrim):
        if not inBackends:
          errors.add(loc & ": warning/hint suppression pragma forbidden outside src/backends/")
        elif idxLine == 0 or not lines[idxLine - 1].strip().startsWith("#"):
          errors.add(loc & ": suppression pragma in src/backends/ requires a preceding # justification comment")

      if trimmed.startsWith("except:") or (trimmed.startsWith("except") and trimmed[6 .. ^1].strip() == ":"):
        errors.add(loc & ": bare `except:` is forbidden; specify `except CatchableError` or concrete type")

      if pureLayer:
        let badTok = hasForbiddenLayerToken(code)
        if badTok.len > 0:
          errors.add(loc & ": forbidden OS/GPU/FFI token `" & badTok & "` in pure layer")
      elif layer == lkApp:
        for tok in tokenizeIdents(code):
          if tok.toLowerAscii() in AppForbiddenFfiTokens:
            errors.add(loc & ": forbidden raw FFI token `" & tok & "` in src/app/ (must live in src/backends/)")
            break

    if pendDir.len > 0:
      pendDir.add(" " & importLine)
      if not directiveNeedsContinuation(pendDir):
        processDirective(pendDir, loc)
        pendDir = ""
    elif isDirectiveStart(importLine):
      if directiveNeedsContinuation(importLine):
        pendDir = importLine
      else:
        processDirective(importLine, loc)
  if pendDir.len > 0:
    processDirective(pendDir, relPath & ": (unterminated directive)")

  for (target, loc) in pendingExports:
    let modulePart = exportModulePart(target)
    var resolved = ""
    if modulePart.contains('/') or modulePart.startsWith("."):
      resolved = resolveModule(idx, modulePart, relDir)
    else:
      for imported in importedModules:
        if lastSegment(imported) == modulePart:
          resolved = imported
          break
      if resolved.len == 0:
        resolved = resolveModule(idx, modulePart, relDir)
    if resolved.len > 0:
      checkModuleTarget(layer, "export", target, resolved, loc, errors)

type
  AuditReport* = object
    errors*: seq[string]
    notes*: seq[string]

proc auditRepo*(rootDir: string): AuditReport =
  result = AuditReport(errors: @[], notes: @[])
  var confCount = 0
  let absRoot = absolutePath(rootDir)
  let idx = buildModuleIndex(absRoot)
  var variants = collectEnumVariants(absRoot)
  for v in CoreEnumVariants:
    variants.incl(v)
  var widgetKinds = initHashSet[string]()
  for v in variants:
    if v.startsWith("wk"): widgetKinds.incl(v)
  var fileLoc = initTable[string, int]()
  var fileIncs = initTable[string, seq[string]]()
  for fullPath in walkDirRec(absRoot, yieldFilter = {pcFile}):
    let relPath = relativePath(fullPath, absRoot).replace("\\", "/")
    if relPath.startsWith(".git/") or relPath.startsWith(".codegraph/") or
       relPath.startsWith("build/") or relPath.startsWith("nimcache/") or
       relPath.startsWith("assets/"):
      continue
    let (_, name, ext) = splitFile(relPath)
    let baseName = name & ext
    if baseName in ForbiddenRepoFiles or ext in ForbiddenRepoExts:
      result.errors.add(relPath & ": Node.js/Python files are forbidden in shapeshifter")
      continue
    if ext == ".js" and not relPath.startsWith("tools/wasm/"):
      result.errors.add(relPath & ": JavaScript files are confined to tools/wasm/ (ADR-010)")
      continue
    if baseName in ["nim.cfg", "nim_wasm.cfg", "shapeshifter.nimble"] or ext == ".nims":
      let cfgLines = splitLines(readFile(fullPath))
      for lineIdx, rawLine in cfgLines:
        let stripped = rawLine.strip()
        if not stripped.startsWith("#") and "--hints:off" in stripped:
          result.errors.add(relPath & ":" & $(lineIdx + 1) & ": `--hints:off` is forbidden (silently disables --hintAsError)")
    if relPath.startsWith("spec/conformance/") and ext == ".json":
      inc confCount
    if ext == ".nim" and (relPath.startsWith("src/") or relPath.startsWith("tools/") or
                          relPath.startsWith("tests/") or relPath.startsWith("scripts/") or
                          relPath.startsWith("templates/")):
      let fLines = splitLines(readFile(fullPath))
      var incs: seq[string] = @[]
      auditNimFile(relPath, fLines, idx, variants, result.errors, result.notes, incs)
      fileLoc[relPath] = fLines.len
      if incs.len > 0:
        fileIncs[relPath] = incs
  proc expandedLoc(path: string; seen: var HashSet[string]): int =
    if path in seen: return 0
    seen.incl(path)
    result = fileLoc.getOrDefault(path, 0)
    if path in fileIncs:
      for incPath in fileIncs[path]:
        result += expandedLoc(incPath, seen)
  for relPath in fileIncs.keys:
    if (relPath.startsWith("src/") or relPath.startsWith("tools/") or
        relPath.startsWith("scripts/") or relPath.startsWith("templates/")) and
       not relPath.endsWith("_inc.nim"):
      var seen = initHashSet[string]()
      let total = expandedLoc(relPath, seen)
      if total > HardLineLimit:
        result.errors.add(relPath & ": include-expanded unit exceeds " & $HardLineLimit &
                          "-line limit (" & $total & " lines)")
  auditDriftChecks(absRoot, confCount, widgetKinds, result.errors)
  auditDriftGuards(absRoot, confCount, result.errors)
  auditCfgStrictness(absRoot, result.errors)

when isMainModule:
  import std/parseopt
  proc main() =
    var rootDir = "."
    var parser = initOptParser(commandLineParams())
    for kind, key, val in parser.getopt():
      case kind
      of cmdLongOption:
        if key == "root" and val.len > 0: rootDir = val
      of cmdShortOption, cmdArgument, cmdEnd: discard
    let report = auditRepo(rootDir)
    for n in report.notes: echo "NOTE: ", n
    if report.errors.len > 0:
      for e in report.errors: stderr.writeLine("AUDIT ERROR: " & e)
      quit(1)
    echo "shapeshifter audit passed (0 violations)."
  main()
