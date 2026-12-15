## Positive/negative fixtures for the STEP-10/STEP-24/STEP-28 drift guards
## (split from tests/audit_fixtures.nim to keep both files under the 450-line
## test cap): test registration/suite counts, ADR numbering/range, full fixture
## MANIFEST coverage, WASM export/hash guards, and template validation.

import std/[os, strutils, times]
import audit/audit
import audit/[cfg_checks, drift_checks]

proc writeStrictCfg(dir: string) =
  writeFile(dir / "nim.cfg", RequiredCfgTokens.join("\n") & "\n")

proc writeAllowlistStubs(root: string) =
  for name in ["test_extractor_cdp", "test_gpu_smoke", "test_native_gl_smoke",
               "test_serve", "test_vulkan_smoke", "test_wasm_api"]:
    writeFile(root / "tests" / (name & ".nim"), "discard\n")

proc checkSuiteAndRegistrationGuards(tmpRoot: string) =
  let root = tmpRoot & "_suites"
  createDir(root)
  createDir(root / "tests")
  createDir(root / "src" / "contracts")
  createDir(root / "src" / "core")
  createDir(root / "src" / "widgets")
  createDir(root / "src" / "backends")
  createDir(root / "tools" / "extractor")
  createDir(root / "spec" / "conformance")
  createDir(root / "docs")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  writeFile(root / "spec" / "conformance" / "one.json", "{}\n")
  writeFile(root / "tests" / "test_all.nim",
    "import ./[test_one]\n\nproc main() =\n  runOneTests()\n")
  writeFile(root / "tests" / "test_one.nim", "proc runOneTests*() = discard\n")
  writeFile(root / "tests" / "test_conformance.nim",
    "proc main() =\n  var suiteCount = 0\n  inc suiteCount; runFooSuite()\n")
  writeAllowlistStubs(root)
  writeFile(root / "src" / "contracts" / "a.nim", "const A* = 1\n")
  writeFile(root / "src" / "core" / "a.nim", "proc a*(): int = 1\n")
  writeFile(root / "src" / "widgets" / "a.nim", "proc w*(): int = 1\n")
  writeFile(root / "src" / "backends" / "a.nim", "proc b*(): int = 1\n")
  writeFile(root / "tools" / "extractor" / "a.nim", "proc e*(): int = 1\n")
  writeFile(root / "README.md",
    "| `nimble test` | **1/1** unit suites |\n" &
    "| `nimble conformance` | **1/1** suites |\n")
  writeFile(root / "AGENTS.md",
    "- Layer 1: pure value types (1 files)\n" &
    "- Layer 2: pure deterministic headless engine (1 files)\n" &
    "- Layer 2.5: declarative widgets (1 files)\n" &
    "- Pure-Nim Chrome CDP extractor (1 files)\n" &
    "- ONLY C FFI layer; 1 files:\n" &
    "- Headless unit runner (1 suites)\n" &
    "- Conformance runner (1 suites)\n")
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0, "Expected suite guard fixture clean: " & clean.errors.join("; ")

  # Orphan test file not in test_all nor the standalone allowlist.
  writeFile(root / "tests" / "test_orphan.nim", "proc runOrphanTests*() = discard\n")
  let orphanRep = auditRepo(root)
  doAssert "tests/test_orphan.nim: not registered in tests/test_all.nim" in
    orphanRep.errors.join("\n"), orphanRep.errors.join("\n")
  removeFile(root / "tests" / "test_orphan.nim")

  # Imported suite module whose run*Tests proc is never called.
  writeFile(root / "tests" / "test_uncalled.nim", "proc runUncalledTests*() = discard\n")
  writeFile(root / "tests" / "test_all.nim",
    "import ./[test_one, test_uncalled]\n\nproc main() =\n  runOneTests()\n")
  let uncalledRep = auditRepo(root)
  doAssert "tests/test_uncalled.nim: suite proc `runUncalledTests` is never called" in
    uncalledRep.errors.join("\n"), uncalledRep.errors.join("\n")
  writeFile(root / "tests" / "test_all.nim",
    "import ./[test_one]\n\nproc main() =\n  runOneTests()\n")
  removeFile(root / "tests" / "test_uncalled.nim")

  # Conformance `inc suiteCount` consistency (Suite() call count still matches).
  writeFile(root / "tests" / "test_conformance.nim",
    "proc main() =\n  runFooSuite()\n")
  let suiteCountRep = auditRepo(root)
  doAssert "anti-drift: 0 `inc suiteCount` increments in main() != 1" in
    suiteCountRep.errors.join("\n"), suiteCountRep.errors.join("\n")
  writeFile(root / "tests" / "test_conformance.nim",
    "proc main() =\n  var suiteCount = 0\n  inc suiteCount; runFooSuite()\n")

  # AGENTS module-count and suite-count guards.
  writeFile(root / "AGENTS.md",
    "- Layer 1: pure value types (9 files)\n" &
    "- Layer 2: pure deterministic headless engine (1 files)\n" &
    "- Layer 2.5: declarative widgets (1 files)\n" &
    "- Pure-Nim Chrome CDP extractor (1 files)\n" &
    "- ONLY C FFI layer; 9 files:\n" &
    "- Headless unit runner (9 suites)\n" &
    "- Conformance runner (9 suites)\n")
  let agentsRep = auditRepo(root)
  let agentsJoined = agentsRep.errors.join("\n")
  doAssert "AGENTS.md: anti-drift: src/contracts count 9 != actual 1" in agentsJoined, agentsJoined
  doAssert "AGENTS.md: anti-drift: src/backends count 9 != actual 1" in agentsJoined, agentsJoined
  doAssert "AGENTS.md: anti-drift: unit suite count 9 != actual 1" in agentsJoined, agentsJoined
  doAssert "AGENTS.md: anti-drift: conformance suite count 9 != actual 1" in agentsJoined, agentsJoined
  writeFile(root / "AGENTS.md",
    "- Layer 1: pure value types (1 files)\n" &
    "- Layer 2: pure deterministic headless engine (1 files)\n" &
    "- Layer 2.5: declarative widgets (1 files)\n" &
    "- Pure-Nim Chrome CDP extractor (1 files)\n" &
    "- ONLY C FFI layer; 1 files:\n" &
    "- Headless unit runner (1 suites)\n" &
    "- Conformance runner (1 suites)\n")

  # docs/11 suite-count guard + README fraction parser hardening.
  writeFile(root / "docs" / "11_TESTING_AND_CONFORMANCE.md",
    "Run `nimble test` (9 unit test suites) and 9 conformance suites.\n")
  writeFile(root / "README.md",
    "| `nimble test` | **9 / 9** unit suites |\n" &
    "| conformance | **9%2F9** suites |\n" &
    "| unrelated | **9/9** suites |\n" &
    "2026/12/15 conformance overview\n")
  let docsRep = auditRepo(root)
  let docsJoined = docsRep.errors.join("\n")
  doAssert "docs/11_TESTING_AND_CONFORMANCE.md: anti-drift: unit suite count 9 != 1" in docsJoined, docsJoined
  doAssert "README.md: anti-drift: unit fraction 9/9 != 1" in docsJoined, docsJoined
  doAssert "README.md: anti-drift: conformance fraction 9/9 != 1" in docsJoined, docsJoined
  doAssert "README.md: anti-drift: suite fraction 9/9 != 1" in docsJoined, docsJoined
  doAssert "2026/12/15" notin docsJoined, docsJoined

