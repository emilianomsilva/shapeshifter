## Core anti-drift guards: test registration/coverage counts and conformance
## `suiteCount` consistency (AUDIT STEP-10/TA-02/TA-06). ADR/doc/WASM/template
## checks live in drift_doc_guards.nim, drift_wasm.nim, drift_templates.nim.

import std/[os, sets, strutils]
import ./drift_checks
import ./module_index
import ./[drift_doc_guards, drift_wasm, drift_templates]

const
  # Standalone test modules that intentionally do not live in tests/test_all.nim.
  # Everything else matching tests/test_*.nim must be imported (directly or
  # transitively) by test_all.nim and have its exported run*Tests proc called.
  # The same list is documented in docs/11_TESTING_AND_CONFORMANCE.md.
  StandaloneTestAllowlist* = [
    "test_conformance",     # universal conformance runner (nimble conformance)
    "test_extractor_cdp",   # live Chrome CDP suite (nimble test_live, CI live)
    "test_gpu_smoke",       # live GPU smoke (manual / CI live)
    "test_native_gl_smoke", # live GL smoke (manual / CI live)
    "test_serve",           # loopback static-server regression (gate + CI)
    "test_vulkan_smoke",    # live Vulkan smoke (nimble test_vulkan, CI live)
    "test_wasm_api"         # native WASM ABI test (gate + wasm_test)
  ]

proc strippedCode(path: string): string =
  if not fileExists(path): return ""
  var inBlock = false
  for rawLine in splitLines(readFile(path)):
    result.add(stripCommentAndStrings(rawLine, inBlock, true))
    result.add('\n')

proc mainBody(path: string): string =
  if not fileExists(path): return ""
  var inMain = false
  var inBlock = false
  for rawLine in splitLines(readFile(path)):
    if "proc main()" in rawLine: inMain = true
    if inMain:
      result.add(stripCommentAndStrings(rawLine, inBlock, true))
      result.add('\n')

proc countIdentCalls(code, suffix: string): int =
  ## Count identifier tokens ending in `suffix` immediately followed by `(`.
  var i = 0
  while i < code.len:
    if code[i] in {'a'..'z', 'A'..'Z', '_'}:
      let start = i
      while i < code.len and code[i] in {'a'..'z', 'A'..'Z', '0'..'9', '_'}:
        inc i
      let ident = code[start ..< i]
      if ident.endsWith(suffix):
        var j = i
        while j < code.len and code[j] in {' ', '\t', '\r', '\n'}: inc j
        if j < code.len and code[j] == '(':
          inc result
      continue
    inc i

proc codeCalls(code, name: string): bool =
  var pos = 0
  while true:
    let hit = code.find(name, pos)
    if hit < 0: break
    let beforeOk = hit == 0 or code[hit - 1] notin {'a'..'z', 'A'..'Z', '0'..'9', '_'}
    var j = hit + name.len
    while j < code.len and code[j] in {' ', '\t', '\r', '\n'}: inc j
    if beforeOk and j < code.len and code[j] == '(':
      return true
    pos = hit + name.len
  false

proc countUnitSuites(rootDir: string): int =
  let body = mainBody(rootDir / "tests" / "test_all.nim")
  if body.len == 0: return 0
  result = countIdentCalls(body, "Tests")

proc testModuleNameFromTarget(target: string): string =
  var name = target.replace("\\", "/").strip()
  if name.startsWith("./"): name = name[2 .. ^1]
  if name.endsWith(".nim"): name = name[0 ..< name.len - 4]
  if '/' in name: return ""
  result = name

proc importedTestModules(path: string; known: HashSet[string]): seq[string] =
  if not fileExists(path): return @[]
  var pending = ""
  var inBlock = false
  proc collect(directive: string; known: HashSet[string]): seq[string] =
    for target in directiveTargets(directive):
      let name = testModuleNameFromTarget(target)
      if name.len > 0 and name in known:
        result.add(name)
  for rawLine in splitLines(readFile(path)):
    let importLine = stripCommentAndStrings(rawLine, inBlock, false).strip()
    if importLine.len == 0: continue
    if pending.len > 0:
      pending.add(" " & importLine)
      if not directiveNeedsContinuation(pending):
        result.add(collect(pending, known))
        pending = ""
    elif isDirectiveStart(importLine):
      if directiveNeedsContinuation(importLine):
        pending = importLine
      else:
        result.add(collect(importLine, known))
  if pending.len > 0: result.add(collect(pending, known))

