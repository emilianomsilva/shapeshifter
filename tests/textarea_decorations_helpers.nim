## Shared decoration fixtures and tail tests for tests/test_textarea_decorations.nim.

import std/[math, strutils, unicode]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types]
import core/multiline_text
import ./textarea_ref_emit
import ./mocks/mock_backends

const
  Ink* = Color(r: 16'u8, g: 16'u8, b: 16'u8, a: 255'u8)
  SelBlue* = Color(r: 70'u8, g: 110'u8, b: 230'u8, a: 255'u8)
  Red* = Color(r: 220'u8, g: 30'u8, b: 30'u8, a: 255'u8)
  Blue* = Color(r: 30'u8, g: 80'u8, b: 220'u8, a: 255'u8)
  Green* = Color(r: 30'u8, g: 170'u8, b: 60'u8, a: 255'u8)
  Yellow* = Color(r: 240'u8, g: 220'u8, b: 60'u8, a: 255'u8)
  Purple* = Color(r: 150'u8, g: 60'u8, b: 200'u8, a: 255'u8)
proc makeTa*(text: string; decorations: seq[DecorationRun];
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
proc emitFor*(node: var InteractiveNode): seq[DrawCmd] =
  var cmds: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  emitTextAreaDrawCmds(node, state, node.styleNormal, 1.0'f32, measure, cmds)
  result = cmds

# --- Reference (old single-color) emission, computed independently here ---
proc cmdsEqual*(a, b: DrawCmd): bool =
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
proc assertSameCmds*(actual, expected: seq[DrawCmd]; label: string) =
  doAssert actual.len == expected.len,
    label & ": cmd count " & $actual.len & " != " & $expected.len
  for i in 0 ..< actual.len:
    doAssert cmdsEqual(actual[i], expected[i]),
      label & ": cmd " & $i & " differs: " & $actual[i].kind & " vs " & $expected[i].kind
proc checkGolden*(node: var InteractiveNode; label: string) =
  var expected: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  referenceEmit(node, state, node.styleNormal, 1.0'f32, measure, expected)
  let actual = emitFor(node)
  assertSameCmds(actual, expected, label)

# --- Extraction helpers ---
type
  ContentSeg* = object
    text*: string
    color*: Color
    x*: float32
    y*: float32
proc contentSegs*(cmds: openArray[DrawCmd]; style: VisualStyle): seq[ContentSeg] =
  result = @[]
  for c in cmds:
    case c.kind
    of cmdText:
      if c.fontSize == style.fontSize and c.fontWeight == style.fontWeight:
        result.add(ContentSeg(text: c.text, color: c.color, x: c.x, y: c.y))
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc contentTexts*(cmds: openArray[DrawCmd]; style: VisualStyle): seq[string] =
  result = @[]
  for seg in contentSegs(cmds, style):
    result.add(seg.text)
proc near*(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32
proc firstRectIdx*(cmds: openArray[DrawCmd]; fill: Color): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if result < 0 and c.fillColor == fill:
        result = i
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc firstTextIdx*(cmds: openArray[DrawCmd]; style: VisualStyle; text: string): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdText:
      if result < 0 and c.text == text and c.fontSize == style.fontSize:
        result = i
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc firstPathIdx*(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdPath:
      if result < 0:
        result = i
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
      discard
proc caretRectIdx*(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if result < 0 and c.rect.w == 1.5'f32:
        result = i
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
proc fgRun*(s0, e0: int32; col: Color): DecorationRun =
  result = DecorationRun(startRune: s0, endRune: e0, hasFgColor: true, fgColor: col,
                         underlineKind: ukNone)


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


proc runTextareaDecorationsTail*() =
  testBgZOrder()
  testGraphemeSnapping()
  testInvalidDecorations()
