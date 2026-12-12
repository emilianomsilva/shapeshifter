## Downstream-package umbrella smoke (Phase A): `import shapeshifter` must
## expose contracts + core engine entry points + widgets barrel with no
## backends/extractor imports, and drive a widget tree + a baked screen
## headlessly. Run as part of the contracts suite (no extra suite count).

import std/[tables, unicode]
import shapeshifter

const MainScreenJson = staticRead("./fixtures/main.ssir.json")

proc umbrellaMeasurer(text: string; fontSize: float32; fontWeight: int32): float32 =
  discard fontWeight
  result = float32(text.runeLen) * (fontSize * 0.5'f32)

proc testUmbrellaWidgetTree() =
  let root = row(id = "r1", children = @[button(id = "b1", text = "Ação")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 400.0'f32, 120.0'f32, retained, nodes, input, evs, umbrellaMeasurer)
  doAssert nodes.len > 0, "umbrella widget tree produced no nodes"

proc testUmbrellaBakedScreen() =
  var screen = parseScreenIr(MainScreenJson)
  var input = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), umbrellaMeasurer, cmds)
  doAssert cmds.len > 0, "umbrella baked screen produced no draw commands"

proc runPackageUmbrellaTests*() =
  testUmbrellaWidgetTree()
  testUmbrellaBakedScreen()
  echo "test_package_umbrella passed (import shapeshifter headless smoke)."

when isMainModule:
  runPackageUmbrellaTests()
