## Text-area decoration emission tests (ADR-011 follow-up, Track B-2a T2).
## Policy under test: empty decorations emit byte-identical commands to the
## old single-color logic; decorated lines clip runs to the line, ignore
## empty/out-of-range runs, snap edges outward to grapheme boundaries, and
## resolve overlaps per-property with later runs winning (fg, bg, underline
## as a unit; ukNone sets nothing). Z-order per line: node background,
## selection, segment bg, segment text, underline, caret.

import std/[math, strutils, unicode]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types]
import core/multiline_text
import ./textarea_ref_emit
import ./mocks/mock_backends

const
  Ink = Color(r: 16'u8, g: 16'u8, b: 16'u8, a: 255'u8)
  SelBlue = Color(r: 70'u8, g: 110'u8, b: 230'u8, a: 255'u8)
  Red = Color(r: 220'u8, g: 30'u8, b: 30'u8, a: 255'u8)
  Blue = Color(r: 30'u8, g: 80'u8, b: 220'u8, a: 255'u8)
  Green = Color(r: 30'u8, g: 170'u8, b: 60'u8, a: 255'u8)
  Yellow = Color(r: 240'u8, g: 220'u8, b: 60'u8, a: 255'u8)
  Purple = Color(r: 150'u8, g: 60'u8, b: 200'u8, a: 255'u8)
proc makeTa(text: string; decorations: seq[DecorationRun];
            caretRune: int32; anchorRune: int32): InteractiveNode =
  result = InteractiveNode(
    id: "ta", kind: nkTextArea, visible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 220.0'f32, h: 120.0'f32),
    textArea: TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32),
    styleNormal: VisualStyle(
      textColor: Ink, selectionColor: SelBlue,
      bgColor: Color(r: 250'u8, g: 250'u8, b: 250'u8, a: 255'u8),
      borderColor: Color(r: 120'u8, g: 120'u8, b: 120'u8, a: 255'u8),
      borderWidth: 1.0'f32, fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
      opacity: 1.0'f32,
      padding: EdgeInsets(top: 6.0'f32, right: 8.0'f32, bottom: 6.0'f32, left: 8.0'f32)),
    text: text, placeholder: "hint text",
    placeholderColor: Color(r: 140'u8, g: 140'u8, b: 140'u8, a: 255'u8),
    caretRuneIdx: caretRune, selectionAnchor: anchorRune)
  result.taState.decorations = decorations
