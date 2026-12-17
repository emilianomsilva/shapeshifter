## Pure UTF-8 rune text input engine: caret, selection, clipboard, shortcuts, click/drag.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 2.

import std/[strutils, unicode]
import contracts/[events, i18n_types, nodes, typography_types]
import ./text_utf8

func hasSelection*(field: InteractiveNode): bool {.inline.} =
  field.selectionAnchor != field.caretRuneIdx

func selectionRange*(field: InteractiveNode): tuple[startRune, endRune: int32] {.inline.} =
  if field.selectionAnchor <= field.caretRuneIdx:
    result = (field.selectionAnchor, field.caretRuneIdx)
  else:
    result = (field.caretRuneIdx, field.selectionAnchor)

func getSelectedText*(field: InteractiveNode): string =
  if not field.hasSelection():
    return ""
  let (sRune, eRune) = field.selectionRange()
  result = runeSlice(field.text, sRune, eRune)

func deleteSelection*(field: var InteractiveNode): bool =
  ## Deletes the active selection on UTF-8 rune boundaries and collapses caret.
  if not field.hasSelection():
    return false
  let (sRune, eRune) = field.selectionRange()
  let sByte = runeByteOffset(field.text, sRune)
  let eByte = runeByteOffset(field.text, eRune)
  field.text.delete(sByte ..< eByte)
  field.caretRuneIdx = sRune
  field.selectionAnchor = sRune
  inc field.taState.textRevision
  result = true

