## Pure UTF-8 rune indexing, UAX #29 grapheme clusters, and word-boundary helpers.
## Layer 2 (core): guarantees zero byte-slicing corruption on multi-byte strings.

import std/unicode

func runeByteOffset*(s: string; targetRune: int32): int =
  ## Converts a 0-based Unicode code-point index into a UTF-8 byte offset.
  if targetRune <= 0'i32:
    return 0
  var rIdx = 0'i32
  var bIdx = 0
  while bIdx < s.len and rIdx < targetRune:
    bIdx += runeLenAt(s, bIdx)
    inc rIdx
  result = bIdx

func runeSlice*(s: string; startRune, endRune: int32): string =
  ## Extracts the half-open rune interval [startRune, endRune) safely.
  if endRune <= startRune:
    return ""
  let sByte = runeByteOffset(s, startRune)
  let eByte = runeByteOffset(s, endRune)
  if sByte >= eByte:
    return ""
  result = s[sByte ..< eByte]

func isWordRune*(r: Rune): bool {.inline.} =
  let u = int32(r)
  if u == int32('_') or (u >= int32('0') and u <= int32('9')):
    return true
  result = isAlpha(r)

func runeAtIndex*(s: string; targetRune: int32): Rune =
  let bIdx = runeByteOffset(s, targetRune)
  result = s.runeAt(bIdx)

func isExtendOrMark*(r: Rune): bool {.inline.} =
  ## Combining marks, variation selectors, ZWNJ, SpacingMark, and extenders (UAX #29 GB9/GB9a).
  let cp = uint32(r)
  cp == 0x200C'u32 or
    (cp >= 0x0300'u32 and cp <= 0x036F'u32) or (cp >= 0x0483'u32 and cp <= 0x0489'u32) or
    (cp >= 0x0591'u32 and cp <= 0x05C7'u32) or (cp >= 0x0610'u32 and cp <= 0x061A'u32) or
    (cp >= 0x064B'u32 and cp <= 0x065F'u32) or cp == 0x0670'u32 or
    (cp >= 0x0900'u32 and cp <= 0x0903'u32) or (cp >= 0x093A'u32 and cp <= 0x094F'u32) or
    (cp >= 0x0962'u32 and cp <= 0x0963'u32) or (cp >= 0x0981'u32 and cp <= 0x0983'u32) or
    (cp >= 0x09BC'u32 and cp <= 0x09C4'u32) or (cp >= 0x0B82'u32 and cp <= 0x0BC2'u32) or
    (cp >= 0x0BC6'u32 and cp <= 0x0BCD'u32) or cp == 0x0E31'u32 or
    (cp >= 0x0E33'u32 and cp <= 0x0E3A'u32) or (cp >= 0x0E47'u32 and cp <= 0x0E4E'u32) or
    (cp >= 0x1AB0'u32 and cp <= 0x1AFF'u32) or (cp >= 0x1DC0'u32 and cp <= 0x1DFF'u32) or
    (cp >= 0x20D0'u32 and cp <= 0x20FF'u32) or (cp >= 0xFE00'u32 and cp <= 0xFE0F'u32) or
    (cp >= 0xFE20'u32 and cp <= 0xFE2F'u32) or (cp >= 0x1F3FB'u32 and cp <= 0x1F3FF'u32) or
    (cp >= 0xE0020'u32 and cp <= 0xE007F'u32) or (cp >= 0xE0100'u32 and cp <= 0xE01EF'u32)

func isPrepend*(r: Rune): bool {.inline.} =
  ## UAX #29 GB9b Prepend characters.
  let cp = uint32(r)
  (cp >= 0x0600'u32 and cp <= 0x0605'u32) or cp == 0x06DD'u32 or
    cp == 0x070F'u32 or (cp >= 0x0890'u32 and cp <= 0x0891'u32) or
    cp == 0x08E2'u32 or cp == 0x110BD'u32 or cp == 0x110CD'u32

