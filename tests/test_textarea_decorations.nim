## Text-area decoration emission tests (ADR-011 follow-up, Track B-2a T2).
## Policy under test: empty decorations emit byte-identical commands to the
## old single-color logic; decorated lines clip runs to the line, ignore
## empty/out-of-range runs, snap edges outward to grapheme boundaries, and
## resolve overlaps per-property with later runs winning (fg, bg, underline
## as a unit; ukNone sets nothing). Z-order per line: node background,
## selection, segment bg, segment text, underline, caret.

import std/[math, strutils]
import contracts/[draw_cmd, geometry, nodes, typography_types]
import core/multiline_text
import ./textarea_decorations_helpers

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

proc runTextareaDecorationTests*() =
  testGoldenNoDecorations()
  testFgSegmentation()
  testPrecedenceAndCoalescing()
  testUnderlines()
  runTextareaDecorationsTail()
  echo "test_textarea_decorations.nim passed (golden compat, fg/bg segments, underlines, z-order, grapheme snapping)."

when isMainModule:
  runTextareaDecorationTests()
