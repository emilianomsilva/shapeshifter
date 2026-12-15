## Shared motion/event conformance helpers for tests/conformance_vectors_motion.nim.

import std/[json]
import contracts/[events, layout_ext_types, nodes]
import core/[gesture_arena, interaction]
import widgets/widgets
import ./conformance_vectors_common
import ./conformance_vectors_events

proc parsePhys*(s: string): ScrollPhysics =
  case s
  of "spClamping": spClamping
  of "spBouncing": spBouncing
  of "spNeverScroll": spNeverScroll
  else: raise newException(ValueError, "Unknown physics: " & s)

proc buildAoTree*(opacity, duration: float32): Widget =
  column(id = "aoRoot", crossAlign = caaStart, children = @[
    animatedOpacity(id = "ao",
      child = sizedBox(w = 50.0'f32, h = 20.0'f32, id = "aoBox",
                       child = text(id = "aoTxt", text = "AO")),
      opacity = opacity, duration = duration)])

proc nodeOpacity*(nodes: seq[InteractiveNode]; id: string): float32 =
  let idx = findNodeIndex(nodes, id)
  doAssert idx >= 0, "missing node " & id
  nodes[idx].styleNormal.opacity


proc assertGestureEvents*(got: openArray[UiEvent]; exp: JsonNode; ctx: string) =
  doAssert got.len == exp.len, ctx & " gesture event count"
  for i in 0 ..< got.len:
    let e = exp[i]
    doAssert eventKindName(got[i].kind) == e["kind"].getStr(), ctx & " kind"
    doAssert got[i].targetId == e["targetId"].getStr(), ctx & " target"
    if e.hasKey("deltaX"): doAssert near(got[i].deltaX, jF(e["deltaX"])), ctx & " deltaX"
    if e.hasKey("deltaY"): doAssert near(got[i].deltaY, jF(e["deltaY"])), ctx & " deltaY"
    if e.hasKey("scaleFactor"):
      doAssert near(got[i].scaleFactor, jF(e["scaleFactor"])), ctx & " scale"
    if e.hasKey("px"): doAssert near(got[i].px, jF(e["px"])), ctx & " px"
    if e.hasKey("py"): doAssert near(got[i].py, jF(e["py"])), ctx & " py"

type
  ArenaLog* = ref object
    accepted*: seq[string]
    rejected*: seq[string]

proc makeArenaMember*(id: string; log: ArenaLog): GestureArenaMember =
  let memberId = id
  result = GestureArenaMember(
    id: memberId,
    onAccept: proc (pointerId: int32) {.closure.} =
      (discard pointerId; log.accepted.add(memberId)),
    onReject: proc (pointerId: int32) {.closure.} =
      (discard pointerId; log.rejected.add(memberId)))

type
  DispatchCalls* = ref object
    taps*: int
    gestures*: int

