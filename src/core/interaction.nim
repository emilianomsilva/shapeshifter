## Pure reverse Z-order hit-testing, pointer state machine, and style priority.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 1.

import std/unicode
import contracts/[events, geometry, nodes, style]
import ./class_deltas

func rectContains*(r: Rect; px, py: float32): bool {.inline.} =
  ## Inclusive point-in-rectangle hit test in logical CSS pixels.
  px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)

func findNodeIndex*(nodes: openArray[InteractiveNode]; id: string): int =
  for i in 0 .. nodes.high:
    if nodes[i].id == id:
      return i
  result = -1

func isInsideClipChain(nodes: openArray[InteractiveNode]; nodeIdx: int;
                       px, py: float32): bool =
  var cid = nodes[nodeIdx].parentClipId
  var steps = 0
  while cid.len > 0 and steps <= nodes.len:
    let ancIdx = findNodeIndex(nodes, cid)
    if ancIdx < 0:
      return false
    if not nodes[ancIdx].visible or not rectContains(nodes[ancIdx].rect, px, py):
      return false
    cid = nodes[ancIdx].parentClipId
    inc steps
  result = cid.len == 0

func isAncestorTreeVisible*(nodes: openArray[InteractiveNode]; nodeIdx: int): bool =
  ## Returns true only if node and every parentId ancestor are visible.
  if nodeIdx < 0 or nodeIdx > nodes.high or not nodes[nodeIdx].visible:
    return false
  var pid = nodes[nodeIdx].parentId
  var steps = 0
  while pid.len > 0 and steps <= nodes.len:
    let pIdx = findNodeIndex(nodes, pid)
    if pIdx < 0 or not nodes[pIdx].visible:
      return false
    pid = nodes[pIdx].parentId
    inc steps
  result = true

func hitTest*(nodes: openArray[InteractiveNode]; px, py: float32): string =
  ## Reverse painter's-order hit-testing skipping panels, disabled, hidden,
  ## and ancestor-clipped nodes.
  for i in countdown(nodes.high, 0):
    if nodes[i].kind == nkPanel or nodes[i].disabled or not isAncestorTreeVisible(nodes, i):
      continue
    if nodes[i].kind == nkRichText:
      var hasHref = false
      for sp in nodes[i].spans:
        if sp.href.len > 0: hasHref = true; break
      if not hasHref: continue
    if rectContains(nodes[i].rect, px, py) and isInsideClipChain(nodes, i, px, py):
      return nodes[i].id
  result = ""

func updateInteraction*(nodes: openArray[InteractiveNode];
                        state: var UiInputState;
                        events: var seq[UiEvent]) =
  ## Advances hover/active/focus state machine and appends UiEvents to events.
  var hitId = hitTest(nodes, state.mouseX, state.mouseY)
  if state.mouseDown and state.activeId.len > 0 and hitId != state.activeId:
    hitId = ""

  if hitId != state.hoveredId:
    if state.hoveredId.len > 0:
      events.add(UiEvent(kind: evMouseLeave, targetId: state.hoveredId, rowIndex: NoRow))
    if hitId.len > 0:
      events.add(UiEvent(kind: evMouseEnter, targetId: hitId, rowIndex: NoRow))
    state.hoveredId = hitId

  if state.mouseJustPressed:
    state.activeId = hitId
    state.focusVisible = false ## pointer focus: no :focus-visible ring until Tab
    if hitId != state.focusedId:
      if state.focusedId.len > 0:
        events.add(UiEvent(kind: evBlur, targetId: state.focusedId, rowIndex: NoRow))
      state.focusedId = hitId
      if hitId.len > 0:
        events.add(UiEvent(kind: evFocus, targetId: hitId, rowIndex: NoRow))
    state.caretBlinkTimer = 0.0'f32
    state.caretVisible = true

  if state.mouseJustReleased:
    if state.activeId.len > 0 and state.activeId == hitId:
      events.add(UiEvent(kind: evClick, targetId: state.activeId, rowIndex: NoRow))
    state.activeId = ""

func updateInteraction*(nodes: openArray[InteractiveNode];
                        state: var UiInputState): seq[UiEvent] =
  result = @[]
  updateInteraction(nodes, state, result)

func hasUsableStyle(s: VisualStyle; normal: VisualStyle): bool {.inline.} =
  ## A styleFocus slot counts as author-provided only when it carries visible
  ## paint (non-zero font) and differs from styleNormal; zero-value focus slots
  ## on hand-built nodes must not blank out a focused control (AUDIT bug #5).
  s.fontSize > 0.0'f32 and (s.bgColor != normal.bgColor or
    s.borderColor != normal.borderColor or s.textColor != normal.textColor or
    s.borderWidth != normal.borderWidth or s.radius != normal.radius or
    s.outlineWidth != normal.outlineWidth or s.outlineColor != normal.outlineColor)