proc checkAdrGuards(tmpRoot: string) =
  let root = tmpRoot & "_adr"
  createDir(root / "adr")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  writeFile(root / "adr" / "ADR-001-first.md", "# ADR-001: First\n")
  writeFile(root / "adr" / "ADR-002-second.md", "# ADR-002: Second\n")
  writeFile(root / "README.md", "See `adr/ADR-001..ADR-002` (2 files).\n")
  writeFile(root / "AGENTS.md", "ADR-001..002\n")
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0, "Expected ADR clean fixture: " & clean.errors.join("; ")

  # README backtick-formatted range mismatch must be caught.
  writeFile(root / "README.md", "See `adr/ADR-001..ADR-999` (2 files).\n")
  let rangeRep = auditRepo(root)
  doAssert "README.md: anti-drift: ADR range must be ADR-001..ADR-002" in
    rangeRep.errors.join("\n"), rangeRep.errors.join("\n")
  writeFile(root / "README.md", "See `adr/ADR-001..ADR-002` (2 files).\n")

  # Duplicate ADR number and heading mismatch. Duplicate detection must sort
  # ties by filename so the reported file is independent of directory order
  # (ext4 hash order differs from creation order on tmpfs).
  writeFile(root / "adr" / "ADR-002-duplicate.md", "# ADR-002: Duplicate\n")
  let dupRep = auditRepo(root)
  doAssert "adr/ADR-002-second.md: duplicate ADR number 002" in
    dupRep.errors.join("\n"), dupRep.errors.join("\n")
  writeFile(root / "adr" / "ADR-002-zzz.md", "# ADR-002: Zzz\n")
  let dupTieRep = auditRepo(root)
  let dupTieJoined = dupTieRep.errors.join("\n")
  doAssert "adr/ADR-002-second.md: duplicate ADR number 002" in
    dupTieJoined, dupTieJoined
  doAssert "adr/ADR-002-zzz.md: duplicate ADR number 002" in
    dupTieJoined, dupTieJoined
  removeFile(root / "adr" / "ADR-002-zzz.md")
  removeFile(root / "adr" / "ADR-002-duplicate.md")
  writeFile(root / "adr" / "ADR-002-second.md", "# ADR-003: Wrong heading\n")
  let headRep = auditRepo(root)
  doAssert "adr/ADR-002-second.md: heading must start with `# ADR-002:`" in
    headRep.errors.join("\n"), headRep.errors.join("\n")
  writeFile(root / "adr" / "ADR-002-second.md", "# ADR-002: Second\n")

  # Numbering gap.
  removeFile(root / "adr" / "ADR-002-second.md")
  writeFile(root / "adr" / "ADR-003-third.md", "# ADR-003: Third\n")
  let gapRep = auditRepo(root)
  doAssert "adr/: ADR numbering gap at ADR-002" in
    gapRep.errors.join("\n"), gapRep.errors.join("\n")

