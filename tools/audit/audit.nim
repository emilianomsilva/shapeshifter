## Static architecture & quality gate for shapeshifter (docs/03_STRICT_COMPILATION_AND_QUALITY.md).
## Enforces layer isolation, zero Node/Python, pragma containment, no bare except,
## exhaustive core enum case statements, file line limits, and no --hints:off bypasses.

import std/[os, strutils]

const
  SoftLineLimit = 350
  HardLineLimit = 450
  ForbiddenRepoFiles = [
    "package.json", "package-lock.json", "pnpm-lock.yaml",
    "requirements.txt", "pyproject.toml"
  ]
  ForbiddenRepoExts = [".mjs", ".cjs", ".py"]
  CoreEnumHints = [
    "kind", "keyAction", "overflowPolicy", "textAlign",
    "textVAlign", "cursor", "direction", "targetLang",
    "transitionProperty", "fillMode", "overlayKind",
    "layoutMode", "flexDirection", "flexWrap", "justifyContent", "alignItems", "gridTrackKind",
    "a11yRole", "fileDialogKind", "menuItemKind",
    "bindAttr", "dockZone",
    "blend", "geometry", "align",
    "mainAlign", "crossAlign", "variant"
  ]
  CoreEnumVariants = [
    "nkPanel", "nkButton", "nkTextInput", "nkViewport", "nkTextArea", "nkRichText",
    "nkTable", "nkCheckbox", "nkRadio", "nkSelect", "nkSlider",
    "cmdRect", "cmdText", "cmdClipPush", "cmdClipPop",
    "cmdShadow", "cmdGradient", "cmdImage", "cmdPath",
    "gkNone", "gkLinear", "gkRadial",
    "evClick", "evMouseEnter", "evMouseLeave", "evFocus", "evBlur",
    "evChange", "evSubmit", "evListSelect", "evOverlayOpen", "evOverlayClose", "evLinkClick",
    "kaNone", "kaBackspace", "kaDelete", "kaLeft", "kaRight", "kaUp", "kaDown",
    "kaHome", "kaEnd", "kaEnter", "kaTab", "kaEscape",
    "kaCopy", "kaCut", "kaPaste", "kaSelectAll", "kaUndo", "kaRedo",
    "opEllipsis", "opClip", "opShrinkToFit",
    "taLeft", "taCenter", "taRight", "tvTop", "tvCenter",
    "ckDefault", "ckPointer", "ckText", "ldLtr", "ldRtl", "mkText", "mkPlural",
    "tlNim", "tlRust", "tlPy", "tlGo", "tlOdin", "tlZig", "tlC",
    "tpAll", "tpBackgroundColor", "tpBorderColor", "tpColor",
    "tpOpacity", "tpTransform", "tpBorderRadius", "tpBoxShadow",
    "adNormal", "adReverse", "adAlternate", "adAlternateReverse",
    "afNone", "afForwards", "afBackwards", "afBoth",
    "okNone", "okModal", "okDrawer", "okPopover", "okTooltip",
    "lmNone", "lmFlex", "lmGrid",
    "fdRow", "fdRowReverse", "fdColumn", "fdColumnReverse",
    "fwNowrap", "fwWrap",
    "jcFlexStart", "jcFlexEnd", "jcCenter", "jcSpaceBetween", "jcSpaceAround", "jcSpaceEvenly",
    "aiStretch", "aiFlexStart", "aiFlexEnd", "aiCenter",
    "gtkPx", "gtkFr", "gtkAuto", "gtkPercent",
    "arWindow", "arGroup", "arButton", "arTextBox", "arList", "arListItem", "arDialog", "arLink", "arHeading",
    "fdOpenFile", "fdOpenMultiple", "fdSaveFile", "fdSelectFolder",
    "mkAction", "mkSeparator", "mkCheckbox", "mkSubmenu",
    "btText", "btValue", "btVisible", "btDisabled",
    "dzNone", "dzLeft", "dzRight", "dzTop", "dzBottom", "dzCenter", "dzFloating",
    "bmNormal", "bmAdditive", "bmMultiply",
    "s2Container", "s2Rect", "s2Circle", "s2Image", "s2Polygon", "s2LineStrip",
    "g3Box", "g3Sphere", "g3Plane", "g3Cylinder", "g3Cone", "g3Torus", "g3Icosphere", "g3Helix", "g3CustomMesh",
    "wkRow", "wkColumn", "wkStack", "wkExpanded", "wkFlexible", "wkPadding",
    "wkAlign", "wkSizedBox", "wkContainer", "wkScaffold", "wkDivider",
    "wkText", "wkButton", "wkTextInput", "wkCheckbox", "wkVirtualList",
    "wkBakedView", "wkCustomViewport", "wkScene2D", "wkScene3D",
    "maaStart", "maaCenter", "maaEnd", "maaSpaceBetween", "maaSpaceAround", "maaSpaceEvenly",
    "caaStart", "caaCenter", "caaEnd", "caaStretch",
    "bvDefault", "bvPrimary", "bvNav", "bvGhost", "bvDanger"
  ]
  CoreForbiddenModules = [
    "backends", "widgets", "app", "cli", "tools", "os", "osproc",
    "httpclient", "net", "times", "sdl", "sdl2", "opengl", "gl", "stb"
  ]
  WidgetsForbiddenModules = [
    "backends", "app", "cli", "tools", "os", "osproc",
    "httpclient", "net", "times", "sdl", "sdl2", "opengl", "gl", "stb"
  ]
  BackendForbiddenPrefixes = ["core/", "widgets/", "app/", "cli/", "tools/"]

