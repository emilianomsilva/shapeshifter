## Phase 9 unit tests: UAX #29 graphemes, UAX #9 BiDi/RTL, CLDR plurals,
## multi-line <textarea>, rich inline spans, and HarfBuzz + FreeType shaper.

import std/[strutils, tables, times, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import core/[bidi, document_view, i18n, multiline_text, rich_text, text_input, text_utf8]
import backends/font_harfbuzz
import ./mocks/mock_backends

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testGraphemeAndBidiEngine() =
  let combining = "cafe\u0301"
  doAssert graphemeCount(combining) == 4'i32
  doAssert nextGraphemeBoundary(combining, 3'i32) == 5'i32
  doAssert prevGraphemeBoundary(combining, 5'i32) == 3'i32

  let zwj = "👨\u200D💻"
  doAssert graphemeCount(zwj) == 1'i32
  doAssert nextGraphemeBoundary(zwj, 0'i32) == 3'i32

  let flag = "🇧🇷"
  doAssert graphemeCount(flag) == 1'i32
  doAssert nextGraphemeBoundary(flag, 0'i32) == 2'i32

  doAssert detectParaDirection("مرحبا بالعالم") == ldRtl
  doAssert detectParaDirection("Hello مرحبا") == ldLtr
  let reord = reorderBidiLine("عدد 42 (مرحبا)", ldRtl)
  doAssert "42" in reord.visualText
  doAssert ")" in reord.visualText

proc testCldrPluralsAndRtlMirroring() =
  let arJson = """{
    "schemaVersion": "1.0.0",
    "locale": "ar-SA",
    "displayName": "العربية",
    "direction": "rtl",
    "messages": {
      "items": {
        "zero": "لا توجد عناصر",
        "one": "عنصر واحد",
        "two": "عنصران",
        "few": "{count} عناصر",
        "many": "{count} عنصرًا",
        "other": "{count} عنصر"
      }
    }
  }"""
  var store = initI18nStore()
  store.registerCatalog(parseLocaleCatalog(arJson))
  store.activeLocale = "ar-SA"
  doAssert resolvePlural(store, "items", 0'i32) == "لا توجد عناصر"
  doAssert resolvePlural(store, "items", 1'i32) == "عنصر واحد"
  doAssert resolvePlural(store, "items", 2'i32) == "عنصران"
  doAssert resolvePlural(store, "items", 5'i32) == "5 عناصر"
  doAssert resolvePlural(store, "items", 14'i32) == "14 عنصرًا"
  doAssert resolvePlural(store, "items", 100'i32) == "100 عنصر"

  var scr = ScreenIR(
    direction: ldLtr, baseDirection: ldLtr, refW1: 1000.0'f32,
    nodes: @[InteractiveNode(
      id: "btn", kind: nkButton,
      rect: Rect(x: 30.0'f32, y: 20.0'f32, w: 120.0'f32, h: 36.0'f32),
      styleNormal: VisualStyle(textAlign: taLeft, padding: EdgeInsets(left: 16.0'f32, right: 4.0'f32))
    )]
  )
  syncScreenDirection(scr, ldRtl, 1000.0'f32)
  doAssert scr.direction == ldRtl and scr.mirroredRtl
  doAssert abs(scr.nodes[0].rect.x - 850.0'f32) < 0.01'f32
  doAssert scr.nodes[0].styleNormal.textAlign == taRight
  doAssert scr.nodes[0].styleNormal.padding.right == 16.0'f32
  syncScreenDirection(scr, ldLtr, 1000.0'f32)
  doAssert abs(scr.nodes[0].rect.x - 30.0'f32) < 0.01'f32
  doAssert scr.nodes[0].styleNormal.textAlign == taLeft

proc testMultilineTextAreaAndRichText() =
  let measure = makeMockTextMeasurer()
  let (clipOps, clipState) = makeMockClipboard()
  var ta = InteractiveNode(
    id: "ta", kind: nkTextArea, visible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 220.0'f32, h: 120.0'f32),
    textArea: TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32),
    styleNormal: VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
                             opacity: 1.0'f32, padding: EdgeInsets(top: 6.0'f32, right: 8.0'f32, bottom: 6.0'f32, left: 8.0'f32)),
    text: "alpha beta gamma delta epsilon\nsecond line ação",
    caretRuneIdx: 0'i32, selectionAnchor: 0'i32
  )
  let wrapped = wrapTextLines(ta.text, 160.0'f32, 14.0'f32, 400'i32, true, measure)
  doAssert wrapped.len >= 3

  # Double-click selects word "alpha", triple-click selects whole line 0
  var st = UiInputState(hoveredId: "ta", focusedId: "ta", mouseX: 52.0'f32, mouseY: 12.0'f32, mouseJustPressed: true)
  updateTextAreaMouse(ta, st, 0.05'f32, measure)
  doAssert ta.taState.clickStreak == 1'i32
  updateTextAreaMouse(ta, st, 0.1'f32, measure)
  doAssert ta.taState.clickStreak == 2'i32 and ta.getSelectedText() == "alpha"
  updateTextAreaMouse(ta, st, 0.1'f32, measure)
  doAssert ta.taState.clickStreak == 3'i32 and ta.getSelectedText() == "alpha beta gamma delta epsilon"

  # Multi-line Ctrl+C / Ctrl+V preserves newlines and Undo/Redo restores cleanly
  var evs: seq[UiEvent] = @[]
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaSelectAll, ctrlDown: true), clipOps, measure, evs)
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaCopy, ctrlDown: true), clipOps, measure, evs)
  doAssert "\n" in clipState.text
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaEnd, ctrlDown: true), clipOps, measure, evs)
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaUp), clipOps, measure, evs)
  processTextAreaInput(ta, st, TextInputEvent(textInput: " X"), clipOps, measure, evs)
  doAssert " X" in ta.text
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaUndo, ctrlDown: true), clipOps, measure, evs)
  doAssert " X" notin ta.text
  processTextAreaInput(ta, st, TextInputEvent(keyAction: kaRedo, ctrlDown: true), clipOps, measure, evs)
  doAssert " X" in ta.text

  let rtNode = InteractiveNode(
    id: "rt", kind: nkRichText, visible: true,
    rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 300.0'f32, h: 80.0'f32),
    styleNormal: VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
                             opacity: 1.0'f32, padding: EdgeInsets(top: 4.0'f32, left: 8.0'f32, right: 8.0'f32)),
    spans: @[RichSpan(text: "Hello "), RichSpan(text: "world", href: "https://nim-lang.org", underline: true)]
  )
  let frags = layoutRichSpans(rtNode.spans, rtNode.rect, rtNode.styleNormal, ldLtr, measure)
  doAssert frags.len == 3
  doAssert hitTestRichLink(rtNode, rtNode.styleNormal, ldLtr, measure, frags[^1].rect.x + 2.0'f32, frags[^1].rect.y + 4.0'f32) == "https://nim-lang.org"

proc testHarfBuzzShaperAndFallbacks() =
  let hb = initHbFontEngine(EmbeddedFont)
  defer: hb.destroy()
  doAssert hb.faceCount() >= 1
  let latin = hb.shapeText("Shapeshifter ação", 16.0'f32)
  doAssert latin.len >= 16
  let m = hb.makeTextMeasurer()
  doAssert m("Shapeshifter", 16.0'f32, 400'i32) > 40.0'f32
  let arabic = hb.shapeText("مرحبا", 16.0'f32, rtl = true)
  doAssert arabic.len >= 3
  let bmp = hb.rasterizeHbGlyph(latin[0].faceIdx, latin[0].glyphId, 16.0'f32)
  when HbGlyphRasterSupported:
    doAssert bmp.w > 0'i32 and bmp.h > 0'i32 and bmp.alpha.len > 0
  else:
    # Non-x86_64/Linux hosts cannot dereference FreeType struct offsets:
    # rasterizeHbGlyph must degrade to an empty glyph instead of garbage.
    doAssert bmp.w == 0'i32 and bmp.h == 0'i32 and bmp.alpha.len == 0
  doAssert hb.shapeWithFace(999, "abc", 16.0'f32).len == 0

proc testGraphemeCursorEquivalence() =
  # The single-pass cursor must land on exactly the same boundaries as
  # nextGraphemeBoundary from every cluster start (combining marks, ZWJ
  # sequences, regional-indicator pairs/runs, CRLF, mark after newline).
  for s in ["cafe\u0301 x", "👨\u200D💻👨\u200D💻 done", "🇧🇷🇧🇷🇧🇷🇧🇷🇧 tail",
            "a🇧🇷b🇧🇷🇧🇷🇧cd", "first\r\nsecond\u0301\n\u0301mark", "ação coração"]:
    let total = int32(s.runeLen)
    var cursor = GraphemeCursor(byteIdx: 0, runeIdx: 0'i32, riRun: 0'i32)
    while cursor.runeIdx < total:
      let expectNext = nextGraphemeBoundary(s, cursor.runeIdx)
      cursor = advanceGraphemeCursor(s, cursor, total).cursor
      doAssert cursor.runeIdx == expectNext

proc cmdTextOrEmpty(c: DrawCmd): string =
  case c.kind
  of cmdText: result = c.text
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: result = ""

proc genWrapStressDoc(nLines: int): string =
  result = ""
  for i in 0 ..< nLines:
    if i mod 500 == 499:
      for k in 0 ..< 40:
        if k > 0: result.add(' ')
        result.add("word" & $k & " ação")
      result.add('\n')
    else:
      result.add("line " & $i & " alpha beta gamma\n")

proc testWrapPerfGuardAndCache() =
  # Perf guard (ADR-011): wrapping a generated ~19k-line / ~500k-rune
  # document must stay far below the frame budget even in the debug
  # profile the gate runs; the previous rescanning wrap took minutes.
  let measure = makeMockTextMeasurer()
  let doc = genWrapStressDoc(19_096)
  doAssert doc.runeLen >= 400_000
  let t0 = cpuTime()
  let lines = wrapTextLines(doc, 800.0'f32, 14.0'f32, 400'i32, true, measure)
  let elapsed = cpuTime() - t0
  doAssert lines.len >= 19_096
  doAssert elapsed < 2.0

  # Emitter populates the TextAreaState wrap cache and reuses it verbatim.
  var ta = InteractiveNode(
    id: "bigta", kind: nkTextArea, visible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 220.0'f32, h: 120.0'f32),
    textArea: TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32),
    styleNormal: VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
                             opacity: 1.0'f32, padding: EdgeInsets(top: 6.0'f32, right: 8.0'f32, bottom: 6.0'f32, left: 8.0'f32)),
    text: genWrapStressDoc(2_000),
    caretRuneIdx: 0'i32, selectionAnchor: 0'i32
  )
  let inp = UiInputState(focusedId: "bigta", caretVisible: true)
  var cmds1: seq[DrawCmd] = @[]
  var cmds2: seq[DrawCmd] = @[]
  emitTextAreaDrawCmds(ta, inp, ta.styleNormal, 1.0'f32, measure, cmds1)
  doAssert ta.taState.wrapCacheValid
  doAssert ta.taState.wrapCacheLines.len >= 2_000
  emitTextAreaDrawCmds(ta, inp, ta.styleNormal, 1.0'f32, measure, cmds2)
  doAssert cmds1.len == cmds2.len
  for i in 0 ..< cmds1.len:
    doAssert cmds1[i].kind == cmds2[i].kind
    doAssert cmdTextOrEmpty(cmds1[i]) == cmdTextOrEmpty(cmds2[i])
  # Any text mutation (here: wholesale replacement) invalidates the cache.
  ta.text = "short\ntext"
  var cmds3: seq[DrawCmd] = @[]
  emitTextAreaDrawCmds(ta, inp, ta.styleNormal, 1.0'f32, measure, cmds3)
  doAssert ta.taState.wrapCacheValid and ta.taState.wrapCacheLines.len == 2

proc testDecorationRunContract() =
  # Runtime-only styled ranges: plain value type, presence-flag colors.
  let red = Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let run = DecorationRun(startRune: 2'i32, endRune: 5'i32,
                          hasFgColor: true, fgColor: red,
                          hasBgColor: false,
                          underlineKind: ukSolid,
                          hasUnderlineColor: true, underlineColor: red)
  doAssert run.startRune == 2'i32 and run.endRune == 5'i32
  doAssert run.hasFgColor and run.fgColor.r == 255'u8
  doAssert not run.hasBgColor
  doAssert run.underlineKind == ukSolid and run.hasUnderlineColor
  var ta = InteractiveNode(id: "dta", kind: nkTextArea, visible: true, text: "hello")
  doAssert ta.taState.decorations.len == 0
  ta.taState.decorations = @[run]
  doAssert ta.taState.decorations.len == 1
  doAssert ta.taState.decorations[0].endRune == 5'i32

proc makeMonoAwareMeasurerP9(): TextMeasurer =
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 =
    discard fontWeight
    result = float32(text.runeLen) * (if mono: fontSize * 1.0'f32 else: fontSize * 0.5'f32)

proc cmdTextMono(cmds: openArray[DrawCmd]; text: string): bool =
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

proc runPhase9TypographyBidiTests*() =
  testGraphemeAndBidiEngine()
  testGraphemeCursorEquivalence()
  testCldrPluralsAndRtlMirroring()
  testMultilineTextAreaAndRichText()
  testWrapPerfGuardAndCache()
  testDecorationRunContract()
  testRichCodeSpanMonoMeasure()
  testDocumentCodeMonoMeasure()
  testHarfBuzzShaperAndFallbacks()
  testImp26TextAndI18nDepth()
  echo "test_phase9_typography_bidi.nim passed (UAX #29/#9, CLDR, RTL mirror, TextArea, RichText, HarfBuzz, IMP-26)."

when isMainModule:
  runPhase9TypographyBidiTests()
