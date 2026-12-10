## Phase 9 unit tests: UAX #29 graphemes, UAX #9 BiDi/RTL, CLDR plurals,
## multi-line <textarea>, rich inline spans, and HarfBuzz + FreeType shaper.

import std/strutils
import contracts/[events, geometry, nodes, style, typography_types]
import core/[bidi, i18n, multiline_text, rich_text, text_input, text_utf8]
import backends/font_harfbuzz
import ./mocks/mock_backends

const
  EmbeddedFont = staticRead("../assets/fonts/Inter-Regular.ttf")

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
  doAssert bmp.w > 0'i32 and bmp.h > 0'i32 and bmp.alpha.len > 0

proc runPhase9TypographyBidiTests*() =
  testGraphemeAndBidiEngine()
  testCldrPluralsAndRtlMirroring()
  testMultilineTextAreaAndRichText()
  testHarfBuzzShaperAndFallbacks()
  echo "test_phase9_typography_bidi.nim passed (UAX #29/#9, CLDR, RTL mirror, TextArea, RichText, HarfBuzz)."

when isMainModule:
  runPhase9TypographyBidiTests()