proc exportedRunProcs(path: string): seq[string] =
  for line in strippedCode(path).splitLines():
    let s = line.strip()
    if not s.startsWith("proc run"): continue
    let star = s.find('*')
    if star <= 5: continue
    let name = s[5 ..< star].strip()
    if name.len > 0 and name notin result:
      result.add(name)

proc checkTestRegistration(rootDir: string; errors: var seq[string]) =
  let testsDir = rootDir / "tests"
  if not dirExists(testsDir): return
  var known = initHashSet[string]()
  for kind, path in walkDir(testsDir):
    if kind != pcFile: continue
    let fname = extractFilename(path)
    if fname.startsWith("test_") and fname.endsWith(".nim") and fname != "test_all.nim":
      known.incl(fname[0 ..< fname.len - 4])
  if known.len == 0: return
  let testAllPath = testsDir / "test_all.nim"
  var registered = initHashSet[string]()
  var queue: seq[string] = @[]
  for name in importedTestModules(testAllPath, known):
    if name notin registered:
      registered.incl(name)
      queue.add(name)
  var qi = 0
  while qi < queue.len:
    let modPath = testsDir / (queue[qi] & ".nim")
    inc qi
    for name in importedTestModules(modPath, known):
      if name notin registered:
        registered.incl(name)
        queue.add(name)
  # Every registered suite module must export a run*Tests proc that is called.
  var allCode = strippedCode(testAllPath)
  for name in registered:
    allCode.add("\n")
    allCode.add(strippedCode(testsDir / (name & ".nim")))
  for name in registered:
    let modPath = testsDir / (name & ".nim")
    let procs = exportedRunProcs(modPath)
    if procs.len == 0:
      errors.add("tests/" & name & ".nim: registered suite has no exported `proc run*Tests*` entry point")
    for p in procs:
      if not codeCalls(allCode, p):
        errors.add("tests/" & name & ".nim: suite proc `" & p &
          "` is never called (register it in tests/test_all.nim)")
  var allowSet = initHashSet[string]()
  for a in StandaloneTestAllowlist: allowSet.incl(a)
  let fullTestTree = fileExists(testAllPath)
  if fullTestTree:
    for a in StandaloneTestAllowlist:
      if a notin known:
        errors.add("tests/" & a & ".nim: stale standalone allowlist entry (file missing)")
      elif a in registered:
        errors.add("tests/" & a & ".nim: in standalone allowlist but already registered in tests/test_all.nim")
  for name in known:
    if name notin registered and name notin allowSet:
      errors.add("tests/" & name & ".nim: not registered in tests/test_all.nim and not in the standalone allowlist (tools/audit/drift_guards.nim + docs/11)")

proc checkConformanceSuiteCount(rootDir: string; confCount: int;
                                errors: var seq[string]) =
  let runner = rootDir / "tests" / "test_conformance.nim"
  if not fileExists(runner) or confCount <= 0: return
  let body = mainBody(runner)
  if body.len == 0: return
  let increments = body.count("inc suiteCount")
  if increments != confCount:
    errors.add("tests/test_conformance.nim: anti-drift: " & $increments &
      " `inc suiteCount` increments in main() != " & $confCount &
      " spec/conformance/*.json suites")

proc auditDriftGuards*(rootDir: string; confCount: int; errors: var seq[string]) =
  let unitCount = countUnitSuites(rootDir)
  checkConformanceSuiteCount(rootDir, confCount, errors)
  checkTestRegistration(rootDir, errors)
  auditDocGuards(rootDir, confCount, unitCount, errors)
  auditWasmGuards(rootDir, errors)
  auditTemplateGuards(rootDir, errors)
