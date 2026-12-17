## Multi-line <textarea> engine: soft word-wrap, line gutter, Undo/Redo, click streaks & scroll.
## Specification: docs/09_WEBVIEW_PARITY_VISION.md Phase 9 & spec/ir_schema_v2.json.

import std/[math, strutils, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import ./[draw_primitives, text_input, text_utf8, text_wrap]

export typography_types ## VisualLine/DecorationRun/TextAreaState live in contracts
export text_wrap ## wrapTextLines/ensureTextAreaWrap/visualLineForCaret (ADR-011 split)

const
  MaxUndoHistory* = 200
  DoubleClickSec* = 0.42'f32

func gutterWidthFor*(node: InteractiveNode): float32 {.inline.} =
  if not node.textArea.showLineNumbers: 0.0'f32
  elif node.textArea.gutterWidth > 0.0'f32: node.textArea.gutterWidth
  else: 40.0'f32


proc pushUndo*(node: var InteractiveNode) =
  node.taState.undoStack.add(UndoSnapshot(text: node.text, caretRuneIdx: node.caretRuneIdx, selectionAnchor: node.selectionAnchor))
  if node.taState.undoStack.len > MaxUndoHistory:
    node.taState.undoStack.delete(0)
  node.taState.redoStack.setLen(0)

proc swapHistory(node: var InteractiveNode; src, dst: var seq[UndoSnapshot]): bool =
  if src.len == 0: return false
  dst.add(UndoSnapshot(text: node.text, caretRuneIdx: node.caretRuneIdx, selectionAnchor: node.selectionAnchor))
  let snap = src[^1]
  src.setLen(src.len - 1)
  node.text = snap.text; node.caretRuneIdx = snap.caretRuneIdx; node.selectionAnchor = snap.selectionAnchor
  markTextChanged(node)
  result = true

proc undoTextArea*(node: var InteractiveNode): bool = swapHistory(node, node.taState.undoStack, node.taState.redoStack)
proc redoTextArea*(node: var InteractiveNode): bool = swapHistory(node, node.taState.redoStack, node.taState.undoStack)

proc insertTextTa(node: var InteractiveNode; payload: string) =
  pushUndo(node)
  discard node.deleteSelection()
  node.text.insert(payload, runeByteOffset(node.text, node.caretRuneIdx))
  markTextChanged(node)
  node.moveCaretTo(node.caretRuneIdx + int32(payload.runeLen), keepSelection = false)

proc clampTaScroll*(node: var InteractiveNode; lineCount: int; lineHeight: float32) =
  let viewH = max(1.0'f32, node.rect.h - node.styleNormal.padding.top - node.styleNormal.padding.bottom)
  let totalH = float32(max(1, lineCount)) * lineHeight
  let maxY = max(0.0'f32, totalH - viewH)
  node.taState.scrollY = clamp(node.taState.scrollY, 0.0'f32, maxY)

proc ensureTaCaretVisible*(node: var InteractiveNode; vLines: openArray[VisualLine];
                           measure: TextMeasurer) =
  let st = node.styleNormal
  let gw = gutterWidthFor(node)
  let viewW = max(8.0'f32, node.rect.w - gw - st.padding.left - st.padding.right)
  let viewH = max(8.0'f32, node.rect.h - st.padding.top - st.padding.bottom)
  let vIdx = visualLineForCaret(vLines, node.caretRuneIdx)
  let topY = float32(vIdx) * st.lineHeight
  if topY < node.taState.scrollY:
    node.taState.scrollY = topY
  elif topY + st.lineHeight > node.taState.scrollY + viewH:
    node.taState.scrollY = topY + st.lineHeight - viewH
  clampTaScroll(node, vLines.len, st.lineHeight)
  let cx = linePrefixWidth(vLines[vIdx], node.caretRuneIdx, st.fontSize, st.fontWeight, measure, st.monospace)
  if not node.textArea.wordWrap:
    if cx - node.taState.scrollX > viewW: node.taState.scrollX = cx - viewW
    elif cx < node.taState.scrollX: node.taState.scrollX = cx
  else:
    node.taState.scrollX = 0.0'f32

proc logicalLineSpan(s: string; caretRune: int32): tuple[sR, eR: int32] =
  ## Logical line [start, end) around caretRune. One forward offset lookup,
  ## then byte scans for '\n' (never a constituent byte of a multi-byte
  ## rune) plus a rune count over the single line only.
  let total = int32(s.runeLen)
  let caret = clamp(caretRune, 0'i32, total)
  let caretByte = runeByteOffset(s, caret)
  var startByte = caretByte
  while startByte > 0 and s[startByte - 1] != '\n': dec startByte
  var backRunes = 0'i32
  var b = startByte
  while b < caretByte:
    b += runeLenAt(s, b)
    inc backRunes
  var hi = caret
  b = caretByte
  while b < s.len and s[b] != '\n':
    b += runeLenAt(s, b)
    inc hi
  result = (caret - backRunes, hi)

proc updateTextAreaMouse*(node: var InteractiveNode; state: UiInputState;
                          dt: float32; measure: TextMeasurer) =
  ## Handles wheel scroll, click-to-caret, drag select, double-click word, and triple-click line.
  if node.kind != nkTextArea or node.disabled or not node.visible:
    return
  node.taState.clickTimer += dt
  let st = node.styleNormal
  let gw = gutterWidthFor(node)
  let contentX = node.rect.x + gw + st.padding.left
  let contentW = max(8.0'f32, node.rect.w - gw - st.padding.left - st.padding.right)
  ensureTextAreaWrap(node, contentW, st.fontSize, st.fontWeight, measure, st.monospace)
  if state.hoveredId == node.id and state.wheelDeltaY != 0.0'f32:
    node.taState.scrollY -= state.wheelDeltaY * st.lineHeight * 2.0'f32
    clampTaScroll(node, node.taState.wrapCacheLines.len, st.lineHeight)
  if not (state.hoveredId == node.id and state.mouseJustPressed) and
     not (state.mouseDown and not state.mouseJustPressed and state.activeId == node.id):
    return
  let relY = state.mouseY - (node.rect.y + st.padding.top) + node.taState.scrollY
  let vIdx = clamp(int(floor(relY / st.lineHeight)), 0, max(0, node.taState.wrapCacheLines.high))
  let relX = state.mouseX - contentX + node.taState.scrollX
  let targetRune = caretAtLineX(node.taState.wrapCacheLines[vIdx], relX, st.fontSize, st.fontWeight, measure, st.monospace)
  node.taState.preferredX = linePrefixWidth(node.taState.wrapCacheLines[vIdx], targetRune, st.fontSize, st.fontWeight, measure, st.monospace)
  if state.mouseJustPressed:
    let nearPrev = abs(state.mouseX - node.taState.lastClickX) <= 6.0'f32 and
                   abs(state.mouseY - node.taState.lastClickY) <= 6.0'f32
    if node.taState.clickTimer <= DoubleClickSec and nearPrev:
      inc node.taState.clickStreak
    else:
      node.taState.clickStreak = 1'i32
    node.taState.clickTimer = 0.0'f32
    node.taState.lastClickX = state.mouseX
    node.taState.lastClickY = state.mouseY
    if node.taState.clickStreak == 2'i32:
      let (w0, w1) = wordRangeAt(node.text, targetRune)
      node.selectionAnchor = w0
      node.caretRuneIdx = w1
    elif node.taState.clickStreak >= 3'i32:
      let (l0, l1) = logicalLineSpan(node.text, targetRune)
      node.selectionAnchor = l0
      node.caretRuneIdx = l1
    else:
      node.moveCaretTo(targetRune, keepSelection = false)
  else:
    node.moveCaretTo(targetRune, keepSelection = true)

proc processTextAreaInput*(node: var InteractiveNode; state: var UiInputState;
                           keyEv: TextInputEvent; clipboard: ClipboardOps;
                           measure: TextMeasurer; events: var seq[UiEvent]) =
  if node.kind != nkTextArea or node.disabled or not node.visible:
    return
  let st = node.styleNormal
  let gw = gutterWidthFor(node)
  let contentW = max(8.0'f32, node.rect.w - gw - st.padding.left - st.padding.right)
  ensureTextAreaWrap(node, contentW, st.fontSize, st.fontWeight, measure, st.monospace)
  let vIdx = visualLineForCaret(node.taState.wrapCacheLines, node.caretRuneIdx)
  let total = int32(node.text.runeLen)
  var moved, changed = false
  ## AUDIT IMP-08: readOnly textareas allow navigation/selection/copy but
  ## never mutate text or undo history (mirrors the single-line guard).
  let editable = not node.readOnly

  case keyEv.keyAction
  of kaLeft:
    if not keyEv.shiftDown and node.hasSelection(): node.moveCaretTo(node.selectionRange().startRune, false)
    else:
      node.moveCaretTo(if keyEv.ctrlDown: prevWordBoundary(node.text, node.caretRuneIdx)
                       else: prevGraphemeBoundary(node.text, node.caretRuneIdx), keyEv.shiftDown)
    moved = true
  of kaRight:
    if not keyEv.shiftDown and node.hasSelection(): node.moveCaretTo(node.selectionRange().endRune, false)
    else:
      node.moveCaretTo(if keyEv.ctrlDown: nextWordBoundary(node.text, node.caretRuneIdx)
                       else: nextGraphemeBoundary(node.text, node.caretRuneIdx), keyEv.shiftDown)
    moved = true
  of kaUp, kaDown, kaPageUp, kaPageDown:
    let delta = if keyEv.keyAction == kaUp: -1 elif keyEv.keyAction == kaDown: 1 elif keyEv.keyAction == kaPageUp: -10 else: 10
    let dst = clamp(vIdx + delta, 0, node.taState.wrapCacheLines.high)
    if dst != vIdx:
      node.moveCaretTo(caretAtLineX(node.taState.wrapCacheLines[dst], node.taState.preferredX, st.fontSize, st.fontWeight, measure, st.monospace), keyEv.shiftDown)
      moved = true
  of kaHome:
    let t = if keyEv.ctrlDown: 0'i32 else: node.taState.wrapCacheLines[vIdx].startRune
    node.moveCaretTo(t, keepSelection = keyEv.shiftDown); moved = true
  of kaEnd:
    let t = if keyEv.ctrlDown: total else: node.taState.wrapCacheLines[vIdx].endRune
    node.moveCaretTo(t, keepSelection = keyEv.shiftDown); moved = true
  of kaEnter:
    if editable:
      insertTextTa(node, "\n"); changed = true
  of kaBackspace:
    if not editable:
      discard
    elif node.hasSelection():
      pushUndo(node); discard node.deleteSelection(); changed = true
    elif node.caretRuneIdx > 0'i32:
      pushUndo(node)
      let prevR = prevGraphemeBoundary(node.text, node.caretRuneIdx)
      node.text.delete(runeByteOffset(node.text, prevR) ..< runeByteOffset(node.text, node.caretRuneIdx))
      markTextChanged(node)
      node.moveCaretTo(prevR, keepSelection = false); changed = true
  of kaDelete:
    if not editable:
      discard
    elif node.hasSelection():
      pushUndo(node); discard node.deleteSelection(); changed = true
    elif node.caretRuneIdx < total:
      pushUndo(node)
      let nextR = nextGraphemeBoundary(node.text, node.caretRuneIdx)
      node.text.delete(runeByteOffset(node.text, node.caretRuneIdx) ..< runeByteOffset(node.text, nextR))
      markTextChanged(node)
      node.selectionAnchor = node.caretRuneIdx; changed = true
  of kaSelectAll:
    node.selectionAnchor = 0'i32; node.caretRuneIdx = total; moved = true
  of kaCopy:
    let sel = node.getSelectedText()
    if sel.len > 0 and clipboard.setText != nil: clipboard.setText(sel)
  of kaCut:
    let sel = node.getSelectedText()
    if sel.len > 0:
      if clipboard.setText != nil: clipboard.setText(sel)
      if editable:
        pushUndo(node); discard node.deleteSelection(); changed = true
  of kaPaste:
    if editable and clipboard.getText != nil:
      let pasted = clipboard.getText().replace("\r\n", "\n").replace("\r", "\n")
      if pasted.len > 0:
        insertTextTa(node, pasted); changed = true
  of kaUndo:
    if editable and undoTextArea(node): changed = true
  of kaRedo:
    if editable and redoTextArea(node): changed = true
  of kaTab, kaEscape, kaInsert, kaNone: discard

  if editable and keyEv.textInput.len > 0:
    insertTextTa(node, keyEv.textInput); changed = true

  if moved or changed:
    ensureTextAreaWrap(node, contentW, st.fontSize, st.fontWeight, measure, st.monospace)
    let nv = visualLineForCaret(node.taState.wrapCacheLines, node.caretRuneIdx)
    if keyEv.keyAction notin {kaUp, kaDown}:
      node.taState.preferredX = linePrefixWidth(node.taState.wrapCacheLines[nv], node.caretRuneIdx, st.fontSize, st.fontWeight, measure, st.monospace)
    ensureTaCaretVisible(node, node.taState.wrapCacheLines, measure)
    state.caretBlinkTimer = 0.0'f32; state.caretVisible = true
  if changed:
    events.add(UiEvent(kind: evChange, targetId: node.id, rowIndex: NoRow))


include ./multiline_text_draw_inc