proc emitFor(node: var InteractiveNode): seq[DrawCmd] =
  var cmds: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  emitTextAreaDrawCmds(node, state, node.styleNormal, 1.0'f32, measure, cmds)
  result = cmds

# --- Reference (old single-color) emission, computed independently here ---
proc cmdsEqual(a, b: DrawCmd): bool =
  ## Field-by-field comparison (variant objects have no generated ==).
  result = false
  if a.blend != b.blend:
    return
  case a.kind
  of cmdRect:
    case b.kind
    of cmdRect:
      result = a.rect == b.rect and a.fillColor == b.fillColor and
        a.borderColor == b.borderColor and a.borderWidth == b.borderWidth and
        a.radius == b.radius and a.radii == b.radii and a.hasRadii == b.hasRadii and
        a.edgeWidths == b.edgeWidths and a.edgeColors == b.edgeColors and
        a.hasEdgeBorders == b.hasEdgeBorders
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  of cmdText:
    case b.kind
    of cmdText:
      result = a.x == b.x and a.y == b.y and a.lineHeight == b.lineHeight and
        a.text == b.text and a.fontSize == b.fontSize and
        a.fontWeight == b.fontWeight and a.color == b.color and
        a.italic == b.italic and a.monospace == b.monospace
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  of cmdClipPush:
    case b.kind
    of cmdClipPush:
      result = a.clipRect == b.clipRect
    of cmdRect, cmdText, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  of cmdClipPop:
    result = b.kind == cmdClipPop
  of cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    ## The text-area emitter never produces these kinds (cmdPath squiggles are
    ## covered separately in testUnderlines); kind equality suffices here.
    result = b.kind == a.kind
proc assertSameCmds(actual, expected: seq[DrawCmd]; label: string) =
  doAssert actual.len == expected.len,
    label & ": cmd count " & $actual.len & " != " & $expected.len
  for i in 0 ..< actual.len:
    doAssert cmdsEqual(actual[i], expected[i]),
      label & ": cmd " & $i & " differs: " & $actual[i].kind & " vs " & $expected[i].kind
proc checkGolden(node: var InteractiveNode; label: string) =
  var expected: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  referenceEmit(node, state, node.styleNormal, 1.0'f32, measure, expected)
  let actual = emitFor(node)
  assertSameCmds(actual, expected, label)

# --- Extraction helpers ---
type
  ContentSeg = object
    text: string
    color: Color
    x: float32
    y: float32
proc contentSegs(cmds: openArray[DrawCmd]; style: VisualStyle): seq[ContentSeg] =
  result = @[]
  for c in cmds:
    case c.kind
    of cmdText:
      if c.fontSize == style.fontSize and c.fontWeight == style.fontWeight:
        result.add(ContentSeg(text: c.text, color: c.color, x: c.x, y: c.y))
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc contentTexts(cmds: openArray[DrawCmd]; style: VisualStyle): seq[string] =
  result = @[]
  for seg in contentSegs(cmds, style):
    result.add(seg.text)
proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32
proc firstRectIdx(cmds: openArray[DrawCmd]; fill: Color): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if result < 0 and c.fillColor == fill:
        result = i
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc firstTextIdx(cmds: openArray[DrawCmd]; style: VisualStyle; text: string): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdText:
      if result < 0 and c.text == text and c.fontSize == style.fontSize:
        result = i
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc firstPathIdx(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdPath:
      if result < 0:
        result = i
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
      discard
proc caretRectIdx(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if result < 0 and c.rect.w == 1.5'f32:
        result = i
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc fgRun(s0, e0: int32; col: Color): DecorationRun =
  result = DecorationRun(startRune: s0, endRune: e0, hasFgColor: true, fgColor: col,
                         underlineKind: ukNone)

proc testGoldenNoDecorations() =
  var a = makeTa("alpha beta gamma delta epsilon\nsecond line ação", @[], 3'i32, 3'i32)
  checkGolden(a, "plain multiline")
  var b = makeTa("", @[], 0'i32, 0'i32)
  checkGolden(b, "placeholder")
  var c = makeTa("alpha beta gamma delta epsilon zeta", @[], 12'i32, 5'i32)
  c.rect.w = 120.0'f32
  c.taState.scrollY = 20.0'f32
  c.taState.scrollX = 7.0'f32
  checkGolden(c, "wrapped+scroll+selection+caret")
  var d = makeTa("x\n\ny", @[], 2'i32, 2'i32)
  checkGolden(d, "empty logical line")

proc testFgSegmentation() =
  var mid = makeTa("alpha beta", @[fgRun(2'i32, 8'i32, Red)], 0'i32, 0'i32)
  let midCmds = emitFor(mid)
  doAssert contentTexts(midCmds, mid.styleNormal) == @["al", "pha be", "ta"]
  let midContent = contentSegs(midCmds, mid.styleNormal)
  doAssert midContent[0].color == Ink and midContent[1].color == Red and
    midContent[2].color == Ink
  doAssert near(midContent[1].x, 44.0'f32 + 14.0'f32) ## 2 runes * 7px from contentX

  var multi = makeTa("alpha beta\ngamma delta", @[fgRun(8'i32, 16'i32, Blue)], 0'i32, 0'i32)
  let multiCmds = emitFor(multi)
  doAssert contentTexts(multiCmds, multi.styleNormal) ==
    @["alpha be", "ta", "gamma", " delta"]
  let multiContent = contentSegs(multiCmds, multi.styleNormal)
  doAssert multiContent[1].color == Blue and multiContent[2].color == Blue
  doAssert multiContent[0].color == Ink and multiContent[3].color == Ink
  doAssert near(multiContent[2].x, 44.0'f32) ## line-local: second line restarts at contentX
  doAssert near(multiContent[2].y, 26.0'f32) ## ly of visual line 1 (6 + 20)

  var wrapped = makeTa("alpha beta gamma", @[fgRun(3'i32, 12'i32, Red)], 0'i32, 0'i32)
  wrapped.rect.w = 120.0'f32
  let wrappedCmds = emitFor(wrapped)
  doAssert contentTexts(wrappedCmds, wrapped.styleNormal) ==
    @["alp", "ha ", "beta ", "g", "amma"],
    contentTexts(wrappedCmds, wrapped.styleNormal).join("|")
  let wrappedContent = contentSegs(wrappedCmds, wrapped.styleNormal)
  doAssert wrappedContent[1].color == Red and wrappedContent[2].color == Red and
    wrappedContent[3].color == Red
  doAssert wrappedContent[0].color == Ink and wrappedContent[4].color == Ink
  doAssert near(wrappedContent[1].x, 44.0'f32 + 21.0'f32)
  doAssert near(wrappedContent[2].x, 44.0'f32) ## wrapped line measures from its own start

proc testPrecedenceAndCoalescing() =
  let vl = VisualLine(logicalIdx: 0'i32, startRune: 0'i32, endRune: 10'i32,
                      isFirstInLogical: true, riRunBefore: 0'i32, text: "abcdefghij")
  let runs = @[
    DecorationRun(startRune: 0'i32, endRune: 6'i32, hasFgColor: true, fgColor: Red,
                  hasBgColor: true, bgColor: Yellow, underlineKind: ukSolid,
                  hasUnderlineColor: true, underlineColor: Red),
    DecorationRun(startRune: 3'i32, endRune: 9'i32, hasFgColor: true, fgColor: Blue,
                  underlineKind: ukNone),
    DecorationRun(startRune: 4'i32, endRune: 5'i32, underlineKind: ukSquiggly,
                  hasUnderlineColor: true, underlineColor: Green)]
  let segs = decorationSegmentsForVisualLine(vl, runs)
  doAssert segs.len == 6, "segments=" & $segs.len
  doAssert segs[0].startRune == 0'i32 and segs[0].endRune == 3'i32
  doAssert segs[0].hasFgColor and segs[0].fgColor == Red
  doAssert segs[0].hasBgColor and segs[0].bgColor == Yellow
  doAssert segs[0].underlineKind == ukSolid and segs[0].underlineColor == Red
  ## [3,4): later fg wins, earlier bg + solid underline survive (ukNone sets nothing)
  doAssert segs[1].startRune == 3'i32 and segs[1].endRune == 4'i32
  doAssert segs[1].fgColor == Blue and segs[1].bgColor == Yellow
  doAssert segs[1].underlineKind == ukSolid and segs[1].underlineColor == Red
  ## [4,5): later underline (kind+color as a unit) wins, fg/bg unchanged
  doAssert segs[2].underlineKind == ukSquiggly and segs[2].underlineColor == Green
  doAssert segs[2].fgColor == Blue and segs[2].bgColor == Yellow
  doAssert segs[3].startRune == 5'i32 and segs[3].endRune == 6'i32
  doAssert segs[3].underlineKind == ukSolid and segs[3].fgColor == Blue
  ## [6,9): only the second run remains
  doAssert segs[4].startRune == 6'i32 and segs[4].endRune == 9'i32
  doAssert segs[4].fgColor == Blue and not segs[4].hasBgColor
  doAssert segs[4].underlineKind == ukNone
  doAssert segs[5].startRune == 9'i32 and segs[5].endRune == 10'i32
  doAssert not segs[5].hasFgColor and segs[5].underlineKind == ukNone
  ## Adjacent runs resolving to the same style coalesce into one segment.
  let flat = decorationSegmentsForVisualLine(vl, @[fgRun(1'i32, 3'i32, Red),
                                                  fgRun(3'i32, 5'i32, Red)])
  doAssert flat.len == 3 and flat[1].startRune == 1'i32 and flat[1].endRune == 5'i32

proc testUnderlines() =
  let runs = @[
    DecorationRun(startRune: 0'i32, endRune: 5'i32, underlineKind: ukSolid,
                  hasUnderlineColor: true, underlineColor: Red),
    DecorationRun(startRune: 6'i32, endRune: 11'i32, hasFgColor: true, fgColor: Purple,
                  underlineKind: ukSquiggly)]
  var node = makeTa("hello world", runs, 0'i32, 0'i32)
  let cmds = emitFor(node)
  doAssert contentTexts(cmds, node.styleNormal) == @["hello", " ", "world"]
  let solidIdx = firstRectIdx(cmds, Red)
  doAssert solidIdx >= 0
  let solidCmd = cmds[solidIdx]
  var solidRect = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  case solidCmd.kind
  of cmdRect: solidRect = solidCmd.rect
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert near(solidRect.x, 44.0'f32)
  doAssert near(solidRect.y, 24.0'f32) ## ly(6) + lineHeight(20) - 2
  doAssert near(solidRect.w, 35.0'f32) ## 5 runes * 7px
  doAssert near(solidRect.h, 1.0'f32)
  let pathIdx = firstPathIdx(cmds)
  doAssert pathIdx >= 0 and pathIdx > solidIdx
  let pathCmd = cmds[pathIdx]
  var pts: seq[float32] = @[]
  var strokeCol = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  var fillCol = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  var strokeW = 0.0'f32
  var isClosed = true
  case pathCmd.kind
  of cmdPath:
    pts = pathCmd.points
    strokeCol = pathCmd.strokeColor
    fillCol = pathCmd.pathFillColor
    strokeW = pathCmd.strokeWidth
    isClosed = pathCmd.closed
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: discard
  doAssert not isClosed
  doAssert near(strokeW, 1.0'f32)
  doAssert strokeCol == Purple ## falls back to segment fg
  doAssert fillCol.a == 0'u8
  doAssert pts.len == 18 ## width 35 -> 8 steps -> 9 points -> 18 floats
  doAssert near(pts[0], 86.0'f32) and near(pts[^2], 121.0'f32) ## 44+6*7 .. +35
  var minY = pts[1]
  var maxY = pts[1]
  for k in 1 .. pts.len div 2 - 1:
    minY = min(minY, pts[2 * k + 1])
    maxY = max(maxY, pts[2 * k + 1])
    doAssert (pts[2 * k + 1] == pts[1]) == (k mod 2 == 0) ## strict alternation
  doAssert near(minY, 22.5'f32) and near(maxY, 25.5'f32) ## baseY 24 +/- 1.5

proc testBgZOrder() =
  let runs = @[DecorationRun(startRune: 1'i32, endRune: 5'i32, hasFgColor: true,
                             fgColor: Red, hasBgColor: true, bgColor: Yellow,
                             underlineKind: ukSolid, hasUnderlineColor: true,
                             underlineColor: Red)]
  var node = makeTa("abcdef", runs, 4'i32, 0'i32)
  let cmds = emitFor(node)
  doAssert cmds[0].kind == cmdRect ## node background first
  doAssert contentTexts(cmds, node.styleNormal) == @["a", "bcde", "f"]
  let selIdx = firstRectIdx(cmds, SelBlue)
  let bgIdx = firstRectIdx(cmds, Yellow)
  let textIdx = firstTextIdx(cmds, node.styleNormal, "bcde")
  let ulIdx = firstRectIdx(cmds, Red)
  let caretIdx = caretRectIdx(cmds)
  doAssert selIdx >= 0 and bgIdx > selIdx and textIdx > bgIdx
  doAssert ulIdx > textIdx and caretIdx > ulIdx
  let bgCmd = cmds[bgIdx]
  var bgRect = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  case bgCmd.kind
  of cmdRect: bgRect = bgCmd.rect
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert near(bgRect.x, 51.0'f32) ## 44 + 7
  doAssert near(bgRect.w, 28.0'f32) ## 4 runes * 7px
  doAssert near(bgRect.y, 8.0'f32) ## ly(6) + 2, selection geometry height
  doAssert near(bgRect.h, 16.0'f32) ## lineHeight(20) - 4

proc checkSnap(text: string; deco: DecorationRun; expected: seq[string]; label: string) =
  var node = makeTa(text, @[deco], 0'i32, 0'i32)
  let cmds = emitFor(node)
  let texts = contentTexts(cmds, node.styleNormal)
  doAssert texts == expected, label & ": " & texts.join("|") & " != " & expected.join("|")
  doAssert texts.join("") == text ## segmentation never splits or drops a cluster
  for t in texts:
    doAssert t.runeLen > 0

proc testGraphemeSnapping() =
  checkSnap("cafe\u0301x", fgRun(4'i32, 6'i32, Red), @["caf", "e\u0301x"],
            "combining mark start snaps down")
  checkSnap("cafe\u0301x", fgRun(3'i32, 4'i32, Red), @["caf", "e\u0301", "x"],
            "combining mark end snaps up")
  checkSnap("a👨\u200D💻b", fgRun(2'i32, 3'i32, Red), @["a", "👨\u200D💻", "b"],
            "ZWJ sequence snaps outward")
  checkSnap("x🇧🇷y", fgRun(2'i32, 3'i32, Red), @["x", "🇧🇷", "y"],
            "regional-indicator pair snaps outward")
  ## The snapped segment carries the decoration color as one cmdText.
  var node = makeTa("cafe\u0301x", @[fgRun(4'i32, 6'i32, Red)], 0'i32, 0'i32)
  let content = contentSegs(emitFor(node), node.styleNormal)
  doAssert content[1].text == "e\u0301x" and content[1].color == Red
  doAssert near(content[1].x, 44.0'f32 + 21.0'f32)

proc testInvalidDecorations() =
  var node = makeTa("abc\ndef", @[
    fgRun(1'i32, 1'i32, Red), fgRun(3'i32, 1'i32, Red), fgRun(100'i32, 200'i32, Red),
    fgRun(-10'i32, -2'i32, Red), fgRun(3'i32, 4'i32, Red), ## newline only
    fgRun(-5'i32, 2'i32, Red), fgRun(5'i32, 100'i32, Blue)], 0'i32, 0'i32)
  let cmds = emitFor(node)
  doAssert contentTexts(cmds, node.styleNormal) == @["ab", "c", "d", "ef"]
  let content = contentSegs(cmds, node.styleNormal)
  doAssert content[0].color == Red and content[1].color == Ink
  doAssert content[2].color == Ink and content[3].color == Blue
  ## Runs that overlap nothing reduce to the plain golden emission.
  var plain = makeTa("abc\ndef", @[fgRun(1'i32, 1'i32, Red), fgRun(100'i32, 200'i32, Blue),
                                   fgRun(3'i32, 4'i32, Green)], 0'i32, 0'i32)
  checkGolden(plain, "only-invalid decorations")
  ## Decorations on an empty document do not disturb the placeholder.
  var empty = makeTa("", @[fgRun(0'i32, 10'i32, Red)], 0'i32, 0'i32)
  let emptyCmds = emitFor(empty)
  doAssert contentTexts(emptyCmds, empty.styleNormal) == @["hint text"]
  doAssert contentSegs(emptyCmds, empty.styleNormal)[0].color ==
    empty.placeholderColor

proc runTextareaDecorationTests*() =
  testGoldenNoDecorations()
  testFgSegmentation()
  testPrecedenceAndCoalescing()
  testUnderlines()
  testBgZOrder()
  testGraphemeSnapping()
  testInvalidDecorations()
  echo "test_textarea_decorations.nim passed (golden compat, fg/bg segments, underlines, z-order, grapheme snapping)."

when isMainModule:
  runTextareaDecorationTests()
