## Pure UTF-8 rune indexing and word-boundary helpers using std/unicode.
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

func isWordRune(r: Rune): bool {.inline.} =
  let u = int32(r)
  if u == int32('_') or (u >= int32('0') and u <= int32('9')):
    return true
  result = isAlpha(r)

func runeAtIndex(s: string; targetRune: int32): Rune =
  let bIdx = runeByteOffset(s, targetRune)
  result = s.runeAt(bIdx)

func prevWordBoundary*(s: string; caretRune: int32): int32 =
  ## Returns the rune index of the start of the previous word (for Ctrl+Left).
  let total = int32(s.runeLen)
  var pos = clamp(caretRune, 0'i32, total)
  if pos == 0'i32:
    return 0'i32
  while pos > 0'i32 and isWhiteSpace(runeAtIndex(s, pos - 1'i32)):
    dec pos
  if pos > 0'i32:
    let wordMode = isWordRune(runeAtIndex(s, pos - 1'i32))
    while pos > 0'i32:
      let r = runeAtIndex(s, pos - 1'i32)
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
    while pos < total and isWordRune(runeAtIndex(s, pos)):
      inc pos
  elif not isWhiteSpace(runeAtIndex(s, pos)):
    while pos < total:
      let r = runeAtIndex(s, pos)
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
  let probe = clamp(caretRune, 0'i32, total - 1'i32)
  let r0 = runeAtIndex(s, probe)
  let isWs = isWhiteSpace(r0)
  let isWd = isWordRune(r0)
  var startR = probe
  var endR = probe + 1'i32
  while startR > 0'i32:
    let r = runeAtIndex(s, startR - 1'i32)
    if isWhiteSpace(r) != isWs or isWordRune(r) != isWd:
      break
    dec startR
  while endR < total:
    let r = runeAtIndex(s, endR)
    if isWhiteSpace(r) != isWs or isWordRune(r) != isWd:
      break
    inc endR
  result = (startR, endR)