func moveCaretTo*(field: var InteractiveNode; newRuneIdx: int32; keepSelection: bool) =
  let clamped = clamp(newRuneIdx, 0'i32, int32(field.text.runeLen))
  field.caretRuneIdx = clamped
  if not keepSelection:
    field.selectionAnchor = clamped

proc fieldPrefixWidth(text: string; byteEnd: int; runeCount: int32; fontSize: float32;
                      fontWeight: int32; mono: bool; letterSpacing: float32;
                      measure: TextMeasurer): float32 =
  let sub = if byteEnd > 0: text[0 ..< byteEnd] else: ""
  result = measure(sub, fontSize, fontWeight, mono)
  if letterSpacing != 0.0'f32 and runeCount > 1'i32:
    result += float32(runeCount - 1'i32) * letterSpacing

proc runeIndexAtX*(field: InteractiveNode; mouseX, paddingLeft: float32;
                   measure: TextMeasurer): int32 =
  ## Maps a logical X pointer coordinate to the nearest grapheme-cluster
  ## boundary (AUDIT IMP-08) by binary-searching cumulative prefix advances.
  let localX = (mouseX - field.rect.x - paddingLeft) + field.scrollOffsetX
  if localX <= 0.0'f32:
    return 0'i32
  let totalRunes = int32(field.text.runeLen)
  if totalRunes <= 0'i32:
    return 0'i32
  var bounds: seq[tuple[runeIdx: int32; byteIdx: int]] = @[]
  var cur = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
  while cur.runeIdx < totalRunes and cur.byteIdx < field.text.len:
    let step = advanceGraphemeCursor(field.text, cur, totalRunes)
    var nxt = step.cursor
    if nxt.runeIdx <= cur.runeIdx or nxt.byteIdx <= cur.byteIdx:
      inc nxt.runeIdx
      nxt.byteIdx = min(nxt.byteIdx + 1, field.text.len)
    bounds.add((nxt.runeIdx, nxt.byteIdx))
    cur = nxt
  if bounds.len == 0:
    return totalRunes
  let st = field.styleNormal
  var lo = 0
  var hi = bounds.high
  var found = -1
  while lo <= hi:
    let mid = (lo + hi) div 2
    let p0 = if mid == 0: 0.0'f32
              elif bounds[mid - 1].byteIdx > 0 and bounds[mid - 1].runeIdx > 0:
                fieldPrefixWidth(field.text, bounds[mid - 1].byteIdx, bounds[mid - 1].runeIdx,
                                 st.fontSize, st.fontWeight, st.monospace, st.letterSpacing, measure)
              else: 0.0'f32
    let p1 = fieldPrefixWidth(field.text, bounds[mid].byteIdx, bounds[mid].runeIdx,
                              st.fontSize, st.fontWeight, st.monospace, st.letterSpacing, measure)
    if localX < (p0 + p1) * 0.5'f32:
      found = mid
      hi = mid - 1
    else:
      lo = mid + 1
  if found < 0:
    return totalRunes
  if found == 0:
    return 0'i32
  result = bounds[found - 1].runeIdx

proc updateTextMouseSelection*(field: var InteractiveNode; state: UiInputState;
                                 paddingLeft: float32; measure: TextMeasurer) =
  ## Updates caret and drag selection from pointer press/hold events.
  if field.kind != nkTextInput or field.disabled or not field.visible:
    return
  if state.mouseJustPressed and state.hoveredId == field.id:
    let idx = runeIndexAtX(field, state.mouseX, paddingLeft, measure)
    field.moveCaretTo(idx, keepSelection = false)
  elif state.mouseDown and not state.mouseJustPressed and state.activeId == field.id:
    let idx = runeIndexAtX(field, state.mouseX, paddingLeft, measure)
    field.moveCaretTo(idx, keepSelection = true)

proc processTextInput*(nodes: var openArray[InteractiveNode];
                       state: var UiInputState;
                       keyEv: TextInputEvent;
                       clipboard: ClipboardOps;
                       dt: float32;
                       events: var seq[UiEvent]) =
  ## Processes caret blink, keyboard navigation, clipboard shortcuts, and UTF-8 input.
  if state.focusedId.len == 0:
    state.caretVisible = false
    return

  state.caretBlinkTimer += dt
  if state.caretBlinkTimer >= CaretBlinkPeriod:
    state.caretBlinkTimer = 0.0'f32
    state.caretVisible = not state.caretVisible

  var idx = -1
  for i in 0 .. nodes.high:
    if nodes[i].id == state.focusedId and nodes[i].kind == nkTextInput and
       not nodes[i].disabled and nodes[i].visible:
      idx = i
      break
  if idx < 0:
    return

  let totalRunes = int32(nodes[idx].text.runeLen)
  nodes[idx].caretRuneIdx = clamp(nodes[idx].caretRuneIdx, 0'i32, totalRunes)
  nodes[idx].selectionAnchor = clamp(nodes[idx].selectionAnchor, 0'i32, totalRunes)

  ## AUDIT §5.2: readOnly (selectableText) allows navigation/selection/copy
  ## but never mutates text; undo snapshots use the shared taState stacks.
  let editable = not nodes[idx].readOnly
  let preText = nodes[idx].text
  let preCaret = nodes[idx].caretRuneIdx
  let preAnchor = nodes[idx].selectionAnchor
  var didUndoRedo = false

  var cursorMoved = false
  var textChanged = false

  case keyEv.keyAction
  of kaLeft:
    if not keyEv.shiftDown and nodes[idx].hasSelection():
      let (sRune, _) = nodes[idx].selectionRange()
      nodes[idx].moveCaretTo(sRune, keepSelection = false)
    else:
      let step =
        if keyEv.ctrlDown: prevWordBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
        else: prevGraphemeBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
      nodes[idx].moveCaretTo(step, keepSelection = keyEv.shiftDown)
    cursorMoved = true
  of kaRight:
    if not keyEv.shiftDown and nodes[idx].hasSelection():
      let (_, eRune) = nodes[idx].selectionRange()
      nodes[idx].moveCaretTo(eRune, keepSelection = false)
    else:
      let step =
        if keyEv.ctrlDown: nextWordBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
        else: nextGraphemeBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
      nodes[idx].moveCaretTo(step, keepSelection = keyEv.shiftDown)
    cursorMoved = true
  of kaHome:
    nodes[idx].moveCaretTo(0'i32, keepSelection = keyEv.shiftDown)
    cursorMoved = true
  of kaEnd:
    nodes[idx].moveCaretTo(totalRunes, keepSelection = keyEv.shiftDown)
    cursorMoved = true
  of kaSelectAll:
    nodes[idx].selectionAnchor = 0'i32
    nodes[idx].caretRuneIdx = totalRunes
    cursorMoved = true
  of kaCopy:
    let sel = nodes[idx].getSelectedText()
    if sel.len > 0 and clipboard.setText != nil:
      clipboard.setText(sel)
  of kaCut:
    let sel = nodes[idx].getSelectedText()
    if sel.len > 0:
      if clipboard.setText != nil:
        clipboard.setText(sel)
      if editable:
        discard nodes[idx].deleteSelection()
        textChanged = true
  of kaPaste:
    if editable and clipboard.getText != nil:
      var pasted = clipboard.getText()
      pasted = pasted.multiReplace([("\r\n", " "), ("\n", " "), ("\r", " ")])
      if pasted.len > 0:
        discard nodes[idx].deleteSelection()
        let insertByte = runeByteOffset(nodes[idx].text, nodes[idx].caretRuneIdx)
        nodes[idx].text.insert(pasted, insertByte)
        inc nodes[idx].taState.textRevision
        nodes[idx].moveCaretTo(nodes[idx].caretRuneIdx + int32(pasted.runeLen), keepSelection = false)
        textChanged = true
  of kaBackspace:
    if not editable:
      discard
    elif nodes[idx].deleteSelection():
      textChanged = true
    elif nodes[idx].caretRuneIdx > 0'i32:
      let prevR = prevGraphemeBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
      let sByte = runeByteOffset(nodes[idx].text, prevR)
      let eByte = runeByteOffset(nodes[idx].text, nodes[idx].caretRuneIdx)
      nodes[idx].text.delete(sByte ..< eByte)
      inc nodes[idx].taState.textRevision
      nodes[idx].moveCaretTo(prevR, keepSelection = false)
      textChanged = true
  of kaDelete:
    if not editable:
      discard
    elif nodes[idx].deleteSelection():
      textChanged = true
    elif nodes[idx].caretRuneIdx < int32(nodes[idx].text.runeLen):
      let nextR = nextGraphemeBoundary(nodes[idx].text, nodes[idx].caretRuneIdx)
      let sByte = runeByteOffset(nodes[idx].text, nodes[idx].caretRuneIdx)
      let eByte = runeByteOffset(nodes[idx].text, nextR)
      nodes[idx].text.delete(sByte ..< eByte)
      inc nodes[idx].taState.textRevision
      nodes[idx].selectionAnchor = nodes[idx].caretRuneIdx
      textChanged = true
  of kaEnter:
    events.add(UiEvent(kind: evSubmit, targetId: nodes[idx].id, rowIndex: NoRow))
  of kaTab:
    ## AUDIT IMP-08: Shift+Tab cycles backwards (direct processTextInput users
    ## previously always moved forward).
    let tabStep = if keyEv.shiftDown: -1 else: 1
    for offset in 1 .. nodes.len:
      var nextIdx = (idx + tabStep * offset) mod nodes.len
      if nextIdx < 0: nextIdx += nodes.len
      if nextIdx != idx and nodes[nextIdx].kind == nkTextInput and
         not nodes[nextIdx].disabled and nodes[nextIdx].visible:
        let oldId = state.focusedId
        let newId = nodes[nextIdx].id
        events.add(UiEvent(kind: evBlur, targetId: oldId, rowIndex: NoRow))
        state.focusedId = newId
        let endRune = int32(nodes[nextIdx].text.runeLen)
        nodes[nextIdx].caretRuneIdx = endRune
        nodes[nextIdx].selectionAnchor = endRune
        events.add(UiEvent(kind: evFocus, targetId: newId, rowIndex: NoRow))
        cursorMoved = true
        break
  of kaUndo:
    ## AUDIT §5.1: single-line undo/redo (was discarded outright).
    if editable and nodes[idx].taState.undoStack.len > 0:
      let snap = nodes[idx].taState.undoStack.pop()
      nodes[idx].taState.redoStack.add(UndoSnapshot(
        text: nodes[idx].text, caretRuneIdx: nodes[idx].caretRuneIdx,
        selectionAnchor: nodes[idx].selectionAnchor))
      nodes[idx].text = snap.text
      inc nodes[idx].taState.textRevision
      let lim = int32(nodes[idx].text.runeLen)
      nodes[idx].caretRuneIdx = clamp(snap.caretRuneIdx, 0'i32, lim)
      nodes[idx].selectionAnchor = clamp(snap.selectionAnchor, 0'i32, lim)
      textChanged = true
      didUndoRedo = true
  of kaRedo:
    if editable and nodes[idx].taState.redoStack.len > 0:
      let snap = nodes[idx].taState.redoStack.pop()
      nodes[idx].taState.undoStack.add(UndoSnapshot(
        text: nodes[idx].text, caretRuneIdx: nodes[idx].caretRuneIdx,
        selectionAnchor: nodes[idx].selectionAnchor))
      nodes[idx].text = snap.text
      inc nodes[idx].taState.textRevision
      let lim = int32(nodes[idx].text.runeLen)
      nodes[idx].caretRuneIdx = clamp(snap.caretRuneIdx, 0'i32, lim)
      nodes[idx].selectionAnchor = clamp(snap.selectionAnchor, 0'i32, lim)
      textChanged = true
      didUndoRedo = true
  of kaUp, kaDown, kaEscape, kaInsert, kaPageUp, kaPageDown, kaNone:
    discard

  if editable and keyEv.isComposing:
    ## IME preedit: update composing buffer without mutating text or undoStack.
    nodes[idx].preeditText = keyEv.composingText
    nodes[idx].preeditCursor = clamp(keyEv.composingCursor, 0'i32, int32(keyEv.composingText.runeLen))
    cursorMoved = true
  elif editable and keyEv.textInput.len > 0:
    nodes[idx].preeditText = ""
    nodes[idx].preeditCursor = 0'i32
    discard nodes[idx].deleteSelection()
    let insertByte = runeByteOffset(nodes[idx].text, nodes[idx].caretRuneIdx)
    nodes[idx].text.insert(keyEv.textInput, insertByte)
    inc nodes[idx].taState.textRevision
    nodes[idx].moveCaretTo(nodes[idx].caretRuneIdx + int32(keyEv.textInput.runeLen), keepSelection = false)
    textChanged = true
  elif keyEv.keyAction != kaNone:
    nodes[idx].preeditText = ""
    nodes[idx].preeditCursor = 0'i32

  if cursorMoved or textChanged:
    state.caretBlinkTimer = 0.0'f32
    state.caretVisible = true
  if editable and textChanged and not didUndoRedo and nodes[idx].text != preText:
    nodes[idx].taState.undoStack.add(UndoSnapshot(
      text: preText, caretRuneIdx: preCaret, selectionAnchor: preAnchor))
    if nodes[idx].taState.undoStack.len > 200:
      nodes[idx].taState.undoStack.delete(0)
    nodes[idx].taState.redoStack.setLen(0)
  if textChanged:
    events.add(UiEvent(kind: evChange, targetId: nodes[idx].id, rowIndex: NoRow))

proc processTextInput*(nodes: var openArray[InteractiveNode];
                       state: var UiInputState;
                       keyEv: TextInputEvent;
                       clipboard: ClipboardOps;
                       dt: float32): seq[UiEvent] =
  result = @[]
  processTextInput(nodes, state, keyEv, clipboard, dt, result)