func resolveStyle*(node: InteractiveNode; state: UiInputState): VisualStyle =
  ## Resolves the active VisualStyle following CSS state priority.
  ## Focus (AUDIT #5): styleFocus now applies to buttons/form controls and
  ## viewport/table/document too — for keyboard focus (`focusVisible`) always,
  ## and for pointer focus when the author supplied a distinct focus style and
  ## the control is a text-bearing input whose caret needs it. `:focus-visible`
  ## semantics: mouse click alone does not paint the ring (Tier 2 §5.1).
  case node.kind
  of nkPanel, nkRichText, nkProgress, nkIcon:
    result = node.styleNormal
  of nkViewport, nkTable, nkDocument:
    if not node.disabled and state.focusedId == node.id and
       state.focusVisible and hasUsableStyle(node.styleFocus, node.styleNormal):
      result = node.styleFocus
    else:
      result = node.styleNormal
  of nkButton, nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch:
    if node.disabled:
      result = node.styleNormal
    elif state.activeId == node.id and state.hoveredId == node.id:
      result = node.styleActive
    elif state.focusedId == node.id and state.focusVisible and
         hasUsableStyle(node.styleFocus, node.styleNormal):
      result = node.styleFocus
    elif state.hoveredId == node.id or state.activeId == node.id:
      result = node.styleHover
    else:
      result = node.styleNormal
    if node.activeClasses.len > 0 and node.classDeltas.len > 0:
      applyActiveDeltasToStyle(result, node)
      if state.hoveredId == node.id:
        result.borderColor = Color(
          r: uint8(min(255, int(result.borderColor.r) + 32)),
          g: uint8(min(255, int(result.borderColor.g) + 32)),
          b: uint8(min(255, int(result.borderColor.b) + 32)),
          a: result.borderColor.a
        )
  of nkTextInput, nkTextArea:
    if node.disabled:
      result = node.styleNormal
    elif state.focusedId == node.id:
      result = node.styleFocus
    elif state.hoveredId == node.id:
      result = node.styleHover
    else:
      result = node.styleNormal

func isFocusableNode*(n: InteractiveNode): bool {.inline.} =
  n.visible and not n.disabled and
    n.kind in {nkTextInput, nkTextArea, nkButton, nkCheckbox, nkRadio, nkSelect, nkSlider, nkViewport, nkSwitch, nkDocument}

proc stepFocusNavigation*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                          keyEv: TextInputEvent; events: var seq[UiEvent]): bool =
  ## Cycles keyboard Tab/Shift+Tab across all focusable widgets & triggers focused button/checkbox via Enter/Space.
  if keyEv.keyAction == kaTab:
    var fList: seq[int] = @[]
    var curPos = -1
    for i in 0 .. nodes.high:
      if isFocusableNode(nodes[i]) and isAncestorTreeVisible(nodes, i):
        if nodes[i].id == state.focusedId: curPos = fList.len
        fList.add(i)
    if fList.len == 0: return false
    let nextPos =
      if curPos < 0: (if keyEv.shiftDown: fList.high else: 0)
      elif keyEv.shiftDown: (curPos + fList.len - 1) mod fList.len
      else: (curPos + 1) mod fList.len
    let nextIdx = fList[nextPos]
    let nextId = nodes[nextIdx].id
    if nextId != state.focusedId:
      if state.focusedId.len > 0: events.add(UiEvent(kind: evBlur, targetId: state.focusedId, rowIndex: NoRow))
      state.focusedId = nextId
      state.focusVisible = true ## Tab navigation: show :focus-visible ring
      let rLen = int32(nodes[nextIdx].text.runeLen)
      nodes[nextIdx].caretRuneIdx = rLen; nodes[nextIdx].selectionAnchor = rLen
      events.add(UiEvent(kind: evFocus, targetId: nextId, rowIndex: NoRow))
    return true
  if state.focusedId.len > 0 and (keyEv.keyAction == kaEnter or keyEv.textInput == " "):
    let idx = findNodeIndex(nodes, state.focusedId)
    if idx >= 0 and isFocusableNode(nodes[idx]) and nodes[idx].kind in {nkButton, nkCheckbox, nkRadio, nkSwitch}:
      events.add(UiEvent(kind: evClick, targetId: nodes[idx].id, rowIndex: NoRow))
      return true
  false
