## Documentation, ADR, and header-count drift guards (AUDIT STEP-10/DOC-04).
## Validates README suite fractions, suite counts across docs, AGENTS module
## counts, and contiguous ADR numbering + range references (including README's
## backtick-formatted range).

import std/[algorithm, os, sets, strutils]

const SuiteCountDocs = [
  "README.md", "AGENTS.md", "CONTRIBUTING_LLM.md",
  "docs/03_STRICT_COMPILATION_AND_QUALITY.md",
  "docs/11_TESTING_AND_CONFORMANCE.md"
]

func parseFractionPairs(line: string): seq[tuple[a, b: int]] =
  var i = 0
  while i < line.len:
    if line[i] in Digits:
      var j = i
      var a = 0
      while j < line.len and line[j] in Digits:
        if a < 100000: a = a * 10 + (ord(line[j]) - ord('0'))
        inc j
      if j - i > 1 and line[i] == '0':
        i = j
        continue
      var k = j
      while k < line.len and line[k] in {' ', '\t'}: inc k
      if k < line.len and line[k] == '/':
        var m = k + 1
        while m < line.len and line[m] in {' ', '\t'}: inc m
        if m < line.len and line[m] in Digits:
          var b = 0
          while m < line.len and line[m] in Digits:
            if b < 100000: b = b * 10 + (ord(line[m]) - ord('0'))
            inc m
          let chained = m < line.len and line[m] == '/'
          if not chained and a <= 1000 and b <= 1000:
            result.add((a, b))
          i = m
          continue
      i = if j > i: j else: i + 1
    else:
      inc i

proc checkReadmeFractions(rootDir: string; confCount, unitCount: int;
                          errors: var seq[string]) =
  let readme = rootDir / "README.md"
  if not fileExists(readme): return
  for rawLine in readFile(readme).splitLines():
    let low = rawLine.toLowerAscii().replace("%2f", "/")
    let wantsConf = "conformance" in low
    let wantsUnit = "unit" in low
    for (a, b) in parseFractionPairs(low):
      if a != b:
        errors.add("README.md: anti-drift: suite fraction " & $a & "/" & $b &
          " must report equal passing/total counts")
        continue
      if wantsConf and not wantsUnit:
        if a != confCount:
          errors.add("README.md: anti-drift: conformance fraction " & $a & "/" & $b &
            " != " & $confCount & " spec/conformance/*.json suites")
      elif wantsUnit and not wantsConf:
        if unitCount > 0 and a != unitCount:
          errors.add("README.md: anti-drift: unit fraction " & $a & "/" & $b &
            " != " & $unitCount & " unit suites")
      elif wantsConf and wantsUnit:
        if a != confCount and (unitCount == 0 or a != unitCount):
          errors.add("README.md: anti-drift: suite fraction " & $a & "/" & $b &
            " != " & $confCount & " conformance or " & $unitCount & " unit suites")
      else:
        if a != confCount and (unitCount == 0 or a != unitCount):
          errors.add("README.md: anti-drift: suite fraction " & $a & "/" & $b &
            " != " & $confCount & " spec/conformance/*.json suites")

const SuiteCountFillers = [
  "unit", "test", "tests", "json", "conformance", "language-agnostic"
]

proc checkDocSuiteCounts(rootDir: string; confCount, unitCount: int;
                         errors: var seq[string]) =
  for docName in SuiteCountDocs:
    let docPath = rootDir / docName
    if not fileExists(docPath): continue
    for rawLine in readFile(docPath).splitLines():
      let low = rawLine.toLowerAscii()
      let words = low.multiReplace(("(", " "), (")", " "), ("`", " "),
                                   (",", " "), (".", " "), (";", " "),
                                   (":", " "), ("|", " "), ("*", " ")).splitWhitespace()
      for wi, word in words:
        if word.len == 0: continue
        var allDigits = true
        for ch in word:
          if ch notin Digits: allDigits = false
        if not allDigits: continue
        var suiteIdx = -1
        for look in 1 .. min(6, words.high - wi):
          if words[wi + look].startsWith("suite"):
            suiteIdx = wi + look
            break
        if suiteIdx < 0: continue
        var fillersOk = true
        for k in wi + 1 ..< suiteIdx:
          if words[k] notin SuiteCountFillers:
            fillersOk = false
            break
        if not fillersOk: continue
        var kind = ""
        for k in wi + 1 ..< suiteIdx:
          if words[k].startsWith("unit"): kind = "unit"
          elif words[k].startsWith("conformance"): kind = "conf"
        if kind.len == 0:
          if "conformance" in low and "unit" notin low: kind = "conf"
          elif "unit" in low and "conformance" notin low: kind = "unit"
          elif "conformance" in low and "unit" in low:
            if wi > 0:
              for k in countdown(wi - 1, 0):
                if words[k].startsWith("conformance"): kind = "conf"; break
                if words[k].startsWith("unit"): kind = "unit"; break
          else:
            kind = "conf"
        let actual = if kind == "unit": unitCount else: confCount
        if actual <= 0: continue
        let value = parseInt(word)
        if value != actual:
          if kind == "unit":
            errors.add(docName & ": anti-drift: unit suite count " & word &
              " != " & $actual)
          else:
            errors.add(docName & ": anti-drift: conformance suite count " & word &
              " != " & $actual)

proc countNimFiles(rootDir, relDir: string): int =
  let dir = rootDir / relDir
  if not dirExists(dir): return -1
  result = 0
  for kind, path in walkDir(dir):
    if kind == pcFile and path.endsWith(".nim"): inc result