func isExtendedPictographic*(r: Rune): bool {.inline.} =
  ## UAX #29 Extended_Pictographic subset for GB11 ZWJ emoji sequences.
  let cp = uint32(r)
  (cp >= 0x1F000'u32 and cp <= 0x1FAFF'u32) or
    (cp >= 0x2600'u32 and cp <= 0x27BF'u32) or
    (cp >= 0x231A'u32 and cp <= 0x23FF'u32) or
    (cp >= 0x2B50'u32 and cp <= 0x2B55'u32) or
    (cp >= 0x25AA'u32 and cp <= 0x25FE'u32) or
    (cp >= 0x2194'u32 and cp <= 0x21AA'u32) or
    cp in [0x203C'u32, 0x2049'u32, 0x2122'u32, 0x2139'u32, 0x24C2'u32,
           0x2934'u32, 0x2935'u32, 0x3030'u32, 0x303D'u32, 0x3297'u32, 0x3299'u32]

type
  HangulKind = enum
    hkNone, hkL, hkV, hkT, hkLV, hkLVT

func hangulKind(r: Rune): HangulKind {.inline.} =
  let cp = uint32(r)
  if (cp >= 0x1100'u32 and cp <= 0x115F'u32) or (cp >= 0xA960'u32 and cp <= 0xA97C'u32):
    return hkL
  if (cp >= 0x1160'u32 and cp <= 0x11A7'u32) or (cp >= 0xD7B0'u32 and cp <= 0xD7C6'u32):
    return hkV
  if (cp >= 0x11A8'u32 and cp <= 0x11FF'u32) or (cp >= 0xD7CB'u32 and cp <= 0xD7FB'u32):
    return hkT
  if cp >= 0xAC00'u32 and cp <= 0xD7A3'u32:
    return if ((cp - 0xAC00'u32) mod 28'u32) == 0'u32: hkLV else: hkLVT
  hkNone

func hangulJoins(prev, next: HangulKind): bool {.inline.} =
  case prev
  of hkL: next in {hkL, hkV, hkLV, hkLVT}
  of hkLV, hkV: next in {hkV, hkT}
  of hkLVT, hkT: next == hkT
  of hkNone: false

func isRegionalIndicator*(r: Rune): bool {.inline.} =
  let cp = uint32(r)
  cp >= 0x1F1E6'u32 and cp <= 0x1F1FF'u32

func isZwj(r: Rune): bool {.inline.} =
  uint32(r) == 0x200D'u32

func isWordContinuation*(r: Rune): bool {.inline.} =
  ## Extend / ZWJ runes never start a new word: they continue the cluster they
  ## attach to (AUDIT IMP-08 — Ctrl+Left/Right and double-click used to split
  ## a base letter from its combining marks).
  isExtendOrMark(r) or isZwj(r)

type
  GraphemeCursor* = object
    ## Sequential grapheme-scan position: byteIdx/runeIdx of the next
    ## cluster start, plus riRun = number of consecutive regional-indicator
    ## runes immediately before runeIdx (pairing state for UAX #29).
    ## Stepping a cursor never rescans from byte 0.
    byteIdx*: int
    runeIdx*: int32
    riRun*: int32

  GraphemeStep* = object
    ## Result of advancing a GraphemeCursor by one cluster.
    cursor*: GraphemeCursor
    firstRune*: Rune

func consumeCursorRune(s: string; cursor: GraphemeCursor):
    tuple[cursor: GraphemeCursor, rune: Rune] =
  ## Decodes the single rune at cursor.byteIdx and moves one rune forward.
  ## Caller must guarantee cursor.byteIdx < s.len.
  result.rune = s.runeAt(cursor.byteIdx)
  result.cursor = GraphemeCursor(
    byteIdx: cursor.byteIdx + runeLenAt(s, cursor.byteIdx),
    runeIdx: cursor.runeIdx + 1'i32, riRun: cursor.riRun)

func graphemeCursorAt*(s: string; runeIdx: int32; totalRunes: int32): GraphemeCursor =
  ## Positions a cursor at runeIdx with one forward scan from byte 0;
  ## riRun is the regional-indicator run immediately before runeIdx.
  let pos = clamp(runeIdx, 0'i32, totalRunes)
  result = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
  var riSuffix = 0'i32
  while result.runeIdx < pos:
    let (afterRune, r) = consumeCursorRune(s, result)
    result = afterRune
    if isRegionalIndicator(r):
      inc riSuffix
    else:
      riSuffix = 0'i32
  result.riRun = riSuffix

func advanceGraphemeCursor*(s: string; cursor: GraphemeCursor;
                             totalRunes: int32): GraphemeStep =
  ## Steps one UAX #29 extended grapheme cluster from cursor, exactly as
  ## nextGraphemeBoundary(s, cursor.runeIdx) would, but by decoding runes
  ## forward from cursor.byteIdx only. Requires cursor.runeIdx < totalRunes
  ## for a real step; at/past the end the cursor is returned unchanged.
  result.firstRune = Rune(0'i32)
  result.cursor = cursor
  if cursor.runeIdx >= totalRunes or cursor.byteIdx >= s.len:
    return
  let startRiRun = cursor.riRun
  var cur = cursor
  var consumed = 0'i32
  var riSuffix = 0'i32
  var (afterFirst, firstRune) = consumeCursorRune(s, cur)
  cur = afterFirst
  result.firstRune = firstRune
  inc consumed
  while isPrepend(firstRune) and cur.runeIdx < totalRunes and cur.byteIdx < s.len:
    let (afterNext, nextRune) = consumeCursorRune(s, cur)
    cur = afterNext
    firstRune = nextRune
    inc consumed
  if isRegionalIndicator(firstRune):
    riSuffix = 1'i32
  if int32(firstRune) == int32('\r') and cur.runeIdx < totalRunes and
     cur.byteIdx < s.len and int32(s.runeAt(cur.byteIdx)) == int32('\n'):
    let (afterLf, _) = consumeCursorRune(s, cur)
    cur = afterLf
    inc consumed
    cur.riRun = 0'i32
    result.cursor = cur
    return
  var prevHk = hangulKind(firstRune)
  while prevHk != hkNone and cur.runeIdx < totalRunes and cur.byteIdx < s.len:
    let nextHk = hangulKind(s.runeAt(cur.byteIdx))
    if not hangulJoins(prevHk, nextHk):
      break
    let (afterH, _) = consumeCursorRune(s, cur)
    cur = afterH
    prevHk = nextHk
    inc consumed
    riSuffix = 0'i32
  if isRegionalIndicator(firstRune) and (startRiRun mod 2) == 0 and
     cur.runeIdx < totalRunes and cur.byteIdx < s.len and
     isRegionalIndicator(s.runeAt(cur.byteIdx)):
    let (afterPair, pairRune) = consumeCursorRune(s, cur)
    cur = afterPair
    inc consumed
    if isRegionalIndicator(pairRune):
      inc riSuffix
  var hasExtPic = isExtendedPictographic(firstRune)
  while cur.runeIdx < totalRunes and cur.byteIdx < s.len:
    let nxt = s.runeAt(cur.byteIdx)
    if isExtendOrMark(nxt):
      let (afterExt, extRune) = consumeCursorRune(s, cur)
      cur = afterExt
      inc consumed
      if isRegionalIndicator(extRune):
        inc riSuffix
      else:
        riSuffix = 0'i32
    elif isZwj(nxt):
      let (afterZwj, zwjRune) = consumeCursorRune(s, cur)
      cur = afterZwj
      inc consumed
      if isRegionalIndicator(zwjRune):
        inc riSuffix
      else:
        riSuffix = 0'i32
      if hasExtPic and cur.runeIdx < totalRunes and cur.byteIdx < s.len and
         isExtendedPictographic(s.runeAt(cur.byteIdx)):
        let (afterNext, nextRune) = consumeCursorRune(s, cur)
        cur = afterNext
        inc consumed
        hasExtPic = true
        if isRegionalIndicator(nextRune):
          inc riSuffix
        else:
          riSuffix = 0'i32
    else:
      break
  cur.riRun = if riSuffix == consumed: startRiRun + riSuffix else: riSuffix
  result.cursor = cur

func nextGraphemeBoundary*(s: string; runeIdx: int32): int32 =
  ## Steps forward one UAX #29 extended grapheme cluster from runeIdx.
  let total = int32(s.runeLen)
  let pos = clamp(runeIdx, 0'i32, total)
  if pos >= total:
    return total
  result = advanceGraphemeCursor(s, graphemeCursorAt(s, pos, total), total).cursor.runeIdx

func prevGraphemeBoundary*(s: string; runeIdx: int32): int32 =
  ## Steps backward one UAX #29 extended grapheme cluster before runeIdx.
  let total = int32(s.runeLen)
  let pos = clamp(runeIdx, 0'i32, total)
  if pos <= 0'i32:
    return 0'i32
  var cur = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
  var prev = 0'i32
  while cur.runeIdx < pos:
    prev = cur.runeIdx
    cur = advanceGraphemeCursor(s, cur, total).cursor
  result = prev

func graphemeCount*(s: string): int32 =
  ## Returns the total count of UAX #29 grapheme clusters in UTF-8 string s.
  let total = int32(s.runeLen)
  var cur = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
  while cur.runeIdx < total:
    cur = advanceGraphemeCursor(s, cur, total).cursor
    inc result

func prevWordBoundary*(s: string; caretRune: int32): int32 =
  ## Returns the rune index of the start of the previous word (for Ctrl+Left).
  let total = int32(s.runeLen)
  var pos = clamp(caretRune, 0'i32, total)
  if pos == 0'i32:
    return 0'i32
  while pos > 0'i32 and isWhiteSpace(runeAtIndex(s, pos - 1'i32)):
    dec pos
  if pos > 0'i32:
    var probe = pos - 1'i32
    while probe > 0'i32 and isWordContinuation(runeAtIndex(s, probe)):
      dec probe
    let wordMode = isWordRune(runeAtIndex(s, probe))
    while pos > 0'i32:
      let r = runeAtIndex(s, pos - 1'i32)
      if isWordContinuation(r): dec pos; continue
      if isWhiteSpace(r) or isWordRune(r) != wordMode:
        break
      dec pos
  result = pos

func nextWordBoundary*(s: string; caretRune: int32): int32 =
  ## Returns the rune index past the end of the next word (for Ctrl+Right).
  let total = int32(s.runeLen)
  var pos = clamp(caretRune, 0'i32, total)
  if pos >= total:
    return total
  if isWordRune(runeAtIndex(s, pos)):
    while pos < total:
      let r = runeAtIndex(s, pos)
      if isWordContinuation(r) or isWordRune(r): inc pos
      else: break
  elif not isWhiteSpace(runeAtIndex(s, pos)):
    while pos < total:
      let r = runeAtIndex(s, pos)
      if isWordContinuation(r): inc pos; continue
      if isWhiteSpace(r) or isWordRune(r):
        break
      inc pos
  while pos < total and isWhiteSpace(runeAtIndex(s, pos)):
    inc pos
  result = pos

func wordRangeAt*(s: string; caretRune: int32): tuple[startRune, endRune: int32] =
  ## Returns the contiguous word or whitespace span around caretRune (double-click).
  let total = int32(s.runeLen)
  if total == 0'i32:
    return (0'i32, 0'i32)
  var probe = clamp(caretRune, 0'i32, total - 1'i32)
  ## Probe the cluster base, not a combining mark inside it.
  while probe > 0'i32 and isWordContinuation(runeAtIndex(s, probe)):
    dec probe
  let r0 = runeAtIndex(s, probe)
  let isWs = isWhiteSpace(r0)
  let isWd = isWordRune(r0)
  var startR = probe
  var endR = probe + 1'i32
  while startR > 0'i32:
    let r = runeAtIndex(s, startR - 1'i32)
    if isWordContinuation(r): dec startR; continue
    if isWhiteSpace(r) != isWs or isWordRune(r) != isWd:
      break
    dec startR
  while endR < total:
    let r = runeAtIndex(s, endR)
    if isWordContinuation(r): inc endR; continue
    if isWhiteSpace(r) != isWs or isWordRune(r) != isWd:
      break
    inc endR
  result = (startR, endR)
