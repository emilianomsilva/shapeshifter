## Document-flow view model tests (core/document_view): layout cache,
## virtualized emission, anchors, block heights, link hit-testing, RTL.
## Headless: deterministic mock measurer (runeLen * fontSize * 0.5), so at
## body 16pt/20pt one rune is 8px and one line is 20px high exactly.

import std/[math, unicode]
import contracts/[draw_cmd, geometry, nodes, style, typography_types]
import core/[document_view, rich_text]
import ./mocks/mock_backends

const
  Black = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  Grey = Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 255'u8)
  CodeBg = Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)

proc near(a: float32; b: float32): bool {.inline.} =
  result = abs(a - b) < 0.01'f32

proc testStyles(): DocStyles =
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

proc para(text: string; anchorId = ""): DocBlock =
  result = DocBlock(kind: dbParagraph, anchorId: anchorId,
                    spans: @[RichSpan(text: text)])

proc cmdTextOrEmpty(c: DrawCmd): string =
  case c.kind
  of cmdText: result = c.text
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdPath, cmdLayerPush, cmdLayerPop: result = ""

proc textXY(c: DrawCmd): tuple[x: float32, y: float32] =
  case c.kind
  of cmdText: result = (c.x, c.y)
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdPath, cmdLayerPush, cmdLayerPop: result = (0.0'f32, 0.0'f32)

proc pathInfo(c: DrawCmd): tuple[points: seq[float32], closed: bool] =
  case c.kind
  of cmdPath: result = (c.points, c.closed)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdImage, cmdLayerPush, cmdLayerPop: result = (@[], false)

