## Anti-drift checks + shared text helpers for the static audit (Phase 15.3/20).
## Extracted from audit.nim to stay under the 350-line file cap.

import std/[os, strutils, sets, algorithm]

const
  CoreEnumVariants* = [
  "nkPanel", "nkButton", "nkTextInput", "nkViewport", "nkTextArea", "nkRichText",
  "nkTable", "nkCheckbox", "nkRadio", "nkSelect", "nkSlider", "cmdRect",
  "cmdText", "cmdClipPush", "cmdClipPop", "cmdShadow", "cmdGradient", "cmdImage",
  "cmdPath", "gkNone", "gkLinear", "gkRadial", "evClick", "evMouseEnter",
  "evMouseLeave", "evFocus", "evBlur", "evChange", "evSubmit", "evListSelect",
  "evOverlayOpen", "evOverlayClose", "evLinkClick", "kaNone", "kaBackspace", "kaDelete",
  "kaLeft", "kaRight", "kaUp", "kaDown", "kaHome", "kaEnd",
  "kaEnter", "kaTab", "kaEscape", "kaCopy", "kaCut", "kaPaste",
  "kaSelectAll", "kaUndo", "kaRedo", "opEllipsis", "opClip", "opShrinkToFit",
  "taLeft", "taCenter", "taRight", "tvTop", "tvCenter", "ckDefault",
  "ckPointer", "ckText", "ldLtr", "ldRtl", "mkText", "mkPlural",
  "tlNim", "tlRust", "tlPy", "tlGo", "tlOdin", "tlZig",
  "tlC", "tpAll", "tpBackgroundColor", "tpBorderColor", "tpColor", "tpOpacity",
  "tpTransform", "tpBorderRadius", "tpBoxShadow", "adNormal", "adReverse", "adAlternate",
  "adAlternateReverse", "afNone", "afForwards", "afBackwards", "afBoth", "okNone",
  "okModal", "okDrawer", "okPopover", "okTooltip", "lmNone", "lmFlex",
  "lmGrid", "fdRow", "fdRowReverse", "fdColumn", "fdColumnReverse", "fwNowrap",
  "fwWrap", "jcFlexStart", "jcFlexEnd", "jcCenter", "jcSpaceBetween", "jcSpaceAround",
  "jcSpaceEvenly", "aiStretch", "aiFlexStart", "aiFlexEnd", "aiCenter", "gtkPx",
  "gtkFr", "gtkAuto", "gtkPercent", "arWindow", "arGroup", "arButton",
  "arTextBox", "arList", "arListItem", "arDialog", "arLink", "arHeading",
  "fdOpenFile", "fdOpenMultiple", "fdSaveFile", "fdSelectFolder", "mkAction", "mkSeparator",
  "mkCheckbox", "mkSubmenu", "btText", "btValue", "btVisible", "btDisabled",
  "dzNone", "dzLeft", "dzRight", "dzTop", "dzBottom", "dzCenter",
  "dzFloating", "bmNormal", "bmAdditive", "bmMultiply", "s2Container", "s2Rect",
  "s2Circle", "s2Image", "s2Polygon", "s2LineStrip", "g3Box", "g3Sphere",
  "g3Plane", "g3Cylinder", "g3Cone", "g3Torus", "g3Icosphere", "g3Helix",
  "g3CustomMesh", "wkRow", "wkColumn", "wkStack", "wkExpanded", "wkFlexible",
  "wkPadding", "wkAlign", "wkSizedBox", "wkContainer", "wkScaffold", "wkDivider",
  "wkText", "wkButton", "wkTextInput", "wkCheckbox", "wkVirtualList", "wkBakedView",
  "wkCustomViewport", "wkScene2D", "wkScene3D", "wkTable", "wkTextArea", "wkRichText",
  "wkRadio", "wkSelect", "wkSlider", "wkWrap", "maaStart", "maaCenter",
  "maaEnd", "maaSpaceBetween", "maaSpaceAround", "maaSpaceEvenly", "caaStart", "caaCenter",
  "caaEnd", "caaStretch", "bvDefault", "bvPrimary", "bvNav", "bvGhost",
  "bvDanger",
  "wkPositioned",
  "wkConstrainedBox",
  "wkAspectRatio",
  "wkFittedBox",
  "wkFractionallySized",
  "wkOverflowBox",
  "wkIntrinsicWidth",
  "wkIntrinsicHeight",
  "wkOffstage",
  "wkBaseline",
  "wkListView",
  "wkGridView",
  "wkPageView",
  "wkSingleChildScroll",
  "wkGestureDetector",
  "wkAbsorbPointer",
  "wkIgnorePointer",
  "wkMouseRegion",
  "wkFocusScope",
  "wkAnimatedBuilder",
  "wkAnimatedContainer",
  "wkAnimatedOpacity",
  "wkAnimatedSwitcher",
  "wkNavigator",
  "wkDialog",
  "wkBottomSheet",
  "wkPopupMenu",
  "wkTooltip",
  "wkAppBar",
  "wkNavigationBar",
  "wkNavigationRail",
  "wkTabBar",
  "wkTabView",
  "wkSwitch",
  "wkChip",
  "wkProgress",
  "wkListTile",
  "wkCard",
  "wkExpansionTile",
  "wkAvatar",
  "wkSearchBar",
  "wkSegmented",
  "wkRangeSlider",
  "wkBadge",
  "wkStepper",
  "wkCarousel",
  "wkDatePicker",
  "wkTimePicker",
  "wkSelectableText",
  "wkTextField",
  "wkImage",
  "wkSemantics",
  "wkSnapshot",
  "bfFill",
  "bfContain",
  "bfCover",
  "bfFitWidth",
  "bfFitHeight",
  "bfNoneFit",
  "bfScaleDown",
  "spClamping",
  "spBouncing",
  "spNeverScroll",
  "axVertical",
  "axHorizontal",
  "arSlider",
  "arSwitch",
  "arProgress",
  "arTab",
  "arImage",
  "caaBaseline",
  "evTap",
  "evDoubleTap",
  "evLongPress",
  "evPanStart",
  "evPanUpdate",
  "evPanEnd",
  "evScaleUpdate",
  "evPointerMove",
  "evPointerCancel",
  "nkSwitch",
  "nkProgress",
  "nkDocument",
  "wkDocument"
  ]
  CoreForbiddenModules* = [
    "backends", "widgets", "app", "cli",
    "tools", "os", "osproc", "httpclient",
    "net", "times", "sdl", "sdl2",
    "opengl", "gl", "stb", "posix",
    "dynlib", "sysrand"
  ]
  WidgetsForbiddenModules* = [
    "backends", "app", "cli", "tools",
    "os", "osproc", "httpclient", "net",
    "times", "sdl", "sdl2", "opengl",
    "gl", "stb", "posix", "dynlib",
    "sysrand"
  ]
  CliForbiddenPrefixes* = ["src/backends/", "src/app/", "src/widgets/"]
  ExtractorForbiddenPrefixes* = ["src/backends/", "src/core/", "src/widgets/", "src/app/", "src/cli/"]
  BackendForbiddenPrefixes* = ["core/", "widgets/", "app/", "cli/", "tools/"]
  UmbrellaForbiddenPrefixes* = ["src/backends/", "src/app/", "src/cli/", "tools/"]


