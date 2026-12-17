## Pure deterministic Accessibility Tree & keyboard navigation engine (Phase 11).
## Layer 2 (core): imports contracts/* and core/* ONLY; zero OS/C FFI imports.

import std/[math, strutils, tables]
import contracts/[animation_types, events, nodes, os_types]
import ./[interaction, overlay]

func roleLabel*(r: A11yRole): string {.inline.} =
  case r
  of arWindow: "window"
  of arGroup: "group"
  of arButton: "button"
  of arTextBox: "textbox"
  of arList: "list"
  of arListItem: "listitem"
  of arDialog: "dialog"
  of arLink: "link"
  of arHeading: "heading"
  of arSlider: "slider"
  of arSwitch: "switch"
  of arProgress: "progressbar"
  of arTab: "tab"
  of arImage: "image"

func parseExplicitRole(s: string; fallback: A11yRole): A11yRole =
  case s.toLowerAscii()
  of "window": arWindow
  of "group": arGroup
  of "button": arButton
  of "textbox": arTextBox
  of "list": arList
  of "listitem": arListItem
  of "dialog": arDialog
  of "link": arLink
  of "heading": arHeading
  of "slider": arSlider
  of "switch": arSwitch
  of "progressbar": arProgress
  of "tab": arTab
  of "image": arImage
  else: fallback

func inferA11yRole*(node: InteractiveNode): A11yRole =
  ## Maps IR node kind, overlay kind, rich links, and explicit ARIA role to A11yRole.
  var base =
    case node.kind
    of nkPanel: arGroup
    of nkButton: arButton
    of nkTextInput, nkTextArea, nkTerminal: arTextBox
    of nkViewport, nkTable: arList
    of nkCheckbox, nkRadio, nkSelect: arButton
    of nkSlider: arSlider
    of nkSwitch: arSwitch
    of nkProgress: arProgress
    of nkIcon: arImage
    of nkDocument: arGroup
    of nkRichText:
      var hasHref = false
      for sp in node.spans:
        if sp.href.len > 0: hasHref = true; break
      if hasHref: arLink else: arGroup
  case node.overlay.kind
  of okModal, okDrawer: base = arDialog
  of okPopover, okTooltip: base = arGroup
  of okNone: discard
  result =
    if node.a11yRole.len > 0: parseExplicitRole(node.a11yRole, base)
    else: base

func isA11yFocusable*(node: InteractiveNode; role: A11yRole): bool {.inline.} =
  if node.disabled: return false
  case role
  of arButton, arTextBox, arList, arLink, arSlider, arSwitch, arTab: true
  of arWindow, arGroup, arListItem, arDialog, arHeading, arProgress, arImage: false

func isSemanticsExcluded(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int): bool =
  ## True when the node or any parentId ancestor carries excludeSemantics.
  var cur = idx
  var steps = 0
  while cur >= 0 and cur < nodes.len and steps <= nodes.len:
    if nodes[cur].excludeSemantics: return true
    if nodes[cur].parentId.len == 0: return false
    cur = parentNodeIndex(index, nodes, cur)
    inc steps
  result = false

func accessibleName(node: InteractiveNode): string =
  if node.a11yLabel.len > 0: return node.a11yLabel
  if node.kind == nkTextInput or node.kind == nkTextArea:
    if node.displayPlaceholder.len > 0: return node.displayPlaceholder
    if node.placeholder.len > 0: return node.placeholder
    return node.id
  if node.displayText.len > 0: return node.displayText
  if node.text.len > 0: return node.text
  if node.spans.len > 0:
    var parts: seq[string] = @[]
    for sp in node.spans: parts.add(sp.text)
    let joined = parts.join("").strip()
    if joined.len > 0: return joined
  result = node.id

