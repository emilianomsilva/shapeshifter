## Shared fixtures for tests/audit_guard_fixtures.nim (kept out of the
## registered-suite scan because this module name does not start with `test_`).
## Covers include-expanded LOC limits and TA-06 two-way widget-kind drift.

import std/[os, strutils]
import audit/audit
import audit/[cfg_checks, drift_checks]

proc writeStrictCfg*(dir: string) =
  writeFile(dir / "nim.cfg", RequiredCfgTokens.join("\n") & "\n")

proc checkIncludeExpandedGuards*(tmpRoot: string) =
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

proc fixtureWidgetKinds(): seq[string] =
  result = @[]
  for v in CoreEnumVariants:
    if v.startsWith("wk"): result.add(v)
  for extra in ["wkIcon", "wkIconButton"]:
    if extra notin result: result.add(extra)

proc writeWidgetTypes(root: string; kinds: seq[string]) =
  var text = "type\n  WidgetKind* = enum\n"
  for kind in kinds:
    text.add("    " & kind & "\n")
  writeFile(root / "src" / "widgets" / "widget_types.nim", text)

proc widgetCatalogJson(kinds: seq[string]): string =
  var entries: seq[string] = @[]
  for kind in kinds:
    entries.add("{ \"kind\": \"" & kind &
      "\", \"constructor\": \"ctor(...)\", \"html\": \"x\" }")
  result = "{\n" &
    "  \"schemaVersion\": \"1.0.0\",\n" &
    "  \"groups\": [\n" &
    "    {\n" &
    "      \"name\": \"All Widgets\",\n" &
    "      \"module\": \"widgets\",\n" &
    "      \"items\": [\n        " &
    entries.join(",\n        ") &
    "\n      ]\n    }\n  ]\n}\n"

