## Universal conformance sub-runner for Phase 12 (Reactive State, Class Deltas,
## Split-Docking Multi-Window, and Built-In Inspector). Zero OS/GPU dependencies.

import std/[json]
import contracts/[draw_cmd, geometry, nodes, reactive_types]
import core/[class_deltas, inspector, ir_loader, reactive, split_dock]

proc jF(n: JsonNode): float32 {.inline.} =
  if n.kind == JInt: float32(n.getBiggestInt()) else: float32(n.getFloat())

proc near(a, b: float32): bool {.inline.} = abs(a - b) <= 0.05'f32

proc findNode(s: ScreenIR; id: string): InteractiveNode =
  for n in s.nodes:
    if n.id == id: return n
  doAssert false, "missing node: " & id

proc runPhase12ReactiveV2Suite*() =
  let suite = parseJson(readFile("spec/conformance/test_phase12_reactive_v2.json"))
  var scr = parseScreenIrJson(suite["screen"])

  # 1. ReactiveStore data-binding sync
  var store = initReactiveStore()
  store.setReactiveText("ticker.price", "$64,210.50")
  let syncRes = syncBindings(scr, store)
  doAssert syncRes.changed
  doAssert scr.findNode("tickerPrice").text == "$64,210.50"
  doAssert scr.findNode("tickerPrice").displayText == "$64,210.50"

  # 2. Compiled CSS class deltas without runtime CSS parser
  doAssert scr.nodes[0].addClass("bullish")
  doAssert scr.nodes[0].styleNormal.bgColor.r == 6'u8
  doAssert scr.nodes[0].styleNormal.textColor.g == 231'u8
  doAssert scr.nodes[0].removeClass("bullish")
  doAssert scr.nodes[0].addClass("bearish")
  doAssert scr.nodes[0].styleNormal.bgColor.r == 127'u8

  # 3. Split-docking workspace + detach secondary window reflow
  var dock = initDockWorkspace(scr, 12.0'f32)
  let ws = suite["workspaceRect"]
  let bounds = Rect(x: jF(ws["x"]), y: jF(ws["y"]), w: jF(ws["w"]), h: jF(ws["h"]))
  resolveSplitDockLayout(scr, dock, bounds)
  let expD = suite["expectedDocked"]
  doAssert near(scr.findNode("leftPane").rect.w, jF(expD["leftW"]))
  doAssert near(scr.findNode("centerPane").rect.x, jF(expD["centerX"]))
  doAssert near(scr.findNode("centerPane").rect.w, jF(expD["centerW"]))
  doAssert near(scr.findNode("rightPane").rect.w, jF(expD["rightW"]))
  doAssert dock.activeWindowCount() == 1'i32

  doAssert dock.detachDockPane("rightPane")
  resolveSplitDockLayout(scr, dock, bounds)
  let expAfter = suite["expectedAfterDetachRight"]
  doAssert dock.activeWindowCount() == 2'i32
  doAssert not scr.findNode("rightPane").visible
  doAssert near(scr.findNode("centerPane").rect.x, jF(expAfter["centerX"]))
  doAssert near(scr.findNode("centerPane").rect.w, jF(expAfter["centerW"]))

  doAssert dock.redockPane("rightPane")
  resolveSplitDockLayout(scr, dock, bounds)
  doAssert scr.findNode("rightPane").visible
  doAssert near(scr.findNode("centerPane").rect.w, jF(expD["centerW"]))

  # 4. Inspector HUD DrawCmd emission
  var cmds: seq[DrawCmd] = @[]
  emitInspectorOverlay(scr, InspectorMetrics(
    hoveredId: "tickerPrice", focusedId: "", nodeCount: int32(scr.nodes.len),
    drawCmdCount: 12'i32, frameTimeMs: 1.5'f32, windowW: 1000.0'f32, windowH: 700.0'f32,
    activeWindowCount: 1'i32, fpsEstimate: 60'i32, enabled: true
  ), cmds)
  doAssert cmds.len == 5 # exact: inspector HUD emission (panel+2 texts+clip pair)
  echo "  phase12_reactive_v2 passed"
