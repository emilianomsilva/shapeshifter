## Pure typography, rich inline spans, and multi-line text area contracts (IR v2.0.0 Phase 9).
## Layer 1 (contracts): imports geometry only; fixed-width numerics.

import ./geometry

type
  RichSpan* = object
    text*: string
    i18nKey*: string
    bold*: bool
    italic*: bool
    code*: bool
    underline*: bool
    href*: string
    hasColor*: bool
    color*: Color
    hasBgColor*: bool
    bgColor*: Color

  TextAreaSpec* = object
    showLineNumbers*: bool
    wordWrap*: bool
    gutterWidth*: float32
    lineNumberBgColor*: Color
    lineNumberColor*: Color
    currentLineHighlight*: bool = false ## steady caret-line band when focused (default off: zero churn)

  VisualLine* = object
    ## One wrapped display line of a multi-line text area (runtime-only,
    ## computed by core/multiline_text; never serialized). startRune/endRune
    ## are the half-open rune range in the full text; text is that slice.
    ## riRunBefore is the count of consecutive regional-indicator runes
    ## immediately before startRune (grapheme pairing state at this line).
    logicalIdx*: int32
    startRune*: int32
    endRune*: int32
    isFirstInLogical*: bool
    riRunBefore*: int32
    text*: string

  UnderlineKind* = enum
    ukNone
    ukSolid
    ukSquiggly

  DecorationRun* = object
    ## A styled rune range of a text area (runtime-only, never serialized).
    ## Half-open range [startRune, endRune) in document rune coordinates.
    ## Presence flags gate the matching color fields, mirroring RichSpan.
    startRune*: int32
    endRune*: int32
    hasFgColor*: bool
    fgColor*: Color
    hasBgColor*: bool
    bgColor*: Color
    underlineKind*: UnderlineKind
    hasUnderlineColor*: bool
    underlineColor*: Color

  UndoSnapshot* = object
    text*: string
    caretRuneIdx*: int32
    selectionAnchor*: int32

  TextAreaState* = object
    ## Runtime-only state owned by core/multiline_text (never serialized;
    ## zero IR schema change). decorations and the wrap cache below are
    ## derived/runtime data only.
    scrollY*: float32
    scrollX*: float32
    clickStreak*: int32
    lastClickX*: float32
    lastClickY*: float32
    clickTimer*: float32
    preferredX*: float32
    undoStack*: seq[UndoSnapshot]
    redoStack*: seq[UndoSnapshot]
    decorations*: seq[DecorationRun] ## styled document rune ranges (runtime-only)
    # Wrap cache (runtime-only): VisualLines for the keyed text/width/font.
    # textRevision is bumped by core text mutators; wrapCacheTextPtr/bytes guard
    # against direct text replacement without an O(n) hash per frame.
    wrapCacheLines*: seq[VisualLine]
    wrapCacheTextBytes*: int32
    wrapCacheTextPtr*: uint64
    wrapCacheTextRevision*: int32
    textRevision*: int32
    wrapCacheHashLo*: uint32
    wrapCacheHashHi*: uint32
    wrapCacheWidth*: float32
    wrapCacheFontSize*: float32
    wrapCacheFontWeight*: int32
    wrapCacheMono*: bool
    wrapCacheWordWrap*: bool
    wrapCacheValid*: bool