proc checkManifestGuards(tmpRoot: string) =
  let root = tmpRoot & "_manifest"
  createDir(root / "tests" / "fixtures")
  createDir(root / "ui")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  var manifest = "# test manifest\n"
  for screen in ShowcaseScreens:
    let html = "<html>" & screen & "</html>\n"
    let ir = "{\"screen\":\"" & screen & "\"}\n"
    writeFile(root / "ui" / (screen & ".html"), html)
    writeFile(root / "tests" / "fixtures" / (screen & ".ssir.json"), ir)
    manifest.add("screen " & screen & " " & fnv1a64Str(html) & " " &
      fnv1a64Str(ir) & "\n")
  let extraHtml = "<html>extra</html>\n"
  let extraPng = "PNG-BYTES\x00\x01\x02"
  writeFile(root / "tests" / "fixtures" / "extra.html", extraHtml)
  writeFile(root / "tests" / "fixtures" / "extra.png", extraPng)
  writeFile(root / "tests" / "fixtures" / "MANIFEST.txt", manifest &
    "file tests/fixtures/extra.html " & fnv1a64Str(extraHtml) & "\n" &
    "file tests/fixtures/extra.png " & fnv1a64Str(extraPng) & "\n")
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0, "Expected manifest clean fixture: " & clean.errors.join("; ")

  # Unlisted committed fixture file.
  writeFile(root / "tests" / "fixtures" / "MANIFEST.txt", manifest &
    "file tests/fixtures/extra.png " & fnv1a64Str(extraPng) & "\n")
  let missingEntryRep = auditRepo(root)
  doAssert "tests/fixtures/MANIFEST.txt: missing hash entry for `tests/fixtures/extra.html`" in
    missingEntryRep.errors.join("\n"), missingEntryRep.errors.join("\n")

  # Tampered fixture content vs manifest hash.
  writeFile(root / "tests" / "fixtures" / "MANIFEST.txt", manifest &
    "file tests/fixtures/extra.html " & fnv1a64Str(extraHtml) & "\n" &
    "file tests/fixtures/extra.png " & fnv1a64Str(extraPng) & "\n")
  writeFile(root / "tests" / "fixtures" / "extra.html", "<html>changed</html>\n")
  let tamperRep = auditRepo(root)
  doAssert "tests/fixtures/extra.html: stale or modified vs tests/fixtures/MANIFEST.txt" in
    tamperRep.errors.join("\n"), tamperRep.errors.join("\n")

  # Manifest entry naming a missing file + malformed old-format line.
  writeFile(root / "tests" / "fixtures" / "extra.html", extraHtml)
  writeFile(root / "tests" / "fixtures" / "MANIFEST.txt", manifest &
    "file tests/fixtures/extra.html " & fnv1a64Str(extraHtml) & "\n" &
    "file tests/fixtures/extra.png " & fnv1a64Str(extraPng) & "\n" &
    "file tests/fixtures/nope.bin 0123456789abcdef\n" &
    "main deadbeef deadbeef\n")
  let badManifestRep = auditRepo(root)
  let badJoined = badManifestRep.errors.join("\n")
  doAssert "tests/fixtures/MANIFEST.txt: missing file `tests/fixtures/nope.bin`" in badJoined, badJoined
  doAssert "tests/fixtures/MANIFEST.txt: malformed entry `main deadbeef deadbeef`" in badJoined, badJoined

