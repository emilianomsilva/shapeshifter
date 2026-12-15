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
