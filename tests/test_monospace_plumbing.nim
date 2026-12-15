## Monospace plumbing tests (ADR-018): style flag -> measurer -> wrap cache,
## caret math, and cmdText emission for text areas, plus the widget
## constructor pass-through. Uses a mono-aware fake measurer (mono advance
## 1.0*size/rune vs proportional 0.5*size/rune) so flag threading is observable.

import std/[math, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import core/[multiline_text, rich_text, text_input, text_wrap]
import widgets/[catalog, theme, widget_types]

const
  Ink = Color(r: 16'u8, g: 16'u8, b: 16'u8, a: 255'u8)
  SelBlue = Color(r: 70'u8, g: 110'u8, b: 230'u8, a: 255'u8)
  Red = Color(r: 220'u8, g: 30'u8, b: 30'u8, a: 255'u8)

proc makeMonoAwareMeasurer(): TextMeasurer =
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 =
    discard fontWeight
    result = float32(text.runeLen) * (if mono: fontSize * 1.0'f32 else: fontSize * 0.5'f32)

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

proc emitWithMeasure(node: var InteractiveNode; measure: TextMeasurer): seq[DrawCmd] =
  var cmds: seq[DrawCmd] = @[]
  let state = UiInputState(focusedId: "ta", caretVisible: true)
  emitTextAreaDrawCmds(node, state, node.styleNormal, 1.0'f32, measure, cmds)
  result = cmds

proc assertAllTextMono(cmds: openArray[DrawCmd]; want: bool; label: string) =
  var seen = 0
  for c in cmds:
    case c.kind
    of cmdText:
      inc seen
      doAssert c.monospace == want, label & ": text='" & c.text & "' monospace=" & $c.monospace
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert seen > 0, label & ": no cmdText emitted"

proc lineTexts(node: InteractiveNode): seq[string] =
  result = @[]
  for vl in node.taState.wrapCacheLines:
    result.add(vl.text)

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32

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

proc testMonospaceEmission() =
  ## style.monospace=true reaches every cmdText site (golden path, decorated
  ## segments, gutter digits, placeholder); the default stays false.
  let measure = makeMonoAwareMeasurer()
  var golden = makeTa("alpha beta", @[], 5'i32, 5'i32)
  golden.styleNormal.monospace = true
  let goldenCmds = emitWithMeasure(golden, measure)
  assertAllTextMono(goldenCmds, true, "golden+gutter")
  ## Caret x uses the mono prefix width: contentX 44 + 5 runes * 14px.
  let caretIdx = caretRectIdx(goldenCmds)
  doAssert caretIdx >= 0
  var caretRect = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  case goldenCmds[caretIdx].kind
  of cmdRect: caretRect = goldenCmds[caretIdx].rect
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert near(caretRect.x, 44.0'f32 + 70.0'f32), "caret x=" & $caretRect.x
  var decorated = makeTa("alpha beta", @[fgRun(0'i32, 5'i32, Red)], 0'i32, 0'i32)
  decorated.styleNormal.monospace = true
  assertAllTextMono(emitWithMeasure(decorated, measure), true, "decorated+gutter")
  var placeholder = makeTa("", @[], 0'i32, 0'i32)
  placeholder.styleNormal.monospace = true
  assertAllTextMono(emitWithMeasure(placeholder, measure), true, "placeholder+gutter")
  var plain = makeTa("alpha beta", @[], 0'i32, 0'i32)
  assertAllTextMono(emitWithMeasure(plain, measure), false, "default proportional")

proc testMonospaceWrapCacheKey() =
  ## Same text/width/font with only the mono flag flipped must rewrap and
  ## flip the cached key back and forth (wrapCacheMono).
  var node = makeTa("alpha beta gamma delta epsilon", @[], 0'i32, 0'i32)
  let measure = makeMonoAwareMeasurer()
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, false)
  doAssert node.taState.wrapCacheValid and not node.taState.wrapCacheMono
  let propTexts = lineTexts(node)
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, false)
  doAssert lineTexts(node) == propTexts ## cache hit, unchanged
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, true)
  doAssert node.taState.wrapCacheMono
  let monoTexts = lineTexts(node)
  doAssert monoTexts.len > propTexts.len,
    "mono lines=" & $monoTexts.len & " prop lines=" & $propTexts.len
  doAssert monoTexts != propTexts
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, false)
  doAssert not node.taState.wrapCacheMono and lineTexts(node) == propTexts

