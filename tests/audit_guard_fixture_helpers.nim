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

proc checkAbiGuards*(tmpRoot: string) =
  ## C ABI header drift guard: prototypes mirror exportc procs, header
  ## constants/enums mirror Nim contracts, and host.js mirrors the same ordinals.
  let root = tmpRoot & "_abi"
  createDir(root / "include")
  createDir(root / "tools" / "wasm" / "host")
  createDir(root / "src" / "contracts")
  defer:
    if dirExists(root): removeDir(root)
  writeStrictCfg(root)
  writeFile(root / "tools" / "wasm" / "shapeshifter_wasm.nim",
    "const\n" &
    "  SsAbiVersion* = 2'i32\n" &
    "  SsErrNoScreen* = -1'i32\n" &
    "  SsErrEngine* = -2'i32\n" &
    "  SsErrBadArg* = -3'i32\n\n" &
    "proc ss_abi_version*(): int32 {.exportc, dynlib.} = SsAbiVersion\n" &
    "proc ss_other*(x: int32): int32 {.exportc.} = x\n")
  writeFile(root / "tools" / "wasm" / "wasm_serialize.nim",
    "const\n" &
    "  SsCmdFloats* = 36'i32\n" &
    "  SsEventFloats* = 9'i32\n" &
    "  SsA11yFloats* = 10'i32\n")
  writeFile(root / "src" / "contracts" / "draw_cmd.nim",
    "type\n  DrawCmdKind* = enum\n    cmdRect\n    cmdText\n")
  writeFile(root / "src" / "contracts" / "events.nim",
    "type\n  UiEventKind* = enum\n    evClick\n    evMouseEnter\n\n" &
    "  KeyAction* = enum\n    kaNone\n    kaBackspace\n    kaRedo\n\n" &
    "  UiEvent* = object\n    pointerKind*: int32 ## 0=mouse, 1=touch, 2=pen\n")
  writeFile(root / "src" / "contracts" / "style.nim",
    "type\n  GradientKind* = enum\n    gkNone\n    gkLinear\n")
  writeFile(root / "src" / "contracts" / "os_types.nim",
    "type\n  A11yRole* = enum\n    arWindow\n    arButton\n")
  writeFile(root / "tools" / "wasm" / "host" / "host.js",
    "const ABI = Object.freeze({ version: 2, cmdFloats: 36, eventFloats: 9, a11yFloats: 10 });\n" &
    "const DRAW_CMD_KIND = Object.freeze({ cmdRect: 0, cmdText: 1 });\n" &
    "const KEY_ACTION = Object.freeze({ kaNone: 0, kaBackspace: 1, kaRedo: 2 });\n" &
    "const GRADIENT_KIND = Object.freeze({ gkNone: 0, gkLinear: 1 });\n" &
    "const BLEND_MODES = ['source-over', 'lighter', 'multiply'];\n")
  writeFile(root / "tools" / "wasm" / "hash_pins.txt",
    "# pins\nSS_HASH=123\nSS_HASH_COV=456\n")
  writeFile(root / "shapeshifter.nimble",
    "version = \"0.0.1\"\n" &
    "task wasm_build, \"build\":\n" &
    "  exec \"nim c -r tools/wasm/wasm_build.nim -- module=tools/wasm/shapeshifter_wasm.nim " &
    "out=build/wasm/x.wasm exports=malloc,free,ss_abi_version,ss_other\"\n\n" &
    "task wasm_test, \"test\":\n" &
    "  exec \"node tools/wasm/test_wasm.js build/wasm/x.wasm " &
    "tests/fixtures/wasm_coverage.ssir.json - 800 600 rows\"\n")
  let header = """#ifndef SHAPESHIFTER_ABI_H
#define SHAPESHIFTER_ABI_H
#include <stdint.h>
#define SS_ABI_VERSION 2
#define SS_OK 0
#define SS_ERR_NO_SCREEN (-1)
#define SS_ERR_ENGINE (-2)
#define SS_ERR_BAD_ARG (-3)
#define SS_CMD_FLOATS 36
#define SS_EVENT_FLOATS 9
#define SS_A11Y_FLOATS 10
typedef enum ss_drawcmd_kind {
  SS_DRAWCMD_RECT = 0,
  SS_DRAWCMD_TEXT = 1
} ss_drawcmd_kind;
typedef enum ss_blend_mode {
  SS_BLEND_NORMAL = 0,
  SS_BLEND_ADDITIVE = 1,
  SS_BLEND_MULTIPLY = 2
} ss_blend_mode;
typedef enum ss_key_action {
  SS_KEY_NONE = 0,
  SS_KEY_BACKSPACE = 1,
  SS_KEY_REDO = 2
} ss_key_action;
typedef enum ss_gradient_kind {
  SS_GRADIENT_NONE = 0,
  SS_GRADIENT_LINEAR = 1
} ss_gradient_kind;
typedef enum ss_event_kind {
  SS_EVENT_CLICK = 0,
  SS_EVENT_MOUSE_ENTER = 1
} ss_event_kind;
typedef enum ss_pointer_kind {
  SS_POINTER_KIND_MOUSE = 0,
  SS_POINTER_KIND_TOUCH = 1,
  SS_POINTER_KIND_PEN = 2
} ss_pointer_kind;
typedef enum ss_a11y_role {
  SS_A11Y_ROLE_WINDOW = 0,
  SS_A11Y_ROLE_BUTTON = 1
} ss_a11y_role;
int32_t ss_abi_version(void);
int32_t ss_other(int32_t x);
void NimMain(void);
void NimDestroyGlobals(void);
#endif
"""
  let headerPath = root / "include" / "shapeshifter_abi.h"
  let wasmPath = root / "tools" / "wasm" / "shapeshifter_wasm.nim"
  let hostPath = root / "tools" / "wasm" / "host" / "host.js"
  writeFile(headerPath, header)
  let clean = auditRepo(root)
  doAssert clean.errors.len == 0,
    "Expected ABI guard fixture clean: " & clean.errors.join("; ")

  let wasmBase = readFile(wasmPath)
  writeFile(wasmPath, wasmBase &
    "proc ss_extra*(): int32 {.exportc, dynlib.} = 0'i32\n")
  let missingProto = auditRepo(root).errors.join("\n")
  doAssert ("tools/wasm/shapeshifter_wasm.nim: {.exportc.} proc `ss_extra` " &
    "has no prototype in include/shapeshifter_abi.h") in missingProto,
    missingProto
  writeFile(wasmPath, wasmBase)

  writeFile(headerPath, header.replace("#endif", "int32_t ss_stale(void);\n#endif"))
  let staleProto = auditRepo(root).errors.join("\n")
  doAssert ("include/shapeshifter_abi.h: stale prototype `ss_stale` " &
    "(no {.exportc.} proc in tools/wasm/shapeshifter_wasm.nim)") in staleProto,
    staleProto
  writeFile(headerPath, header.replace("#endif", "void NimUnknown(void);\n#endif"))
  let unknownHelper = auditRepo(root).errors.join("\n")
  doAssert ("include/shapeshifter_abi.h: stale prototype `NimUnknown` " &
    "(no {.exportc.} proc in tools/wasm/shapeshifter_wasm.nim)") in unknownHelper,
    unknownHelper
  writeFile(headerPath, header)

  writeFile(headerPath, header.replace("#define SS_EVENT_FLOATS 9",
    "#define SS_EVENT_FLOATS 10"))
  let badDefine = auditRepo(root).errors.join("\n")
  doAssert ("include/shapeshifter_abi.h: SS_EVENT_FLOATS = 10, expected 9 " &
    "(tools/wasm/wasm_serialize.nim SsEventFloats)") in badDefine, badDefine
  writeFile(headerPath, header)

  writeFile(headerPath, header.replace("SS_KEY_REDO = 2", "SS_KEY_REDO = 3"))
  let badEnum = auditRepo(root).errors.join("\n")
  doAssert ("include/shapeshifter_abi.h: SS_KEY_REDO = 3, expected 2 " &
    "(src/contracts/events.nim KeyAction)") in badEnum, badEnum
  writeFile(headerPath, header)

  let hostBase = readFile(hostPath)
  writeFile(hostPath, hostBase.replace("version: 2", "version: 3"))
  let badHost = auditRepo(root).errors.join("\n")
  doAssert ("tools/wasm/host/host.js: ABI.version = 3, expected 2 " &
    "(tools/wasm/shapeshifter_wasm.nim SsAbiVersion)") in badHost, badHost
  writeFile(hostPath, hostBase)
  let finalClean = auditRepo(root)
  doAssert finalClean.errors.len == 0,
    "Expected ABI guard fixture to return clean: " & finalClean.errors.join("; ")