proc imageInfo(c: DrawCmd): tuple[id: string, x: float32] =
  case c.kind
  of cmdImage: result = (c.imageId, c.imageRect.x)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdPath, cmdLayerPush, cmdLayerPop: result = ("", 0.0'f32)

proc cmdTexts(cmds: seq[DrawCmd]): seq[string] =
  result = @[]
  for c in cmds:
    let t = cmdTextOrEmpty(c)
    if t.len > 0: result.add(t)

proc countKind(cmds: seq[DrawCmd]; kind: DrawCmdKind): int =
  result = 0
  for c in cmds:
    if c.kind == kind: inc result

proc testCacheReuseAndInvalidation() =
  let measure = makeMockTextMeasurer()
  let styles = testStyles()
  var blocks = @[para("alpha"), para("beta")]
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, styles, ldLtr, 1'i32, 7'i32,
                           measure)
  doAssert st.layoutCount == 1'i32 and st.valid
  doAssert near(st.totalHeight, 50.0'f32) # 20 + gap 10 + 20
  doAssert st.prefixHeights.len == 3 and near(st.prefixHeights[0], 0.0'f32) and
           near(st.prefixHeights[1], 30.0'f32) and
           near(st.prefixHeights[2], 50.0'f32)
  # Same key: no recompute, identical layout.
  doAssert not ensureDocLayout(st, blocks, 400.0'f32, styles, ldLtr, 1'i32,
                               7'i32, measure)
  doAssert st.layoutCount == 1'i32 and near(st.totalHeight, 50.0'f32)
  # Each key component invalidates exactly once.
  doAssert ensureDocLayout(st, blocks, 400.0'f32, styles, ldLtr, 2'i32, 7'i32,
                           measure)
  doAssert st.layoutCount == 2'i32
  doAssert ensureDocLayout(st, blocks, 401.0'f32, styles, ldLtr, 2'i32, 7'i32,
                           measure)
  doAssert st.layoutCount == 3'i32
  doAssert ensureDocLayout(st, blocks, 401.0'f32, styles, ldLtr, 2'i32, 8'i32,
                           measure)
  doAssert st.layoutCount == 4'i32
  doAssert ensureDocLayout(st, blocks, 401.0'f32, styles, ldRtl, 2'i32, 8'i32,
                           measure)
  doAssert st.layoutCount == 5'i32
  blocks[0].spans[0].text = "changed text here"
  doAssert ensureDocLayout(st, blocks, 401.0'f32, styles, ldRtl, 3'i32, 8'i32,
                           measure)
  doAssert st.layoutCount == 6'i32

proc testBlockHeightsSum() =
  let measure = makeMockTextMeasurer()
  let styles = testStyles()
  let table = DocBlock(
    kind: dbTable, columnWeights: @[1.0'f32, 1.0'f32],
    rows: @[
      DocTableRow(isHeader: true,
                  cells: @[@[RichSpan(text: "A")], @[RichSpan(text: "B")]]),
      DocTableRow(cells: @[@[RichSpan(text: "short")],
                           @[RichSpan(text: "aaaa bbbb cccc dddd eeee ffff gggg")]])])
  let blocks = @[
    DocBlock(kind: dbHeading, headingLevel: 1'i32,
             spans: @[RichSpan(text: "Title", bold: true)]),
    para("one line"),
    DocBlock(kind: dbCode, spans: @[RichSpan(text: "a\nbb\nccc", code: true)]),
    table,
    DocBlock(kind: dbImage, imageId: "img-1", imageWidth: 200.0'f32,
             imageAspect: 2.0'f32),
    DocBlock(kind: dbHorizontalRule)]
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, styles, ldLtr, 1'i32, 1'i32,
                           measure)
  doAssert near(st.layout[0].rect.h, 40.0'f32)   # heading 20 * scale 2.0
  doAssert near(st.layout[1].rect.h, 20.0'f32)   # paragraph, one line
  doAssert near(st.layout[2].rect.h, 54.0'f32)   # code: 3 lines * 18
  doAssert near(st.layout[3].rect.h, 76.0'f32)   # table: 28 + 48
  doAssert near(st.layout[4].rect.h, 100.0'f32)  # image: 200 / 2
  doAssert near(st.layout[5].rect.h, 18.0'f32)   # rule: 2 + 8 + 8
  # Tops: 0, +40+10, +20+10, +54+10, +76+10, +100+10; total adds last + 18.
  doAssert near(st.totalHeight, 358.0'f32)
  doAssert st.prefixHeights.len == 7 and near(st.prefixHeights[4], 230.0'f32) and
           near(st.prefixHeights[6], 358.0'f32)
  doAssert near(st.layout[4].imageRect.x, 100.0'f32) # centered: (400-200)/2
  doAssert st.layout[3].tableCols == 2'i32 and st.layout[3].cellRects.len == 4
  doAssert st.layout[3].rowIsHeader.len == 2 and st.layout[3].rowIsHeader[0]
  doAssert not st.layout[3].rowIsHeader[1]
  # Default heading scales kick in when the caller supplies none.
  var defStyles = styles
  defStyles.headingScales = @[]
  var st2 = DocViewState()
  doAssert ensureDocLayout(st2, blocks[0 ..< 1], 400.0'f32, defStyles, ldLtr,
                           1'i32, 1'i32, measure)
  doAssert near(st2.totalHeight, 38.0'f32) # 20 * 1.9 default scale

proc testVirtualizedEmission() =
  let measure = makeMockTextMeasurer()
  var blocks: seq[DocBlock] = @[]
  for i in 0 ..< 20:
    blocks.add(para("p" & $i))
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, testStyles(), ldLtr, 1'i32,
                           1'i32, measure)
  doAssert near(st.totalHeight, 590.0'f32) # 20*20 + 19*10
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 100.0'f32, 1.0'f32, cmds)
  doAssert cmds[0].kind == cmdClipPush and cmds[^1].kind == cmdClipPop
  doAssert cmdTexts(cmds) == @["p0", "p1", "p2", "p3"]
  # Far-scrolled window emits only the last block, translated to the origin.
  cmds.setLen(0)
  emitDocumentDrawCmds(st, 5.0'f32, 7.0'f32, 570.0'f32, 100.0'f32, 1.0'f32, cmds)
  doAssert cmdTexts(cmds) == @["p19"]
  doAssert cmds[1].kind == cmdText
  let (tx, ty) = textXY(cmds[1])
  doAssert near(ty, 7.0'f32) and near(tx, 5.0'f32)
  # A window strictly inside one block's span still emits just that block.
  cmds.setLen(0)
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 305.0'f32, 10.0'f32, 1.0'f32, cmds)
  doAssert cmdTexts(cmds) == @["p10"]
  # viewportH <= 0 means "emit everything".
  cmds.setLen(0)
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert cmdTexts(cmds).len == 20

proc testAnchorsAndScroll() =
  let measure = makeMockTextMeasurer()
  let blocks = @[para("a", "top"), para("b"), para("c", "mid"), para("d", "end")]
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, testStyles(), ldLtr, 1'i32,
                           1'i32, measure)
  let mid = findDocAnchor(st, "mid")
  doAssert mid.found and near(mid.y, 60.0'f32)
  let missing = findDocAnchor(st, "nope")
  doAssert not missing.found
  doAssert near(st.totalHeight, 110.0'f32)
  doAssert near(maxDocScrollY(st, 50.0'f32), 60.0'f32)
  doAssert near(scrollToDocAnchor(st, "mid", 0.0'f32, 50.0'f32), 60.0'f32)
  doAssert near(scrollToDocAnchor(st, "end", 0.0'f32, 50.0'f32), 60.0'f32)
  doAssert near(scrollToDocAnchor(st, "nope", 25.0'f32, 50.0'f32), 25.0'f32)
  doAssert near(scrollToDocAnchor(st, "nope", 999.0'f32, 50.0'f32), 60.0'f32)
  doAssert near(clampDocScrollY(st, -5.0'f32, 50.0'f32), 0.0'f32)
  # Duplicate anchors: first occurrence wins.
  var dup = DocViewState()
  doAssert ensureDocLayout(dup, @[para("a", "x"), para("b"), para("c", "x")],
                           400.0'f32, testStyles(), ldLtr, 1'i32, 1'i32, measure)
  doAssert near(findDocAnchor(dup, "x").y, 0.0'f32)

proc testLinkHitTest() =
  let measure = makeMockTextMeasurer()
  let blocks = @[DocBlock(kind: dbParagraph, spans: @[
    RichSpan(text: "go "),
    RichSpan(text: "here", href: "https://example.invalid/page")])]
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, testStyles(), ldLtr, 1'i32,
                           1'i32, measure)
  let frags = st.layout[0].fragments
  doAssert frags.len == 3
  let link = frags[2]
  doAssert link.href.len > 0 and near(link.rect.x, 24.0'f32) # "go" 16 + " " 8
  let hit = hitTestDocLink(st, link.rect.x + 4.0'f32, link.rect.y + 4.0'f32)
  doAssert hit.found and hit.href == "https://example.invalid/page" and
           hit.blockIdx == 0'i32 and hit.spanIdx == 1'i32
  doAssert not hitTestDocLink(st, 5.0'f32, 5.0'f32).found # on "go", not a link
  let miss = hitTestDocLink(st, 390.0'f32, 10.0'f32)
  doAssert not miss.found and miss.href.len == 0 and miss.blockIdx == -1'i32
  # Emission translates the link fragment into viewport coordinates:
  # clipPush, "go", " ", "here" — the link text lands at x 24 + origin 100.
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(st, 100.0'f32, 50.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert cmdTexts(cmds) == @["go", " ", "here"]
  let (lx, ly) = textXY(cmds[3])
  doAssert near(lx, 124.0'f32) and near(ly, 50.0'f32)

proc testListsTasksQuoteEmission() =
  let measure = makeMockTextMeasurer()
  let blocks = @[
    DocBlock(kind: dbListItem, ordered: true, spans: @[RichSpan(text: "first")]),
    DocBlock(kind: dbListItem, ordered: true, spans: @[RichSpan(text: "second")]),
    DocBlock(kind: dbListItem, listDepth: 2'i32,
             spans: @[RichSpan(text: "nested")]),
    DocBlock(kind: dbTaskItem, taskChecked: true, taskId: "t1",
             spans: @[RichSpan(text: "done")]),
    DocBlock(kind: dbBlockQuote, spans: @[RichSpan(text: "quoted")])]
  var st = DocViewState()
  doAssert ensureDocLayout(st, blocks, 400.0'f32, testStyles(), ldLtr, 1'i32,
                           1'i32, measure)
  doAssert near(st.layout[0].fragments[0].rect.x, 24.0'f32) # marker reserve
  doAssert near(st.layout[2].fragments[0].rect.x, 72.0'f32) # 2*24 indent + 24
  doAssert near(st.layout[2].markerRect.x, 48.0'f32)
  doAssert st.layout[3].taskId == "t1" and st.layout[3].taskChecked
  doAssert near(st.layout[3].auxRect.w, 16.0'f32)
  doAssert near(st.layout[3].fragments[0].rect.x, 24.0'f32) # checkbox 16 + 8
  doAssert near(st.layout[4].fragments[0].rect.x, 12.0'f32) # bar 4 + gap 8
  doAssert near(st.layout[4].auxRect.w, 4.0'f32)
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  let texts = cmdTexts(cmds)
  doAssert "1." in texts and "2." in texts # auto-numbered, contiguous
  doAssert "\u2022" in texts              # unordered bullet
  doAssert "\u2713" in texts              # checked task glyph
  doAssert countKind(cmds, cmdRect) >= 2  # checkbox + quote bar

proc testRtlLayout() =
  let measure = makeMockTextMeasurer()
  let styles = testStyles()
  var st = DocViewState()
  doAssert ensureDocLayout(st, @[para("abc")], 400.0'f32, styles, ldLtr, 1'i32,
                           1'i32, measure)
  doAssert near(st.layout[0].fragments[0].rect.x, 0.0'f32)
  doAssert ensureDocLayout(st, @[para("abc")], 400.0'f32, styles, ldRtl, 1'i32,
                           1'i32, measure)
  # Minimal documented flip: taLeft start-aligns right under RTL (via
  # layoutRichSpans' effective alignment), so the fragment hugs the right.
  let frag = st.layout[0].fragments[0]
  doAssert near(frag.rect.x, 376.0'f32) and near(frag.rect.w, 24.0'f32)
  # Arabic text lays out without crashing and stays inside the doc width.
  let blocks = @[
    para("مرحبا بالعالم"),
    DocBlock(kind: dbListItem, listDepth: 1'i32,
             spans: @[RichSpan(text: "item")]),
    DocBlock(kind: dbCode, spans: @[RichSpan(text: "x=1", code: true)])]
  doAssert ensureDocLayout(st, blocks, 400.0'f32, styles, ldRtl, 2'i32, 1'i32,
                           measure)
  doAssert st.layout.len == 3
  for lb in st.layout:
    for f in lb.fragments:
      doAssert f.rect.x >= -0.01'f32 and f.rect.x + f.rect.w <= 400.01'f32
  # RTL list: marker sits on the right (400 - indent 24 - marker 24).
  doAssert near(st.layout[1].markerRect.x, 352.0'f32)

proc testCodeWrapFlagAndUtf8() =
  let measure = makeMockTextMeasurer()
  let styles = testStyles()
  let codeBlk = DocBlock(kind: dbCode,
                         spans: @[RichSpan(text: "aaaa bbbb cccc dddd eeee")])
  var nowrap = DocViewState()
  doAssert ensureDocLayout(nowrap, @[codeBlk], 80.0'f32, styles, ldLtr, 1'i32,
                           1'i32, measure)
  doAssert near(nowrap.totalHeight, 18.0'f32) # one pre-wrapped line, overflow ok
  var wrapStyles = styles
  wrapStyles.codeWrap = true
  var wrapped = DocViewState()
  doAssert ensureDocLayout(wrapped, @[codeBlk], 80.0'f32, wrapStyles, ldLtr,
                           1'i32, 1'i32, measure)
  doAssert near(wrapped.totalHeight, 54.0'f32) # three wrapped lines * 18
  # Trailing newline counts a final empty line when nowrap.
  var trail = DocViewState()
  let trailBlk = DocBlock(kind: dbCode, spans: @[RichSpan(text: "a\n")])
  doAssert ensureDocLayout(trail, @[trailBlk], 400.0'f32, styles, ldLtr, 1'i32,
                           1'i32, measure)
  doAssert near(trail.totalHeight, 36.0'f32)
  # Multi-byte runes measure/wrap by rune count through the mock measurer.
  var utf = DocViewState()
  doAssert ensureDocLayout(utf, @[para("ação coração €100 日本語")], 120.0'f32,
                           styles, ldLtr, 1'i32, 1'i32, measure)
  doAssert near(utf.totalHeight, 40.0'f32) # wraps to exactly two lines
  doAssert utf.layout[0].fragments.len > 0

proc testImageTableEmission() =
  let measure = makeMockTextMeasurer()
  let styles = testStyles()
  # SVG-only image: normalized points scale into imageRect (centered 100x100).
  let svgBlk = DocBlock(
    kind: dbImage, imageWidth: 100.0'f32, imageAspect: 1.0'f32,
    svgPaths: @[VectorPathOp(
      points: @[0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32, 1.0'f32, 1.0'f32],
      closed: true, fillColor: Black, strokeColor: Black, strokeWidth: 1.0'f32)])
  var st = DocViewState()
  doAssert ensureDocLayout(st, @[svgBlk], 400.0'f32, styles, ldLtr, 1'i32, 1'i32,
                           measure)
  doAssert near(st.layout[0].imageRect.x, 150.0'f32)
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert countKind(cmds, cmdPath) == 1 and countKind(cmds, cmdImage) == 0
  for c in cmds:
    if c.kind == cmdPath:
      let (pts, closed) = pathInfo(c)
      doAssert pts.len == 6 and near(pts[0], 150.0'f32) and
               near(pts[2], 250.0'f32) and near(pts[5], 100.0'f32) and
               closed
  # Raster image id passes through as cmdImage; caption sits below the image.
  let imgBlk = DocBlock(kind: dbImage, imageId: "img-1", imageWidth: 200.0'f32,
                        imageAspect: 2.0'f32,
                        spans: @[RichSpan(text: "cap", italic: true)])
  doAssert ensureDocLayout(st, @[imgBlk], 400.0'f32, styles, ldLtr, 2'i32, 1'i32,
                           measure)
  doAssert near(st.layout[0].rect.h, 124.0'f32) # 100 + gap 4 + caption 20
  cmds.setLen(0)
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert countKind(cmds, cmdImage) == 1
  for c in cmds:
    if c.kind == cmdImage:
      let (imgId, imgX) = imageInfo(c)
      doAssert imgId == "img-1" and near(imgX, 100.0'f32)
  doAssert "cap" in cmdTexts(cmds)
  # Table emission: header shading + cell borders, then cell text.
  let tblBlk = DocBlock(
    kind: dbTable, columnWeights: @[1.0'f32, 1.0'f32],
    rows: @[DocTableRow(isHeader: true,
                        cells: @[@[RichSpan(text: "A")], @[RichSpan(text: "B")]])])
  doAssert ensureDocLayout(st, @[tblBlk], 400.0'f32, styles, ldLtr, 3'i32, 1'i32,
                           measure)
  cmds.setLen(0)
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert countKind(cmds, cmdRect) == 4 # 2 header fills + 2 border outlines
  doAssert "A" in cmdTexts(cmds) and "B" in cmdTexts(cmds)

proc testEmptyDocAndScrollSync() =
  let measure = makeMockTextMeasurer()
  var st = DocViewState()
  doAssert ensureDocLayout(st, newSeq[DocBlock](), 400.0'f32, testStyles(),
                           ldLtr, 1'i32, 1'i32, measure)
  doAssert st.layout.len == 0 and near(st.totalHeight, 0.0'f32) and
           st.prefixHeights.len == 1
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(st, 0.0'f32, 0.0'f32, 0.0'f32, 100.0'f32, 1.0'f32, cmds)
  doAssert cmds.len == 2 and cmds[0].kind == cmdClipPush and
           cmds[1].kind == cmdClipPop
  doAssert near(clampDocScrollY(st, 999.0'f32, 50.0'f32), 0.0'f32)
  doAssert not findDocAnchor(st, "x").found
  # Proportional sync is a pure ratio map over raw heights.
  doAssert near(docScrollRatio(300.0'f32, 100.0'f32, 50.0'f32), 0.25'f32)
  doAssert near(docScrollRatio(100.0'f32, 200.0'f32, 0.0'f32), 0.0'f32)
  doAssert near(syncDocScroll(50.0'f32, 100.0'f32, 300.0'f32, 50.0'f32,
                              150.0'f32), 25.0'f32)
  doAssert near(syncDocScroll(999.0'f32, 100.0'f32, 300.0'f32, 50.0'f32,
                              150.0'f32), 100.0'f32)
  doAssert near(syncDocScroll(50.0'f32, 100.0'f32, 100.0'f32, 50.0'f32,
                              150.0'f32), 0.0'f32)

proc testRichRtlSplitDirection() =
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

proc runDocumentViewTests*() =
  testCacheReuseAndInvalidation()
  testBlockHeightsSum()
  testVirtualizedEmission()
  testAnchorsAndScroll()
  testLinkHitTest()
  testListsTasksQuoteEmission()
  testRtlLayout()
  testCodeWrapFlagAndUtf8()
  testImageTableEmission()
  testEmptyDocAndScrollSync()
  testRichRtlSplitDirection()
  echo "test_document_view.nim passed (cache, heights, virtualization, anchors, links, RTL, code wrap, rich RTL split)."

when isMainModule:
  runDocumentViewTests()