func stripCommentAndStrings*(line: string; inBlockComment: var bool;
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


func tokenizeIdents*(code: string): seq[string] =
  var cur = ""
  for ch in code:
    if ch in {'a'..'z', 'A'..'Z', '0'..'9', '_'}:
      cur.add(ch)
    elif cur.len > 0:
      result.add(cur); cur.setLen(0)
  if cur.len > 0: result.add(cur)


func fracPairs(line: string): seq[tuple[a, b: int]] =
  var i = 0
  while i < line.len:
    if line[i] in Digits:
      var j = i
      var a = 0
      while j < line.len and line[j] in Digits:
        a = a * 10 + (ord(line[j]) - ord('0')); inc j
      if j + 1 < line.len and line[j] == '/' and line[j + 1] in Digits:
        var k = j + 1
        var b = 0
        while k < line.len and line[k] in Digits:
          b = b * 10 + (ord(line[k]) - ord('0')); inc k
        result.add((a, b)); i = k; continue
      i = j
    else:
      inc i

proc auditDriftChecks*(rootDir: string; confCount: int; widgetKinds: HashSet[string];
                       errors: var seq[string]) =
  var sortedKinds: seq[string] = @[]
  for v in widgetKinds:
    if v.startsWith("wk"): sortedKinds.add(v)
  sortedKinds.sort()
  for docRel in ["docs/13_FLUTTER_STYLE_WIDGET_SPEC.md", "docs/WIDGET_QUICKREF.md", "spec/widgets_catalog.json"]:
    let docPath = rootDir / docRel
    if fileExists(docPath):
      let docToks = tokenizeIdents(readFile(docPath))
      for v in sortedKinds:
        if v notin docToks:
          errors.add(docRel & ": anti-drift: missing widget kind `" & v & "`")
  let readme = rootDir / "README.md"
  if fileExists(readme):
    for line in readFile(readme).splitLines():
      let low = line.toLowerAscii().replace("%2f", "/")
      if "conformance" notin low and not ("suite" in low and "unit" notin low): continue
      for (a, b) in fracPairs(low):
        if a != confCount or b != confCount:
          errors.add("README.md: anti-drift: conformance fraction " & $a & "/" & $b &
            " != " & $confCount & " spec/conformance/*.json suites")
  # Fixture/build drift: committed clean-checkout fixtures must byte-match
  # fresh extractor output whenever build/ exists (auditor E-M4), AND
  # must match tests/fixtures/MANIFEST.txt alongside ui/*.html (IMP-17).
  proc fnv1a64Str(data: string): string =
    var h = 14695981039346656037'u64
    for ch in data:
      h = h xor uint64(ord(ch))
      h *= 1099511628211'u64
    result = ""
    var shift = 60
    while shift >= 0:
      result.add("0123456789abcdef"[int((h shr shift) and 0xf'u64)])
      shift -= 4

  let fixturesDir = rootDir / "tests" / "fixtures"
  let manifestPath = fixturesDir / "MANIFEST.txt"
  if dirExists(fixturesDir):
    if not fileExists(manifestPath):
      errors.add("tests/fixtures/MANIFEST.txt: missing fixture hash manifest")
    else:
      var seenScreens: seq[string] = @[]
      for rawLine in readFile(manifestPath).splitLines():
        let line = rawLine.strip()
        if line.len == 0 or line.startsWith("#"): continue
        let parts = line.splitWhitespace()
        if parts.len != 3:
          errors.add("tests/fixtures/MANIFEST.txt: malformed entry `" & line & "`")
          continue
        let sName = parts[0]
        seenScreens.add(sName)
        let htmlPath = rootDir / "ui" / (sName & ".html")
        let fixPath = fixturesDir / (sName & ".ssir.json")
        if not fileExists(htmlPath) or not fileExists(fixPath):
          errors.add("tests/fixtures/MANIFEST.txt: missing ui/ or fixture for `" & sName & "`")
          continue
        if fnv1a64Str(readFile(htmlPath)) != parts[1]:
          errors.add("ui/" & sName & ".html: changed vs tests/fixtures/MANIFEST.txt (re-extract and update fixture + manifest)")
        if fnv1a64Str(readFile(fixPath)) != parts[2]:
          errors.add("tests/fixtures/" & sName & ".ssir.json: stale or modified vs MANIFEST.txt")
      for sName in ["main", "showcase_phase9", "cloud_pipeline_p10", "media_vault_p11",
                    "quant_desk_p12", "studio_3d_table_p13", "hybrid_widgets_p14"]:
        if sName notin seenScreens:
          errors.add("tests/fixtures/MANIFEST.txt: missing required screen `" & sName & "`")

  for screenName in ["main", "showcase_phase9", "cloud_pipeline_p10", "media_vault_p11",
                     "quant_desk_p12", "studio_3d_table_p13", "hybrid_widgets_p14"]:
    let built = rootDir / "build" / (screenName & ".ssir.json")
    let committed = rootDir / "tests" / "fixtures" / (screenName & ".ssir.json")
    if fileExists(built) and fileExists(committed) and readFile(built) != readFile(committed):
      errors.add("tests/fixtures/" & screenName &
        ".ssir.json: fixture drift vs build/ (re-run nimble extract and copy build/*.ssir.json into tests/fixtures/)")
  # ADR range guard: README/AGENTS must name the actual ADR count.
  block:
    var adrCount = 0
    let adrDir = rootDir / "adr"
    if dirExists(adrDir):
      for kind, path in walkDir(adrDir):
        if kind == pcFile and extractFilename(path).startsWith("ADR-"):
          inc adrCount
    if adrCount > 0:
      let wantLong = "ADR-001..ADR-" & align($adrCount, 3, '0')
      let wantShort = "ADR-001.." & align($adrCount, 3, '0')
      for docName in ["README.md", "AGENTS.md"]:
        let docPath = rootDir / docName
        if fileExists(docPath):
          let docText = readFile(docPath)
          if "ADR-001.." in docText and wantLong notin docText and wantShort notin docText:
            errors.add(docName & ": anti-drift: ADR range must be " & wantLong)
  # AGENTS src/core file-count guard.
  block:
    let agentsPath = rootDir / "AGENTS.md"
    let coreDir = rootDir / "src" / "core"
    if fileExists(agentsPath) and dirExists(coreDir):
      var coreCount = 0
      for kind, path in walkDir(coreDir):
        if kind == pcFile and path.endsWith(".nim"):
          inc coreCount
      for line in readFile(agentsPath).splitLines():
        if "Layer 2:" in line and " files" in line:
          var numStr = ""
          var j = line.find(" files") - 1
          while j >= 0 and line[j] in Digits:
            numStr = $line[j] & numStr
            dec j
          if numStr.len > 0 and parseInt(numStr) != coreCount:
            errors.add("AGENTS.md: anti-drift: src/core count " & numStr & " != actual " & $coreCount)
  # Docs suite-count guard: "<n> suites" must equal the derived count.
  for docName in ["docs/03_STRICT_COMPILATION_AND_QUALITY.md", "CONTRIBUTING_LLM.md"]:
    let docPath = rootDir / docName
    if fileExists(docPath) and confCount > 0:
      for line in readFile(docPath).splitLines():
        let words = line.replace("(", " ").replace(")", " ").splitWhitespace()
        for wi in 0 ..< words.high:
          var allDigits = words[wi].len > 0
          for ch in words[wi]:
            if ch notin Digits: allDigits = false
          if allDigits and words[wi + 1].startsWith("suites") and parseInt(words[wi]) != confCount:
            errors.add(docName & ": anti-drift: suite count " & words[wi] & " != " & $confCount)
  # nim_wasm.cfg must mirror the load-bearing builder flags (auditor E-M9).
  block:
    let cfgPath = rootDir / "tools" / "wasm" / "nim_wasm.cfg"
    if fileExists(cfgPath):
      let cfgText = readFile(cfgPath)
      for tok in ["stack-size=8388608", "-lsetjmp", "nimAllocPagesViaMalloc"]:
        if tok notin cfgText:
          errors.add("tools/wasm/nim_wasm.cfg: anti-drift: missing load-bearing flag token `" &
            tok & "` (must mirror wasm_build.nim)")
  let runner = rootDir / "tests" / "test_conformance.nim"
  if fileExists(runner) and confCount > 0:
    let text = readFile(runner)
    var stripped = ""
    var blk = false
    var inMain = false
    for line in text.splitLines():
      if "proc main()" in line: inMain = true
      if inMain: stripped.add(stripCommentAndStrings(line, blk, true) & "\n")
    if inMain:
      let body = stripped
      var calls = 0
      var pos = 0
      while true:
        let hit = body.find("Suite()", pos)
        if hit < 0: break
        inc calls; pos = hit + 6
      if calls != confCount:
        errors.add("tests/test_conformance.nim: anti-drift: " & $calls &
          " suite calls in main() != " & $confCount & " spec/conformance/*.json suites")

