## Current-line highlight emission tests (TextAreaSpec.currentLineHighlight).
## Policy under test: the spec flag defaults off and off-state emission is
## byte-identical to the pre-feature golden path (independent reference
## emission, field-by-field, following the decorations-test precedent).
## When on and the node is focused, exactly one extra cmdRect (the caret's
## visual line band: selection color at 35% alpha, behind selection/text,
## above the node background) is emitted, regardless of the caret blink
## phase. Unfocused/disabled nodes emit no band, wrapped carets highlight
## only their continuation line, and the band follows the loop's ly math
## under vertical scroll while spanning the visible content width.

import std/math
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types]
import core/[draw_primitives, multiline_text]
import widgets/[catalog, widget_types]
import ./textarea_ref_emit
import ./mocks/mock_backends

const
  Ink = Color(r: 16'u8, g: 16'u8, b: 16'u8, a: 255'u8)
  SelBlue = Color(r: 70'u8, g: 110'u8, b: 230'u8, a: 255'u8)

proc makeTa(text: string; caretRune: int32; anchorRune: int32;
            highlight: bool): InteractiveNode =
  result = InteractiveNode(
    id: "ta", kind: nkTextArea, visible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 220.0'f32, h: 120.0'f32),
    textArea: TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32,
                           currentLineHighlight: highlight),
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

