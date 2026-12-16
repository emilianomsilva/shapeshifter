## Pure reverse Z-order hit-testing, pointer state machine, and style priority.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 1.

import std/[math, tables, unicode]
import contracts/[events, geometry, nodes, style]
import ./class_deltas

type
  NodeIndex* = object
    ## First-occurrence id -> index map matching `findNodeIndex` semantics,
    ## plus precomputed integer parent/clip links to avoid string hashes in
    ## per-frame ancestor walks.
    byId*: Table[string, int]
    parentIdx*: seq[int]
    clipIdx*: seq[int]

func rectContains*(r: Rect; px, py: float32): bool {.inline.} =
  ## Inclusive point-in-rectangle hit test in logical CSS pixels.
  px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)

proc populateNodeIndex*(index: var NodeIndex; nodes: openArray[InteractiveNode]) =
  ## Rebuilds an existing NodeIndex, reusing its table/seq storage across frames.
  index.byId.clear()
  for i in 0 .. nodes.high:
    let id = nodes[i].id
    if id notin index.byId:
      index.byId[id] = i
  if index.parentIdx.len != nodes.len: index.parentIdx.setLen(nodes.len)
  if index.clipIdx.len != nodes.len: index.clipIdx.setLen(nodes.len)
  for i in 0 .. nodes.high:
    index.parentIdx[i] = if nodes[i].parentId.len > 0:
      index.byId.getOrDefault(nodes[i].parentId, -1) else: -1
    index.clipIdx[i] = if nodes[i].parentClipId.len > 0:
      index.byId.getOrDefault(nodes[i].parentClipId, -1) else: -1

func buildNodeIndex*(nodes: openArray[InteractiveNode]): NodeIndex =
  result.byId = initTable[string, int](nodes.len)
  populateNodeIndex(result, nodes)

func findNodeIndex*(index: NodeIndex; id: string): int {.inline.} =
  if index.byId.len == 0: return -1
  result = index.byId.getOrDefault(id, -1)

func findNodeIndex*(nodes: openArray[InteractiveNode]; id: string): int =
  for i in 0 .. nodes.high:
    if nodes[i].id == id:
      return i
  result = -1

func parentNodeIndex*(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int): int {.inline.} =
  if idx < 0 or idx >= nodes.len: return -1
  if idx < index.parentIdx.len: return index.parentIdx[idx]
  if nodes[idx].parentId.len > 0: findNodeIndex(index, nodes[idx].parentId) else: -1

func clipNodeIndex*(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int): int {.inline.} =
  if idx < 0 or idx >= nodes.len: return -1
  if idx < index.clipIdx.len: return index.clipIdx[idx]
  if nodes[idx].parentClipId.len > 0: findNodeIndex(index, nodes[idx].parentClipId) else: -1

func isInsideClipChain(index: NodeIndex; nodes: openArray[InteractiveNode];
                       nodeIdx: int; px, py: float32): bool =
  var cIdx = clipNodeIndex(index, nodes, nodeIdx)
  if cIdx < 0 and nodes[nodeIdx].parentClipId.len > 0:
    return false
  var steps = 0
  while cIdx >= 0 and steps <= nodes.len:
    if not nodes[cIdx].visible or not rectContains(nodes[cIdx].rect, px, py):
      return false
    let nextIdx = clipNodeIndex(index, nodes, cIdx)
    if nextIdx < 0 and nodes[cIdx].parentClipId.len > 0:
      return false
    cIdx = nextIdx
    inc steps
  result = cIdx < 0

func isAncestorTreeVisible*(index: NodeIndex; nodes: openArray[InteractiveNode];
                            nodeIdx: int): bool =
  ## Indexed ancestor-visibility walk (deterministic, O(depth)).
  if nodeIdx < 0 or nodeIdx > nodes.high or not nodes[nodeIdx].visible:
    return false
  var pIdx = parentNodeIndex(index, nodes, nodeIdx)
  if pIdx < 0 and nodes[nodeIdx].parentId.len > 0:
    return false
  var steps = 0
  while pIdx >= 0 and steps <= nodes.len:
    if not nodes[pIdx].visible:
      return false
    let nextIdx = parentNodeIndex(index, nodes, pIdx)
    if nextIdx < 0 and nodes[pIdx].parentId.len > 0:
      return false
    pIdx = nextIdx
    inc steps
  result = pIdx < 0 or steps > nodes.len