proc buildA11yTree*(screen: ScreenIR; input: UiInputState; overlays: OverlayState;
                    listRows = initTable[string, seq[string]]();
                    announcement = ""): A11yTree =
  ## Builds a deterministic AT-SPI2 / UIA / NSAccessibility tree snapshot from ScreenIR.
  var a11yNodes: seq[A11yNode] = @[]
  var parentChildren = initTable[string, seq[string]]()
  var rootKids: seq[string] = @[]
  let index = buildNodeIndex(screen.nodes)

  for i in 0 .. screen.nodes.high:
    let n = screen.nodes[i]
    if isSemanticsExcluded(index, screen.nodes, i):
      continue
    let ovRoot = rootOverlayForNode(index, screen.nodes, i)
    if ovRoot.len > 0 and not overlays.isOverlayOpen(ovRoot):
      continue
    if not isAncestorTreeVisible(index, screen.nodes, i):
      continue
    let role = inferA11yRole(n)
    let focusable = isA11yFocusable(n, role) and not n.skipFocus
    var val = n.a11yValue
    if n.kind == nkTextInput or n.kind == nkTextArea:
      val = n.text
    elif n.kind == nkViewport and n.id in listRows:
      let rows = listRows[n.id]
      if n.list.selectedIndex >= 0'i32 and int(n.list.selectedIndex) < rows.len:
        val = rows[int(n.list.selectedIndex)]
      else:
        val = $rows.len & " items"
    if val.len == 0:
      # Form-state values (Phase 11): only when no explicit a11yValue/text
      # override won above, so `a11yValue` keeps precedence.
      case n.kind
      of nkSwitch:
        val = if n.form.checked: "on" else: "off"
      of nkCheckbox, nkRadio:
        val = if n.form.checked: "checked" else: "not checked"
      of nkSlider:
        let span = max(0.0001'f32, n.form.sliderMax - n.form.sliderMin)
        let pct = int32(round(clamp((n.form.sliderValue - n.form.sliderMin) / span,
                                    0.0'f32, 1.0'f32) * 100.0'f32))
        val = $pct & "%"
      of nkProgress:
        if n.form.indeterminate:
          val = "indeterminate"
        else:
          let pct = int32(round(clamp(n.form.progressValue, 0.0'f32, 1.0'f32) * 100.0'f32))
          val = $pct & "%"
      of nkPanel, nkButton, nkTextInput, nkViewport, nkTextArea, nkRichText,
         nkTable, nkSelect, nkDocument, nkIcon, nkTerminal:
        discard

    let pId = if n.parentId.len > 0: n.parentId else: "__root__"
    if pId == "__root__": rootKids.add(n.id)
    else:
      if pId notin parentChildren: parentChildren[pId] = @[]
      parentChildren[pId].add(n.id)

    a11yNodes.add(A11yNode(
      id: n.id, parentId: pId, role: role, name: accessibleName(n), value: val,
      rect: n.rect, focusable: focusable, focused: input.focusedId == n.id,
      disabled: n.disabled, expanded: n.overlay.kind != okNone and overlays.isOverlayOpen(n.id),
      hidden: false, children: @[], hint: n.a11yHint
    ))

  for i in 0 .. a11yNodes.high:
    if a11yNodes[i].id in parentChildren:
      a11yNodes[i].children = parentChildren[a11yNodes[i].id]

  let rootNode = A11yNode(
    id: "__root__", parentId: "", role: arWindow,
    name: if screen.title.len > 0: screen.title else: screen.screenId,
    value: "", focused: input.focusedId.len == 0,
    disabled: false, expanded: true, hidden: false, children: rootKids
  )
  result = A11yTree(
    rootTitle: rootNode.name,
    focusedId: input.focusedId,
    nodes: @[rootNode] & a11yNodes,
    announcement: announcement
  )

func describeFocusedA11y*(tree: A11yTree): string =
  ## Formats a human/screen-reader description of the focused accessible control.
  if tree.focusedId.len == 0:
    return tree.rootTitle & ", window"
  for n in tree.nodes:
    if n.id == tree.focusedId:
      result = n.name & ", " & roleLabel(n.role)
      if n.value.len > 0: result.add(": " & n.value)
      if n.hint.len > 0: result.add(", " & n.hint)
      if n.disabled: result.add(" (disabled)")
      return
  result = tree.rootTitle & ", window"

proc focusNextA11yNode*(screen: ScreenIR; input: var UiInputState;
                        overlays: OverlayState; backwards = false;
                        events: var seq[UiEvent]): string =
  ## Moves keyboard accessibility focus forward/backward through visible focusable nodes,
  ## strictly respecting open trapFocus modal layers.
  let index = buildNodeIndex(screen.nodes)
  let trapIdx = topTrapOverlayIdx(index, screen.nodes, overlays)
  let trapId = if trapIdx >= 0: screen.nodes[trapIdx].id else: ""
  let focusedIdx = if input.focusedId.len > 0: findNodeIndex(index, input.focusedId) else: -1
  let curGroup = if focusedIdx >= 0: screen.nodes[focusedIdx].focusGroup else: ""
  var order: seq[string] = @[]
  var groupOrder: seq[string] = @[]
  for i in 0 .. screen.nodes.high:
    let n = screen.nodes[i]
    if n.skipFocus or isSemanticsExcluded(index, screen.nodes, i):
      continue
    let ovRoot = rootOverlayForNode(index, screen.nodes, i)
    if trapId.len > 0:
      if ovRoot != trapId: continue
    elif ovRoot.len > 0 and not overlays.isOverlayOpen(ovRoot):
      continue
    if not isAncestorTreeVisible(index, screen.nodes, i):
      continue
    let r = inferA11yRole(n)
    if isA11yFocusable(n, r):
      order.add(n.id)
      if curGroup.len > 0 and n.focusGroup == curGroup:
        groupOrder.add(n.id)
  if curGroup.len > 0 and groupOrder.len > 0:
    order = groupOrder
  if order.len == 0:
    return ""
  var idx = order.find(input.focusedId)
  if idx < 0:
    idx = if backwards: order.high else: 0
  else:
    idx = if backwards: (idx - 1 + order.len) mod order.len else: (idx + 1) mod order.len
  let nextId = order[idx]
  if input.focusedId != nextId:
    if input.focusedId.len > 0:
      events.add(UiEvent(kind: evBlur, targetId: input.focusedId, rowIndex: NoRow))
    input.focusedId = nextId
    input.focusVisible = true
    events.add(UiEvent(kind: evFocus, targetId: nextId, rowIndex: NoRow))
  result = nextId

proc handleA11yKeyActivation*(screen: var ScreenIR; overlays: var OverlayState;
                              input: var UiInputState; keyEv: TextInputEvent;
                              events: var seq[UiEvent]): bool =
  ## Activates focused accessible buttons/links (Enter/Space) and list row selection (Up/Down).
  if input.focusedId.len == 0: return false
  let index = buildNodeIndex(screen.nodes)
  let fIdx = findNodeIndex(index, input.focusedId)
  if fIdx < 0 or screen.nodes[fIdx].disabled or not isAncestorTreeVisible(index, screen.nodes, fIdx):
    return false
  let role = inferA11yRole(screen.nodes[fIdx])
  case role
  of arButton, arLink, arSwitch, arTab:
    # Switch/tab Enter/Space emit evClick; the app must then run
    # updateFormWidgets so the forms machinery toggles the switch on evClick.
    if keyEv.keyAction == kaEnter or keyEv.textInput == " ":
      events.add(UiEvent(kind: evClick, targetId: input.focusedId, rowIndex: NoRow))
      for n in screen.nodes:
        if n.overlay.kind in {okModal, okDrawer, okPopover} and n.overlay.triggerId == input.focusedId:
          toggleOverlay(overlays, screen.nodes, n.id, input, events)
      return true
  of arList:
    if keyEv.keyAction in {kaUp, kaDown, kaPageUp, kaPageDown} and screen.nodes[fIdx].list.itemCount > 0'i32:
      let cnt = screen.nodes[fIdx].list.itemCount
      var cur = screen.nodes[fIdx].list.selectedIndex
      let step = if keyEv.keyAction in {kaPageUp, kaPageDown}: 10'i32 else: 1'i32
      if keyEv.keyAction in {kaDown, kaPageDown}:
        cur = if cur < 0'i32: 0'i32 else: min(cnt - 1'i32, cur + step)
      else:
        cur = if cur <= 0'i32: 0'i32 else: max(0'i32, cur - step)
      screen.nodes[fIdx].list.selectedIndex = cur
      let rowH = max(1.0'f32, screen.nodes[fIdx].viewport.rowHeight)
      let topY = float32(cur) * rowH
      let viewH = max(rowH, screen.nodes[fIdx].rect.h)
      if topY < screen.nodes[fIdx].list.scrollY:
        screen.nodes[fIdx].list.scrollY = topY
      elif topY + rowH > screen.nodes[fIdx].list.scrollY + viewH:
        screen.nodes[fIdx].list.scrollY = topY + rowH - viewH
      events.add(UiEvent(kind: evListSelect, targetId: input.focusedId, rowIndex: cur))
      return true
  of arSlider:
    if stepSliderKeyboard(screen.nodes[fIdx], keyEv, events):
      return true
  of arWindow, arGroup, arTextBox, arListItem, arDialog, arHeading, arProgress, arImage:
    discard
  result = false
