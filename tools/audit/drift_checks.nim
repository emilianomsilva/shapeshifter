## Anti-drift checks + shared text helpers for the static audit (Phase 15.3/20).
## Extracted from audit.nim to stay under the 350-line file cap.

import std/[os, strutils]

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
  "bvDanger"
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
  WasmEngineForbiddenPrefixes* = ["src/backends/", "src/app/", "src/cli/", "tools/extractor/"]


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

proc auditDriftChecks*(rootDir: string; confCount: int; errors: var seq[string]) =
  let doc13 = rootDir / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md"
  if fileExists(doc13):
    let text = readFile(doc13)
    let docToks = tokenizeIdents(text)
    for v in CoreEnumVariants:
      if v.startsWith("wk") and v notin docToks:
        errors.add("docs/13_FLUTTER_STYLE_WIDGET_SPEC.md: anti-drift: missing widget kind `" & v & "`")
  let readme = rootDir / "README.md"
  if fileExists(readme):
    for line in readFile(readme).splitLines():
      let low = line.toLowerAscii().replace("%2f", "/")
      if "conformance" notin low and not ("suite" in low and "unit" notin low): continue
      for (a, b) in fracPairs(low):
        if a != confCount or b != confCount:
          errors.add("README.md: anti-drift: conformance fraction " & $a & "/" & $b &
            " != " & $confCount & " spec/conformance/*.json suites")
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