func isAncestorTreeVisible*(nodes: openArray[InteractiveNode]; nodeIdx: int): bool =
  ## Returns true only if node and every parentId ancestor are visible.
  isAncestorTreeVisible(buildNodeIndex(nodes), nodes, nodeIdx)

func hitTest*(nodes: openArray[InteractiveNode]; px, py: float32): string =
  ## Reverse painter's-order hit-testing skipping panels, disabled, hidden,
  ## and ancestor-clipped nodes.
  let index = buildNodeIndex(nodes)
  for i in countdown(nodes.high, 0):
    if nodes[i].kind == nkPanel or nodes[i].disabled or
       not isAncestorTreeVisible(index, nodes, i):
      continue
    if nodes[i].kind == nkRichText:
      var hasHref = false
      for sp in nodes[i].spans:
        if sp.href.len > 0: hasHref = true; break
      if not hasHref: continue
    if rectContains(nodes[i].rect, px, py) and isInsideClipChain(index, nodes, i, px, py):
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
  of nkViewport, nkTable, nkDocument, nkTerminal:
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
  n.visible and not n.disabled and not n.skipFocus and
    n.kind in {nkTextInput, nkTextArea, nkButton, nkCheckbox, nkRadio, nkSelect, nkSlider, nkViewport, nkSwitch, nkDocument, nkTerminal}

