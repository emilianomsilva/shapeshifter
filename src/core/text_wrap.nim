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
      var segCursor = GraphemeCursor(byteIdx: lineStartByte, runeIdx: lineStartRune, riRun: 0'i32)
      var pos = lineStartRune
      var first = true
      while pos < logEnd:
        let segStartCursor = segCursor
        var bestEnd = pos
        var bestCursor = segCursor
        var lastSpaceEnd = -1'i32
        var lastSpaceCursor = segCursor
        var curCursor = segCursor
        var firstNxt = -1'i32
        var firstCursor = segCursor
        while curCursor.runeIdx < logEnd:
          let step = advanceGraphemeCursor(text, curCursor, totalRunes)
          curCursor = step.cursor
          let nxt = curCursor.runeIdx
          if firstNxt < 0'i32:
            firstNxt = nxt
            firstCursor = curCursor
          let cand = if segStartCursor.byteIdx < curCursor.byteIdx:
                       text[segStartCursor.byteIdx ..< curCursor.byteIdx]
                     else: ""
          if measure(cand, fontSize, fontWeight, mono) > maxWidth:
            break
          bestEnd = nxt
          bestCursor = curCursor
          if int32(step.firstRune) == int32(' '):
            lastSpaceEnd = nxt
            lastSpaceCursor = curCursor
        if bestEnd == pos:
          bestEnd = firstNxt
          bestCursor = firstCursor
          if bestEnd <= pos: ## defensive: never emit a zero-width segment
            bestEnd = pos + 1'i32
            bestCursor = GraphemeCursor(byteIdx: min(segStartCursor.byteIdx + 1, text.len),
                                         runeIdx: bestEnd, riRun: segStartCursor.riRun)
        elif bestEnd < logEnd and lastSpaceEnd > pos:
          bestEnd = lastSpaceEnd
          bestCursor = lastSpaceCursor
        let segText = if segStartCursor.byteIdx < bestCursor.byteIdx:
                        text[segStartCursor.byteIdx ..< bestCursor.byteIdx]
                      else: ""
        result.add(VisualLine(logicalIdx: logicalIdx, startRune: pos, endRune: bestEnd,
                              isFirstInLogical: first, riRunBefore: segStartCursor.riRun,
                              text: segText))
        segCursor = bestCursor
        pos = bestEnd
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

func textHash64(s: string): uint64 =
  ## FNV-1a 64 over the raw bytes (cache key only; see ADR-011).
  var h = 0xcbf29ce484222325'u64
  for i in 0 ..< s.len:
    h = (h xor uint64(uint8(s[i]))) * 0x100000001b3'u64
  result = h

proc ensureTextAreaWrap*(node: var InteractiveNode; contentW, fontSize: float32;
                         fontWeight: int32; measure: TextMeasurer; mono = false) =
  ## Populates node.taState.wrapCacheLines for (text, contentW, fontSize,
  ## fontWeight, mono, wordWrap) when the cached key no longer matches. The text
  ## key is byte length plus a 64-bit FNV-1a hash, so any text mutation is
  ## detected without a version counter on every edit path. Callers read
  ## node.taState.wrapCacheLines directly after ensuring.
  let hash = textHash64(node.text)
  let textBytes = int32(node.text.len)
  if node.taState.wrapCacheValid and
     node.taState.wrapCacheTextBytes == textBytes and
     node.taState.wrapCacheHashLo == uint32(hash) and
     node.taState.wrapCacheHashHi == uint32(hash shr 32) and
     node.taState.wrapCacheWidth == contentW and
     node.taState.wrapCacheFontSize == fontSize and
     node.taState.wrapCacheFontWeight == fontWeight and
     node.taState.wrapCacheMono == mono and
     node.taState.wrapCacheWordWrap == node.textArea.wordWrap:
    return
  node.taState.wrapCacheLines = wrapTextLines(node.text, contentW, fontSize, fontWeight,
                                              node.textArea.wordWrap, measure, mono)
  node.taState.wrapCacheTextBytes = textBytes
  node.taState.wrapCacheHashLo = uint32(hash)
  node.taState.wrapCacheHashHi = uint32(hash shr 32)
  node.taState.wrapCacheWidth = contentW
  node.taState.wrapCacheFontSize = fontSize
  node.taState.wrapCacheFontWeight = fontWeight
  node.taState.wrapCacheMono = mono
  node.taState.wrapCacheWordWrap = node.textArea.wordWrap
  node.taState.wrapCacheValid = true

proc visualLineForCaret*(vLines: openArray[VisualLine]; caretRune: int32): int =
  for i in 0 .. vLines.high:
    let vl = vLines[i]
    if caretRune >= vl.startRune and caretRune <= vl.endRune:
      if caretRune == vl.endRune and i < vLines.high and
         vLines[i + 1].logicalIdx == vl.logicalIdx and vLines[i + 1].startRune == caretRune:
        continue
      return i
  result = max(0, vLines.high)

type
  DecorationSegment* = object
    ## Resolved style for one grapheme-aligned slice of a VisualLine
    ## (runtime-only, computed by decorationSegmentsForVisualLine). Range is
    ## half-open document rune coordinates inside the source line. Colors are
    ## zero when the matching has* flag is false.
    startRune*: int32
    endRune*: int32
    hasFgColor*: bool
    fgColor*: Color
    hasBgColor*: bool
    bgColor*: Color
    underlineKind*: UnderlineKind
    hasUnderlineColor*: bool
    underlineColor*: Color

  SnappedDecoration = object
    startRune*: int32
    endRune*: int32
    run: DecorationRun

func graphemeBoundariesForLine(vl: VisualLine): seq[int32] =
  ## Line-local grapheme boundary rune offsets (0 ..< totalLocal), stepping a
  ## GraphemeCursor seeded with vl.riRunBefore over vl.text only.
  result = @[0'i32]
  let totalLocal = vl.endRune - vl.startRune
  if totalLocal <= 0'i32:
    return
  var cursor = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: vl.riRunBefore)
  while cursor.runeIdx < totalLocal:
    let before = cursor.runeIdx
    cursor = advanceGraphemeCursor(vl.text, cursor, totalLocal).cursor
    if cursor.runeIdx <= before: ## defensive: always progress
      cursor.runeIdx = before + 1'i32
      cursor.byteIdx = min(cursor.byteIdx + 1, vl.text.len)
    result.add(cursor.runeIdx)
  if result[^1] != totalLocal:
    result.add(totalLocal)

func snapBoundaryDown(boundaries: openArray[int32]; localRune: int32): int32 =
  ## Largest grapheme boundary at or before localRune (0 for an empty list).
  result = 0'i32
  for b in boundaries:
    if b <= localRune:
      result = b
    else:
      break

func snapBoundaryUp(boundaries: openArray[int32]; localRune: int32): int32 =
  ## Smallest grapheme boundary at or after localRune.
  result = if boundaries.len > 0: boundaries[^1] else: localRune
  for b in boundaries:
    if b >= localRune:
      result = b
      break

func sameDecorationStyle(a, b: DecorationSegment): bool {.inline.} =
  a.hasFgColor == b.hasFgColor and (not a.hasFgColor or a.fgColor == b.fgColor) and
    a.hasBgColor == b.hasBgColor and (not a.hasBgColor or a.bgColor == b.bgColor) and
    a.underlineKind == b.underlineKind and
    a.hasUnderlineColor == b.hasUnderlineColor and
    (not a.hasUnderlineColor or a.underlineColor == b.underlineColor)

proc decorationSegmentsForVisualLine*(vl: VisualLine;
                                      decorations: openArray[DecorationRun]): seq[DecorationSegment] =
  ## Segments one VisualLine at decoration boundaries (ADR-011 follow-up).
  ## Policy: decorations are caller-owned runtime data; this proc clips and
  ## snaps copies only and never rewrites the stored runs (callers must shift
  ## or clear them on edit/undo themselves). Each run is clipped to the line,
  ## empty/inverted/out-of-range runs are ignored, and surviving edges snap
  ## OUTWARD to grapheme boundaries so a cluster is never split. Precedence
  ## is per-property, later runs winning: fg from the last hasFgColor run, bg
  ## from the last hasBgColor run, and underline (kind + optional color) as a
  ## unit from the last run with underlineKind != ukNone (ukNone sets nothing;
  ## hasUnderlineColor without a kind is ignored). Adjacent slices with the
  ## same resolved style coalesce. An empty line yields no segments; a line
  ## with no overlapping run yields one default-styled segment.
  result = @[]
  if vl.endRune <= vl.startRune or vl.text.len == 0:
    return
  var clipped: seq[SnappedDecoration] = @[]
  if decorations.len > 0:
    let boundaries = graphemeBoundariesForLine(vl)
    for run in decorations:
      if run.endRune <= run.startRune:
        continue
      let s0 = max(run.startRune, vl.startRune)
      let e0 = min(run.endRune, vl.endRune)
      if e0 <= s0:
        continue
      let snappedStart = vl.startRune + snapBoundaryDown(boundaries, s0 - vl.startRune)
      let snappedEnd = vl.startRune + snapBoundaryUp(boundaries, e0 - vl.startRune)
      if snappedEnd <= snappedStart:
        continue
      clipped.add(SnappedDecoration(startRune: snappedStart, endRune: snappedEnd, run: run))
  if clipped.len == 0:
    result.add(DecorationSegment(startRune: vl.startRune, endRune: vl.endRune,
                                 underlineKind: ukNone))
    return
  var points: seq[int32] = @[vl.startRune, vl.endRune]
  for c in clipped:
    points.add(c.startRune)
    points.add(c.endRune)
  points.sort()
  var uniq: seq[int32] = @[]
  for p in points:
    if uniq.len == 0 or uniq[^1] != p:
      uniq.add(p)
  for i in 0 ..< uniq.len - 1:
    let segStart = uniq[i]
    let segEnd = uniq[i + 1]
    if segEnd <= segStart:
      continue
    var seg = DecorationSegment(startRune: segStart, endRune: segEnd, underlineKind: ukNone)
    for c in clipped:
      if c.startRune <= segStart and segEnd <= c.endRune:
        if c.run.hasFgColor:
          seg.hasFgColor = true
          seg.fgColor = c.run.fgColor
        if c.run.hasBgColor:
          seg.hasBgColor = true
          seg.bgColor = c.run.bgColor
        if c.run.underlineKind != ukNone:
          seg.underlineKind = c.run.underlineKind
          seg.hasUnderlineColor = c.run.hasUnderlineColor
          seg.underlineColor = if c.run.hasUnderlineColor: c.run.underlineColor
                               else: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
    if result.len > 0 and result[^1].endRune == seg.startRune and
       sameDecorationStyle(result[^1], seg):
      result[^1].endRune = seg.endRune
    else:
      result.add(seg)
