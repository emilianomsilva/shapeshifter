## Single-pass multi-line text wrapping and the TextAreaState wrap cache.
## Specification: docs/09_WEBVIEW_PARITY_VISION.md Phase 9; design ADR-011.
## Layer 2 (core): contracts + pure stdlib only; no clock/OS/FFI.

import std/[algorithm, math, unicode]
import contracts/[geometry, i18n_types, nodes, typography_types]
import ./text_utf8

proc wrapTextLines*(text: string; maxWidth, fontSize: float32; fontWeight: int32;
                    wordWrap: bool; measure: TextMeasurer; mono = false): seq[VisualLine] =
  ## Breaks text on '\n' and wraps softly to maxWidth when wordWrap is enabled.
  ## Single forward pass: the outer scan walks runes/bytes once to find each
  ## logical line end, and wrapped lines step grapheme cursors forward from
  ## the line start. No per-rune rescans from byte 0 (see ADR-011).
  ## Wrapping semantics are unchanged: a whole logical line that measures
  ## within maxWidth is one VisualLine; otherwise each segment grows by
  ## grapheme clusters, backs off to the last space when the next cluster
  ## does not fit, and always advances at least one cluster.
  result = @[]
  let totalRunes = int32(text.runeLen)
  var logicalIdx = 0'i32
  var byteIdx = 0
  var runeIdx = 0'i32

  while true:
    let lineStartByte = byteIdx
    let lineStartRune = runeIdx
    while byteIdx < text.len:
      if int32(text.runeAt(byteIdx)) == int32('\n'):
        break
      byteIdx += runeLenAt(text, byteIdx)
      inc runeIdx
    let logEnd = runeIdx
    let logSlice = if lineStartByte < byteIdx: text[lineStartByte ..< byteIdx] else: ""
    if not wordWrap or maxWidth <= 8.0'f32 or measure(logSlice, fontSize, fontWeight, mono) <= maxWidth:
      result.add(VisualLine(logicalIdx: logicalIdx, startRune: lineStartRune, endRune: logEnd,
                            isFirstInLogical: true, riRunBefore: 0'i32, text: logSlice))
    else:
      ## Collect grapheme-cluster boundaries for this logical line once, then
      ## binary-search each segment's fit width instead of measuring every
      ## growing prefix (exact same predicate for monotone measurers).
      var clusterEnds: seq[GraphemeCursor] = @[]
      var clusterFirst: seq[Rune] = @[]
      var scanCursor = GraphemeCursor(byteIdx: lineStartByte, runeIdx: lineStartRune, riRun: 0'i32)
      while scanCursor.runeIdx < logEnd:
        let step = advanceGraphemeCursor(text, scanCursor, totalRunes)
        var nxt = step.cursor
        if nxt.runeIdx <= scanCursor.runeIdx or nxt.byteIdx <= scanCursor.byteIdx:
          nxt.runeIdx = scanCursor.runeIdx + 1'i32
          nxt.byteIdx = min(scanCursor.byteIdx + 1, text.len)
        clusterEnds.add(nxt)
        clusterFirst.add(step.firstRune)
        scanCursor = nxt
      var segCursor = GraphemeCursor(byteIdx: lineStartByte, runeIdx: lineStartRune, riRun: 0'i32)
      var segIdx = 0
      var first = true
      while segIdx < clusterEnds.len:
        let remaining = clusterEnds.len - segIdx
        var bestT = 0
        var probe = 1
        var failed = false
        while probe <= remaining:
          let endCur = clusterEnds[segIdx + probe - 1]
          let cand = if segCursor.byteIdx < endCur.byteIdx:
                       text[segCursor.byteIdx ..< endCur.byteIdx]
                     else: ""
          if measure(cand, fontSize, fontWeight, mono) <= maxWidth:
            bestT = probe
            if probe == remaining: break
            probe = min(remaining, probe * 2)
          else:
            failed = true
            break
        if failed:
          var lo = bestT + 1
          var hi = probe - 1
          while lo <= hi:
            let mid = (lo + hi) div 2
            let endCur = clusterEnds[segIdx + mid - 1]
            let cand = if segCursor.byteIdx < endCur.byteIdx:
                         text[segCursor.byteIdx ..< endCur.byteIdx]
                       else: ""
            if measure(cand, fontSize, fontWeight, mono) <= maxWidth:
              bestT = mid
              lo = mid + 1
            else:
              hi = mid - 1
        if bestT == 0:
          bestT = 1 ## defensive: always advance at least one cluster
        elif bestT < remaining:
          var spaceT = bestT
          while spaceT > 0 and int32(clusterFirst[segIdx + spaceT - 1]) != int32(' '):
            dec spaceT
          if spaceT > 0:
            bestT = spaceT
        let endCur = clusterEnds[segIdx + bestT - 1]
        let segText = if segCursor.byteIdx < endCur.byteIdx:
                        text[segCursor.byteIdx ..< endCur.byteIdx]
                      else: ""
        result.add(VisualLine(logicalIdx: logicalIdx, startRune: segCursor.runeIdx,
                              endRune: endCur.runeIdx, isFirstInLogical: first,
                              riRunBefore: segCursor.riRun, text: segText))
        segCursor = endCur
        segIdx += bestT
        first = false
      if logEnd == lineStartRune:
        result.add(VisualLine(logicalIdx: logicalIdx, startRune: lineStartRune, endRune: logEnd,
                              isFirstInLogical: true, riRunBefore: 0'i32, text: ""))

    if byteIdx >= text.len:
      break
    byteIdx += 1
    inc runeIdx
    inc logicalIdx
    if byteIdx >= text.len:
      result.add(VisualLine(logicalIdx: logicalIdx, startRune: runeIdx, endRune: runeIdx,
                            isFirstInLogical: true, riRunBefore: 0'i32, text: ""))
      break

proc markTextChanged*(node: var InteractiveNode) {.inline.} =
  ## Core text mutators bump the revision so the wrap cache stays O(1) to validate.
  inc node.taState.textRevision

proc ensureTextAreaWrap*(node: var InteractiveNode; contentW, fontSize: float32;
                         fontWeight: int32; measure: TextMeasurer; mono = false) =
  ## Populates node.taState.wrapCacheLines for (text, contentW, fontSize,
  ## fontWeight, mono, wordWrap) when the cached key no longer matches.
  ## Validity is O(1): textRevision + byte length + string data pointer detect
  ## core mutations (revision bump) and direct text replacement (new buffer or
  ## length) without hashing the full document every frame. Callers read
  ## node.taState.wrapCacheLines directly after ensuring.
  let textBytes = int32(node.text.len)
  let textPtr = if node.text.len > 0: cast[uint64](node.text[0].addr) else: 0'u64
  let revision = node.taState.textRevision
  if node.taState.wrapCacheValid and
     node.taState.wrapCacheTextBytes == textBytes and
     node.taState.wrapCacheTextPtr == textPtr and
     node.taState.wrapCacheTextRevision == revision and
     node.taState.wrapCacheWidth == contentW and
     node.taState.wrapCacheFontSize == fontSize and
     node.taState.wrapCacheFontWeight == fontWeight and
     node.taState.wrapCacheMono == mono and
     node.taState.wrapCacheWordWrap == node.textArea.wordWrap:
    return
  node.taState.wrapCacheLines = wrapTextLines(node.text, contentW, fontSize, fontWeight,
                                              node.textArea.wordWrap, measure, mono)
  node.taState.wrapCacheTextBytes = textBytes
  node.taState.wrapCacheTextPtr = textPtr
  node.taState.wrapCacheTextRevision = revision
  node.taState.wrapCacheWidth = contentW
  node.taState.wrapCacheFontSize = fontSize
  node.taState.wrapCacheFontWeight = fontWeight
  node.taState.wrapCacheMono = mono
  node.taState.wrapCacheWordWrap = node.textArea.wordWrap
  node.taState.wrapCacheValid = true

var prefixWidthBuf {.threadvar.}: string

proc linePrefixWidth*(vLine: VisualLine; runeIdx: int32; fontSize: float32;
                      fontWeight: int32; measure: TextMeasurer; mono = false): float32 =
  ## Width of vLine.text up to document runeIdx, measured line-locally. Reuses
  ## a thread-local prefix buffer so per-frame caret/selection/decor lookups
  ## do not allocate a fresh substring each call.
  let total = vLine.endRune - vLine.startRune
  let local = clamp(runeIdx - vLine.startRune, 0'i32, total)
  if local <= 0'i32:
    return measure("", fontSize, fontWeight, mono)
  let byteEnd = if local >= total: vLine.text.len else: runeByteOffset(vLine.text, local)
  if byteEnd <= 0:
    return measure("", fontSize, fontWeight, mono)
  prefixWidthBuf.setLen(byteEnd)
  copyMem(prefixWidthBuf[0].addr, vLine.text[0].addr, byteEnd)
  result = measure(prefixWidthBuf, fontSize, fontWeight, mono)

proc caretAtLineX*(vLine: VisualLine; relX, fontSize: float32;
                   fontWeight: int32; measure: TextMeasurer; mono = false): int32 =
  ## Maps relX within one VisualLine to a grapheme boundary via binary-search
  ## cumulative prefix advances (cursor seeded with the line's riRunBefore).
  if relX <= 0.0'f32:
    return vLine.startRune
  let totalLocal = vLine.endRune - vLine.startRune
  if totalLocal <= 0'i32:
    return vLine.endRune
  var bounds: seq[tuple[r: int32; b: int]] = @[(0'i32, 0)]
  var cursor = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: vLine.riRunBefore)
  while cursor.runeIdx < totalLocal:
    let before = cursor.runeIdx
    cursor = advanceGraphemeCursor(vLine.text, cursor, totalLocal).cursor
    if cursor.runeIdx <= before:
      inc cursor.runeIdx
      cursor.byteIdx = min(cursor.byteIdx + 1, vLine.text.len)
    bounds.add((cursor.runeIdx, cursor.byteIdx))
  let n = bounds.len - 1
  if n <= 0:
    return vLine.endRune
  var lo = 1
  var hi = n
  var found = -1
  while lo <= hi:
    let mid = (lo + hi) div 2
    let prevB = bounds[mid - 1].b
    let p0 = if mid == 1: 0.0'f32
             elif prevB > 0: measure(vLine.text[0 ..< prevB], fontSize, fontWeight, mono)
             else: 0.0'f32
    let curB = bounds[mid].b
    let p1 = if curB > 0: measure(vLine.text[0 ..< curB], fontSize, fontWeight, mono)
             else: measure("", fontSize, fontWeight, mono)
    if relX < (p0 + p1) * 0.5'f32:
      found = mid
      hi = mid - 1
    else:
      lo = mid + 1
  if found < 0:
    return vLine.endRune
  result = vLine.startRune + bounds[found - 1].r

proc visualLineForCaret*(vLines: openArray[VisualLine]; caretRune: int32): int =
  ## Lines are ordered by startRune; the last line starting at/before the caret
  ## is the one containing it (wrapped boundaries continue onto the next line).
  if vLines.len == 0:
    return 0
  var lo = 0
  var hi = vLines.high
  var ans = 0
  while lo <= hi:
    let mid = (lo + hi) div 2
    if vLines[mid].startRune <= caretRune:
      ans = mid
      lo = mid + 1
    else:
      hi = mid - 1
  if caretRune >= vLines[ans].startRune and caretRune <= vLines[ans].endRune:
    return ans
  result = max(0, vLines.high)


include ./text_wrap_decorations_inc