proc emitFor(node: var InteractiveNode; focused: bool; caretVisible = true): seq[DrawCmd] =
  var cmds: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: (if focused: "ta" else: "other"),
                           caretVisible: caretVisible)
  emitTextAreaDrawCmds(node, state, node.styleNormal, 1.0'f32, measure, cmds)
  result = cmds

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32

proc hlFill(style: VisualStyle): Color {.inline.} =
  ## Expected band fill at effOpacity 1.0: selection color at 35% alpha.
  scaleAlpha(style.selectionColor, 1.0'f32 * 0.35'f32)

# --- Field-by-field command comparison (decorations-test precedent) ---
proc cmdsEqual(a, b: DrawCmd): bool =
  ## Variant objects have no generated ==, so compare the fields that the
  ## kind actually carries (cmdPath squiggles never occur without decorations).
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
    result = b.kind == a.kind

proc assertSameCmds(actual, expected: openArray[DrawCmd]; label: string) =
  doAssert actual.len == expected.len,
    label & ": cmd count " & $actual.len & " != " & $expected.len
  for i in 0 ..< actual.len:
    doAssert cmdsEqual(actual[i], expected[i]),
      label & ": cmd " & $i & " differs: " & $actual[i].kind & " vs " & $expected[i].kind

# --- Reference (pre-feature) emission, computed independently here ---
proc checkGolden(node: var InteractiveNode; label: string) =
  var expected: seq[DrawCmd] = @[]
  let measure = makeMockTextMeasurer()
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  referenceEmit(node, state, node.styleNormal, 1.0'f32, measure, expected)
  let actual = emitFor(node, focused = true, caretVisible = true)
  assertSameCmds(actual, expected, label)

# --- Extraction helpers ---
proc rectOf(cmd: DrawCmd): Rect =
  result = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  case cmd.kind
  of cmdRect: result = cmd.rect
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard

proc fillIdxs(cmds: openArray[DrawCmd]; fill: Color): seq[int] =
  result = @[]
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if c.fillColor == fill:
        result.add(i)
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard

proc firstTextIdx(cmds: openArray[DrawCmd]; style: VisualStyle; text: string): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdText:
      if result < 0 and c.text == text and c.fontSize == style.fontSize and
         c.fontWeight == style.fontWeight:
        result = i
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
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

proc testOffMatchesReference() =
  ## (a) With the flag off (explicitly or by zero default), emission is
  ## identical to the pre-feature reference, field by field.
  let defSpec = TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32)
  doAssert not defSpec.currentLineHighlight ## zero default
  var a = makeTa("alpha beta gamma delta epsilon\nsecond line ação", 3'i32, 3'i32, false)
  checkGolden(a, "off plain multiline")
  var b = makeTa("", 0'i32, 0'i32, false)
  checkGolden(b, "off placeholder")
  var c = makeTa("alpha beta gamma delta epsilon zeta", 12'i32, 5'i32, false)
  c.rect.w = 120.0'f32
  c.taState.scrollY = 20.0'f32
  c.taState.scrollX = 7.0'f32
  checkGolden(c, "off wrapped+scroll+selection+caret")
  var d = makeTa("x\n\ny", 2'i32, 2'i32, false)
  checkGolden(d, "off empty logical line")

proc testOnFocusedHighlight() =
  ## (b) On+focused: exactly one extra band rect before the selection and
  ## content text on the caret line, spanning the content width with the
  ## selection-geometry height, selection color at 35% alpha. Emitted with
  ## the caret blink off to prove the band is steady, not blink-gated.
  var on = makeTa("alpha\nbeta\ngamma", 8'i32, 6'i32, true)
  let onCmds = emitFor(on, focused = true, caretVisible = false)
  var off = makeTa("alpha\nbeta\ngamma", 8'i32, 6'i32, false)
  let offCmds = emitFor(off, focused = true, caretVisible = false)
  let fill = hlFill(on.styleNormal)
  doAssert fill.r == SelBlue.r and fill.g == SelBlue.g and fill.b == SelBlue.b
  doAssert fill.a == 89'u8, "band alpha=" & $fill.a & " (255 * 0.35)"
  let idxs = fillIdxs(onCmds, fill)
  doAssert idxs.len == 1, "highlight rects=" & $idxs.len
  let band = rectOf(onCmds[idxs[0]])
  doAssert near(band.x, 44.0'f32), "band x=" & $band.x ## contentX: gutter 36 + pad 8
  doAssert near(band.w, 168.0'f32), "band w=" & $band.w ## 220 - 36 - 8 - 8
  doAssert near(band.y, 28.0'f32), "band y=" & $band.y ## ly(26) + 2 on visual line 1
  doAssert near(band.h, 16.0'f32), "band h=" & $band.h ## lineHeight 20 - 4
  let selIdxs = fillIdxs(onCmds, SelBlue)
  doAssert selIdxs.len == 1 and idxs[0] < selIdxs[0], "band must precede selection"
  let textIdx = firstTextIdx(onCmds, on.styleNormal, "beta")
  doAssert textIdx > idxs[0], "band must precede content text"
  doAssert caretRectIdx(onCmds) == -1, "blink-off: no caret, but band stays"
  var stripped: seq[DrawCmd] = @[]
  for i, c in onCmds:
    if i != idxs[0]:
      stripped.add(c)
  assertSameCmds(stripped, offCmds, "on minus band == off")

proc testOnUnfocusedNoHighlight() =
  ## (c) On but unfocused (or disabled): the flag adds nothing at all.
  var on = makeTa("alpha\nbeta", 7'i32, 6'i32, true)
  let onCmds = emitFor(on, focused = false, caretVisible = true)
  var off = makeTa("alpha\nbeta", 7'i32, 6'i32, false)
  let offCmds = emitFor(off, focused = false, caretVisible = true)
  assertSameCmds(onCmds, offCmds, "unfocused on == off")
  doAssert fillIdxs(onCmds, hlFill(on.styleNormal)).len == 0
  var disOn = makeTa("alpha\nbeta", 7'i32, 6'i32, true)
  disOn.disabled = true
  let disOnCmds = emitFor(disOn, focused = true, caretVisible = true)
  var disOff = makeTa("alpha\nbeta", 7'i32, 6'i32, false)
  disOff.disabled = true
  let disOffCmds = emitFor(disOff, focused = true, caretVisible = true)
  assertSameCmds(disOnCmds, disOffCmds, "disabled on == off")
  doAssert fillIdxs(disOnCmds, hlFill(disOn.styleNormal)).len == 0

proc testWrappedContinuationHighlight() =
  ## (d) Caret on a wrapped continuation highlights that visual line only.
  var node = makeTa("alpha beta gamma delta", 17'i32, 17'i32, true)
  node.rect.w = 120.0'f32 ## contentW 68 at 7px/rune forces soft wraps
  let cmds = emitFor(node, focused = true, caretVisible = true)
  doAssert node.taState.wrapCacheLines.len > 1, "expected wrapped lines"
  let vIdx = visualLineForCaret(node.taState.wrapCacheLines, node.caretRuneIdx)
  doAssert vIdx >= 1, "caret must sit on a continuation line, vIdx=" & $vIdx
  let idxs = fillIdxs(cmds, hlFill(node.styleNormal))
  doAssert idxs.len == 1, "highlight rects=" & $idxs.len
  let band = rectOf(cmds[idxs[0]])
  let expectY = 6.0'f32 + float32(vIdx) * 20.0'f32 + 2.0'f32
  doAssert near(band.y, expectY), "band y=" & $band.y & " want " & $expectY
  doAssert not near(band.y, 8.0'f32), "first visual line must not be highlighted"
  doAssert near(band.x, 44.0'f32) and near(band.w, 68.0'f32),
    "band span x=" & $band.x & " w=" & $band.w

proc testScrolledHighlight() =
  ## (e) The band follows the loop's ly math under scrollY (and its span
  ## covers the visible content width regardless of scrollX).
  var node = makeTa("l0\nl1\nl2\nl3\nl4 ação", 10'i32, 10'i32, true)
  node.taState.scrollY = 25.0'f32
  node.taState.scrollX = 7.0'f32
  let cmds = emitFor(node, focused = true, caretVisible = true)
  let idxs = fillIdxs(cmds, hlFill(node.styleNormal))
  doAssert idxs.len == 1, "highlight rects=" & $idxs.len
  let band = rectOf(cmds[idxs[0]])
  ## ly of visual line 3 = 0 + 6 + 3*20 - 25 = 41; band y = ly + 2.
  doAssert near(band.y, 43.0'f32), "band y=" & $band.y
  doAssert near(band.x, 44.0'f32) and near(band.w, 168.0'f32),
    "band span x=" & $band.x & " w=" & $band.w
  let textIdx = firstTextIdx(cmds, node.styleNormal, "l3")
  doAssert textIdx >= 0
  var textY = 0.0'f32
  case cmds[textIdx].kind
  of cmdText: textY = cmds[textIdx].y
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert near(band.y, textY + 2.0'f32), "band must track the line's ly"

proc testCatalogPassthrough() =
  ## The widgets constructor forwards the trailing flag into the spec and
  ## defaults it off, leaving existing calls unchanged.
  let on: Widget = textArea(id = "hlTa", text = "x", currentLineHighlight = true)
  doAssert on.textAreaSpec.currentLineHighlight
  let off: Widget = textArea(id = "hlTa2", text = "x")
  doAssert not off.textAreaSpec.currentLineHighlight

proc runCurrentLineHighlightTests*() =
  testOffMatchesReference()
  testOnFocusedHighlight()
  testOnUnfocusedNoHighlight()
  testWrappedContinuationHighlight()
  testScrolledHighlight()
  testCatalogPassthrough()
  echo "test_current_line_highlight.nim passed (off=golden, on+focused band, unfocused/disabled quiet, wrap continuation, scroll ly, catalog passthrough)."

when isMainModule:
  runCurrentLineHighlightTests()
