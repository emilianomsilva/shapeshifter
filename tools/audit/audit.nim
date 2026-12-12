## Static architecture & quality gate for shapeshifter (docs/03_STRICT_COMPILATION_AND_QUALITY.md).
## Enforces layer isolation, zero Node/Python, pragma containment, no bare except,
## exhaustive core enum case statements, file line limits, and no --hints:off bypasses.

import std/[os, strutils]
import ./drift_checks

const
  SoftLineLimit = 350
  HardLineLimit = 450
  ForbiddenRepoFiles = [
    "package.json", "package-lock.json", "pnpm-lock.yaml",
    "requirements.txt", "pyproject.toml"
  ]
  ForbiddenRepoExts = [".mjs", ".cjs", ".py", ".zip"]
  CoreEnumHints = [
    "kind", "keyAction", "overflowPolicy", "textAlign", "textVAlign",
    "cursor", "direction", "targetLang", "transitionProperty", "fillMode",
    "overlayKind", "layoutMode", "flexDirection", "flexWrap", "justifyContent",
    "alignItems", "gridTrackKind", "a11yRole", "fileDialogKind", "menuItemKind",
    "bindAttr", "dockZone", "blend", "geometry", "align",
    "mainAlign", "crossAlign", "variant"
  ]
func extractImportTargets(trimmed: string): seq[string] =
  var rest = ""
  if trimmed.startsWith("import "): rest = trimmed[7 .. ^1]
  elif trimmed.startsWith("from "):
    let idx = trimmed.find(" import ")
    if idx > 5: rest = trimmed[5 ..< idx]
  if rest.len == 0: return
  let bOpen = rest.find('[')
  if bOpen >= 0:
    let prefix = rest[0 ..< bOpen].strip()
    let bClose = rest.find(']', bOpen)
    if bClose > bOpen:
      for part in rest[bOpen + 1 ..< bClose].split(','):
        let p = part.strip()
        if p.len > 0: result.add(prefix & p)
  else:
    for part in rest.split(','):
      let p = part.strip().split(' ')[0]
      if p.len > 0: result.add(p)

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

func resolveImportPath(imp, relDir: string): string =
  ## Canonical repo-relative module path for an import target (audit hardening):
  ## "./" and "../" segments are folded against the importing file's directory;
  ## bare module names resolve under src/ (nim.cfg path), std/ stays as-is.
  let clean = imp.replace("\\", "/")
  if clean.startsWith("std/"): return clean
  var stack: seq[string] = @[]
  if clean.startsWith("."):
    for part in relDir.split('/'):
      if part.len > 0: stack.add(part)
  else:
    let firstSeg = clean.split('/')[0]
    if firstSeg in ["wasm", "extractor", "audit"]:
      stack.add("tools")
    else:
      stack.add("src")
  for part in clean.split('/'):
    if part.len == 0 or part == ".": continue
    if part == "..":
      if stack.len > 0: discard stack.pop()
      else: stack.add("..")
    else:
      stack.add(part)
  result = stack.join("/")

