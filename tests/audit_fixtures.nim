## Static-audit positive/negative fixtures (AUDIT IMP-02/03/04).
## Split out of tests/test_contracts.nim to stay under the 450-line test cap.

import std/[os, strutils, times]
import audit/audit
import audit/cfg_checks
import ./audit_guard_fixtures

proc writeStrictCfg(dir: string) =
  ## Minimal nim.cfg carrying every token the strictness guard requires.
  writeFile(dir / "nim.cfg", RequiredCfgTokens.join("\n") & "\n")

proc runAuditGateFixtures*() =
  let stamp = int64(epochTime() * 1000.0)
  let tmpRoot = getTempDir() / ("shapeshifter_audit_test_" & $getCurrentProcessId() & "_" & $stamp)
  for rel in ["src/contracts", "src/core", "src/backends", "src/widgets", "src/cli",
              "src/app", "tools/extractor", "tools/wasm"]:
    createDir(tmpRoot / rel)
  defer:
    if dirExists(tmpRoot):
      removeDir(tmpRoot)

  # 1. Valid minimal fixture (including justified pragma in src/backends/)
  writeStrictCfg(tmpRoot)
  writeFile(tmpRoot / "src" / "contracts" / "ok.nim", "import std/tables\ntype X* = Table[string, int]\n")
  writeFile(tmpRoot / "src" / "contracts" / "geometry.nim", "type Rect* = object\n  w*: float32\n")
  writeFile(tmpRoot / "src" / "core" / "anchor_solver.nim", "proc solve*(): int = 1\n")
  writeFile(tmpRoot / "src" / "core" / "draw_builder.nim", "proc build*(): int = 1\n")
  writeFile(tmpRoot / "src" / "backends" / "render_gl.nim", "proc draw*(): int = 1\n")
  writeFile(tmpRoot / "src" / "cli" / "shapeshifter_cli.nim", "proc run*(): int = 1\n")
  writeFile(
    tmpRoot / "src" / "backends" / "ok_gl.nim",
    "# Silence C header warning from vendor/stb_truetype.h\n{.push warning[User]: off.}\n{.pop.}\n"
  )
  let cleanRep = auditRepo(tmpRoot)
  doAssert cleanRep.errors.len == 0, "Expected clean fixture to pass, got: " & cleanRep.errors.join("; ")

  # 2. Inject violations across all audit rules
  writeFile(tmpRoot / "src" / "contracts" / "bad_imp.nim", "import std/os\n")
  writeFile(tmpRoot / "src" / "core" / "bad_core.nim", "import std/times\nproc f() =\n  try:\n    discard\n  except:\n    discard\n")
  writeFile(tmpRoot / "src" / "core" / "bad_enum.nim", "proc g(k: int) =\n  case k\n  of nkPanel: discard\n  else: discard\n")
  writeFile(tmpRoot / "src" / "core" / "bad_pragma.nim", "{.push warning[User]: off.}\n")
  writeFile(tmpRoot / "src" / "core" / "huge.nim", repeat("let x = 1\n", 451))
  writeFile(tmpRoot / "src" / "backends" / "bad_back.nim", "import core/anchor_solver\n{.push warning[User]: off.}\n")
  writeFile(tmpRoot / "package.json", "{}\n")
  writeFile(tmpRoot / "nim.cfg", "--hints:off\n")

  let badRep = auditRepo(tmpRoot)
  let joined = badRep.errors.join("\n")
  doAssert badRep.errors.len >= 9, "Expected >= 9 violations, got " & $badRep.errors.len & ":\n" & joined
  doAssert "forbidden import in src/contracts/" in joined
  doAssert "forbidden import in src/core/" in joined
  doAssert "bare `except:`" in joined
  doAssert "`else:` branch forbidden on core enum `case`" in joined
  doAssert "suppression pragma forbidden outside src/backends/" in joined
  doAssert "exceeds hard 450-line limit" in joined
  doAssert "forbidden import in src/backends/" in joined
  doAssert "requires a preceding # justification comment" in joined
  doAssert "Node.js/Python files are forbidden" in joined
  doAssert "`--hints:off` is forbidden" in joined
  doAssert "missing required strictness token" in joined

  # 3. Anti-drift rules (Phase 15.3): docs/13 widget kinds, README conformance
  #    fraction, and test_conformance main() call count vs spec/conformance/*.json.
  let driftRoot = tmpRoot & "_drift"
  createDir(driftRoot / "docs")
  createDir(driftRoot / "spec" / "conformance")
  createDir(driftRoot / "tests")
  defer:
    if dirExists(driftRoot):
      removeDir(driftRoot)
  writeStrictCfg(driftRoot)
  writeFile(driftRoot / "spec" / "conformance" / "one.json", "{}\n")
  writeFile(driftRoot / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md", "wkRow only\n")
  writeFile(driftRoot / "README.md", "| `nimble conformance` | **9/9** suites |\n")
  writeFile(driftRoot / "tests" / "test_conformance.nim",
    "proc main() =\n  runFooSuite()\n  runBarSuite()\n")
  let driftRep = auditRepo(driftRoot)
  let driftJoined = driftRep.errors.join("\n")
  doAssert "anti-drift: missing widget kind `wkFlexible`" in driftJoined, driftJoined
  doAssert "anti-drift: conformance fraction 9/9 != 1" in driftJoined, driftJoined
  doAssert "anti-drift: 2 suite calls in main() != 1" in driftJoined, driftJoined
  # Corrected fixture passes drift checks cleanly.
  writeFile(driftRoot / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md",
    "wkRow wkColumn wkStack wkExpanded wkFlexible wkPadding wkAlign wkSizedBox " &
    "wkContainer wkScaffold wkDivider wkText wkButton wkTextInput wkCheckbox " &
    "wkVirtualList wkBakedView wkCustomViewport wkScene2D wkScene3D " &
    "wkTable wkTextArea wkRichText wkRadio wkSelect wkSlider wkWrap wkPositioned wkConstrainedBox wkAspectRatio wkFittedBox wkFractionallySized wkOverflowBox wkIntrinsicWidth wkIntrinsicHeight wkOffstage wkBaseline wkListView wkGridView wkPageView wkSingleChildScroll wkGestureDetector wkAbsorbPointer wkIgnorePointer wkMouseRegion wkFocusScope wkAnimatedBuilder wkAnimatedContainer wkAnimatedOpacity wkAnimatedSwitcher wkNavigator wkDialog wkBottomSheet wkPopupMenu wkTooltip wkAppBar wkNavigationBar wkNavigationRail wkTabBar wkTabView wkSwitch wkChip wkProgress wkListTile wkCard wkExpansionTile wkAvatar wkSearchBar wkSegmented wkRangeSlider wkBadge wkStepper wkCarousel wkDatePicker wkTimePicker wkSelectableText wkTextField wkImage wkSemantics wkSnapshot bfFill bfContain bfCover bfFitWidth bfFitHeight bfNoneFit bfScaleDown spClamping spBouncing spNeverScroll axVertical axHorizontal arSlider arSwitch arProgress arTab arImage caaBaseline evTap evDoubleTap evLongPress evPanStart evPanUpdate evPanEnd evScaleUpdate evPointerMove evPointerCancel nkSwitch nkProgress nkDocument wkDocument wkIcon wkIconButton nkIcon ikSettings ikSearch ikHome ikArrowLeft ikCheck ikClose ikAdd ikDelete ikEdit ikMenu ikStar ikPerson ikWarning ikInfo iksVector iksGlyph iksImage\n")
  writeFile(driftRoot / "README.md", "| `nimble conformance` | **1/1** suites |\n")
  writeFile(driftRoot / "tests" / "test_conformance.nim",
    "proc main() =\n  var suiteCount = 0\n  inc suiteCount; runFooSuite()\n")
  let driftClean = auditRepo(driftRoot)
  doAssert driftClean.errors.len == 0, "Expected drift-clean fixture to pass: " & driftClean.errors.join("; ")

  # 4. Audit-bypass regressions (Phase 20 hardening): relative imports,
  #    no-space pragma, wk token boundary, comment suite-count, cli imports.
  createDir(driftRoot / "src" / "core")
  createDir(driftRoot / "src" / "backends")
  createDir(driftRoot / "src" / "cli")
  # Modules referenced by the bypass fixtures must exist so the layer rule
  # (not the "unresolved import" rule) is what fires.
  writeFile(driftRoot / "src" / "backends" / "render_gl.nim", "proc draw*(): int = 1\n")
  writeFile(driftRoot / "src" / "cli" / "shapeshifter_cli.nim", "proc run*(): int = 1\n")
  writeFile(driftRoot / "src" / "core" / "draw_builder.nim", "proc build*(): int = 1\n")
  writeFile(driftRoot / "src" / "core" / "evil.nim", "import ./../backends/render_gl\n")
  writeFile(driftRoot / "src" / "backends" / "badpragma2.nim", "{.push warning[User]:off.}\n")
  writeFile(driftRoot / "src" / "cli" / "badcli.nim", "import backends/render_gl\n")
  writeFile(driftRoot / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md", "wkTextArea wkRow\n")
  writeFile(driftRoot / "tests" / "test_conformance.nim",
    "proc main() =\n  # runBogusSuite() in a comment must not count\n  runFooSuite()\n")
  let bypassRep = auditRepo(driftRoot)
  let bypassJoined = bypassRep.errors.join("\n")
  doAssert "forbidden import in src/core/" in bypassJoined, bypassJoined
  doAssert "requires a preceding # justification comment" in bypassJoined, bypassJoined
  doAssert "forbidden import in src/cli/" in bypassJoined, bypassJoined
  # 5. Umbrella-module boundary (Phase A): src/shapeshifter.nim must never
  #    import backends/app/cli/tools, even via a relative path.
  writeFile(driftRoot / "src" / "shapeshifter.nim", "import ./backends/render_gl\n")
  let umbrellaRep = auditRepo(driftRoot)
  doAssert "forbidden import in umbrella module src/shapeshifter.nim" in
    umbrellaRep.errors.join("\n"), umbrellaRep.errors.join("\n")

  # 6. Second-ring closure (IMP-19): pure stdlib allowlist, app FFI ban,
  #    stray .sh script, and third-party nimble requires.
  createDir(driftRoot / "src" / "app")
  writeFile(driftRoot / "src" / "core" / "badstd.nim", "import std/random\n")
  writeFile(driftRoot / "src" / "app" / "badapp.nim", "proc foo() {.importc: \"foo\".}\n")
  writeFile(driftRoot / "helper.sh", "#!/bin/sh\necho hi\n--hints:off\n")
  writeFile(driftRoot / "shapeshifter.nimble", "requires \"nim >= 2.0.0\", \"jester >= 0.5.0\"\n")
  let ring2Rep = auditRepo(driftRoot)
  let ring2Joined = ring2Rep.errors.join("\n")
  doAssert "forbidden import in src/core/: std/random (not in pure stdlib allowlist)" in ring2Joined, ring2Joined
  doAssert "forbidden raw FFI token `importc` in src/app/" in ring2Joined, ring2Joined
  doAssert "helper.sh: Node.js/Python files are forbidden" in ring2Joined, ring2Joined
  doAssert "`--hints:off` is forbidden" notin ring2Joined, ring2Joined
  doAssert "third-party nimble `requires` is forbidden" in ring2Joined, ring2Joined
  # 6. Layer-branch regressions (auditor C4): app->cli, cli->core beyond
  #    ir_loader, wasm engine/serialize allowlists.
  createDir(driftRoot / "src" / "app")
  createDir(driftRoot / "tools" / "wasm")
  writeFile(driftRoot / "src" / "app" / "badapp.nim", "import cli/shapeshifter_cli\n")
  writeFile(driftRoot / "src" / "cli" / "badcore.nim", "import core/draw_builder\n")
  writeFile(driftRoot / "tools" / "wasm" / "shapeshifter_wasm.nim", "import backends/render_gl\n")
  writeFile(driftRoot / "tools" / "wasm" / "wasm_serialize.nim", "import std/os\n")
  let branchRep = auditRepo(driftRoot)
  let branchJoined = branchRep.errors.join("\n")
  doAssert "forbidden import in src/app/" in branchJoined, branchJoined
  doAssert "src/cli/ may import only src/core/ir_loader" in branchJoined, branchJoined
  doAssert "forbidden import in WASM engine" in branchJoined, branchJoined
  doAssert "forbidden import in WASM serialize" in branchJoined, branchJoined
  doAssert "anti-drift: missing widget kind `wkText`" in bypassJoined, bypassJoined
  doAssert "suite calls in main()" notin bypassJoined, bypassJoined

  # 7. Spelling / export / include bypasses (AUDIT IMP-02): tools modules reached
  #    by bare name, `include` instead of `import`, and `export` of a forbidden
  #    module must all be caught.
  writeFile(tmpRoot / "tools" / "extractor" / "extractor_main.nim", "import std/os\n")
  writeFile(tmpRoot / "tools" / "golden_lib.nim", "import std/json\n")
  writeFile(tmpRoot / "src" / "core" / "evil_spelling.nim", "import extractor/extractor_main\n")
  writeFile(tmpRoot / "src" / "core" / "evil_include.nim", "include ../backends/render_gl\n")
  writeFile(tmpRoot / "src" / "widgets" / "evil_golden.nim", "import golden_lib\n")
  writeFile(tmpRoot / "src" / "core" / "evil_multiline.nim",
    "import contracts/geometry\nimport backends/render_gl\nexport geometry,\n       render_gl\n")
  writeFile(tmpRoot / "src" / "core" / "evil_typo.nim", "import core/does_not_exist\n")
  writeFile(tmpRoot / "src" / "shapeshifter.nim",
    "import contracts/geometry\nexport backends/render_gl\n")
  let spellingRep = auditRepo(tmpRoot)
  let spellingJoined = spellingRep.errors.join("\n")
  doAssert "forbidden import in src/core/: extractor/extractor_main" in spellingJoined, spellingJoined
  doAssert "forbidden include in src/core/: ../backends/render_gl" in spellingJoined, spellingJoined
  doAssert "forbidden import in src/widgets/: golden_lib" in spellingJoined, spellingJoined
  doAssert "forbidden export in src/core/: render_gl" in spellingJoined, spellingJoined
  doAssert "unresolved module import in src/core/: core/does_not_exist" in spellingJoined, spellingJoined
  doAssert "forbidden export in umbrella module src/shapeshifter.nim: backends/render_gl" in
    spellingJoined, spellingJoined

  # 8. Nested `case` frames + variants derived from declarations (AUDIT IMP-04):
  #    an inner case must not hide an outer core-enum `else:`, and an enum that
  #    only exists as a declaration (not in the static list) must be detected.
  writeFile(tmpRoot / "src" / "contracts" / "fixture_enums.nim",
    "type\n  FixtureKind* = enum\n    fkAlpha\n    fkBeta\n")
  writeFile(tmpRoot / "src" / "core" / "bad_nested_enum.nim",
    "proc g(k: int, j: int) =\n  case k\n  of nkPanel:\n    case j\n    of 1: discard\n    else: discard\n  else: discard\n")
  writeFile(tmpRoot / "src" / "core" / "bad_derived_enum.nim",
    "proc h(v: int) =\n  case v\n  of fkAlpha: discard\n  else: discard\n")
  let enumRep = auditRepo(tmpRoot)
  let enumJoined = enumRep.errors.join("\n")
  doAssert enumJoined.count("`else:` branch forbidden on core enum `case` statement") >= 2, enumJoined
  doAssert "bad_nested_enum.nim:7" in enumJoined, enumJoined
  doAssert "bad_derived_enum.nim:4" in enumJoined, enumJoined

  # 9. nim.cfg strictness guard (AUDIT IMP-03): a removed promotion and a
  #    demotion must both fail the gate.
  let cfgRoot = tmpRoot & "_cfg"
  createDir(cfgRoot / "src" / "contracts")
  defer:
    if dirExists(cfgRoot):
      removeDir(cfgRoot)
  writeStrictCfg(cfgRoot)
  writeFile(cfgRoot / "src" / "contracts" / "ok.nim", "import std/tables\n")
  doAssert auditRepo(cfgRoot).errors.len == 0,
    "Expected strict-cfg fixture to pass: " & auditRepo(cfgRoot).errors.join("; ")
  let fullCfg = RequiredCfgTokens.join("\n")
  writeFile(cfgRoot / "nim.cfg",
    fullCfg.replace("--warningAsError:UnusedImport:on", "") & "\n")
  let missingRep = auditRepo(cfgRoot)
  doAssert "missing required strictness token `--warningAsError:UnusedImport:on`" in
    missingRep.errors.join("\n"), missingRep.errors.join("\n")
  writeFile(cfgRoot / "nim.cfg", fullCfg & "\n--warningAsError:UnusedImport:off\n")
  let demoteRep = auditRepo(cfgRoot)
  doAssert "warning/hint demotion `--warningAsError:UnusedImport:off` is forbidden" in
    demoteRep.errors.join("\n"), demoteRep.errors.join("\n")
  # Commented-out strictness tokens must not satisfy the guard; inline comments
  # after a live token must still pass.
  writeFile(cfgRoot / "nim.cfg",
    fullCfg.replace("--warningAsError:UnusedImport:on", "# --warningAsError:UnusedImport:on") & "\n")
  let commentedRep = auditRepo(cfgRoot)
  doAssert "missing required strictness token `--warningAsError:UnusedImport:on`" in
    commentedRep.errors.join("\n"), commentedRep.errors.join("\n")
  writeFile(cfgRoot / "nim.cfg",
    fullCfg.replace("--warningAsError:UnusedImport:on", "#[ --warningAsError:UnusedImport:on ]#") & "\n")
  let blockCommentedRep = auditRepo(cfgRoot)
  doAssert "missing required strictness token `--warningAsError:UnusedImport:on`" in
    blockCommentedRep.errors.join("\n"), blockCommentedRep.errors.join("\n")
  writeFile(cfgRoot / "nim.cfg",
    fullCfg.replace("--warningAsError:UnusedImport:on", "--warningAsError:UnusedImport:on # on") & "\n")
  let inlineCommentRep = auditRepo(cfgRoot)
  doAssert inlineCommentRep.errors.len == 0, inlineCommentRep.errors.join("; ")

  # 10. Loophole hardening (AUDIT TA-06): .codegraph skip, scripts/templates
  #     generic audit rules, unresolved include targets as errors.
  let miscRoot = tmpRoot & "_misc"
  for rel in ["src/contracts", "src/core", "scripts", "templates", ".codegraph"]:
    createDir(miscRoot / rel)
  defer:
    if dirExists(miscRoot):
      removeDir(miscRoot)
  writeStrictCfg(miscRoot)
  writeFile(miscRoot / ".codegraph" / "index.js", "console.log('ignored')\n")
  writeFile(miscRoot / ".codegraph" / "bad.nims", "--warningAsError:UnusedImport:off\n")
  writeFile(miscRoot / "src" / "contracts" / "ok.nim", "import std/tables\n")
  writeFile(miscRoot / "scripts" / "ok_script.nim",
    "import std/[os, osproc]\nproc run*(): int = 1\n")
  writeFile(miscRoot / "templates" / "ok_template.nim",
    "import std/times\nproc stamp*(): float = 1.0\n")
  writeFile(miscRoot / "src" / "core" / "part_inc.nim", "proc helper*(): int = 1\n")
  writeFile(miscRoot / "src" / "core" / "uses_inc.nim", "include ./part_inc\n")
  let miscClean = auditRepo(miscRoot)
  doAssert miscClean.errors.len == 0, "Expected misc fixture to pass: " & miscClean.errors.join("; ")
  writeFile(miscRoot / "scripts" / "bad_script.nim",
    "proc f() =\n  try:\n    discard\n  except:\n    discard\n")
  writeFile(miscRoot / "templates" / "bad_template.nim", "{.push warning[User]: off.}\n")
  writeFile(miscRoot / "templates" / "huge_template.nim", repeat("let x = 1\n", 451))
  writeFile(miscRoot / "src" / "core" / "bad_include.nim", "include ./missing_inc\n")
  writeFile(miscRoot / "scripts" / "bad_include_script.nim", "include ./missing_script_inc\n")
  let miscBad = auditRepo(miscRoot)
  let miscJoined = miscBad.errors.join("\n")
  doAssert "scripts/bad_script.nim:4: bare `except:`" in miscJoined, miscJoined
  doAssert "templates/bad_template.nim:1: warning/hint suppression pragma forbidden outside src/backends/" in
    miscJoined, miscJoined
  doAssert "templates/huge_template.nim: exceeds hard 450-line limit" in
    miscJoined, miscJoined
  doAssert "src/core/bad_include.nim:1: unresolved module include in src/core/: ./missing_inc" in
    miscJoined, miscJoined
  doAssert "scripts/bad_include_script.nim:1: unresolved module include: ./missing_script_inc" in
    miscJoined, miscJoined

  runAuditGuardFixtures()

