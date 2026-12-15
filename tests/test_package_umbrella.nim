## Downstream-package umbrella smoke (Phase A): `import shapeshifter` must
## expose contracts + core engine entry points + widgets barrel with no
## backends/extractor imports, and drive a widget tree + a baked screen
## headlessly. Run as part of the contracts suite (no extra suite count).

import std/[tables, unicode]
import shapeshifter
import ./repo_root_helper

const MainScreenJson = staticRead("./fixtures/main.ssir.json")

proc umbrellaMeasurer(text: string; fontSize: float32; fontWeight: int32;
                      mono: bool): float32 =
  discard fontWeight
  discard mono
  result = float32(text.runeLen) * (fontSize * 0.5'f32)

proc testUmbrellaWidgetTree() =
  let root = row(id = "r1", children = @[button(id = "b1", text = "Ação")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 400.0'f32, 120.0'f32, retained, nodes, input, evs, umbrellaMeasurer)
  doAssert nodes.len == 2, "umbrella widget tree must produce row+button nodes"

proc testUmbrellaBakedScreen() =
  var screen = parseScreenIr(MainScreenJson)
  var input = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), umbrellaMeasurer, cmds)
  ## 25 = 24 prior cmds + the itemList viewport's style shadow (WF-04 shared emitter).
  doAssert cmds.len == 25, "umbrella baked screen must produce the pinned 25 DrawCmds"


proc testUmbrellaSurface() =
  ## One live symbol per umbrella-exported module (dropping a module from
  ## src/shapeshifter.nim must break this test, auditor E-L4).
  doAssert abs(BezierEase.x1 - 0.25'f32) < 0.001'f32        # animation_types
  doAssert DrawCmdSchemaVersionV2 == "2.0.0"                 # draw_cmd
  doAssert ord(lmFlex) == 1                                  # layout_types
  doAssert ord(spClamping) == 0                              # layout_ext_types
  doAssert ord(arButton) == 2                                # os_types (A11yRole)
  doAssert ord(btValue) == 1                                 # reactive_types (BindTarget)
  let v2 = Vec2(x: 1.0'f32, y: 2.0'f32)                       # scene_types
  doAssert v2.x == 1.0'f32
  doAssert ord(tlNim) == 0                                   # target_types
  let span = RichSpan(text: "héllo", bold: true)             # typography_types
  doAssert span.text.runeLen == 5
  discard TableSpec()                                        # contracts/widget_types
  discard VisualStyle()                                      # style
  let store = initI18nStore()                                # core/i18n
  doAssert store.activeLocale == "en-US"
  doAssert hitTest(newSeq[InteractiveNode](), 0.0'f32, 0.0'f32) == "" # core/interaction
  let field = InteractiveNode(kind: nkTextInput, text: "héllo",
                              caretRuneIdx: 2'i32, selectionAnchor: 0'i32) # core/text_input
  doAssert getSelectedText(field) == "hé"
  doAssert runeSlice("héllo", 0'i32, 2'i32) == "hé"          # core/text_utf8
  let metrics = computeVirtualListMetrics(                   # core/virtual_list
    Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32), 20.0'f32, 3'i32, 0.0'f32)
  doAssert metrics.lastIdx >= metrics.firstIdx
  doAssert sizeof(TextMeasurer) > 0                          # i18n_types

proc runPackageUmbrellaTests*() =
  ensureRepoRoot()
  testUmbrellaWidgetTree()
  testUmbrellaBakedScreen()
  testUmbrellaSurface()
  echo "test_package_umbrella passed (import shapeshifter headless smoke)."

when isMainModule:
  runPackageUmbrellaTests()