proc testMonospaceClickToCaret() =
  ## Click-to-caret resolves through mono advances when styleNormal is mono:
  ## relX 49px at 14px/rune lands on rune 4 (midpoint rule), not rune 7+.
  var node = makeTa("alpha beta gamma", @[], 0'i32, 0'i32)
  node.styleNormal.monospace = true
  let measure = makeMonoAwareMeasurer()
  var st = UiInputState(hoveredId: "ta", mouseX: 44.0'f32 + 49.0'f32, mouseY: 10.0'f32,
                        mouseJustPressed: true)
  updateTextAreaMouse(node, st, 0.05'f32, measure)
  doAssert node.caretRuneIdx == 4'i32, "caret=" & $node.caretRuneIdx
  doAssert node.taState.wrapCacheMono

proc testWidgetTextAreaMonospace() =
  ## textArea(monospace=true) sets the flag on all four styles
  ## (normal/hover/active/focus) so hover/focus never flips the face;
  ## the default stays proportional on every style.
  let monoTa = textArea(id = "monoTa", text = "x", monospace = true)
  doAssert monoTa.styleNormal.monospace and monoTa.styleHover.monospace and
    monoTa.styleActive.monospace and monoTa.styleFocus.monospace
  let propTa = textArea(id = "propTa", text = "x")
  doAssert not propTa.styleNormal.monospace and not propTa.styleHover.monospace and
    not propTa.styleActive.monospace and not propTa.styleFocus.monospace
  doAssert baseVisualStyle(defaultDarkTheme(), Color(), Color(), Color(),
                           monospace = true).monospace
  doAssert not baseVisualStyle(defaultDarkTheme(), Color(), Color(), Color()).monospace

proc testWrapBinaryAndCacheInvalidation() =
  let measure = makeMonoAwareMeasurer()
  var node = makeTa("alpha beta", @[], 0'i32, 0'i32)
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, false)
  doAssert lineTexts(node) == @["alpha beta"]
  node.text = "omega zeta" # same byte length, different content
  ensureTextAreaWrap(node, 70.0'f32, 14.0'f32, 400'i32, measure, false)
  doAssert lineTexts(node) == @["omega zeta"],
    "same-length replacement must invalidate the wrap cache"
  # A grapheme cluster wider than maxWidth still advances whole (never splits combining mark).
  let gr = wrapTextLines("e\u0301e\u0301", 10.0'f32, 14.0'f32, 400'i32, true, measure, false)
  doAssert gr.len == 2
  for l in gr:
    doAssert l.text == "e\u0301"
  # Binary-search wrapping of a long no-space line preserves every rune.
  let longLine = "日本語日本語日本語日本語日本語日本語日本語日本語日本語日本語"
  let wrapped = wrapTextLines(longLine, 45.0'f32, 14.0'f32, 400'i32, true, measure, false)
  doAssert wrapped.len > 1
  var joined = ""
  for l in wrapped:
    doAssert l.text.len > 0
    joined.add(l.text)
  doAssert joined == longLine

proc testBinaryCaretAndRuneIndex() =
  let measure = makeMonoAwareMeasurer()
  var field = InteractiveNode(id: "f", kind: nkTextInput, visible: true, text: "ação",
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 30.0'f32))
  field.styleNormal.fontSize = 10.0'f32
  field.styleNormal.fontWeight = 400'i32
  doAssert runeIndexAtX(field, 2.4'f32, 0.0'f32, measure) == 0'i32
  doAssert runeIndexAtX(field, 2.6'f32, 0.0'f32, measure) == 1'i32
  doAssert runeIndexAtX(field, 11.9'f32, 0.0'f32, measure) == 2'i32
  doAssert runeIndexAtX(field, 30.0'f32, 0.0'f32, measure) == 4'i32
  field.styleNormal.letterSpacing = 4.0'f32
  doAssert runeIndexAtX(field, 2.4'f32, 0.0'f32, measure) == 0'i32
  doAssert runeIndexAtX(field, 2.6'f32, 0.0'f32, measure) == 1'i32
  doAssert runeIndexAtX(field, 9.4'f32, 0.0'f32, measure) == 1'i32
  let vl = VisualLine(text: "e\u0301x", startRune: 5'i32, endRune: 8'i32,
                      logicalIdx: 0'i32, isFirstInLogical: true)
  for xi in 0 .. 30:
    let cx = caretAtLineX(vl, float32(xi), 14.0'f32, 400'i32, measure, false)
    doAssert cx == 5'i32 or cx == 7'i32 or cx == 8'i32,
      "caret split grapheme at x=" & $xi & ": " & $cx

proc testRichLayoutCacheInvalidation() =
  let measure = makeMonoAwareMeasurer()
  let style = VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32,
                          fontWeight: 400'i32, textColor: Ink)
  let box = Rect(x: 10.0'f32, y: 20.0'f32, w: 200.0'f32, h: 40.0'f32)
  var spans = @[RichSpan(text: "abc", bold: true)]
  let a = layoutRichSpans(spans, box, style, ldLtr, measure)
  doAssert a.len == 1 and a[0].text == "abc" and a[0].rect.x == 10.0'f32
  spans[0].text = "xyz"
  let b = layoutRichSpans(spans, box, style, ldLtr, measure)
  doAssert b.len == 1 and b[0].text == "xyz"
  spans[0].bold = false
  let c = layoutRichSpans(spans, box, style, ldLtr, measure)
  doAssert not c[0].bold
  let moved = layoutRichSpans(spans, Rect(x: 25.0'f32, y: 30.0'f32, w: 200.0'f32, h: 40.0'f32),
                              style, ldLtr, measure)
  doAssert moved[0].rect.x == 25.0'f32 and moved[0].rect.y == 30.0'f32

proc runMonospacePlumbingTests*() =
  testMonospaceEmission()
  testMonospaceWrapCacheKey()
  testMonospaceClickToCaret()
  testWidgetTextAreaMonospace()
  testWrapBinaryAndCacheInvalidation()
  testBinaryCaretAndRuneIndex()
  testRichLayoutCacheInvalidation()
  echo "test_monospace_plumbing.nim passed (textarea emission sites, wrap cache key, click-to-caret, widget styles, binary wrap/caret, rich cache)."

when isMainModule:
  runMonospacePlumbingTests()
