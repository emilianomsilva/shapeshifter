## Shared fixtures/assertion helpers for tests/test_document_view.nim.
## Headless: deterministic mock measurer (runeLen * fontSize * 0.5), so at
## body 16pt/20pt one rune is 8px and one line is 20px high exactly.

import std/[math, unicode]
import contracts/[draw_cmd, geometry, nodes, style, typography_types]
import core/[document_view, rich_text]
import ./mocks/mock_backends

const
  Black* = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  Grey = Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 255'u8)
  CodeBg = Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)

proc near*(a: float32; b: float32): bool {.inline.} =
  result = abs(a - b) < 0.01'f32

proc testStyles*(): DocStyles =
  result = DocStyles(
    body: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
                     fontWeight: 400'i32, textColor: Black, bgColor: White,
                     textAlign: taLeft),
    heading: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
                         fontWeight: 400'i32, textColor: Black, bgColor: White),
    headingScales: @[2.0'f32, 1.5'f32],
    code: VisualStyle(fontSize: 14.0'f32, lineHeight: 18.0'f32,
                      fontWeight: 400'i32, textColor: Black, bgColor: CodeBg),
    quote: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
                       fontWeight: 400'i32, textColor: Black, bgColor: White),
    blockGap: 10.0'f32, listIndent: 24.0'f32, checkboxSize: 16.0'f32,
    codeWrap: false, tableCellPadding: 4.0'f32,
    borderColor: Black, hasBorderColor: true,
    tableHeaderBg: Grey, hasTableHeaderBg: true,
    ruleColor: Black, hasRuleColor: true, ruleHeight: 2.0'f32,
    imageMaxHeight: 0.0'f32, quoteBarWidth: 4.0'f32)

proc para*(text: string; anchorId = ""): DocBlock =
  result = DocBlock(kind: dbParagraph, anchorId: anchorId,
                    spans: @[RichSpan(text: text)])

proc cmdTextOrEmpty(c: DrawCmd): string =
  case c.kind
  of cmdText: result = c.text
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdPath, cmdLayerPush, cmdLayerPop: result = ""

proc textXY*(c: DrawCmd): tuple[x: float32, y: float32] =
  case c.kind
  of cmdText: result = (c.x, c.y)
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdPath, cmdLayerPush, cmdLayerPop: result = (0.0'f32, 0.0'f32)

proc pathInfo*(c: DrawCmd): tuple[points: seq[float32], closed: bool] =
  case c.kind
  of cmdPath: result = (c.points, c.closed)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdImage, cmdLayerPush, cmdLayerPop: result = (@[], false)

proc imageInfo*(c: DrawCmd): tuple[id: string, x: float32] =
  case c.kind
  of cmdImage: result = (c.imageId, c.imageRect.x)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdPath, cmdLayerPush, cmdLayerPop: result = ("", 0.0'f32)

proc cmdTexts*(cmds: seq[DrawCmd]): seq[string] =
  result = @[]
  for c in cmds:
    let t = cmdTextOrEmpty(c)
    if t.len > 0: result.add(t)

proc countKind*(cmds: seq[DrawCmd]; kind: DrawCmdKind): int =
  result = 0
  for c in cmds:
    if c.kind == kind: inc result

proc testRichRtlSplitDirection*() =
  ## WF-18: oversized-token split must reorder with the enclosing direction,
  ## not hardcoded ldLtr.
  let meas = makeMockTextMeasurer()
  let tok = "abcالعربيةxyz"
  let spans = @[RichSpan(text: tok)]
  var style = VisualStyle(fontSize: 10.0'f32, lineHeight: 12.5'f32,
                          fontWeight: 400'i32, textColor: Black)
  style.padding = EdgeInsets()
  let box = Rect(x: 0.0'f32, y: 0.0'f32, w: 35.0'f32, h: 100.0'f32)
  let fr = layoutRichSpans(spans, box, style, ldRtl, meas)
  let fl = layoutRichSpans(spans, box, style, ldLtr, meas)
  doAssert fr.len >= 2 and fl.len >= 2
  var sR = ""
  var sL = ""
  for f in fr: sR.add(f.text)
  for f in fl: sL.add(f.text)
  doAssert sR != sL, "RTL split path must reorder with RTL base direction"
  let arabic = "العربيةالعربيةالعربية"
  let frA = layoutRichSpans(@[RichSpan(text: arabic)], box, style, ldRtl, meas)
  doAssert frA.len >= 2
  var aTxt = ""
  for f in frA: aTxt.add(f.text)
  doAssert aTxt.runeLen == arabic.runeLen