proc auditNimFile(relPath: string; lines: seq[string];
                  errors, notes: var seq[string]) =
  let inContracts = relPath.startsWith("src/contracts/")
  let inCore = relPath.startsWith("src/core/")
  let inWidgets = relPath.startsWith("src/widgets/")
  let inBackends = relPath.startsWith("src/backends/")
  let inCli = relPath.startsWith("src/cli/")
  let inExtractor = relPath.startsWith("tools/extractor/")
  let inUmbrella = relPath == "src/shapeshifter.nim"
  let inWasmEngine = relPath == "tools/wasm/shapeshifter_wasm.nim"
  let inWasmSerialize = relPath == "tools/wasm/wasm_serialize.nim"
  let inApp = relPath.startsWith("src/app/")
  let inSrcOrTools = relPath.startsWith("src/") or relPath.startsWith("tools/")
  if inSrcOrTools:
    if lines.len > HardLineLimit:
      errors.add(relPath & ": exceeds hard " & $HardLineLimit & "-line limit (" & $lines.len & " lines)")
    elif lines.len > SoftLineLimit:
      notes.add(relPath & ": exceeds soft " & $SoftLineLimit & "-line guideline (" & $lines.len & " lines)")
  elif relPath.startsWith("tests/") and lines.len > HardLineLimit:
    # Tests carry a hard cap only (soft 350 guideline applies to src/tools);
    # documented in AGENTS.md invariant 10 (post-audit clarification).
    errors.add(relPath & ": exceeds hard " & $HardLineLimit & "-line limit (" & $lines.len & " lines)")

  var inBlock = false
  var caseActive = false
  var caseIndent = 0
  var caseCoreEnum = false
  var pendImp = ""
  for idx, rawLine in lines:
    let loc = relPath & ":" & $(idx + 1)
    var blockImport = inBlock
    let importLine = stripCommentAndStrings(rawLine, blockImport, stripStrings = false).strip()
    let code = stripCommentAndStrings(rawLine, inBlock, stripStrings = true)
    let trimmed = code.strip()
    if trimmed.len == 0: continue

    let indent = code.len - code.strip(leading = true, trailing = false).len
    if caseActive and indent <= caseIndent and
       not trimmed.startsWith("of ") and not trimmed.startsWith("elif ") and
       not trimmed.startsWith("else:"):
      caseActive = false

    let lowTrim = trimmed.toLowerAscii()
    if ("warning[" in lowTrim or "hint[" in lowTrim) and (": off" in lowTrim or ":off" in lowTrim):
      if not inBackends:
        errors.add(loc & ": warning/hint suppression pragma forbidden outside src/backends/")
      elif idx == 0 or not lines[idx - 1].strip().startsWith("#"):
        errors.add(loc & ": suppression pragma in src/backends/ requires a preceding # justification comment")

    if trimmed.startsWith("except:") or (trimmed.startsWith("except") and trimmed[6 .. ^1].strip() == ":"):
      errors.add(loc & ": bare `except:` is forbidden; specify `except CatchableError` or concrete type")

    if inSrcOrTools:
      if trimmed.startsWith("case "):
        caseActive = true; caseIndent = indent; caseCoreEnum = false
        for hint in CoreEnumHints:
          if hint in trimmed: caseCoreEnum = true; break
      elif caseActive and indent == caseIndent:
        if trimmed.startsWith("of "):
          let colonIdx = trimmed.find(':')
          let patPart = if colonIdx > 3: trimmed[3 ..< colonIdx] else: trimmed
          for v in CoreEnumVariants:
            if v in tokenizeIdents(patPart): caseCoreEnum = true; break
        elif trimmed.startsWith("else:") and caseCoreEnum:
          errors.add(loc & ": `else:` branch forbidden on core enum `case` statement")

    var impCheckLine = ""
    if pendImp.len > 0:
      pendImp.add(" " & importLine)
      if ']' in importLine: (impCheckLine = pendImp; pendImp.setLen(0))
    elif (importLine.startsWith("import ") or importLine.startsWith("from ")) and '[' in importLine and ']' notin importLine:
      pendImp = importLine
    else:
      impCheckLine = importLine

    let relDir = (let slashIdx = relPath.rfind('/'); if slashIdx >= 0: relPath[0 ..< slashIdx] else: "")
    for part in impCheckLine.split(';'):
      for imp in extractImportTargets(part.strip()):
        let rawStd = imp.replace("\\", "/")
        let resolved = resolveImportPath(imp, relDir)
        proc hitForbidden(modName: string): bool =
          resolved == "src/" & modName or resolved.startsWith("src/" & modName & "/") or
            rawStd == modName or rawStd == "std/" & modName or rawStd.startsWith(modName & "/")
        if inContracts:
          let okStd = rawStd == "std/tables" or rawStd == "std/options"
          if not okStd and not resolved.startsWith("src/contracts/"):
            errors.add(loc & ": forbidden import in src/contracts/: " & imp)
        elif inCore:
          for modName in CoreForbiddenModules:
            if hitForbidden(modName):
              errors.add(loc & ": forbidden import in src/core/: " & imp)
        elif inWidgets:
          for modName in WidgetsForbiddenModules:
            if hitForbidden(modName):
              errors.add(loc & ": forbidden import in src/widgets/: " & imp)
        elif inBackends:
          for pfx in BackendForbiddenPrefixes:
            if resolved.startsWith("src/" & pfx):
              errors.add(loc & ": forbidden import in src/backends/: " & imp)
        elif inCli:
          for pfx in CliForbiddenPrefixes:
            if resolved.startsWith(pfx):
              errors.add(loc & ": forbidden import in src/cli/: " & imp)
          if resolved.startsWith("src/core/") and not resolved.startsWith("src/core/ir_loader"):
            errors.add(loc & ": src/cli/ may import only src/core/ir_loader* from src/core/: " & imp)
        elif inExtractor:
          for pfx in ExtractorForbiddenPrefixes:
            if resolved.startsWith(pfx):
              errors.add(loc & ": forbidden import in tools/extractor/: " & imp)
        elif inUmbrella:
          for pfx in UmbrellaForbiddenPrefixes:
            if resolved.startsWith(pfx) or rawStd.startsWith(pfx):
              errors.add(loc & ": forbidden import in umbrella module src/shapeshifter.nim: " & imp)
        elif inWasmEngine:
          # Allowlist (ADR-010): contracts + core + sibling wasm_serialize +
          # pure stdlib only. OS stdlib modules are forbidden (no os/net/FFI).
          let osStd = rawStd == "std/os" or rawStd == "std/osproc" or
            rawStd == "std/net" or rawStd == "std/times" or rawStd == "std/dynlib" or
            rawStd == "std/posix" or rawStd == "std/httpclient" or rawStd == "std/asyncdispatch"
          let allowed = resolved.startsWith("src/contracts/") or
            resolved.startsWith("src/core/") or resolved == "tools/wasm/wasm_serialize" or
            (rawStd.startsWith("std/") and not osStd)
          if not allowed:
            errors.add(loc & ": forbidden import in WASM engine tools/wasm/shapeshifter_wasm.nim: " & imp)
        elif inWasmSerialize:
          let osStd = rawStd == "std/os" or rawStd == "std/osproc" or
            rawStd == "std/net" or rawStd == "std/times" or rawStd == "std/dynlib" or
            rawStd == "std/posix" or rawStd == "std/httpclient"
          let allowed = resolved.startsWith("src/contracts/") or
            (rawStd.startsWith("std/") and not osStd)
          if not allowed:
            errors.add(loc & ": forbidden import in WASM serialize tools/wasm/wasm_serialize.nim: " & imp)
        elif inApp:
          if resolved.startsWith("src/cli/") or resolved.startsWith("tools/") or rawStd.startsWith("tools/"):
            errors.add(loc & ": forbidden import in src/app/: " & imp)

    if inContracts or inCore or inWidgets or inWasmEngine or inWasmSerialize:
      let badTok = hasForbiddenLayerToken(code)
      if badTok.len > 0:
        errors.add(loc & ": forbidden OS/GPU/FFI token `" & badTok & "` in pure layer")

