## Embedded terminal contracts (ADR-019): cell/grid model, launch spec, host
## PTY callback surface, and retained parser state. Layer 1 (contracts):
## pure value types only; no OS/FFI. The PTY itself lives in src/backends/;
## widgets/core only ever see opaque int32 handles and byte chunks.

import ./geometry

type
  TerminalCell* = object
    ## One terminal cell: a grapheme cluster (usually one rune) plus style.
    text*: string          ## "" = blank cell; wide runes occupy 2 cells (cont)
    fg*: Color             ## cell foreground; a=0 means default fg
    bg*: Color             ## cell background; a=0 means default bg
    bold*: bool
    dim*: bool
    italic*: bool
    underline*: bool
    strike*: bool
    reverse*: bool
    cont*: bool            ## wide-char continuation cell (never drawn alone)

  TerminalLaunchSpec* = object
    ## Declarative spawn request carried by wkTerminal props/nodes.
    ## Empty argv resolves to $SHELL on POSIX (fallback /bin/sh) in the backend.
    argv*: seq[string]
    cwd*: string           ## "" = process working directory
    title*: string         ## optional initial window/tab title from the app

  PtyDataChunk* = tuple[id: int32, data: string]
    ## One drained output chunk from TerminalPtyOps.poll; empty data = EOF
    ## (the process exited or closed its output; the handle is then dead).

  TerminalPtyOps* = object
    ## Host PTY service injected by the app (ClipboardOps precedent).
    ## spawn returns a handle id > 0, or 0 when unavailable/refused; a nil
    ## spawn proc means terminals are disabled in this host entirely.
    spawn*: proc (argv: openArray[string]; cwd: string;
                  cols, rows: int32): int32 {.closure, gcsafe, raises: [].}
    write*: proc (id: int32; data: string) {.closure, gcsafe, raises: [].}
    resize*: proc (id: int32; cols, rows: int32) {.closure, gcsafe, raises: [].}
    kill*: proc (id: int32) {.closure, gcsafe, raises: [].}
    poll*: proc (): seq[PtyDataChunk] {.closure, gcsafe, raises: [].}

  TerminalHost* = ref object
    ## Retained terminal state (parser + grid + scrollback + PTY binding).
    ## Ref object: retained store and draw snapshots share one host per node.
    cols*: int32
    rows*: int32
    screen*: seq[seq[TerminalCell]]       ## visible grid (rows x cols)
    scrollback*: seq[seq[TerminalCell]]   ## spilled lines, oldest first
    altScreen*: seq[seq[TerminalCell]]    ## saved main grid while alt active
    altActive*: bool
    savedAltCursorX*: int32
    savedAltCursorY*: int32
    cursorX*: int32
    cursorY*: int32
    cursorVisible*: bool
    scrollOffset*: int32                  ## 0 = follow output (bottom)
    maxScrollbackLines*: int32            ## cap; oldest lines dropped beyond it
    title*: string
    ptyId*: int32
    lastPtyCols*: int32          ## last size sent to the PTY (resize dedupe)
    lastPtyRows*: int32
    spawned*: bool
    alive*: bool
    deadMsg*: string                      ## shown when unavailable/dead
    blinkTimer*: float32
    blinkOn*: bool
    # Selection (cell coordinates in the combined scrollback+screen space;
    # y = 0 is the oldest scrollback line). selActive false = no selection.
    selActive*: bool
    selAnchorX*: int32
    selAnchorY*: int32
    selFocusX*: int32
    selFocusY*: int32
    # ---- VT parser runtime state (never serialized) ----
    parseMode*: int32          ## 0 ground, 1 esc, 2 csi, 3 osc, 4 charset, 5 esc-paren
    csiBuf*: string            ## parameter/intermediate bytes of current CSI
    csiPrivate*: bool          ## '?' private marker seen
    oscBuf*: string            ## OSC payload accumulator
    oscIsTitle*: bool          ## current OSC string came from ESC ] (title)
    charsetActive*: bool       ## last charset introducer was ESC ( (vs ESC ))
    pendingUtf8*: string       ## incomplete UTF-8 tail across chunk boundaries
    decCharset*: bool          ## active DEC special graphics charset
    wrapPending*: bool         ## DECAWM: cursor parked on last column
    autowrap*: bool            ## DECAWM mode (default on)
    curFg*: Color
    curBg*: Color
    curBold*: bool
    curDim*: bool
    curItalic*: bool
    curUnderline*: bool
    curStrike*: bool
    curReverse*: bool
    scrollTop*: int32
    scrollBottom*: int32       ## inclusive; rows-1 = full screen
    savedX*: int32
    savedY*: int32
    savedFg*: Color
    savedBg*: Color
    savedBold*: bool
    savedDim*: bool
    savedItalic*: bool
    savedUnderline*: bool
    savedStrike*: bool
    savedReverse*: bool
    savedDecCharset*: bool