proc checkWasmGuards(tmpRoot: string) =
  let root = tmpRoot & "_wasm"
  createDir(root / "tools" / "wasm")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  writeFile(root / "tools" / "wasm" / "shapeshifter_wasm.nim",
    "proc ss_a*(): int32 {.exportc.} = 0'i32\n" &
    "proc ss_b*(x: int32;\n" &
    "           y: int32): int32 {.exportc.} = x + y\n" &
    "proc helper(): int32 = 1'i32\n")
  writeFile(root / "tools" / "wasm" / "hash_pins.txt",
    "# pins\nSS_HASH=123\nSS_HASH_COV=456\n")
  let cleanNimble = "version = \"0.0.1\"\n" &
    "task wasm_build, \"build\":\n" &
    "  exec \"nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/shapeshifter_wasm.nim out=build/wasm/x.wasm exports=malloc,free,ss_a,ss_b\"\n\n" &
    "task wasm_test, \"test\":\n" &
    "  exec \"node tools/wasm/test_wasm.js build/wasm/x.wasm tests/fixtures/wasm_coverage.ssir.json - 800 600 rows\"\n"
  writeFile(root / "shapeshifter.nimble", cleanNimble)
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0, "Expected WASM guard clean fixture: " & clean.errors.join("; ")

  writeFile(root / "shapeshifter.nimble",
    cleanNimble.replace("exports=malloc,free,ss_a,ss_b", "exports=malloc,free,ss_a,ss_c"))
  let exportRep = auditRepo(root)
  let exportJoined = exportRep.errors.join("\n")
  doAssert "wasm_build exports missing {.exportc.} proc `ss_b`" in exportJoined, exportJoined
  doAssert "wasm_build exports stale `ss_c`" in exportJoined, exportJoined

  writeFile(root / "shapeshifter.nimble",
    cleanNimble.replace("wasm_coverage.ssir.json - 800", "wasm_coverage.ssir.json 999 800"))
  let hashArgRep = auditRepo(root)
  doAssert "wasm_test coverage run must pass hash arg `-`" in
    hashArgRep.errors.join("\n"), hashArgRep.errors.join("\n")

  writeFile(root / "shapeshifter.nimble", cleanNimble)
  writeFile(root / "tools" / "wasm" / "hash_pins.txt", "# pins\nSS_HASH=123\n")
  let pinsRep = auditRepo(root)
  doAssert "tools/wasm/hash_pins.txt: anti-drift: missing `SS_HASH_COV=` pin" in
    pinsRep.errors.join("\n"), pinsRep.errors.join("\n")

