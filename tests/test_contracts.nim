## Phase 0 unit tests: pure contract verification + static audit negative/positive fixtures.

import std/[os, strutils, tables, times]
import contracts/[animation_types, geometry, layout_types, os_types, reactive_types, scene_types, style, nodes, events, draw_cmd, i18n_types, target_types]
import audit/audit
import ./test_package_umbrella

proc testFixedWidthNumerics() =
  doAssert sizeof(float32) == 4
  doAssert sizeof(int32) == 4
  doAssert sizeof(uint8) == 1
  doAssert sizeof(uint32) == 4
  doAssert sizeof(bool) == 1
  doAssert IrSchemaVersion == "1.0.0"
  doAssert DrawCmdSchemaVersion == "1.0.0"
  doAssert I18nSchemaVersion == "1.0.0"
  doAssert CaretBlinkPeriod == 0.53'f32
  doAssert NoRow == -1'i32
  doAssert DrawCmdSchemaVersionV2 == "2.0.0"
  doAssert abs(BezierEase.x1 - 0.25'f32) < 0.001'f32 and abs(BezierEase.y1 - 0.1'f32) < 0.001'f32
  doAssert abs(BezierEaseOut.x1 - 0.0'f32) < 0.001'f32 and abs(BezierEaseOut.y2 - 1.0'f32) < 0.001'f32

proc testNamedConstructionAndVariants() =
  let r = Rect(x: 10.0'f32, y: 20.0'f32, w: 120.0'f32, h: 36.0'f32)
  let c = Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  let ins = EdgeInsets(top: 0.0'f32, right: 12.0'f32, bottom: 0.0'f32, left: 12.0'f32)
  let anc = AnchorSpec(ax: 0.0'f32, ay: 0.0'f32, aw: 1.0'f32, ah: 0.0'f32,
                       minW: 96.0'f32, minH: 34.0'f32)
  let st = VisualStyle(
    bgColor: c, borderColor: c, textColor: c, selectionColor: c,
    borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: 14.0'f32,
    lineHeight: 20.0'f32, fontWeight: 500'i32, opacity: 1.0'f32,
    padding: ins, textAlign: taCenter
  )
  let vp = ViewportSpec(
    rowHeight: 36.0'f32, rowPaddingX: 12.0'f32,
    rowHoverColor: c, rowSelectedColor: c, scrollbarThumbColor: c
  )
  let vl = VirtualListState(
    itemCount: 100'i32, scrollY: 0.0'f32,
    selectedIndex: NoRow, hoveredIndex: NoRow
  )
  let node = InteractiveNode(
    id: "btnSave", kind: nkButton, zOrder: 0'i32, parentClipId: "",
    baseRect: r, anchor: anc, styleNormal: st, styleHover: st,
    styleActive: st, styleFocus: st, text: "Save", i18nKey: "nav.save",
    placeholder: "", placeholderI18nKey: "", placeholderColor: c,
    overflowPolicy: opEllipsis, minFontSize: 10.0'f32, textVAlign: tvCenter,
    cursor: ckPointer, disabled: false, visible: true, viewport: vp,
    rect: r, displayText: "Save", displayPlaceholder: "",
    caretRuneIdx: 0'i32, selectionAnchor: 0'i32, scrollOffsetX: 0.0'f32,
    list: vl
  )
  let screen = ScreenIR(
    schemaVersion: IrSchemaVersion, screenId: "main", title: "App",
    titleI18nKey: "app.title", direction: ldLtr, backgroundColor: c,
    fontFamily: "Inter", refW1: 1000.0'f32, refH1: 700.0'f32,
    refW2: 1200.0'f32, refH2: 800.0'f32, minWindowW: 640.0'f32,
    minWindowH: 480.0'f32, nodes: @[node]
  )
  doAssert screen.nodes.len == 1
  doAssert screen.nodes[0].id == "btnSave"

  let ev = UiEvent(kind: evListSelect, targetId: "itemList", rowIndex: 3'i32)
  let kev = TextInputEvent(textInput: "ação", keyAction: kaNone,
                           shiftDown: false, ctrlDown: false)
  let inp = UiInputState(
    mouseX: 15.0'f32, mouseY: 25.0'f32, wheelDeltaY: 0.0'f32,
    mouseDown: false, mouseJustPressed: false, mouseJustReleased: false,
    hoveredId: "btnSave", activeId: "", focusedId: "",
    caretBlinkTimer: 0.0'f32, caretVisible: false
  )
  doAssert ev.rowIndex == 3'i32
  doAssert kev.textInput == "ação"
  doAssert inp.hoveredId == "btnSave"

  let cmds = [
    DrawCmd(kind: cmdRect, rect: r, fillColor: c, borderColor: c,
            borderWidth: 1.0'f32, radius: 4.0'f32),
    DrawCmd(kind: cmdText, x: 10.0'f32, y: 20.0'f32, lineHeight: 20.0'f32,
            text: "ação", fontSize: 14.0'f32, fontWeight: 400'i32, color: c),
    DrawCmd(kind: cmdClipPush, clipRect: r),
    DrawCmd(kind: cmdClipPop)
  ]
  doAssert cmds.len == 4

  var msgTable = initTable[string, Message]()
  msgTable["save"] = Message(kind: mkText, text: "Salvar")
  msgTable["items"] = Message(kind: mkPlural, zero: "0", one: "1",
                              other: "{count}", hasZero: true, hasOne: true)
  let cat = LocaleCatalog(
    schemaVersion: I18nSchemaVersion, locale: "pt-BR",
    displayName: "Português", direction: ldLtr, messages: msgTable
  )
  var clipBuf = ""
  let clip = ClipboardOps(
    getText: proc (): string = clipBuf,
    setText: proc (t: string) = clipBuf = t
  )
  let measurer: TextMeasurer = proc (text: string; fontSize: float32;
                                     fontWeight: int32): float32 =
    discard fontWeight
    float32(text.len) * fontSize * 0.5'f32
  clip.setText("coração")
  doAssert clip.getText() == "coração"
  doAssert measurer("abc", 16.0'f32, 400'i32) == 24.0'f32
  doAssert cat.messages.len == 2

proc testExhaustiveEnums() =
  var seen = 0
  for v in TextAlign:
    case v
    of taLeft, taCenter, taRight: inc seen
  for v in TextVAlign:
    case v
    of tvTop, tvCenter: inc seen
  for v in OverflowPolicy:
    case v
    of opEllipsis, opClip, opShrinkToFit: inc seen
  for v in CursorKind:
    case v
    of ckDefault, ckPointer, ckText: inc seen
  for v in NodeKind:
    case v
    of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText,
       nkTable, nkCheckbox, nkRadio, nkSelect, nkSlider: inc seen
  for v in LayoutDirection:
    case v
    of ldLtr, ldRtl: inc seen
  for v in UiEventKind:
    case v
    of evClick, evMouseEnter, evMouseLeave, evFocus, evBlur, evChange, evSubmit,
       evListSelect, evOverlayOpen, evOverlayClose, evLinkClick:
      inc seen
  for v in KeyAction:
    case v
    of kaNone, kaBackspace, kaDelete, kaLeft, kaRight, kaUp, kaDown, kaHome, kaEnd,
       kaEnter, kaTab, kaEscape, kaCopy, kaCut, kaPaste, kaSelectAll, kaUndo, kaRedo:
      inc seen
  for v in TransitionProperty:
    case v
    of tpAll, tpBackgroundColor, tpBorderColor, tpColor,
       tpOpacity, tpTransform, tpBorderRadius, tpBoxShadow: inc seen
  for v in AnimationDirection:
    case v
    of adNormal, adReverse, adAlternate, adAlternateReverse: inc seen
  for v in AnimationFillMode:
    case v
    of afNone, afForwards, afBackwards, afBoth: inc seen
  for v in OverlayKind:
    case v
    of okNone, okModal, okDrawer, okPopover, okTooltip: inc seen
  for v in GradientKind:
    case v
    of gkNone, gkLinear, gkRadial: inc seen
  for v in DrawCmdKind:
    case v
    of cmdRect, cmdText, cmdClipPush, cmdClipPop,
       cmdShadow, cmdGradient, cmdImage, cmdPath: inc seen
  for v in MessageKind:
    case v
    of mkText, mkPlural: inc seen
  for v in TargetLang:
    case v
    of tlNim, tlRust, tlPy, tlGo, tlOdin, tlZig, tlC: inc seen
  for v in LayoutMode:
    case v
    of lmNone, lmFlex, lmGrid: inc seen
  for v in FlexDirection:
    case v
    of fdRow, fdRowReverse, fdColumn, fdColumnReverse: inc seen
  for v in FlexWrap:
    case v
    of fwNowrap, fwWrap: inc seen
  for v in JustifyContent:
    case v
    of jcFlexStart, jcFlexEnd, jcCenter, jcSpaceBetween, jcSpaceAround, jcSpaceEvenly: inc seen
  for v in AlignItems:
    case v
    of aiStretch, aiFlexStart, aiFlexEnd, aiCenter: inc seen
  for v in GridTrackKind:
    case v
    of gtkPx, gtkFr, gtkAuto, gtkPercent: inc seen
  for v in A11yRole:
    case v
    of arWindow, arGroup, arButton, arTextBox, arList, arListItem, arDialog, arLink, arHeading: inc seen
  for v in FileDialogKind:
    case v
    of fdOpenFile, fdOpenMultiple, fdSaveFile, fdSelectFolder: inc seen
  for v in MenuItemKind:
    case v
    of mkAction, mkSeparator, mkCheckbox, mkSubmenu: inc seen
  for v in BindTarget:
    case v
    of btText, btValue, btVisible, btDisabled: inc seen
  for v in DockZone:
    case v
    of dzNone, dzLeft, dzRight, dzTop, dzBottom, dzCenter, dzFloating: inc seen
  for v in Blend2DMode:
    case v
    of bmNormal, bmAdditive, bmMultiply: inc seen
  for v in Sprite2DKind:
    case v
    of s2Container, s2Rect, s2Circle, s2Image, s2Polygon, s2LineStrip: inc seen
  for v in Geometry3DKind:
    case v
    of g3Box, g3Sphere, g3Plane, g3Cylinder, g3Cone, g3Torus, g3Icosphere, g3Helix, g3CustomMesh: inc seen
  doAssert seen == 3 + 2 + 3 + 3 + 11 + 2 + 11 + 18 + 8 + 4 + 4 + 5 + 3 + 8 + 2 + 7 + 3 + 4 + 2 + 6 + 4 + 4 + 9 + 4 + 4 + 4 + 7 + 3 + 6 + 9

proc testAuditGateWithFixtures() =
  let stamp = int64(epochTime() * 1000.0)
  let tmpRoot = getTempDir() / ("shapeshifter_audit_test_" & $getCurrentProcessId() & "_" & $stamp)
  createDir(tmpRoot / "src" / "contracts")
  createDir(tmpRoot / "src" / "core")
  createDir(tmpRoot / "src" / "backends")
  defer:
    if dirExists(tmpRoot):
      removeDir(tmpRoot)

  # 1. Valid minimal fixture (including justified pragma in src/backends/)
  writeFile(tmpRoot / "nim.cfg", "--warnings:on\n")
  writeFile(tmpRoot / "src" / "contracts" / "ok.nim", "import std/tables\ntype X* = Table[string, int]\n")
  writeFile(
    tmpRoot / "src" / "backends" / "ok_gl.nim",
    "# Silence C header warning from vendor/stb_truetype.h\n{.push warning[User]: off.}\n{.pop.}\n"
  )
  let cleanRep = auditRepo(tmpRoot)
  doAssert cleanRep.errors.len == 0, "Expected clean fixture to pass, got: " & cleanRep.errors.join("; ")

  # 2. Inject violations across all 8 audit rules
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

  # 3. Anti-drift rules (Phase 15.3): docs/13 widget kinds, README conformance
  #    fraction, and test_conformance main() call count vs spec/conformance/*.json.
  let driftRoot = tmpRoot & "_drift"
  createDir(driftRoot / "docs")
  createDir(driftRoot / "spec" / "conformance")
  createDir(driftRoot / "tests")
  defer:
    if dirExists(driftRoot):
      removeDir(driftRoot)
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
    "wkTable wkTextArea wkRichText wkRadio wkSelect wkSlider wkWrap\n")
  writeFile(driftRoot / "README.md", "| `nimble conformance` | **1/1** suites |\n")
  writeFile(driftRoot / "tests" / "test_conformance.nim",
    "proc main() =\n  runFooSuite()\n")
  let driftClean = auditRepo(driftRoot)
  doAssert driftClean.errors.len == 0, "Expected drift-clean fixture to pass: " & driftClean.errors.join("; ")

  # 4. Audit-bypass regressions (Phase 20 hardening): relative imports,
  #    no-space pragma, wk token boundary, comment suite-count, cli imports.
  createDir(driftRoot / "src" / "core")
  createDir(driftRoot / "src" / "backends")
  createDir(driftRoot / "src" / "cli")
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

proc runContractTests*() =
  testFixedWidthNumerics()
  testNamedConstructionAndVariants()
  testExhaustiveEnums()
  testAuditGateWithFixtures()
  runPackageUmbrellaTests()
  echo "test_contracts.nim passed (all contract & audit tests green)."

when isMainModule:
  runContractTests()
