## Terminal style state (ADR-019): ANSI palette, SGR application, DEC
## graphics charset, cursor save/restore, alternate screen, full reset.
## Extracted from terminal_parser.nim to respect the 350-line file policy.

import std/unicode
import contracts/[geometry, terminal_types]
import ./terminal_grid

export terminal_grid

const
  AnsiPaletteHex: array[16, uint32] = [
    0x000000'u32, 0xCD0000'u32, 0x00CD00'u32, 0xCDCD00'u32,
    0x0000EE'u32, 0xCD00CD'u32, 0x00CDCD'u32, 0xE5E5E5'u32,
    0x7F7F7F'u32, 0xFF0000'u32, 0x00FF00'u32, 0xFFFF00'u32,
    0x5C5CFF'u32, 0xFF00FF'u32, 0x00FFFF'u32, 0xFFFFFF'u32
  ]

proc paletteColor*(idx: int32): Color =
  let v = AnsiPaletteHex[clamp(idx, 0'i32, 15'i32).int]
  Color(r: uint8((v shr 16) and 0xFF'u32), g: uint8((v shr 8) and 0xFF'u32),
        b: uint8(v and 0xFF'u32), a: 255'u8)

proc color256*(idx: int32): Color =
  if idx < 16'i32:
    return paletteColor(idx)
  if idx < 232'i32:
    let v = idx - 16'i32
    let levels: array[6, uint8] = [0'u8, 95'u8, 135'u8, 175'u8, 215'u8, 255'u8]
    return Color(r: levels[int(v div 36'i32)], g: levels[int((v div 6'i32) mod 6'i32)],
                 b: levels[int(v mod 6'i32)], a: 255'u8)
  let g = uint8(8 + 10 * clamp(idx - 232'i32, 0'i32, 23'i32))
  Color(r: g, g: g, b: g, a: 255'u8)

proc runeWidth*(r: Rune): int32 =
  ## 0 = combining/zero-width, 2 = wide (East Asian), 1 = normal.
  let cp = int32(r)
  if cp == 0'i32:
    return 0'i32
  if (cp >= 0x0300'i32 and cp <= 0x036F'i32) or
     (cp >= 0x0483'i32 and cp <= 0x0489'i32) or
     (cp >= 0x0591'i32 and cp <= 0x05BD'i32) or
     (cp >= 0x0610'i32 and cp <= 0x061A'i32) or
     (cp >= 0x064B'i32 and cp <= 0x065F'i32) or
     (cp >= 0x200B'i32 and cp <= 0x200F'i32) or
     (cp >= 0x20D0'i32 and cp <= 0x20FF'i32) or
     (cp >= 0xFE00'i32 and cp <= 0xFE0F'i32) or
     (cp >= 0xFE20'i32 and cp <= 0xFE2F'i32):
    return 0'i32
  if (cp >= 0x1100'i32 and cp <= 0x115F'i32) or
     (cp >= 0x2E80'i32 and cp <= 0xA4CF'i32 and cp != 0x303F'i32) or
     (cp >= 0xAC00'i32 and cp <= 0xD7A3'i32) or
     (cp >= 0xF900'i32 and cp <= 0xFAFF'i32) or
     (cp >= 0xFE30'i32 and cp <= 0xFE6F'i32) or
     (cp >= 0xFF00'i32 and cp <= 0xFF60'i32) or
     (cp >= 0xFFE0'i32 and cp <= 0xFFE6'i32) or
     (cp >= 0x1F300'i32 and cp <= 0x1FAFF'i32) or
     (cp >= 0x20000'i32 and cp <= 0x3FFFD'i32):
    return 2'i32
  1'i32

proc decGraphicsRune*(cp: int32): Rune =
  ## DEC special graphics (right half) for bytes 0x5f..0x7e.
  case cp
  of 0x60'i32: Rune(0x25C6)
  of 0x61'i32: Rune(0x2592)
  of 0x62'i32: Rune(0x2409)
  of 0x63'i32: Rune(0x240C)
  of 0x64'i32: Rune(0x240D)
  of 0x65'i32: Rune(0x240A)
  of 0x66'i32: Rune(0x00B0)
  of 0x67'i32: Rune(0x00B1)
  of 0x68'i32: Rune(0x2424)
  of 0x69'i32: Rune(0x240B)
  of 0x6A'i32: Rune(0x2518)
  of 0x6B'i32: Rune(0x2510)
  of 0x6C'i32: Rune(0x250C)
  of 0x6D'i32: Rune(0x2514)
  of 0x6E'i32: Rune(0x253C)
  of 0x6F'i32: Rune(0x23BA)
  of 0x70'i32: Rune(0x23BB)
  of 0x71'i32: Rune(0x2500)
  of 0x72'i32: Rune(0x23BC)
  of 0x73'i32: Rune(0x23BD)
  of 0x74'i32: Rune(0x251C)
  of 0x75'i32: Rune(0x2524)
  of 0x76'i32: Rune(0x2534)
  of 0x77'i32: Rune(0x252C)
  of 0x78'i32: Rune(0x2502)
  of 0x79'i32: Rune(0x2264)
  of 0x7A'i32: Rune(0x2265)
  of 0x7B'i32: Rune(0x03C0)
  of 0x7C'i32: Rune(0x2260)
  of 0x7D'i32: Rune(0x00A3)
  of 0x7E'i32: Rune(0x00B7)
  else: Rune(cp)

proc resetAttrs*(host: TerminalHost) =
  host.curFg = Color()
  host.curBg = Color()
  host.curBold = false
  host.curDim = false
  host.curItalic = false
  host.curUnderline = false
  host.curStrike = false
  host.curReverse = false

proc saveCursor*(host: TerminalHost) =
  host.savedX = host.cursorX
  host.savedY = host.cursorY
  host.savedFg = host.curFg
  host.savedBg = host.curBg
  host.savedBold = host.curBold
  host.savedDim = host.curDim
  host.savedItalic = host.curItalic
  host.savedUnderline = host.curUnderline
  host.savedStrike = host.curStrike
  host.savedReverse = host.curReverse
  host.savedDecCharset = host.decCharset

proc restoreCursor*(host: TerminalHost) =
  host.cursorX = host.savedX
  host.cursorY = host.savedY
  host.curFg = host.savedFg
  host.curBg = host.savedBg
  host.curBold = host.savedBold
  host.curDim = host.savedDim
  host.curItalic = host.savedItalic
  host.curUnderline = host.savedUnderline
  host.curStrike = host.savedStrike
  host.curReverse = host.savedReverse
  host.decCharset = host.savedDecCharset
  host.wrapPending = false
  host.clampCursor()

proc enterAltScreen*(host: TerminalHost; saveCursorFirst: bool) =
  if host.altActive:
    return
  if saveCursorFirst:
    host.saveCursor()
  host.altScreen = host.screen
  host.screen = blankGrid(host.cols, host.rows)
  host.altActive = true
  if saveCursorFirst:
    host.cursorX = 0'i32
    host.cursorY = 0'i32

proc exitAltScreen*(host: TerminalHost; restoreCursorAfter: bool) =
  if not host.altActive:
    return
  host.screen = host.altScreen
  host.altScreen = blankGrid(host.cols, host.rows)
  host.altActive = false
  if restoreCursorAfter:
    host.restoreCursor()

proc resetAll*(host: TerminalHost) =
  ## RIS (ESC c): full reset, scrollback cleared.
  host.screen = blankGrid(host.cols, host.rows)
  host.altScreen = blankGrid(host.cols, host.rows)
  host.altActive = false
  host.scrollback.setLen(0)
  host.scrollOffset = 0'i32
  host.cursorX = 0'i32
  host.cursorY = 0'i32
  host.cursorVisible = true
  host.autowrap = true
  host.scrollTop = 0'i32
  host.scrollBottom = host.rows - 1'i32
  host.wrapPending = false
  host.decCharset = false
  host.resetAttrs()

proc applySgr*(host: TerminalHost; params: seq[int32]) =
  var i = 0
  var ps = params
  if ps.len == 0:
    ps = @[0'i32]
  while i < ps.len:
    let p = ps[i]
    case p
    of 0'i32: host.resetAttrs()
    of 1'i32: host.curBold = true
    of 2'i32: host.curDim = true
    of 3'i32: host.curItalic = true
    of 4'i32: host.curUnderline = true
    of 7'i32: host.curReverse = true
    of 9'i32: host.curStrike = true
    of 22'i32: host.curBold = false; host.curDim = false
    of 23'i32: host.curItalic = false
    of 24'i32: host.curUnderline = false
    of 27'i32: host.curReverse = false
    of 29'i32: host.curStrike = false
    of 30'i32 .. 37'i32: host.curFg = paletteColor(p - 30'i32)
    of 38'i32:
      if i + 1 < ps.len and ps[i + 1] == 5'i32 and i + 2 < ps.len:
        host.curFg = color256(ps[i + 2]); i += 2
      elif i + 1 < ps.len and ps[i + 1] == 2'i32 and i + 4 < ps.len:
        host.curFg = Color(r: uint8(clamp(ps[i + 2], 0'i32, 255'i32)),
                           g: uint8(clamp(ps[i + 3], 0'i32, 255'i32)),
                           b: uint8(clamp(ps[i + 4], 0'i32, 255'i32)), a: 255'u8)
        i += 4
    of 39'i32: host.curFg = Color()
    of 40'i32 .. 47'i32: host.curBg = paletteColor(p - 40'i32)
    of 48'i32:
      if i + 1 < ps.len and ps[i + 1] == 5'i32 and i + 2 < ps.len:
        host.curBg = color256(ps[i + 2]); i += 2
      elif i + 1 < ps.len and ps[i + 1] == 2'i32 and i + 4 < ps.len:
        host.curBg = Color(r: uint8(clamp(ps[i + 2], 0'i32, 255'i32)),
                           g: uint8(clamp(ps[i + 3], 0'i32, 255'i32)),
                           b: uint8(clamp(ps[i + 4], 0'i32, 255'i32)), a: 255'u8)
        i += 4
    of 49'i32: host.curBg = Color()
    of 58'i32:
      if i + 1 < ps.len and ps[i + 1] == 5'i32 and i + 2 < ps.len:
        i += 2
      elif i + 1 < ps.len and ps[i + 1] == 2'i32 and i + 4 < ps.len:
        i += 4
    of 90'i32 .. 97'i32: host.curFg = paletteColor(p - 90'i32 + 8'i32)
    of 100'i32 .. 107'i32: host.curBg = paletteColor(p - 100'i32 + 8'i32)
    else: discard
    inc i