type
  AuditReport* = object
    errors*: seq[string]
    notes*: seq[string]

proc auditRepo*(rootDir: string): AuditReport =
  result = AuditReport(errors: @[], notes: @[])
  var confCount = 0
  let absRoot = absolutePath(rootDir)
  for fullPath in walkDirRec(absRoot, yieldFilter = {pcFile}):
    let relPath = relativePath(fullPath, absRoot).replace("\\", "/")
    if relPath.startsWith(".git/") or relPath.startsWith("build/") or relPath.startsWith("nimcache/"):
      continue
    let (_, name, ext) = splitFile(relPath)
    let baseName = name & ext
    if baseName in ForbiddenRepoFiles or ext in ForbiddenRepoExts:
      result.errors.add(relPath & ": Node.js/Python files are forbidden in shapeshifter")
      continue
    if ext == ".js" and not relPath.startsWith("tools/wasm/"):
      result.errors.add(relPath & ": JavaScript files are confined to tools/wasm/ (ADR-010)")
      continue
    if baseName in ["nim.cfg", "nim_wasm.cfg", "shapeshifter.nimble"] or ext in [".nims", ".sh"]:
      let cfgLines = splitLines(readFile(fullPath))
      for idx, rawLine in cfgLines:
        let stripped = rawLine.strip()
        if not stripped.startsWith("#") and "--hints:off" in stripped:
          result.errors.add(relPath & ":" & $(idx + 1) & ": `--hints:off` is forbidden (silently disables --hintAsError)")
    if relPath.startsWith("spec/conformance/") and ext == ".json":
      inc confCount
    if ext == ".nim" and (relPath.startsWith("src/") or relPath.startsWith("tools/") or relPath.startsWith("tests/")):
      auditNimFile(relPath, splitLines(readFile(fullPath)), result.errors, result.notes)
  auditDriftChecks(absRoot, confCount, result.errors)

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