func stripCommentAndStrings(line: string; inBlockComment: var bool;
                            stripStrings: bool): string =
  var i = 0
  var inStr = false
  var outBuf = ""
  while i < line.len:
    if inBlockComment:
      if i + 1 < line.len and line[i] == ']' and line[i + 1] == '#':
        inBlockComment = false
        i += 2
      else: inc i
    elif inStr:
      if not stripStrings: outBuf.add(line[i])
      if line[i] == '\\' and i + 1 < line.len:
        if not stripStrings: outBuf.add(line[i + 1])
        i += 2
      else:
        if line[i] == '"':
          inStr = false
          if stripStrings: outBuf.add('"')
        inc i
    elif i + 1 < line.len and line[i] == '#' and line[i + 1] == '[':
      inBlockComment = true; i += 2
    elif line[i] == '#': break
    else:
      if line[i] == '"':
        inStr = true
        outBuf.add('"')
      else:
        outBuf.add(line[i])
      inc i
  result = outBuf

func tokenizeIdents(code: string): seq[string] =
  var cur = ""
  for ch in code:
    if ch in {'a'..'z', 'A'..'Z', '0'..'9', '_'}:
      cur.add(ch)
    elif cur.len > 0:
      result.add(cur); cur.setLen(0)
  if cur.len > 0: result.add(cur)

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

func isContractImportAllowed(target: string): bool =
  target == "std/tables" or target == "std/options" or
    target.startsWith("./") or target.startsWith("contracts/")

func hasForbiddenLayerToken(code: string): string =
  for tok in tokenizeIdents(code):
    let low = tok.toLowerAscii()
    if low in ["importc", "passl", "passc", "emit", "compile",
               "sdl", "sdl2", "opengl", "gl", "stb", "stbtt"]:
      return tok
    if low.startsWith("sdl") or low.startsWith("opengl") or low.startsWith("stbtt") or
       (tok.startsWith("gl") and tok.len > 2 and tok[2] in {'A'..'Z', '_'}):
      return tok
  result = ""

proc auditNimFile(relPath: string; lines: seq[string];
                  errors, notes: var seq[string]) =
  let inContracts = relPath.startsWith("src/contracts/")
  let inCore = relPath.startsWith("src/core/")
  let inWidgets = relPath.startsWith("src/widgets/")
  let inBackends = relPath.startsWith("src/backends/")
  let inSrcOrTools = relPath.startsWith("src/") or relPath.startsWith("tools/")
  if inSrcOrTools:
    if lines.len > HardLineLimit:
      errors.add(relPath & ": exceeds hard " & $HardLineLimit & "-line limit (" & $lines.len & " lines)")
    elif lines.len > SoftLineLimit:
      notes.add(relPath & ": exceeds soft " & $SoftLineLimit & "-line guideline (" & $lines.len & " lines)")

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
    if ("warning[" in lowTrim or "hint[" in lowTrim) and ": off" in lowTrim:
      if not inBackends:
        errors.add(loc & ": warning/hint suppression pragma forbidden outside src/backends/")
      elif idx == 0 or not lines[idx - 1].strip().startsWith("#"):
        errors.add(loc & ": suppression pragma in src/backends/ requires a preceding # justification comment")

    if trimmed == "except:" or (trimmed.startsWith("except") and trimmed[6 .. ^1].strip() == ":"):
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

    for imp in extractImportTargets(impCheckLine):
      var normImp = imp.replace("\\", "/")
      if normImp.startsWith("../"): normImp = normImp[3 .. ^1]
      if inContracts and not isContractImportAllowed(normImp):
        errors.add(loc & ": forbidden import in src/contracts/: " & imp)
      elif inCore:
        for modName in CoreForbiddenModules:
          if normImp == modName or normImp == "std/" & modName or
             normImp.startsWith(modName & "/") or normImp.startsWith("src/" & modName & "/"):
            errors.add(loc & ": forbidden import in src/core/: " & imp)
      elif inWidgets:
        for modName in WidgetsForbiddenModules:
          if normImp == modName or normImp == "std/" & modName or
             normImp.startsWith(modName & "/") or normImp.startsWith("src/" & modName & "/"):
            errors.add(loc & ": forbidden import in src/widgets/: " & imp)
      elif inBackends:
        for pfx in BackendForbiddenPrefixes:
          if normImp.startsWith(pfx) or normImp.startsWith("src/" & pfx):
            errors.add(loc & ": forbidden import in src/backends/: " & imp)

    if inContracts or inCore or inWidgets:
      let badTok = hasForbiddenLayerToken(code)
      if badTok.len > 0:
        errors.add(loc & ": forbidden OS/GPU/FFI token `" & badTok & "` in pure layer")

type
  AuditReport* = object
    errors*: seq[string]
    notes*: seq[string]

proc auditRepo*(rootDir: string): AuditReport =
  result = AuditReport(errors: @[], notes: @[])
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
    if baseName in ["nim.cfg", "shapeshifter.nimble"] or ext in [".nims", ".sh"]:
      let cfgLines = splitLines(readFile(fullPath))
      for idx, rawLine in cfgLines:
        let stripped = rawLine.strip()
        if not stripped.startsWith("#") and "--hints:off" in stripped:
          result.errors.add(relPath & ":" & $(idx + 1) & ": `--hints:off` is forbidden (silently disables --hintAsError)")
    if ext == ".nim" and (relPath.startsWith("src/") or relPath.startsWith("tools/") or relPath.startsWith("tests/")):
      auditNimFile(relPath, splitLines(readFile(fullPath)), result.errors, result.notes)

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
