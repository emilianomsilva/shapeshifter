## Event assertion helpers for conformance vector extensions.

import std/json
import contracts/events

proc parseEventKind*(s: string): UiEventKind =
  case s
  of "click": evClick
  of "mouseEnter": evMouseEnter
  of "mouseLeave": evMouseLeave
  of "focus": evFocus
  of "blur": evBlur
  of "change": evChange
  of "submit": evSubmit
  of "listSelect": evListSelect
  of "overlayOpen": evOverlayOpen
  of "overlayClose": evOverlayClose
  of "linkClick": evLinkClick
  of "tap": evTap
  of "doubleTap": evDoubleTap
  of "longPress": evLongPress
  of "panStart": evPanStart
  of "panUpdate": evPanUpdate
  of "panEnd": evPanEnd
  of "scaleUpdate": evScaleUpdate
  of "pointerMove": evPointerMove
  of "pointerCancel": evPointerCancel
  else: raise newException(ValueError, "Unknown event kind: " & s)

proc parseKeyAction*(s: string): KeyAction =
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

proc eventKindName*(k: UiEventKind): string =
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

proc assertUiEvents*(got: openArray[UiEvent]; exp: JsonNode; ctx: string) =
  doAssert got.len == exp.len, ctx & " event count: got " & $got.len & " exp " & $exp.len
  for i in 0 ..< got.len:
    let e = exp[i]
    if e.hasKey("kind"):
      doAssert eventKindName(got[i].kind) == e["kind"].getStr(), ctx & " event[" & $i & "] kind"
    if e.hasKey("targetId"):
      doAssert got[i].targetId == e["targetId"].getStr(), ctx & " event[" & $i & "] targetId"
    if e.hasKey("rowIndex"):
      doAssert got[i].rowIndex == int32(e["rowIndex"].getInt()), ctx & " event[" & $i & "] rowIndex"
