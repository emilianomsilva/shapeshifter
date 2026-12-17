## Incremental VT byte-stream parser for the embedded terminal (ADR-019):
## ground/ESC/CSI/OSC/charset state machine over arbitrarily chunked PTY
## output, plus host key encoding. Pure: bytes in, grid mutations out.

import std/[strutils, unicode]
import contracts/[events, terminal_types]
import ./terminal_grid
import ./terminal_sgr

var csiParamsScratch {.threadvar.}: seq[int32]

proc parseCsiParams(buf: string): seq[int32] =
  ## Allocation-free CSI parameter parse (reuses a per-thread buffer; callers
  ## consume the result synchronously inside dispatchCsi).
  csiParamsScratch.setLen(0)
  if buf.len == 0:
    return csiParamsScratch
  var start = 0
  for i in 0 .. buf.len:
    if i == buf.len or buf[i] == ';':
      var v = 0
      var j = start
      while j < i:
        let ch = buf[j]
        if ch in Digits:
          v = v * 10 + (ord(ch) - ord('0'))
          if v > 65535: v = 65535
        inc j
      csiParamsScratch.add(int32(v))
      start = i + 1
  csiParamsScratch

proc paramOr(params: seq[int32]; idx: int; fallback: int32): int32 =
  if idx < params.len and params[idx] != 0'i32: params[idx] else: fallback

proc setModes(host: TerminalHost; params: seq[int32]; enable: bool) =
  if params.len == 0:
    return
  for p in params:
    if host.csiPrivate:
      case p
      of 25'i32: host.cursorVisible = enable
      of 7'i32: host.autowrap = enable
      of 47'i32, 1047'i32:
        if enable: host.enterAltScreen(false) else: host.exitAltScreen(false)
      of 1048'i32:
        if enable: host.saveCursor() else: host.restoreCursor()
      of 1049'i32:
        if enable: host.enterAltScreen(true) else: host.exitAltScreen(true)
      else: discard
    else:
      discard ## non-private modes (insert mode etc.): accepted, ignored in v1

