## Shared assertion/parsing helpers for tests/test_conformance.nim.
## Pure, deterministic helpers: no OS/GPU/display dependencies.

import std/json
import contracts/[events, geometry]

const
  FloatTol = 0.01'f32

proc nearF32*(a, b: float32; tol = FloatTol): bool {.inline.} =
  abs(a - b) <= tol

proc jF32*(n: JsonNode): float32 {.inline.} =
  if n.kind == JInt: float32(n.getBiggestInt()) else: float32(n.getFloat())

proc jRect*(n: JsonNode): Rect =
  Rect(x: jF32(n["x"]), y: jF32(n["y"]), w: jF32(n["w"]), h: jF32(n["h"]))

proc jColor*(n: JsonNode): Color =
  Color(r: uint8(n["r"].getInt()), g: uint8(n["g"].getInt()),
        b: uint8(n["b"].getInt()), a: uint8(n["a"].getInt()))

proc assertRectNear*(got, exp: Rect; ctx: string) =
  doAssert nearF32(got.x, exp.x), ctx & " x: got " & $got.x & " exp " & $exp.x
  doAssert nearF32(got.y, exp.y), ctx & " y: got " & $got.y & " exp " & $exp.y
  doAssert nearF32(got.w, exp.w), ctx & " w: got " & $got.w & " exp " & $exp.w
  doAssert nearF32(got.h, exp.h), ctx & " h: got " & $got.h & " exp " & $exp.h

proc eventKindStr*(k: UiEventKind): string =
  case k
  of evClick: "click"
  of evMouseEnter: "mouseEnter"
  of evMouseLeave: "mouseLeave"
  of evFocus: "focus"
  of evBlur: "blur"
  of evChange: "change"
  of evSubmit: "submit"
  of evListSelect: "listSelect"
  of evOverlayOpen: "overlayOpen"
  of evOverlayClose: "overlayClose"
  of evLinkClick: "linkClick"
  of evTap: "tap"
  of evDoubleTap: "doubleTap"
  of evLongPress: "longPress"
  of evPanStart: "panStart"
  of evPanUpdate: "panUpdate"
  of evPanEnd: "panEnd"
  of evScaleUpdate: "scaleUpdate"
  of evPointerMove: "pointerMove"
  of evPointerCancel: "pointerCancel"

proc assertEventsMatch*(got: openArray[UiEvent]; expArr: JsonNode; ctx: string) =
  doAssert got.len == expArr.len, ctx & " event count mismatch: got " & $got.len & " exp " & $expArr.len
  for i in 0 ..< got.len:
    let e = expArr[i]
    doAssert eventKindStr(got[i].kind) == e["kind"].getStr(), ctx & " kind mismatch"
    doAssert got[i].targetId == e["targetId"].getStr(), ctx & " targetId mismatch"
    doAssert got[i].rowIndex == int32(e["rowIndex"].getInt()), ctx & " rowIndex mismatch"

proc parseAction*(s: string): KeyAction =
  case s
  of "none": kaNone
  of "backspace": kaBackspace
  of "delete": kaDelete
  of "left": kaLeft
  of "right": kaRight
  of "up": kaUp
  of "down": kaDown
  of "home": kaHome
  of "end": kaEnd
  of "enter": kaEnter
  of "tab": kaTab
  of "escape": kaEscape
  of "copy": kaCopy
  of "cut": kaCut
  of "paste": kaPaste
  of "selectAll": kaSelectAll
  of "undo": kaUndo
  of "redo": kaRedo
  else: raise newException(ValueError, "Unknown keyAction: " & s)
