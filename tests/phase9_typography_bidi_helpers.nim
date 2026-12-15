## Tail text/mono/i18n coverage for tests/test_phase9_typography_bidi.nim.

import std/[strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import core/[bidi, document_view, i18n, multiline_text, rich_text, text_input, text_utf8]
import ./mocks/mock_backends

proc makeMonoAwareMeasurerP9*(): TextMeasurer =
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 =
    discard fontWeight
    result = float32(text.runeLen) * (if mono: fontSize * 1.0'f32 else: fontSize * 0.5'f32)

proc cmdTextMono*(cmds: openArray[DrawCmd]; text: string): bool =
  ## Monospace flag of the first cmdText carrying `text` (false if absent).
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == text: return c.monospace
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  result = false


proc testRichCodeSpanMonoMeasure() =
  ## ADR-018: code spans measure with mono=true (matching their
  ## monospace=true emission); non-code spans stay proportional.
  let measure = makeMonoAwareMeasurerP9()
  let style = VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
                          opacity: 1.0'f32,
                          padding: EdgeInsets(top: 4.0'f32, left: 8.0'f32, right: 8.0'f32))
  let spans = @[RichSpan(text: "ill "), RichSpan(text: "WWW", code: true)]
  let box = Rect(x: 0.0'f32, y: 0.0'f32, w: 400.0'f32, h: 100.0'f32)
  let frags = layoutRichSpans(spans, box, style, ldLtr, measure)
  var sawIll, sawCode = false
  for f in frags:
    if f.text == "ill":
      sawIll = true
      doAssert not f.code and abs(f.rect.w - 21.0'f32) < 0.01'f32 # 3 * 14 * 0.5
    elif f.text == "WWW":
      sawCode = true
      doAssert f.code and abs(f.rect.w - 48.0'f32) < 0.01'f32 # 3 * 14 mono + 6 pad
  doAssert sawIll and sawCode
  var node = InteractiveNode(id: "rtm", kind: nkRichText, visible: true, rect: box,
                             styleNormal: style, spans: spans)
  var cmds: seq[DrawCmd] = @[]
  emitRichTextDrawCmds(node, style, ldLtr, 1.0'f32, measure, cmds)
  doAssert cmdTextMono(cmds, "WWW"), "code fragment must emit monospace=true"
  doAssert not cmdTextMono(cmds, "ill"), "plain fragment must emit monospace=false"

proc testDocumentCodeMonoMeasure() =
  ## No-wrap code blocks measure with mono=true, matching the monospace
  ## emission for dbCode fragments (ADR-018).
  let measure = makeMonoAwareMeasurerP9()
  let codeStyle = VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32,
                              fontWeight: 400'i32, opacity: 1.0'f32)
  let styles = DocStyles(body: codeStyle, code: codeStyle, codeWrap: false)
  var state = DocViewState()
  let blocks = @[DocBlock(kind: dbCode, spans: @[RichSpan(text: "ill WWW", code: true)])]
  doAssert ensureDocLayout(state, blocks, 400.0'f32, styles, ldLtr, 1'i32, 0'i32, measure)
  doAssert state.layout.len == 1 and state.layout[0].fragments.len == 1
  let frag = state.layout[0].fragments[0]
  doAssert frag.code and abs(frag.rect.w - 98.0'f32) < 0.01'f32 # 7 runes * 14 mono
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(state, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert cmdTextMono(cmds, "ill WWW"), "dbCode fragment must emit monospace=true"

proc testImp26TextAndI18nDepth() =
  ## IMP-26: UAX #29 ZWNJ/Prepend/Hangul/GB11 ZWJ, letterSpacing fit/caret,
  ## BCP47 subtag walk + found-catalog plural + pl/ja CLDR, Syriac/Thaana/Adlam BiDi + N1,
  ## RichText grapheme-break, and IME composition preedit without undo.
  let meas = makeMockTextMeasurer()
  # 1. UAX #29: ZWNJ (GB9), Hangul Jamo L+V+T (GB6-8), GB11 ZWJ gating
  doAssert graphemeCount("a\u200Cb") == 2'i32 # a+ZWNJ | b
  doAssert graphemeCount("\u1100\u1161\u11A8") == 1'i32 # Hangul L+V+T
  doAssert graphemeCount("a\u200Db") == 2'i32 # non-pictographic ZWJ does NOT join 'b'
  doAssert graphemeCount("👨\u200D💻") == 1'i32 # pictographic ZWJ joins

  # 2. letterSpacing in fitTextToWidth and runeIndexAtX
  let fitNoSp = fitTextToWidth("ABCD", 30.0'f32, 14.0'f32, 400'i32, opEllipsis, 10.0'f32, meas, 0.0'f32)
  let fitSp = fitTextToWidth("ABCD", 30.0'f32, 14.0'f32, 400'i32, opEllipsis, 10.0'f32, meas, 4.0'f32)
  doAssert fitNoSp.fittedText == "ABCD"
  doAssert fitSp.fittedText != "ABCD" # 4*7 + 3*4 = 40 > 30.5 -> ellipsis

  # 3. BCP47 subtag walk + found-catalog plural + pl/ja CLDR
  doAssert cldrPluralCategory("pl", 1'i32) == "one"
  doAssert cldrPluralCategory("pl", 3'i32) == "few"
  doAssert cldrPluralCategory("pl", 5'i32) == "many"
  doAssert cldrPluralCategory("ja", 1'i32) == "other"
  var store = initI18nStore(fallbackLocale = "pl-PL", activeLocale = "zh-Hant-TW")
  store.catalogs["zh-Hant"] = LocaleCatalog(locale: "zh-Hant", messages: {
    "hi": Message(kind: mkText, text: "繁體")
  }.toTable)
  store.catalogs["pl-PL"] = LocaleCatalog(locale: "pl-PL", messages: {
    "items": Message(kind: mkPlural, hasOne: true, one: "{count} plik",
                     hasFew: true, few: "{count} pliki",
                     hasMany: true, many: "{count} plikow", other: "{count}x")
  }.toTable)
  doAssert resolveText(store, "hi") == "繁體"
  doAssert resolvePlural(store, "items", 3'i32) == "3 pliki"

  # 4. BiDi Syriac/Thaana/Adlam + N1 neutral inside RTL
  doAssert classifyBidi(Rune(0x0710'i32)) == bcAL # Syriac
  doAssert classifyBidi(Rune(0x0780'i32)) == bcAL # Thaana
  doAssert classifyBidi(Rune(0x1E900'i32)) == bcR # Adlam
  let n1 = reorderBidiLine("שלום hello world", ldRtl)
  doAssert n1.visualText.contains("hello world"), "N1 must keep LTR space inside RTL: " & n1.visualText

  # 5. RichText grapheme-breaks oversized non-space token
  let st = VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32, opacity: 1.0'f32)
  let longFrags = layoutRichSpans(@[RichSpan(text: "ABCDEFGHIJKL")],
                                  Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 100.0'f32),
                                  st, ldLtr, meas)
  doAssert longFrags.len >= 2, "oversized token must grapheme-wrap across lines"

  # 6. IME composition preedit without touching text or undoStack
  var inpNode = InteractiveNode(id: "ime1", kind: nkTextInput, visible: true,
                                text: "ab", caretRuneIdx: 2'i32, selectionAnchor: 2'i32,
                                rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 32.0'f32),
                                styleNormal: st)
  var inpNodes = @[inpNode]
  var uState = UiInputState(focusedId: "ime1")
  let clip = ClipboardOps(getText: proc (): string {.gcsafe, raises: [].} = "",
                          setText: proc (t: string) {.gcsafe, raises: [].} = discard)
  let ev1 = processTextInput(inpNodes, uState,
    TextInputEvent(isComposing: true, composingText: "にほん", composingCursor: 2'i32),
    clip, 0.016'f32)
  doAssert inpNodes[0].text == "ab" and inpNodes[0].preeditText == "にほん"
  doAssert inpNodes[0].taState.undoStack.len == 0 and ev1.len == 0
  let ev2 = processTextInput(inpNodes, uState,
    TextInputEvent(textInput: "日本"), clip, 0.016'f32)
  doAssert inpNodes[0].text == "ab日本" and inpNodes[0].preeditText == ""
  doAssert inpNodes[0].taState.undoStack.len == 1 and ev2.len == 1


proc runPhase9TypographyBidiTail*() =
  testRichCodeSpanMonoMeasure()
  testDocumentCodeMonoMeasure()
  testImp26TextAndI18nDepth()