proc checkTemplateGuards(tmpRoot: string) =
  let root = tmpRoot & "_templates"
  createDir(root / "templates")
  createDir(root / "ui")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  let enJson = """{
  "schemaVersion": "1.0.0",
  "locale": "en-US",
  "displayName": "English",
  "direction": "ltr",
  "messages": {"app.title": "Studio", "lang.ar": "AR"}
}
"""
  let ptJson = """{
  "schemaVersion": "1.0.0",
  "locale": "pt-BR",
  "displayName": "Português",
  "direction": "ltr",
  "messages": {"app.title": "Estúdio", "lang.ar": "AR"}
}
"""
  let html = "<!DOCTYPE html>\n<html><head><meta charset=\"UTF-8\">" &
    "<title data-i18n=\"app.title\">Studio</title></head>" &
    "<body data-i18n=\"lang.ar\">AR</body></html>\n"
  writeFile(root / "templates" / "locales_en_US.json", enJson)
  writeFile(root / "templates" / "locales_pt_BR.json", ptJson)
  writeFile(root / "templates" / "ui_starter_main.html", html)
  writeFile(root / "ui" / "main.html", html)
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0, "Expected template clean fixture: " & clean.errors.join("; ")

  writeFile(root / "templates" / "locales_en_US.json", "{bad json\n")
  let badJsonRep = auditRepo(root)
  doAssert "templates/locales_en_US.json: invalid template locale JSON" in
    badJsonRep.errors.join("\n"), badJsonRep.errors.join("\n")

  writeFile(root / "templates" / "locales_en_US.json",
    enJson.replace("\"lang.ar\": \"AR\"", "\"other\": \"x\""))
  let missingKeyRep = auditRepo(root)
  let missingJoined = missingKeyRep.errors.join("\n")
  doAssert "templates/locales_en_US.json: template locale messages missing `lang.ar`" in
    missingJoined, missingJoined
  doAssert "templates/ui_starter_main.html: i18n key `lang.ar` missing" in
    missingJoined, missingJoined

  writeFile(root / "templates" / "locales_en_US.json", enJson)
  writeFile(root / "templates" / "ui_starter_main.html",
    html.replace("</body>", "<span data-i18n=\"missing.key\">x</span></body>"))
  let htmlKeyRep = auditRepo(root)
  doAssert "i18n key `missing.key` missing from template locale message catalogs" in
    htmlKeyRep.errors.join("\n"), htmlKeyRep.errors.join("\n")
  writeFile(root / "templates" / "ui_starter_main.html", html)

  writeFile(root / "ui" / "main.html", html.replace("Studio", "Changed"))
  let staleRep = auditRepo(root)
  doAssert "templates/ui_starter_main.html: stale vs ui/main.html" in
    staleRep.errors.join("\n"), staleRep.errors.join("\n")

proc checkIncludeExpandedGuards(tmpRoot: string) =
  ## TA-06: include-expanded units over the 450-line hard cap are audit errors,
  ## even when every individual source/include file is under the cap.
  let root = tmpRoot & "_include_expanded"
  createDir(root / "src" / "core")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  writeFile(root / "src" / "core" / "part_inc.nim", repeat("let x = 1\n", 198))
  writeFile(root / "src" / "core" / "expanded_unit.nim",
    "include ./part_inc\n" & repeat("let x = 1\n", 249))
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0,
    "Expected 450-line include-expanded fixture to pass: " & clean.errors.join("; ")
  writeFile(root / "src" / "core" / "expanded_unit.nim",
    "include ./part_inc\n" & repeat("let x = 1\n", 250))
  let bad = auditRepo(root)
  let joined = bad.errors.join("\n")
  doAssert "src/core/expanded_unit.nim: include-expanded unit exceeds 450-line limit (451 lines)" in
    joined, joined
  doAssert bad.notes.len == 0, bad.notes.join("\n")

proc runAuditGuardFixtures*() =
  let stamp = int64(epochTime() * 1000.0)
  let tmpRoot = getTempDir() / ("shapeshifter_guards_" & $getCurrentProcessId() &
    "_" & $stamp)
  checkSuiteAndRegistrationGuards(tmpRoot)
  checkAdrGuards(tmpRoot)
  checkManifestGuards(tmpRoot)
  checkWasmGuards(tmpRoot)
  checkTemplateGuards(tmpRoot)
  checkIncludeExpandedGuards(tmpRoot)