proc checkWidgetKindGuards*(tmpRoot: string) =
  ## TA-06: every wk* token in docs/13, WIDGET_QUICKREF, and widgets_catalog
  ## must belong to the derived WidgetKind enum; catalog kind/constructor
  ## structure is validated and missing enum kinds are caught.
  let root = tmpRoot & "_widget_kinds"
  createDir(root / "src" / "widgets")
  createDir(root / "docs")
  createDir(root / "spec")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  let kinds = fixtureWidgetKinds()
  let docText = "Widget kinds: " & kinds.join(" ") & "\n"
  let catalog = widgetCatalogJson(kinds)
  writeWidgetTypes(root, kinds)
  writeFile(root / "src" / "widgets" / "catalog_fixture.nim",
    "proc ctor*() = discard\n")
  writeFile(root / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md", docText)
  writeFile(root / "docs" / "WIDGET_QUICKREF.md", docText)
  writeFile(root / "spec" / "widgets_catalog.json", catalog)
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0,
    "Expected widget-kind guard fixture clean: " & clean.errors.join("; ")

  # Retired/unknown wk token in docs/13 and WIDGET_QUICKREF.
  writeFile(root / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md",
    docText & "wkRetired\n")
  let docRetired = auditRepo(root)
  doAssert ("docs/13_FLUTTER_STYLE_WIDGET_SPEC.md: anti-drift: unknown widget " &
    "kind token `wkRetired` (not in derived WidgetKind variants)") in
    docRetired.errors.join("\n"), docRetired.errors.join("\n")
  writeFile(root / "docs" / "13_FLUTTER_STYLE_WIDGET_SPEC.md", docText)
  writeFile(root / "docs" / "WIDGET_QUICKREF.md", docText & "wkOldCard\n")
  let quickRetired = auditRepo(root)
  doAssert ("docs/WIDGET_QUICKREF.md: anti-drift: unknown widget kind token " &
    "`wkOldCard` (not in derived WidgetKind variants)") in
    quickRetired.errors.join("\n"), quickRetired.errors.join("\n")
  writeFile(root / "docs" / "WIDGET_QUICKREF.md", docText)

  # Doc/catalog still naming a kind removed from the derived WidgetKind enum.
  var reduced: seq[string] = @[]
  for kind in kinds:
    if kind != "wkDocument": reduced.add(kind)
  writeWidgetTypes(root, reduced)
  let removedKind = auditRepo(root)
  let removedJoined = removedKind.errors.join("\n")
  doAssert ("docs/13_FLUTTER_STYLE_WIDGET_SPEC.md: anti-drift: unknown widget " &
    "kind token `wkDocument` (not in derived WidgetKind variants)") in
    removedJoined, removedJoined
  doAssert ("spec/widgets_catalog.json: anti-drift: unknown widget kind " &
    "`wkDocument` in group `All Widgets` item ") in removedJoined, removedJoined
  writeWidgetTypes(root, kinds)

  # Catalog structure failures: malformed JSON, missing groups, unknown kind,
  # duplicate kind, and non-empty constructor requirement.
  writeFile(root / "spec" / "widgets_catalog.json", "{bad json\n")
  let badJson = auditRepo(root)
  doAssert "spec/widgets_catalog.json: invalid widgets catalog JSON:" in
    badJson.errors.join("\n"), badJson.errors.join("\n")
  writeFile(root / "spec" / "widgets_catalog.json", "{}\n")
  let noGroups = auditRepo(root)
  doAssert "spec/widgets_catalog.json: widgets catalog must contain a `groups` array" in
    noGroups.errors.join("\n"), noGroups.errors.join("\n")
  let retiredCatalog = catalog.replace("\"wkRow\"", "\"wkRetired\"")
  writeFile(root / "spec" / "widgets_catalog.json", retiredCatalog)
  let catalogRetired = auditRepo(root)
  let catalogRetiredJoined = catalogRetired.errors.join("\n")
  doAssert ("spec/widgets_catalog.json: anti-drift: unknown widget kind token " &
    "`wkRetired`") in catalogRetiredJoined, catalogRetiredJoined
  doAssert ("spec/widgets_catalog.json: anti-drift: unknown widget kind " &
    "`wkRetired` in group `All Widgets` item ") in catalogRetiredJoined,
    catalogRetiredJoined
  let rowEntry = "{ \"kind\": \"wkRow\", \"constructor\": \"ctor(...)\", \"html\": \"x\" }"
  let emptyCtor = catalog.replace(rowEntry,
    "{ \"kind\": \"wkRow\", \"constructor\": \"   \", \"html\": \"x\" }")
  writeFile(root / "spec" / "widgets_catalog.json", emptyCtor)
  let emptyCtorRep = auditRepo(root)
  doAssert ("spec/widgets_catalog.json: anti-drift: widget `wkRow` missing " &
    "non-empty `constructor`") in emptyCtorRep.errors.join("\n"),
    emptyCtorRep.errors.join("\n")
  let dupCatalog = catalog.replace(rowEntry, rowEntry & ",\n        " & rowEntry)
  writeFile(root / "spec" / "widgets_catalog.json", dupCatalog)
  let dupRep = auditRepo(root)
  doAssert ("spec/widgets_catalog.json: anti-drift: duplicate widget kind `wkRow`") in
    dupRep.errors.join("\n"), dupRep.errors.join("\n")
  let badCtor = catalog.replace(rowEntry,
    "{ \"kind\": \"wkRow\", \"constructor\": \"missingCtor(...)\", \"html\": \"x\" }")
  writeFile(root / "spec" / "widgets_catalog.json", badCtor)
  let badCtorRep = auditRepo(root)
  doAssert ("spec/widgets_catalog.json: anti-drift: constructor proc `missingCtor` " &
    "for widget `wkRow` not found in src/widgets") in
    badCtorRep.errors.join("\n"), badCtorRep.errors.join("\n")
  writeFile(root / "spec" / "widgets_catalog.json", catalog)
  let finalClean = auditRepo(root)
  doAssert finalClean.errors.len == 0,
    "Expected widget-kind fixture to return clean: " & finalClean.errors.join("; ")