proc sliderRatio*(node: InteractiveNode): float32 {.inline.} =
  let span = max(0.0001'f32, node.form.sliderMax - node.form.sliderMin)
  clamp((node.form.sliderValue - node.form.sliderMin) / span, 0.0'f32, 1.0'f32)

proc quantizeSliderValue*(node: var InteractiveNode; rawRatio: float32): bool =
  let r = clamp(rawRatio, 0.0'f32, 1.0'f32)
  let sMin = node.form.sliderMin
  let sMax = max(sMin + 0.0001'f32, node.form.sliderMax)
  var v = sMin + r * (sMax - sMin)
  if node.form.sliderStep > 0.0001'f32:
    v = sMin + round((v - sMin) / node.form.sliderStep) * node.form.sliderStep
  v = clamp(v, sMin, sMax)
  if abs(v - node.form.sliderValue) > 0.0001'f32:
    node.form.sliderValue = v
    return true
  result = false

proc rangeRatioOf*(node: InteractiveNode; v: float32): float32 {.inline.} =
  let span = max(0.0001'f32, node.form.sliderMax - node.form.sliderMin)
  clamp((v - node.form.sliderMin) / span, 0.0'f32, 1.0'f32)

proc updateRangeThumb*(node: var InteractiveNode; rawRatio: float32): tuple[changed: bool, value: float32] =
  ## Moves the thumb closer to `rawRatio` (ties go to the high thumb), keeping
  ## rangeMin <= rangeMax; `value` is the assigned thumb value (post-clamp).
  let r = clamp(rawRatio, 0.0'f32, 1.0'f32)
  let sMin = node.form.sliderMin
  let sMax = max(sMin + 0.0001'f32, node.form.sliderMax)
  var v = clamp(sMin + r * (sMax - sMin), sMin, sMax)
  if node.form.sliderStep > 0.0001'f32:
    v = sMin + round((v - sMin) / node.form.sliderStep) * node.form.sliderStep
  v = clamp(v, sMin, sMax)
  result.value = v
  if abs(r - rangeRatioOf(node, node.form.rangeMax)) <= abs(r - rangeRatioOf(node, node.form.rangeMin)):
    node.rangeLowActive = false
    result.value = max(v, node.form.rangeMin)
    if abs(result.value - node.form.rangeMax) > 0.0001'f32:
      node.form.rangeMax = result.value
      node.form.sliderValue = result.value
      result.changed = true
  else:
    node.rangeLowActive = true
    result.value = min(v, node.form.rangeMax)
    if abs(result.value - node.form.rangeMin) > 0.0001'f32:
      node.form.rangeMin = result.value
      result.changed = true

proc stepSliderKeyboard*(node: var InteractiveNode; keyEv: TextInputEvent;
                         events: var seq[UiEvent]): bool =
  ## Single authoritative keyboard handler for single/range sliders (forms + a11y).
  ## Range sliders adjust the active thumb (`rangeLowActive` from the last drag).
  if node.disabled or keyEv.keyAction notin {kaLeft, kaRight}: return false
  let f = node.form
  let sMin = f.sliderMin
  let sMax = max(sMin + 0.0001'f32, f.sliderMax)
  let span = max(0.0001'f32, sMax - sMin)
  let stepRatio = if f.sliderStep > 0.0001'f32: max(0.05'f32, f.sliderStep / span) else: 0.05'f32
  let deltaV = (if keyEv.keyAction == kaRight: stepRatio else: -stepRatio) * span
  if f.isRange:
    if node.rangeLowActive:
      var v = node.form.rangeMin + deltaV
      if f.sliderStep > 0.0001'f32:
        v = sMin + round((v - sMin) / f.sliderStep) * f.sliderStep
      v = clamp(v, sMin, node.form.rangeMax)
      if abs(v - node.form.rangeMin) > 0.0001'f32:
        node.form.rangeMin = v
        events.add(UiEvent(kind: evChange, targetId: node.id,
          rowIndex: int32(round(rangeRatioOf(node, v) * 1000.0'f32))))
        return true
    else:
      var v = node.form.rangeMax + deltaV
      if f.sliderStep > 0.0001'f32:
        v = sMin + round((v - sMin) / f.sliderStep) * f.sliderStep
      v = clamp(v, node.form.rangeMin, sMax)
      if abs(v - node.form.rangeMax) > 0.0001'f32:
        node.form.rangeMax = v
        node.form.sliderValue = v
        events.add(UiEvent(kind: evChange, targetId: node.id,
          rowIndex: int32(round(rangeRatioOf(node, v) * 1000.0'f32))))
        return true
  else:
    var v = node.form.sliderValue + deltaV
    if f.sliderStep > 0.0001'f32:
      v = sMin + round((v - sMin) / f.sliderStep) * f.sliderStep
    v = clamp(v, sMin, sMax)
    if abs(v - node.form.sliderValue) > 0.0001'f32:
      node.form.sliderValue = v
      events.add(UiEvent(kind: evChange, targetId: node.id,
        rowIndex: int32(round(clamp((v - sMin) / span, 0.0'f32, 1.0'f32) * 1000.0'f32))))
      return true
  result = false

proc stepFocusNavigation*(nodes: var openArray[InteractiveNode]; state: var UiInputState;
                          keyEv: TextInputEvent; events: var seq[UiEvent]): bool =
  ## Cycles keyboard Tab/Shift+Tab across all focusable widgets & triggers focused button/checkbox via Enter/Space.
  let index = buildNodeIndex(nodes)
  if keyEv.keyAction == kaTab:
    var fList: seq[int] = @[]
    var curPos = -1
    var curGroup = ""
    for i in 0 .. nodes.high:
      if isFocusableNode(nodes[i]) and isAncestorTreeVisible(index, nodes, i):
        if nodes[i].id == state.focusedId:
          curPos = fList.len
          curGroup = nodes[i].focusGroup
        fList.add(i)
    if curPos >= 0 and curGroup.len > 0:
      ## Focus scope grouping: Tab cycles inside the focused group when present.
      var grouped: seq[int] = @[]
      for idx in fList:
        if nodes[idx].focusGroup == curGroup: grouped.add(idx)
      if grouped.len > 0:
        fList = grouped
        curPos = -1
        for j in 0 .. fList.high:
          if nodes[fList[j]].id == state.focusedId: curPos = j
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
    let idx = findNodeIndex(index, state.focusedId)
    if idx >= 0 and isFocusableNode(nodes[idx]) and nodes[idx].kind in {nkButton, nkCheckbox, nkRadio, nkSwitch}:
      events.add(UiEvent(kind: evClick, targetId: nodes[idx].id, rowIndex: NoRow))
      return true
  false