func numberAfter(line, marker: string): int =
  let hit = line.find(marker)
  if hit < 0: return -1
  var i = hit + marker.len
  while i < line.len and line[i] in {' ', '\t'}: inc i
  if i >= line.len or line[i] notin Digits: return -1
  var n = 0
  while i < line.len and line[i] in Digits:
    n = n * 10 + (ord(line[i]) - ord('0'))
    inc i
  result = n

proc checkAgentsCounts(rootDir: string; unitCount, confCount: int;
                       errors: var seq[string]) =
  let agents = rootDir / "AGENTS.md"
  if not fileExists(agents): return
  let contracts = countNimFiles(rootDir, "src/contracts")
  let core = countNimFiles(rootDir, "src/core")
  let widgets = countNimFiles(rootDir, "src/widgets")
  let backends = countNimFiles(rootDir, "src/backends")
  let extractor = countNimFiles(rootDir, "tools/extractor")
  for line in readFile(agents).splitLines():
    for item in [
      ("Layer 1: pure value types (", contracts, "src/contracts"),
      ("Layer 2: pure deterministic headless engine (", core, "src/core"),
      ("Layer 2.5: declarative widgets (", widgets, "src/widgets"),
      ("Pure-Nim Chrome CDP extractor (", extractor, "tools/extractor"),
      ("ONLY C FFI layer; ", backends, "src/backends")
    ]:
      if item[1] < 0: continue
      let got = numberAfter(line, item[0])
      if got >= 0 and got != item[1]:
        errors.add("AGENTS.md: anti-drift: " & item[2] & " count " & $got &
          " != actual " & $item[1])
    let gotUnit = numberAfter(line, "Headless unit runner (")
    if gotUnit >= 0 and unitCount > 0 and gotUnit != unitCount:
      errors.add("AGENTS.md: anti-drift: unit suite count " & $gotUnit &
        " != actual " & $unitCount)
    let gotConf = numberAfter(line, "Conformance runner (")
    if gotConf >= 0 and confCount > 0 and gotConf != confCount:
      errors.add("AGENTS.md: anti-drift: conformance suite count " & $gotConf &
        " != actual " & $confCount)

proc checkAdrRange(docPath, docName: string; maxNum: int;
                   errors: var seq[string]) =
  if not fileExists(docPath) or maxNum <= 0: return
  let text = readFile(docPath)
  let needle = "ADR-001.."
  let want = "ADR-001..ADR-" & align($maxNum, 3, '0')
  var found = false
  var pos = 0
  while true:
    let hit = text.find(needle, pos)
    if hit < 0: break
    found = true
    var i = hit + needle.len
    if i + 4 <= text.len and text[i ..< i + 4] == "ADR-":
      i += 4
    let start = i
    var num = 0
    while i < text.len and text[i] in Digits:
      num = num * 10 + (ord(text[i]) - ord('0'))
      inc i
    if i == start or num != maxNum:
      errors.add(docName & ": anti-drift: ADR range must be " & want)
    pos = hit + needle.len
  if not found:
    errors.add(docName & ": anti-drift: missing ADR range " & want)

proc checkAdrNumbering(rootDir: string; errors: var seq[string]) =
  let adrDir = rootDir / "adr"
  if not dirExists(adrDir): return
  var files: seq[tuple[num: int; name: string]] = @[]
  for kind, path in walkDir(adrDir):
    if kind != pcFile: continue
    let fname = extractFilename(path)
    if not fname.startsWith("ADR-") or not fname.endsWith(".md"): continue
    let rest = fname[4 .. ^1]
    let dash = rest.find('-')
    if dash <= 0:
      errors.add("adr/" & fname & ": malformed ADR filename (expected ADR-NNN-slug.md)")
      continue
    let numPart = rest[0 ..< dash]
    var allDigits = numPart.len > 0
    for ch in numPart:
      if ch notin Digits: allDigits = false
    if not allDigits:
      errors.add("adr/" & fname & ": malformed ADR number `" & numPart & "`")
      continue
    var num = 0
    for ch in numPart:
      num = num * 10 + (ord(ch) - ord('0'))
    if numPart.len != 3:
      errors.add("adr/" & fname & ": ADR number must be zero-padded to 3 digits")
    files.add((num, fname))
  if files.len == 0: return
  # Stable tie-break by filename keeps duplicate-number diagnostics
  # deterministic across filesystems' readdir ordering.
  files.sort(proc (a, b: tuple[num: int; name: string]): int =
    let byNum = cmp(a.num, b.num)
    if byNum != 0: byNum else: cmp(a.name, b.name))
  var seen = initHashSet[int]()
  var maxNum = 0
  for item in files:
    if item.num > maxNum: maxNum = item.num
    if item.num in seen:
      errors.add("adr/" & item.name & ": duplicate ADR number " & align($item.num, 3, '0'))
    seen.incl(item.num)
    let heading = "# ADR-" & align($item.num, 3, '0') & ":"
    let firstLine = readFile(adrDir / item.name).splitLines()[0].strip()
    if not firstLine.startsWith(heading):
      errors.add("adr/" & item.name & ": heading must start with `" & heading & "`")
  for n in 1 .. maxNum:
    if n notin seen:
      errors.add("adr/: ADR numbering gap at ADR-" & align($n, 3, '0'))
  for docName in ["README.md", "AGENTS.md"]:
    checkAdrRange(rootDir / docName, docName, maxNum, errors)

proc auditDocGuards*(rootDir: string; confCount, unitCount: int;
                     errors: var seq[string]) =
  checkReadmeFractions(rootDir, confCount, unitCount, errors)
  checkDocSuiteCounts(rootDir, confCount, unitCount, errors)
  checkAgentsCounts(rootDir, unitCount, confCount, errors)
  checkAdrNumbering(rootDir, errors)
