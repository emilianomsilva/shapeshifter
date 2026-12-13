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


proc linePrefixWidth(vLine: VisualLine; runeIdx: int32; fontSize: float32;
                     fontWeight: int32; measure: TextMeasurer; mono = false): float32 =
  ## Width of vLine.text up to document runeIdx, measured line-locally.
  let local = clamp(runeIdx - vLine.startRune, 0'i32, vLine.endRune - vLine.startRune)
  result = measure(runeSlice(vLine.text, 0'i32, local), fontSize, fontWeight, mono)

proc caretAtLineX(vLine: VisualLine; relX, fontSize: float32;
                  fontWeight: int32; measure: TextMeasurer; mono = false): int32 =
  ## Steps grapheme clusters within vLine.text only (cursor seeded with the
  ## line's riRunBefore pairing state), never rescanning the full document.
  if relX <= 0.0'f32: return vLine.startRune
  let totalLocal = vLine.endRune - vLine.startRune
  var cursor = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: vLine.riRunBefore)
  var prevW = 0.0'f32
  while cursor.runeIdx < totalLocal:
    let curLocal = cursor.runeIdx
    cursor = advanceGraphemeCursor(vLine.text, cursor, totalLocal).cursor
    if cursor.runeIdx <= curLocal: ## defensive: always progress
      inc cursor.runeIdx
      cursor.byteIdx = min(cursor.byteIdx + 1, vLine.text.len)
    let w = measure(runeSlice(vLine.text, 0'i32, cursor.runeIdx), fontSize, fontWeight, mono)
    if relX < (prevW + w) * 0.5'f32:
      return vLine.startRune + curLocal
    prevW = w
  result = vLine.endRune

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
  result = true

proc undoTextArea*(node: var InteractiveNode): bool = swapHistory(node, node.taState.undoStack, node.taState.redoStack)
proc redoTextArea*(node: var InteractiveNode): bool = swapHistory(node, node.taState.redoStack, node.taState.undoStack)

proc insertTextTa(node: var InteractiveNode; payload: string) =
  pushUndo(node)
  discard node.deleteSelection()
  node.text.insert(payload, runeByteOffset(node.text, node.caretRuneIdx))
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
  of kaUp, kaDown:
    let dst = if keyEv.keyAction == kaUp: max(0, vIdx - 1) else: min(node.taState.wrapCacheLines.high, vIdx + 1)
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
  of kaTab, kaEscape, kaNone: discard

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

proc emitTaRect(rect: Rect; fill: Color; radius = 0.0'f32; cmds: var seq[DrawCmd]) {.inline.} =
  const Trans = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  cmds.add(DrawCmd(kind: cmdRect, rect: rect, fillColor: fill, borderColor: Trans, borderWidth: 0.0'f32, radius: radius))

func resolvedUnderlineColor(seg: DecorationSegment; effOpacity: float32;
                            effText: Color): Color {.inline.} =
  ## Winning underline color, else the segment fg, else the line text color.
  ## effText is already alpha-scaled by the caller; never scale it again.
  if seg.hasUnderlineColor:
    result = scaleAlpha(seg.underlineColor, effOpacity)
  elif seg.hasFgColor:
    result = scaleAlpha(seg.fgColor, effOpacity)
  else:
    result = effText

proc squigglyPoints(x0, x1, baseY: float32): seq[float32] =
  ## Zigzag polyline points (alternating x, y) for one ukSquiggly segment:
  ## nominal 4px tooth (at least 2 steps so narrow segments still zig) and
  ## 1.5px amplitude around baseY. Emitted as a cmdPath stroke (both the GL
  ## and software renderers stroke open cmdPath polylines), not rects.
  result = @[]
  if x1 <= x0:
    return
  let width = x1 - x0
  var steps = int(width / 4.0'f32)
  if steps < 2:
    steps = 2
  let amp = 1.5'f32
  for k in 0 .. steps:
    let px = x0 + width * float32(k) / float32(steps)
    let py = if (k mod 2) == 0: baseY - amp else: baseY + amp
    result.add(px)
    result.add(py)

proc emitDecoratedTextLine(node: InteractiveNode; vl: VisualLine; ly: float32;
                           contentX: float32; style: VisualStyle; effOpacity: float32;
                           effText: Color; measure: TextMeasurer;
                           cmds: var seq[DrawCmd]) =
  ## Segmented emission for one decorated line (ADR-011 follow-up):
  ## decorations are caller-owned; core never rewrites stored runs on edit or
  ## undo (callers shift/clamp/clear them), it only clips/snaps copies here.
  ## Per line, z-order is: node background, selection (emitted by the caller
  ## before this proc), segment backgrounds, segment text, underlines, then
  ## the caret (emitted by the caller after). Segment x offsets reuse the
  ## line-local linePrefixWidth so wrapped lines measure from their own start.
  let segs = decorationSegmentsForVisualLine(vl, node.taState.decorations)
  var starts: seq[float32] = @[]
  var ends: seq[float32] = @[]
  for seg in segs:
    starts.add(linePrefixWidth(vl, seg.startRune, style.fontSize, style.fontWeight, measure, style.monospace))
    ends.add(linePrefixWidth(vl, seg.endRune, style.fontSize, style.fontWeight, measure, style.monospace))
  for i in 0 ..< segs.len:
    if segs[i].hasBgColor:
      emitTaRect(Rect(x: contentX + starts[i] - node.taState.scrollX, y: ly + 2.0'f32,
                      w: max(1.0'f32, ends[i] - starts[i]),
                      h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(segs[i].bgColor, effOpacity), 0.0'f32, cmds)
  for i in 0 ..< segs.len:
    let segText = runeSlice(vl.text, segs[i].startRune - vl.startRune,
                            segs[i].endRune - vl.startRune)
    if segText.len == 0:
      continue
    let segColor = if segs[i].hasFgColor: scaleAlpha(segs[i].fgColor, effOpacity)
                   else: effText
    cmds.add(DrawCmd(kind: cmdText, x: contentX + starts[i] - node.taState.scrollX, y: ly,
                     lineHeight: style.lineHeight, text: segText, fontSize: style.fontSize,
                     fontWeight: style.fontWeight, color: segColor, monospace: style.monospace, letterSpacing: style.letterSpacing))
  for i in 0 ..< segs.len:
    case segs[i].underlineKind
    of ukNone:
      discard
    of ukSolid:
      emitTaRect(Rect(x: contentX + starts[i] - node.taState.scrollX,
                      y: ly + style.lineHeight - 2.0'f32,
                      w: max(1.0'f32, ends[i] - starts[i]), h: 1.0'f32),
                 resolvedUnderlineColor(segs[i], effOpacity, effText), 0.0'f32, cmds)
    of ukSquiggly:
      let segX0 = contentX + starts[i] - node.taState.scrollX
      let segX1 = contentX + ends[i] - node.taState.scrollX
      cmds.add(DrawCmd(kind: cmdPath,
                       points: squigglyPoints(segX0, segX1, ly + style.lineHeight - 2.0'f32),
                       closed: false,
                       pathFillColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                       strokeColor: resolvedUnderlineColor(segs[i], effOpacity, effText),
                       strokeWidth: 1.0'f32))

include ./text_area_scrollbars_inc

proc emitTextAreaDrawCmds*(node: var InteractiveNode; state: UiInputState;
                           style: VisualStyle; effOpacity: float32;
                           measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  ## node is `var` solely so the wrap cache in taState can be populated and
  ## reused across frames (ADR-011); no other node field is mutated and the
  ## emitted DrawCmds are identical to the uncached computation.
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)
  cmds.add(DrawCmd(kind: cmdRect, rect: node.rect, fillColor: scaleAlpha(style.bgColor, effOpacity),
                   borderColor: scaleAlpha(style.borderColor, effOpacity),
                   borderWidth: style.borderWidth, radius: style.radius))
  let gw = gutterWidthFor(node)
  let contentX = node.rect.x + gw + style.padding.left
  let contentW = max(8.0'f32, node.rect.w - gw - style.padding.left - style.padding.right)
  ensureTextAreaWrap(node, contentW, style.fontSize, style.fontWeight, measure, style.monospace)
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  if gw > 0.0'f32:
    emitTaRect(Rect(x: node.rect.x, y: node.rect.y, w: gw, h: node.rect.h),
               scaleAlpha(node.textArea.lineNumberBgColor, effOpacity), 0.0'f32, cmds)
    ## AUDIT §5.1: 1px divider hairline between gutter and text.
    emitTaRect(Rect(x: node.rect.x + gw - 1.0'f32, y: node.rect.y, w: 1.0'f32, h: node.rect.h),
               scaleAlpha(style.borderColor, effOpacity), 0.0'f32, cmds)
  ## AUDIT #11: when horizontally scrolled, clip text to the content region
  ## (starting after the gutter) so it can never paint over the line numbers.
  let textClipPushed = node.taState.scrollX > 0.0'f32
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
      x: node.rect.x + gw, y: node.rect.y,
      w: max(0.0'f32, node.rect.w - gw), h: node.rect.h)))
  let isFoc = (state.focusedId == node.id) and not node.disabled
  let (selS, selE) = node.selectionRange()
  let cVLine = visualLineForCaret(node.taState.wrapCacheLines, node.caretRuneIdx)
  let effText = scaleAlpha(style.textColor, effOpacity)

  for idx in 0 ..< node.taState.wrapCacheLines.len:
    let ly = node.rect.y + style.padding.top + float32(idx) * style.lineHeight - node.taState.scrollY
    if ly + style.lineHeight < node.rect.y or ly > node.rect.y + node.rect.h: continue
    let vl = node.taState.wrapCacheLines[idx]
    if gw > 0.0'f32 and vl.isFirstInLogical:
      let numStr = $(vl.logicalIdx + 1'i32)
      ## Gutter digits follow the textarea flag: mono digits keep a stable
      ## right-aligned column when the editor face is monospace.
      let nw = measure(numStr, style.fontSize * 0.85'f32, 400'i32, style.monospace)
      cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + max(2.0'f32, gw - nw - 6.0'f32), y: ly,
                       lineHeight: style.lineHeight, text: numStr, fontSize: style.fontSize * 0.85'f32,
                       fontWeight: 400'i32, color: scaleAlpha(node.textArea.lineNumberColor, effOpacity),
                       monospace: style.monospace, letterSpacing: style.letterSpacing))
    if node.textArea.currentLineHighlight and isFoc and idx == cVLine:
      ## Steady caret-line band (drawn regardless of the caret blink phase):
      ## behind selection/text, above the node bg, spanning the visible
      ## content width. Fill is the selection color at 35% alpha (x
      ## effOpacity), so the band stays subordinate to a real selection.
      ## Horizontal scroll does not shift it (it covers the viewport width);
      ## vertical placement follows the loop's ly (scrollY) math.
      emitTaRect(Rect(x: contentX, y: ly + 2.0'f32, w: contentW,
                      h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(style.selectionColor, effOpacity * 0.35'f32), 0.0'f32, cmds)
    if isFoc and node.hasSelection() and selE > vl.startRune and selS < vl.endRune:
      let s0 = max(selS, vl.startRune); let e0 = min(selE, vl.endRune)
      let sx = linePrefixWidth(vl, s0, style.fontSize, style.fontWeight, measure, style.monospace)
      let ex = linePrefixWidth(vl, e0, style.fontSize, style.fontWeight, measure, style.monospace)
      emitTaRect(Rect(x: contentX + sx - node.taState.scrollX, y: ly + 2.0'f32,
                      w: max(3.0'f32, ex - sx), h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 scaleAlpha(style.selectionColor, effOpacity), 2.0'f32, cmds)
    if vl.text.len > 0 and node.taState.decorations.len == 0:
      ## Golden path: with no decorations the emitted sequence is identical
      ## to the pre-decoration single-color emission, field for field.
      cmds.add(DrawCmd(kind: cmdText, x: contentX - node.taState.scrollX, y: ly,
                       lineHeight: style.lineHeight, text: vl.text, fontSize: style.fontSize,
                       fontWeight: style.fontWeight, color: effText, monospace: style.monospace, letterSpacing: style.letterSpacing))
    elif vl.text.len > 0:
      emitDecoratedTextLine(node, vl, ly, contentX, style, effOpacity, effText, measure, cmds)
    elif idx == 0 and node.text.len == 0 and node.placeholder.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: contentX, y: ly, lineHeight: style.lineHeight,
                       text: node.placeholder, fontSize: style.fontSize,
                       fontWeight: style.fontWeight, color: scaleAlpha(node.placeholderColor, effOpacity),
                       monospace: style.monospace, letterSpacing: style.letterSpacing))
    if isFoc and state.caretVisible and idx == cVLine:
      let cx = linePrefixWidth(vl, node.caretRuneIdx, style.fontSize, style.fontWeight, measure, style.monospace)
      emitTaRect(Rect(x: contentX + cx - node.taState.scrollX, y: ly + 2.0'f32,
                      w: 1.5'f32, h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                 effText, 0.0'f32, cmds)
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPop))
  emitTextAreaScrollbars(node, style, effOpacity, effText, contentX, contentW, measure, cmds)
  cmds.add(DrawCmd(kind: cmdClipPop))