proc dispatchCsi(host: TerminalHost; finalByte: uint8) =
  let params = parseCsiParams(host.csiBuf)
  case char(finalByte)
  of 'A': host.moveCursor(host.cursorX, host.cursorY - paramOr(params, 0, 1'i32))
  of 'B': host.moveCursor(host.cursorX, host.cursorY + paramOr(params, 0, 1'i32))
  of 'C': host.moveCursor(host.cursorX + paramOr(params, 0, 1'i32), host.cursorY)
  of 'D': host.moveCursor(host.cursorX - paramOr(params, 0, 1'i32), host.cursorY)
  of 'E':
    host.cursorX = 0'i32
    host.moveCursor(0'i32, host.cursorY + paramOr(params, 0, 1'i32))
  of 'F':
    host.cursorX = 0'i32
    host.moveCursor(0'i32, host.cursorY - paramOr(params, 0, 1'i32))
  of 'G': host.moveCursor(paramOr(params, 0, 1'i32) - 1'i32, host.cursorY)
  of 'H', 'f':
    host.moveCursor(paramOr(params, 1, 1'i32) - 1'i32, paramOr(params, 0, 1'i32) - 1'i32)
  of 'd': host.moveCursor(host.cursorX, paramOr(params, 0, 1'i32) - 1'i32)
  of 'J': host.eraseInDisplay(paramOr(params, 0, 0'i32))
  of 'K': host.eraseInLine(paramOr(params, 0, 0'i32))
  of 'X': host.eraseChars(paramOr(params, 0, 1'i32))
  of '@': host.insertBlanks(paramOr(params, 0, 1'i32))
  of 'P': host.deleteChars(paramOr(params, 0, 1'i32))
  of 'S': host.scrollUpRegion(paramOr(params, 0, 1'i32), host.scrollTop, host.scrollBottom)
  of 'T': host.scrollDownRegion(paramOr(params, 0, 1'i32), host.scrollTop, host.scrollBottom)
  of 'L': host.insertLines(paramOr(params, 0, 1'i32))
  of 'M': host.deleteLines(paramOr(params, 0, 1'i32))
  of 'r':
    let top = paramOr(params, 0, 1'i32) - 1'i32
    var bottom = paramOr(params, 1, host.rows) - 1'i32
    if params.len > 1 and params[1] == 0'i32:
      bottom = host.rows - 1'i32
    host.scrollTop = clamp(top, 0'i32, host.rows - 1'i32)
    host.scrollBottom = clamp(bottom, host.scrollTop, host.rows - 1'i32)
    host.cursorX = 0'i32
    host.cursorY = 0'i32
    host.wrapPending = false
  of 's': host.saveCursor()
  of 'u': host.restoreCursor()
  of 'm': host.applySgr(params)
  of 'h': host.setModes(params, true)
  of 'l': host.setModes(params, false)
  else: discard ## DSR/DECSCUSR/other finals: accepted, ignored in v1

proc execControl(host: TerminalHost; b: uint8): bool =
  ## Execute a C0 control in ground context; true when consumed.
  case b
  of 0x0D'u8: host.carriageReturn()
  of 0x0A'u8, 0x0B'u8, 0x0C'u8: host.lineFeed()
  of 0x08'u8: host.backspace()
  of 0x09'u8: host.forwardTab()
  of 0x0E'u8: host.decCharset = true
  of 0x0F'u8: host.decCharset = false
  of 0x00'u8, 0x01'u8, 0x02'u8, 0x03'u8, 0x04'u8, 0x05'u8, 0x06'u8, 0x07'u8,
     0x10'u8, 0x11'u8, 0x12'u8, 0x13'u8, 0x14'u8, 0x15'u8, 0x16'u8, 0x17'u8,
     0x18'u8, 0x19'u8, 0x1A'u8, 0x1C'u8, 0x1D'u8, 0x1E'u8, 0x1F'u8, 0x7F'u8:
    discard ## ignored controls (BEL included)
  else:
    return false
  result = true

proc finishOsc(host: TerminalHost) =
  if host.oscIsTitle:
    let parts = host.oscBuf.split(';')
    if parts.len >= 2 and (parts[0] == "0" or parts[0] == "2"):
      host.title = parts[1 .. ^1].join(";")
  host.oscBuf = ""
  host.oscIsTitle = false

proc feedTerminalBytes*(host: TerminalHost; chunk: string) =
  ## Feed one arbitrary PTY output chunk (incremental; safe to split anywhere,
  ## including inside UTF-8 sequences and CSI/OSC sequences).
  if chunk.len == 0:
    return
  var data: string
  if host.pendingUtf8.len > 0:
    data = host.pendingUtf8 & chunk
    host.pendingUtf8 = ""
  else:
    data = chunk
  var i = 0
  while i < data.len:
    let b = uint8(data[i])
    case host.parseMode
    of 0'i32: # ground
      if b == 0x1B'u8:
        host.parseMode = 1'i32
        inc i
      elif b < 0x80'u8:
        if not host.execControl(b):
          var r = Rune(b)
          if host.decCharset and b >= 0x5F'u8 and b <= 0x7E'u8:
            r = decGraphicsRune(int32(b))
          host.putRune(r, 1'i32)
        inc i
      else:
        let need = (if b >= 0xF0'u8: 4 elif b >= 0xE0'u8: 3 elif b >= 0xC0'u8: 2 else: 1)
        if need == 1:
          host.putRune(Rune(0xFFFD), 1'i32)
          inc i
        elif i + need > data.len:
          host.pendingUtf8 = data[i .. ^1]
          break
        elif i + need == data.len and need > 1 and
             (uint8(data[i + need - 1]) < 0x80'u8 or uint8(data[i + need - 1]) > 0xBF'u8):
          host.putRune(Rune(0xFFFD), 1'i32)
          inc i
        else:
          var cp = int32(b) and (if need == 2: 0x1F'i32 elif need == 3: 0x0F'i32 else: 0x07'i32)
          var valid = true
          for k in 1 ..< need:
            let cb = uint8(data[i + k])
            if cb < 0x80'u8 or cb > 0xBF'u8:
              valid = false
              break
            cp = (cp shl 6) or (int32(cb) and 0x3F'i32)
          if valid and cp >= 0'i32 and cp <= 0x10FFFF'i32 and
             not (cp >= 0xD800'i32 and cp <= 0xDFFF'i32):
            let r = Rune(cp)
            host.putRune(r, runeWidth(r))
            i += need
          else:
            host.putRune(Rune(0xFFFD), 1'i32)
            inc i
    of 1'i32: # ESC dispatch on next byte
      inc i
      case b
      of 0x5B'u8: # [
        host.parseMode = 2'i32
        host.csiBuf = ""
        host.csiPrivate = false
      of 0x5D'u8: # ]
        host.parseMode = 3'i32
        host.oscBuf = ""
        host.oscIsTitle = true
      of 0x50'u8, 0x58'u8, 0x5E'u8, 0x5F'u8: # DCS/SOS/PM/APC strings: consume & drop
        host.parseMode = 3'i32
        host.oscBuf = ""
        host.oscIsTitle = false
      of 0x28'u8, 0x29'u8: # ( ) charset designate
        host.charsetActive = b == 0x28'u8
        host.parseMode = 4'i32
      of 0x25'u8: # % charset select (consume one byte, charset off)
        host.charsetActive = false
        host.parseMode = 4'i32
      of 0x37'u8: # 7 save cursor
        host.saveCursor()
        host.parseMode = 0'i32
      of 0x38'u8: # 8 restore cursor
        host.restoreCursor()
        host.parseMode = 0'i32
      of 0x4D'u8: # M reverse index
        host.reverseIndex()
        host.parseMode = 0'i32
      of 0x44'u8: # D index
        host.lineFeed()
        host.parseMode = 0'i32
      of 0x45'u8: # E next line
        host.cursorX = 0'i32
        host.lineFeed()
        host.parseMode = 0'i32
      of 0x63'u8: # c RIS full reset
        host.resetAll()
        host.parseMode = 0'i32
      of 0x1B'u8:
        host.parseMode = 1'i32 ## stray ESC: stay in esc dispatch
      else:
        host.parseMode = 0'i32 ## unknown escape: ignore byte
    of 2'i32: # CSI parameter/intermediate/final
      if b >= 0x40'u8 and b <= 0x7E'u8:
        host.dispatchCsi(b)
        host.csiBuf = ""
        host.csiPrivate = false
        host.parseMode = 0'i32
        inc i
      elif b == 0x1B'u8:
        host.csiBuf = ""
        host.csiPrivate = false
        host.parseMode = 1'i32
        inc i
      elif b < 0x20'u8:
        discard host.execControl(b)
        inc i
      else:
        if b == 0x3F'u8 and host.csiBuf.len == 0 and not host.csiPrivate:
          host.csiPrivate = true
        elif b != 0x7F'u8:
          host.csiBuf.add(char(b))
        inc i
    of 3'i32: # OSC / string consume
      if b == 0x07'u8:
        host.finishOsc()
        host.parseMode = 0'i32
        inc i
      elif b == 0x1B'u8:
        host.parseMode = 5'i32
        inc i
      else:
        if host.oscBuf.len < 4096:
          host.oscBuf.add(char(b))
        inc i
    of 4'i32: # charset designate: one byte
      if host.charsetActive:
        host.decCharset = b == 0x30'u8
      host.parseMode = 0'i32
      inc i
    else: # 5: ESC seen inside OSC/string
      if b == 0x5C'u8: # ST terminator
        host.finishOsc()
        host.parseMode = 0'i32
        inc i
      else:
        host.oscBuf = ""
        host.oscIsTitle = false
        host.parseMode = 1'i32
        # byte not consumed: reprocess as ESC dispatch byte

proc encodeTerminalKey*(ev: TextInputEvent): string =
  ## Encode one host key/text event as bytes to write to the PTY master.
  ## Ctrl+letter/non-printing actions map to control bytes; printable text
  ## passes through as UTF-8; Alt (meta) prefixes the sequence with ESC.
  if ev.ctrlDown:
    case ev.keyAction
    of kaCopy: return "\x03"
    of kaPaste: return "\x16"
    of kaCut: return "\x18"
    of kaSelectAll: return "\x01"
    of kaUndo: return "\x1A"
    of kaRedo: return "\x19"
    of kaNone, kaBackspace, kaDelete, kaLeft, kaRight, kaUp, kaDown, kaHome,
       kaEnd, kaEnter, kaTab, kaEscape, kaInsert, kaPageUp, kaPageDown:
      discard
  var body = ""
  if ev.textInput.len > 0 and ev.keyAction == kaNone:
    body = ev.textInput
  else:
    body =
      case ev.keyAction
      of kaEnter: "\r"
      of kaTab: (if ev.shiftDown: "\x1B[Z" else: "\t")
      of kaBackspace: "\x7F"
      of kaDelete: "\x1B[3~"
      of kaLeft: "\x1B[D"
      of kaRight: "\x1B[C"
      of kaUp: "\x1B[A"
      of kaDown: "\x1B[B"
      of kaHome: "\x1B[H"
      of kaEnd: "\x1B[F"
      of kaEscape: "\x1B"
      of kaInsert: "\x1B[2~"
      of kaPageUp: "\x1B[5~"
      of kaPageDown: "\x1B[6~"
      of kaNone, kaCopy, kaCut, kaPaste, kaSelectAll, kaUndo, kaRedo: ""
  result = if ev.altDown and body.len > 0: "\x1B" & body else: body
