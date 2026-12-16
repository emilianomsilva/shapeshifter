## Embedded-terminal grid model (ADR-019 T1): pure cell grid, scrollback,
## cursor/scroll-region operations, resizing, selection text extraction.
## No I/O, no clock: byte feeds arrive from the VT parser (terminal_parser).

import std/[strutils, unicode]
import contracts/[geometry, terminal_types]

const
  DefaultScrollbackLines* = 10000'i32
  DefaultTerminalCols* = 80'i32
  DefaultTerminalRows* = 24'i32
proc blankCell*(): TerminalCell = TerminalCell(text: "", fg: Color(), bg: Color())
proc blankRow*(cols: int32): seq[TerminalCell] =
  ## NewSeq default-initializes every cell to blankCell()'s zero fields.
  result = newSeq[TerminalCell](max(0, cols.int))
proc blankGrid*(cols, rows: int32): seq[seq[TerminalCell]] =
  result = newSeq[seq[TerminalCell]](max(0, rows.int))
  for i in 0 ..< result.len:
    result[i] = blankRow(cols)
proc newTerminalHost*(cols, rows: int32; maxScrollbackLines = DefaultScrollbackLines): TerminalHost =
  ## Fresh host with a blank screen; sizes clamp to at least 1x1.
  let c = max(1'i32, cols)
  let r = max(1'i32, rows)
  result = TerminalHost(
    cols: c, rows: r, screen: blankGrid(c, r), altScreen: blankGrid(c, r),
    scrollback: @[], cursorVisible: true, blinkOn: true, autowrap: true,
    scrollBottom: r - 1'i32, maxScrollbackLines: max(0'i32, maxScrollbackLines), alive: true
  )
proc clampCursor*(host: TerminalHost) =
  host.cursorX = clamp(host.cursorX, 0'i32, max(0'i32, host.cols - 1'i32))
  host.cursorY = clamp(host.cursorY, 0'i32, max(0'i32, host.rows - 1'i32))
proc trimScrollback(host: TerminalHost) =
  if int32(host.scrollback.len) > host.maxScrollbackLines:
    let excess = int32(host.scrollback.len) - host.maxScrollbackLines
    for _ in 0 ..< excess.int:
      host.scrollback.delete(0)
proc pushScrollbackLine(host: TerminalHost; line: seq[TerminalCell]) =
  if host.maxScrollbackLines <= 0'i32:
    return
  host.scrollback.add(line)
  host.trimScrollback()
proc scrollUpRegion*(host: TerminalHost; count: int32; top, bottom: int32) =
  ## Scroll region content up; lines leaving the top spill to scrollback
  ## only for a full-screen region (top == 0), matching real terminals.
  let n = max(0'i32, count)
  if n == 0 or top < 0'i32 or bottom < top or bottom >= host.rows:
    return
  for _ in 0 ..< n:
    let leaving = host.screen[top.int]
    if top == 0'i32:
      host.pushScrollbackLine(leaving)
    for y in top ..< bottom:
      host.screen[y.int] = host.screen[y.int + 1]
    host.screen[bottom.int] = blankRow(host.cols)
proc scrollDownRegion*(host: TerminalHost; count: int32; top, bottom: int32) =
  let n = max(0'i32, count)
  if n == 0 or top < 0'i32 or bottom < top or bottom >= host.rows:
    return
  for _ in 0 ..< n:
    for y in countdown(bottom, top + 1'i32):
      host.screen[y.int] = host.screen[y.int - 1]
    host.screen[top.int] = blankRow(host.cols)
proc lineFeed*(host: TerminalHost) =
  ## LF/IND: move down, scrolling the region at its bottom edge.
  host.wrapPending = false
  if host.cursorY == host.scrollBottom:
    host.scrollUpRegion(1'i32, host.scrollTop, host.scrollBottom)
  elif host.cursorY < host.rows - 1'i32:
    inc host.cursorY
proc reverseIndex*(host: TerminalHost) =
  ## RI (ESC M): move up, scrolling the region down at its top edge.
  host.wrapPending = false
  if host.cursorY == host.scrollTop:
    host.scrollDownRegion(1'i32, host.scrollTop, host.scrollBottom)
  elif host.cursorY > 0'i32:
    dec host.cursorY
proc carriageReturn*(host: TerminalHost) =
  host.cursorX = 0'i32
  host.wrapPending = false

proc backspace*(host: TerminalHost) =
  host.wrapPending = false
  if host.cursorX > 0'i32:
    dec host.cursorX

proc forwardTab*(host: TerminalHost) =
  host.wrapPending = false
  host.cursorX = min(host.cols - 1'i32, ((host.cursorX div 8'i32) + 1'i32) * 8'i32)

proc moveCursor*(host: TerminalHost; x, y: int32) =
  host.cursorX = x
  host.cursorY = y
  host.wrapPending = false
  host.clampCursor()

proc eraseCells(host: TerminalHost; y, x0, x1: int32) =
  if y < 0'i32 or y >= host.rows:
    return
  for x in x0 .. min(x1, host.cols - 1'i32):
    if x >= 0'i32:
      host.screen[y.int][x.int] = blankCell()

proc eraseInLine*(host: TerminalHost; mode: int32) =
  ## K: 0 cursor..end, 1 start..cursor, 2 whole line.
  case mode
  of 0'i32: host.eraseCells(host.cursorY, host.cursorX, host.cols - 1'i32)
  of 1'i32: host.eraseCells(host.cursorY, 0'i32, host.cursorX)
  of 2'i32: host.eraseCells(host.cursorY, 0'i32, host.cols - 1'i32)
  else: discard

proc eraseInDisplay*(host: TerminalHost; mode: int32) =
  ## J: 0 cursor..end, 1 start..cursor, 2 all, 3 all + scrollback.
  case mode
  of 0'i32:
    host.eraseInLine(0'i32)
    for y in host.cursorY + 1'i32 ..< host.rows:
      host.eraseCells(y, 0'i32, host.cols - 1'i32)
  of 1'i32:
    for y in 0'i32 ..< host.cursorY:
      host.eraseCells(y, 0'i32, host.cols - 1'i32)
    host.eraseInLine(1'i32)
  of 2'i32:
    for y in 0'i32 ..< host.rows:
      host.eraseCells(y, 0'i32, host.cols - 1'i32)
  of 3'i32:
    for y in 0'i32 ..< host.rows:
      host.eraseCells(y, 0'i32, host.cols - 1'i32)
    host.scrollback.setLen(0)
    host.scrollOffset = 0'i32
  else: discard

proc eraseChars*(host: TerminalHost; count: int32) =
  ## X: erase n characters starting at the cursor (spaces, no shift).
  let n = max(1'i32, count)
  host.eraseCells(host.cursorY, host.cursorX, host.cursorX + n - 1'i32)

proc insertBlanks*(host: TerminalHost; count: int32) =
  ## ICH: insert n blank cells at the cursor, shifting right (truncated).
  let n = max(0'i32, count)
  if n == 0:
    return
  let y = host.cursorY.int
  let x = host.cursorX.int
  if y < 0 or y >= host.screen.len or x < 0 or x >= host.screen[y].len:
    return
  var blanks: seq[TerminalCell] = @[]
  for _ in 0 ..< n:
    blanks.add(blankCell())
  host.screen[y] = host.screen[y][0 ..< x] & blanks & host.screen[y][0 ..< max(0, host.screen[y].len - x - n.int)]

proc deleteChars*(host: TerminalHost; count: int32) =
  ## DCH: delete n cells at the cursor, shifting left, pad blank at end.
  let n = max(0'i32, count)
  if n == 0:
    return
  let y = host.cursorY.int
  let x = host.cursorX.int
  if y < 0 or y >= host.screen.len or x < 0 or x >= host.screen[y].len:
    return
  var tail: seq[TerminalCell] = @[]
  let after = x + n.int
  if after < host.screen[y].len:
    tail = host.screen[y][after .. ^1]
  host.screen[y] = host.screen[y][0 ..< x] & tail
  while int32(host.screen[y].len) < host.cols:
    host.screen[y].add(blankCell())

proc insertLines*(host: TerminalHost; count: int32) =
  ## IL: insert n blank lines at cursor (only inside the scroll region).
  if host.cursorY < host.scrollTop or host.cursorY > host.scrollBottom:
    return
  host.scrollDownRegion(count, host.cursorY, host.scrollBottom)

proc deleteLines*(host: TerminalHost; count: int32) =
  ## DL: delete n lines at cursor (only inside the scroll region).
  if host.cursorY < host.scrollTop or host.cursorY > host.scrollBottom:
    return
  host.scrollUpRegion(count, host.cursorY, host.scrollBottom)

proc styleCell(host: TerminalHost; text: string; cont: bool): TerminalCell =
  TerminalCell(text: text, fg: host.curFg, bg: host.curBg,
               bold: host.curBold, dim: host.curDim, italic: host.curItalic,
               underline: host.curUnderline, strike: host.curStrike,
               reverse: host.curReverse, cont: cont)

var asciiCellText {.threadvar.}: array[128, string]
var asciiCellReady {.threadvar.}: bool

proc runeCellText(r: Rune): string {.inline.} =
  ## ASCII cells reuse immutable one-char strings (Nim string assignment is
  ## copy-on-write on append), avoiding one heap allocation per printed byte.
  let cp = int32(r)
  if cp >= 0'i32 and cp < 128'i32:
    if not asciiCellReady:
      for i in 0 .. 127: asciiCellText[i] = $char(i)
      asciiCellReady = true
    return asciiCellText[int(cp)]
  $r

proc putRune*(host: TerminalHost; r: Rune; width: int32) =
  ## Place one decoded rune at the cursor with current attrs (parser entry).
  if width == 0'i32:
    # Combining/zero-width: append to the previous cell's text.
    var px = host.cursorX - 1'i32
    var py = host.cursorY
    if host.wrapPending:
      px = host.cols - 1'i32
    if px >= 0'i32 and py >= 0'i32 and py < host.rows:
      host.screen[py.int][px.int].text.add($r)
    return
  if host.wrapPending:
    if host.autowrap:
      host.cursorX = 0'i32
      host.lineFeed()
    host.wrapPending = false
  if width == 2'i32 and host.cursorX == host.cols - 1'i32 and host.cols > 1'i32:
    # Wide rune does not fit in the last column: blank it and wrap first.
    host.screen[host.cursorY.int][host.cursorX.int] = blankCell()
    if host.autowrap:
      host.cursorX = 0'i32
      host.lineFeed()
    else:
      return
  let y = host.cursorY.int
  let x = host.cursorX.int
  host.screen[y][x] = host.styleCell(runeCellText(r), false)
  if width == 2'i32 and x + 1 < host.screen[y].len:
    host.screen[y][x + 1] = host.styleCell("", true)
  if host.cursorX >= host.cols - 1'i32:
    host.wrapPending = true
  else:
    host.cursorX += width

proc resizeHost*(host: TerminalHost; newCols, newRows: int32) =
  ## Resize screen (+ scrollback widths) anchored top-left for columns and
  ## bottom-anchored for rows: shrinking spills top lines to scrollback,
  ## growing pads blanks at the bottom (ADR-019 v1 policy, no reflow).
  let nc = max(1'i32, newCols)
  let nr = max(1'i32, newRows)
  if nc == host.cols and nr == host.rows:
    return
  proc fitRow(line: seq[TerminalCell]): seq[TerminalCell] =
    result = line
    if int32(result.len) > nc:
      result.setLen(nc.int)
    while int32(result.len) < nc:
      result.add(blankCell())
  for i in 0 ..< host.scrollback.len:
    host.scrollback[i] = fitRow(host.scrollback[i])
  var rowDelta = 0'i32 ## negative when rows shrink (cursor follows content)
  if nr < host.rows:
    let spill = host.rows - nr
    rowDelta = -spill
    for i in 0'i32 ..< spill:
      host.pushScrollbackLine(host.screen[i.int])
    host.screen = host.screen[spill.int .. ^1]
  while int32(host.screen.len) < nr:
    host.screen.add(blankRow(nc))
  for i in 0 ..< host.screen.len:
    host.screen[i] = fitRow(host.screen[i])
  host.altScreen = blankGrid(nc, nr)
  host.altActive = false
  host.cols = nc
  host.rows = nr
  host.scrollTop = 0'i32
  host.scrollBottom = nr - 1'i32
  host.cursorY += rowDelta
  host.clampCursor()
  host.trimScrollback()

proc combinedLineCount*(host: TerminalHost): int32 = int32(host.scrollback.len) + host.rows

proc combinedLine*(host: TerminalHost; idx: int32): seq[TerminalCell] =
  if idx < int32(host.scrollback.len):
    result = host.scrollback[idx.int]
  else:
    let sy = idx - int32(host.scrollback.len)
    if sy >= 0'i32 and sy < host.rows:
      result = host.screen[sy.int]

proc rowText*(host: TerminalHost; y: int32): string =
  ## Screen row y as plain text (trailing blanks trimmed); test/draw helper.
  if y < 0'i32 or y >= host.rows:
    return ""
  var last = -1
  for x in 0 ..< host.screen[y.int].len:
    if host.screen[y.int][x].text.len > 0:
      last = x
  if last < 0:
    return ""
  result = ""
  for x in 0 .. last:
    let cell = host.screen[y.int][x]
    result.add(if cell.cont: "" else: (if cell.text.len > 0: cell.text else: " "))

proc cellSelected*(host: TerminalHost; combinedIdx, x: int32): bool =
  ## True when cell (combinedIdx, x) lies inside the current selection range.
  if not host.selActive:
    return false
  let y0 = min(host.selAnchorY, host.selFocusY)
  let y1 = max(host.selAnchorY, host.selFocusY)
  if combinedIdx < y0 or combinedIdx > y1:
    return false
  if y0 == y1:
    return x >= min(host.selAnchorX, host.selFocusX) and
           x <= max(host.selAnchorX, host.selFocusX)
  if combinedIdx == host.selAnchorY:
    return x >= host.selAnchorX
  if combinedIdx == host.selFocusY:
    return x <= host.selFocusX
  true

proc selectionLines(host: TerminalHost): seq[string] =
  if not host.selActive:
    return @[]
  var y0 = min(host.selAnchorY, host.selFocusY)
  var y1 = max(host.selAnchorY, host.selFocusY)
  y0 = max(0'i32, y0)
  y1 = min(host.combinedLineCount() - 1'i32, y1)
  for y in y0 .. y1:
    let line = host.combinedLine(y)
    var xs = 0'i32
    var xe = int32(line.len) - 1'i32
    if y == host.selAnchorY and y == host.selFocusY:
      xs = min(host.selAnchorX, host.selFocusX)
      xe = max(host.selAnchorX, host.selFocusX)
    elif y == host.selAnchorY:
      xs = host.selAnchorX
    elif y == host.selFocusY:
      xe = host.selFocusX
    var text = ""
    var lastNz = -1
    for x in xs .. xe:
      if x < 0'i32 or x >= int32(line.len):
        continue
      let cell = line[x.int]
      if cell.cont:
        continue
      let piece = if cell.text.len > 0: cell.text else: " "
      text.add(piece)
      if cell.text.len > 0:
        lastNz = text.len
    if lastNz >= 0:
      text.setLen(lastNz)
    result.add(text.strip(trailing = true))

proc selectionText*(host: TerminalHost): string =
  ## Selected text (lines joined by \n, trailing blanks trimmed per line).
  host.selectionLines().join("\n")
