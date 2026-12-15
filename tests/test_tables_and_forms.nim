## Headless unit & CPU framebuffer verification for Formatted Tables & Form Widgets.

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types, widget_types]
import core/[draw_builder, draw_primitives, draw_viewport, i18n, ir_loader, multiline_text,
             rich_text, widgets_forms, widgets_table]
import backends/[font_stb, render_software]
import ./mocks/mock_backends

const
  SuiteJson = staticRead("../spec/conformance/test_phase13_tables_forms_v2.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testLargeVirtualTableScrollAndSort() =
  var n = InteractiveNode(
    id: "bigTbl", kind: nkTable, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 500.0'f32, h: 200.0'f32),
    visible: true, baseVisible: true,
    table: TableSpec(
      columns: @[
        TableColSpec(title: "ID", width: 80.0'f32, align: taLeft, sortable: true),
        TableColSpec(title: "Score", width: 120.0'f32, align: taRight, sortable: true)
      ],
      headerHeight: 30.0'f32, rowHeight: 24.0'f32, cellPaddingX: 8.0'f32,
      scrollbarWidth: 10.0'f32, scrollbarRadius: 5.0'f32
    ),
    tableState: TableState(selectedRow: -1'i32, hoveredRow: -1'i32, sortCol: -1'i32)
  )
  var rows = newSeqOfCap[seq[string]](500)
  for i in 0 ..< 500:
    rows.add(@["Row " & $i, "$" & $(500 - i) & ".25"])
  initTableRows(n, rows)
  doAssert n.tableState.rows.len == 500

  var evs: seq[UiEvent] = @[]
  var drag = UiInputState(mouseX: 492.0'f32, mouseY: 45.0'f32, mouseDown: true, mouseJustPressed: true)
  updateTable(n, drag, evs)
  doAssert n.tableState.draggingScrollbar
  drag.mouseJustPressed = false; drag.mouseY = 175.0'f32
  updateTable(n, drag, evs)
  doAssert n.tableState.scrollY > 5000.0'f32

  sortTableByColumn(n, 1'i32) # ascending score -> $1.25 first
  doAssert n.tableState.rows[0][1] == "$1.25"

  # Mixed numeric/label column obeys strict weak order and preserves selectedRow
  var mixTbl = InteractiveNode(
    id: "mixTbl", kind: nkTable, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 180.0'f32),
    visible: true, baseVisible: true,
    table: TableSpec(columns: @[TableColSpec(title: "Val", width: 200.0'f32, align: taLeft, sortable: true)],
                     headerHeight: 30.0'f32, rowHeight: 24.0'f32, cellPaddingX: 8.0'f32),
    tableState: TableState(selectedRow: 0'i32, hoveredRow: -1'i32, sortCol: -1'i32)
  )
  initTableRows(mixTbl, @[@["Mesh-2D"], @["10 ms"], @["Mesh-3D"], @["2 ms"]])
  sortTableByColumn(mixTbl, 0'i32)
  doAssert mixTbl.tableState.rows == @[@["2 ms"], @["10 ms"], @["Mesh-2D"], @["Mesh-3D"]]
  doAssert mixTbl.tableState.selectedRow == 2'i32

proc testCpuRenderTablesAndOpenSelectPopup() =
  let font = initFontEngine(EmbeddedFont)
  let measure = font.makeTextMeasurer()
  var scr = parseScreenIr(SuiteJson.substr(SuiteJson.find("\"screen\":") + 9, SuiteJson.rfind("}") - 1))
  scr.nodes[4].form.open = true # Verify deferred select popup renders cleanly on CPU
  var evs: seq[UiEvent] = @[]
  discard updateFormWidgets(scr.nodes, UiInputState(focusedId: "sldRiskCap"),
                            TextInputEvent(keyAction: kaRight), evs)
  doAssert scr.nodes[5].form.sliderValue > 25.0'f32
  # Clicking trigger while popup is open dismisses popup cleanly without click-through
  var popSt = UiInputState(mouseX: scr.nodes[4].rect.x + 10.0'f32,
                           mouseY: scr.nodes[4].rect.y + 10.0'f32,
                           mouseDown: true, mouseJustPressed: true)
  doAssert routeFormPopupPreHit(scr.nodes, popSt, evs, 700.0'f32)
  doAssert not scr.nodes[4].form.open and popSt.activeId.len == 0
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), measure, cmds)
  let surf = renderToRgba(1000'i32, 700'i32, scr.backgroundColor, cmds, font, scr.images)
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != scr.backgroundColor.r or surf.rgba[i + 1] != scr.backgroundColor.g:
      inc nonBg
  doAssert nonBg > 12000

## Phase 16.1 characterization pins: semantics the widget layer MUST preserve
## when wrapping these core controls (added before any widget catalog change).
proc testCoreFormSemanticsPins() =
  # Slider step quantization + clamping (widgets/slider must emit these values).
  var sld = InteractiveNode(
    id: "pinSld", kind: nkSlider, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 28.0'f32),
    visible: true, baseVisible: true,
    form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32, sliderStep: 25.0'f32,
                          sliderValue: 0.0'f32, selectedIndex: NoRow))
  doAssert quantizeSliderValue(sld, 0.33'f32) and abs(sld.form.sliderValue - 25.0'f32) < 0.01'f32
  doAssert quantizeSliderValue(sld, 1.5'f32) and abs(sld.form.sliderValue - 100.0'f32) < 0.01'f32
  doAssert quantizeSliderValue(sld, -1.0'f32) and abs(sld.form.sliderValue) < 0.01'f32
  doAssert abs(sliderRatio(sld)) < 0.01'f32
  # Select with out-of-range selectedIndex falls back to displayText (no crash).
  var sel = InteractiveNode(
    id: "pinSel", kind: nkSelect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 180.0'f32, h: 34.0'f32),
    visible: true, baseVisible: true, text: "fallback", displayText: "fallback",
    form: FormControlSpec(options: @["A", "B"], selectedIndex: 5'i32))
  sel.styleNormal.fontSize = 13.0'f32
  sel.styleNormal.lineHeight = 16.25'f32
  var selCmds: seq[DrawCmd] = @[]
  emitFormWidgetDrawCmds(sel, sel.styleNormal, UiInputState(), 1.0'f32, makeMockTextMeasurer(), selCmds)
  var sawFallback = false
  for c in selCmds:
    case c.kind
    of cmdText:
      if c.text == "fallback": sawFallback = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawFallback
  # TextArea undo/redo stacks (widget retention must carry taState stacks across rebuilds).
  let clip = makeMockClipboard()
  var taStyle = VisualStyle(fontSize: 13.0'f32, lineHeight: 16.25'f32, fontWeight: 400'i32,
                            padding: EdgeInsets(top: 6.0'f32, right: 10.0'f32, bottom: 6.0'f32, left: 10.0'f32))
  var ta = InteractiveNode(
    id: "pinTa", kind: nkTextArea, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 120.0'f32),
    visible: true, baseVisible: true, text: "ação", caretRuneIdx: 4'i32, selectionAnchor: 4'i32,
    styleNormal: taStyle,
    textArea: TextAreaSpec(showLineNumbers: true, wordWrap: true, gutterWidth: 36.0'f32))
  var taState = UiInputState(focusedId: "pinTa", caretVisible: true)
  var taEvs: seq[UiEvent] = @[]
  processTextAreaInput(ta, taState, TextInputEvent(textInput: "é"), clip.ops, makeMockTextMeasurer(), taEvs)
  doAssert ta.text == "açãoé" and ta.taState.undoStack.len == 1
  processTextAreaInput(ta, taState, TextInputEvent(keyAction: kaUndo, ctrlDown: true),
                       clip.ops, makeMockTextMeasurer(), taEvs)
  doAssert ta.text == "ação" and ta.taState.redoStack.len == 1
  processTextAreaInput(ta, taState, TextInputEvent(textInput: "!"), clip.ops, makeMockTextMeasurer(), taEvs)
  doAssert ta.text == "ação!" and ta.taState.redoStack.len == 0 # new edit clears redo
  # RichText spans emit per-span cmdText segments (widget must populate node.spans verbatim).
  var richStyle = VisualStyle(fontSize: 13.0'f32, lineHeight: 16.25'f32, fontWeight: 400'i32,
                              textColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8))
  var richNode = InteractiveNode(
    id: "pinRich", kind: nkRichText, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 24.0'f32),
    visible: true, baseVisible: true, styleNormal: richStyle,
    spans: @[RichSpan(text: "Ação", bold: true), RichSpan(text: " €100", code: true)])
  var richScr = ScreenIR(screenId: "pinRichScr", refW1: 400.0'f32, refH1: 200.0'f32,
                         minWindowW: 100.0'f32, minWindowH: 100.0'f32, nodes: @[richNode])
  var richCmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(richScr, UiInputState(), initTable[string, seq[string]](),
                     makeMockTextMeasurer(), richCmds)
  var sawBold, sawCode = false
  for c in richCmds:
    case c.kind
    of cmdText:
      if c.text.contains("Ação"): sawBold = true
      if c.text.contains("€100"): sawCode = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawBold and sawCode

const
  TestInk = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  TestPaper = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  TestBlue = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  TestRed = Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8)

proc testBaseStyle(): VisualStyle =
  VisualStyle(bgColor: TestPaper, borderColor: TestInk, textColor: TestInk,
              borderWidth: 1.0'f32, radius: 4.0'f32, fontSize: 13.0'f32,
              lineHeight: 16.0'f32, fontWeight: 400'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 8.0'f32))

proc testFocusStyle(base: VisualStyle): VisualStyle =
  result = base
  result.bgColor = Color(r: 240'u8, g: 244'u8, b: 255'u8, a: 255'u8)
  result.outlineColor = TestBlue
  result.outlineWidth = 2.0'f32
  result.outlineOffset = 3.0'f32

proc testShadowedStyle(): VisualStyle =
  result = testBaseStyle()
  result.opacity = 0.75'f32
  result.hasRadii = true
  result.radii = CornerRadii(topLeft: 8.0'f32, topRight: 6.0'f32,
                             bottomRight: 5.0'f32, bottomLeft: 4.0'f32)
  result.hasEdgeBorders = true
  result.edgeWidths = EdgeInsets(top: 2.0'f32, right: 1.0'f32, bottom: 3.0'f32, left: 1.0'f32)
  result.edgeColors = EdgeColors(top: TestBlue, right: TestInk, bottom: TestRed, left: TestInk)
  result.outlineColor = TestBlue
  result.outlineWidth = 2.0'f32
  result.outlineOffset = 2.0'f32
  result.shadows = @[
    BoxShadow(offsetX: 0.0'f32, offsetY: 2.0'f32, blurRadius: 8.0'f32,
              spreadRadius: 0.0'f32, color: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 120'u8), inset: false),
    BoxShadow(offsetX: 1.0'f32, offsetY: 1.0'f32, blurRadius: 0.0'f32,
              spreadRadius: 0.0'f32, color: TestRed, inset: true)
  ]

proc findOutlineIndex(cmds: openArray[DrawCmd]; rect: Rect; color: Color;
                      width, offset: float32): int =
  let grow = offset + width
  let want = Rect(x: rect.x - grow, y: rect.y - grow,
                  w: rect.w + grow * 2.0'f32, h: rect.h + grow * 2.0'f32)
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdRect:
      if c.fillColor.a == 0'u8 and abs(c.borderWidth - width) < 0.001'f32 and
         c.borderColor == color and abs(c.rect.x - want.x) < 0.01'f32 and
         abs(c.rect.y - want.y) < 0.01'f32 and abs(c.rect.w - want.w) < 0.01'f32 and
         abs(c.rect.h - want.h) < 0.01'f32:
        return i
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  result = -1

proc checkStyledBox(cmds: openArray[DrawCmd]; rect: Rect; sty: VisualStyle;
                    op: float32; label: string) =
  doAssert findOutlineIndex(cmds, rect, scaleAlpha(sty.outlineColor, op),
                            sty.outlineWidth, sty.outlineOffset) >= 0,
    label & ": focus outline missing"
  var shadowCount = 0
  var boxOk = false
  for c in cmds:
    case c.kind
    of cmdShadow:
      if c.shadowRect == rect:
        doAssert c.shadowRadii == effRadii(sty), label & ": shadow radii"
        var matched = false
        for sh in sty.shadows:
          if c.shadowColor == scaleAlpha(sh.color, op): matched = true
        doAssert matched, label & ": shadow color opacity"
        inc shadowCount
    of cmdRect:
      if c.rect == rect and c.fillColor == scaleAlpha(sty.bgColor, op) and
         c.borderColor == scaleAlpha(sty.borderColor, op):
        doAssert c.hasRadii and c.radii == effRadii(sty), label & ": radii"
        doAssert c.hasEdgeBorders and c.edgeWidths == effEdgeWidths(sty), label & ": edge widths"
        doAssert c.edgeColors == effEdgeColors(sty, op), label & ": edge colors"
        boxOk = true
    of cmdText, cmdClipPush, cmdClipPop, cmdGradient, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop:
      discard
  doAssert shadowCount == sty.shadows.len, label & ": multi-shadows " & $shadowCount
  doAssert boxOk, label & ": box fill/border"

proc testFormFocusOutlineEmission() =
  let measure = makeMockTextMeasurer()
  let base = testBaseStyle()
  let focus = testFocusStyle(base)
  let rect = Rect(x: 20.0'f32, y: 30.0'f32, w: 160.0'f32, h: 32.0'f32)
  var nodes: seq[tuple[label: string, node: InteractiveNode]] = @[]
  nodes.add(("slider", InteractiveNode(id: "fSlider", kind: nkSlider,
    rect: rect, visible: true, baseVisible: true,
    form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32, sliderValue: 50.0'f32))))
  nodes.add(("rangeSlider", InteractiveNode(id: "fRange", kind: nkSlider,
    rect: rect, visible: true, baseVisible: true,
    form: FormControlSpec(sliderMin: 0.0'f32, sliderMax: 100.0'f32, rangeMin: 20.0'f32,
                          rangeMax: 80.0'f32, sliderValue: 80.0'f32, isRange: true))))
  nodes.add(("checkbox", InteractiveNode(id: "fCheck", kind: nkCheckbox,
    rect: rect, visible: true, baseVisible: true, displayText: "Ação")))
  nodes.add(("switch", InteractiveNode(id: "fSwitch", kind: nkSwitch,
    rect: rect, visible: true, baseVisible: true, displayText: "On")))
  nodes.add(("select", InteractiveNode(id: "fSelect", kind: nkSelect,
    rect: rect, visible: true, baseVisible: true, displayText: "A",
    form: FormControlSpec(options: @["A", "B"], selectedIndex: 0'i32))))
  let rowH = 32.0'f32
  for item in nodes:
    var node = item.node
    node.styleNormal = base
    node.styleFocus = focus
    var scr = ScreenIR(screenId: "focus_" & item.label, refW1: 320.0'f32, refH1: 200.0'f32,
                       backgroundColor: TestPaper, nodes: @[node])
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(focusedId: node.id, focusVisible: true),
                       initTable[string, seq[string]](), measure, cmds)
    let outIdx = findOutlineIndex(cmds, rect, focus.outlineColor,
                                  focus.outlineWidth, focus.outlineOffset)
    doAssert outIdx == 0, item.label & ": focus outline not emitted before fills"
    cmds.setLen(0)
    buildFrameDrawCmds(scr, UiInputState(focusedId: node.id, focusVisible: false),
                       initTable[string, seq[string]](), measure, cmds)
    doAssert findOutlineIndex(cmds, rect, focus.outlineColor,
                              focus.outlineWidth, focus.outlineOffset) < 0,
      item.label & ": pointer focus must not paint ring"
  var sel = nodes[4].node
  sel.styleNormal = base
  sel.styleFocus = focus
  sel.form.open = true
  var nodesArr = @[sel]
  var state = UiInputState(mouseX: rect.x + 4.0'f32, mouseY: rect.y + rect.h + 8.0'f32 + rowH * 1.5'f32,
                           mouseDown: true, mouseJustPressed: true, activeId: sel.id,
                           hoveredId: sel.id)
  var evs: seq[UiEvent] = @[]
  doAssert routeFormPopupPreHit(nodesArr, state, evs, 700.0'f32)
  doAssert not nodesArr[0].form.open and nodesArr[0].form.selectedIndex == 1'i32
  doAssert nodesArr[0].text == "B" and state.activeId.len == 0 and state.hoveredId.len == 0
  doAssert evs.len == 1 and evs[0].kind == evChange and evs[0].rowIndex == 1'i32

proc testStyledBoxEmission() =
  let measure = makeMockTextMeasurer()
  let post = testShadowedStyle()
  let op = 0.75'f32
  let rect = Rect(x: 10.0'f32, y: 12.0'f32, w: 180.0'f32, h: 90.0'f32)
  let tbl = InteractiveNode(id: "stTbl", kind: nkTable, rect: rect,
                            visible: true, baseVisible: true,
                            table: TableSpec(headerHeight: 20.0'f32, rowHeight: 20.0'f32))
  var cmds: seq[DrawCmd] = @[]
  emitTableDrawCmds(tbl, post, op, measure, cmds)
  checkStyledBox(cmds, rect, post, op, "table")

  let vp = InteractiveNode(id: "stVp", kind: nkViewport, rect: rect,
                           visible: true, baseVisible: true)
  cmds.setLen(0)
  emitViewport(vp, post, op, @[], measure, cmds)
  checkStyledBox(cmds, rect, post, op, "viewport")

  let rich = InteractiveNode(id: "stRich", kind: nkRichText, rect: rect,
                             visible: true, baseVisible: true,
                             spans: @[RichSpan(text: "Ação €100")])
  cmds.setLen(0)
  emitRichTextDrawCmds(rich, post, ldLtr, op, measure, cmds)
  checkStyledBox(cmds, rect, post, op, "richText")

  var ta = InteractiveNode(id: "stTa", kind: nkTextArea, rect: rect,
                           visible: true, baseVisible: true, text: "日本",
                           textArea: TextAreaSpec(wordWrap: true))
  cmds.setLen(0)
  emitTextAreaDrawCmds(ta, UiInputState(), post, op, measure, cmds)
  checkStyledBox(cmds, rect, post, op, "textArea")

  let formNode = InteractiveNode(id: "stSwitch", kind: nkSwitch, rect: rect,
                                 visible: true, baseVisible: true, displayText: "On")
  cmds.setLen(0)
  emitFormWidgetDrawCmds(formNode, post, UiInputState(), op, measure, cmds)
  var formShadows = 0
  for c in cmds:
    case c.kind
    of cmdShadow:
      if c.shadowRect == rect:
        doAssert c.shadowRadii == effRadii(post), "form: shadow radii"
        inc formShadows
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert formShadows == post.shadows.len, "form: multi-shadows"
  doAssert findOutlineIndex(cmds, rect, scaleAlpha(post.outlineColor, op),
                            post.outlineWidth, post.outlineOffset) >= 0,
    "form: outline/opacity"

  let docNode = InteractiveNode(id: "stDoc", kind: nkDocument, rect: rect,
                                visible: true, baseVisible: true, styleNormal: post)
  var scr = ScreenIR(screenId: "styledDoc", refW1: 300.0'f32, refH1: 200.0'f32,
                     backgroundColor: TestPaper, nodes: @[docNode])
  cmds.setLen(0)
  buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), measure, cmds)
  checkStyledBox(cmds, rect, post, op, "document")

  # Gradient path shares the normalized radii/edge style (CL-02).
  let richGrad = rich
  var gradStyle = post
  gradStyle.gradient = GradientSpec(kind: gkLinear, angleDeg: 90.0'f32,
                                    stops: @[GradientStop(offset: 0.0'f32, color: TestPaper),
                                             GradientStop(offset: 1.0'f32, color: TestBlue)])
  cmds.setLen(0)
  emitRichTextDrawCmds(richGrad, gradStyle, ldLtr, op, measure, cmds)
  var sawGrad = false
  for c in cmds:
    case c.kind
    of cmdGradient:
      sawGrad = true
      doAssert c.gradRect == rect and c.gradRadii == effRadii(gradStyle)
      doAssert c.gradEdgeWidths == effEdgeWidths(gradStyle)
      doAssert c.gradEdgeColors == effEdgeColors(gradStyle, op)
      doAssert c.gradient.stops.len == 2 and
               c.gradient.stops[1].color == scaleAlpha(TestBlue, op)
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawGrad

proc testTableCellFitCacheInvalidation() =
  let measure = makeMockTextMeasurer()
  let ink = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let style = VisualStyle(fontSize: 14.0'f32, lineHeight: 20.0'f32,
                          fontWeight: 400'i32, textColor: ink)
  var tbl = InteractiveNode(id: "fitTbl", kind: nkTable,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 100.0'f32), visible: true,
    table: TableSpec(columns: @[TableColSpec(title: "A", width: 200.0'f32,
                                              align: taLeft, sortable: true)],
                     headerHeight: 24.0'f32, rowHeight: 24.0'f32, cellPaddingX: 4.0'f32),
    tableState: TableState(rows: @[@["alpha"], @["beta"]], sortCol: -1'i32,
                           selectedRow: -1'i32, hoveredRow: -1'i32))
  var cmds: seq[DrawCmd] = @[]
  emitTableDrawCmds(tbl, style, 1.0'f32, measure, cmds)
  var sawAlpha = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "alpha": sawAlpha = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawAlpha
  tbl.tableState.rows[0][0] = "gamma"
  cmds.setLen(0)
  emitTableDrawCmds(tbl, style, 1.0'f32, measure, cmds)
  var sawAlpha2, sawGamma = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "alpha": sawAlpha2 = true
      if c.text == "gamma": sawGamma = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawGamma and not sawAlpha2, "cached cell fit must miss after row text change"
  # Cached fit agrees with direct fitting for clipped/ellipsized cells.
  let direct = fitTextToWidth("supercalifragilistic", 60.0'f32, 12.0'f32, 700'i32,
                              opEllipsis, 12.0'f32, measure)
  let cached = fitTextToWidthCached("supercalifragilistic", 60.0'f32, 12.0'f32, 700'i32,
                                    opEllipsis, 12.0'f32, measure)
  doAssert cached.fittedText == direct.fittedText and
           cached.fittedFontSize == direct.fittedFontSize and
           cached.needsClip == direct.needsClip
  let shrunk = fitTextToWidth("Configurações", 84.0'f32, 16.0'f32, 400'i32,
                              opShrinkToFit, 10.0'f32, measure)
  doAssert shrunk.fittedText == "Configurações" and
           abs(shrunk.fittedFontSize - 12.5'f32) < 0.001'f32 and not shrunk.needsClip
  let minShrunk = fitTextToWidth("Configurações do Sistema", 80.0'f32, 16.0'f32,
                                 400'i32, opShrinkToFit, 10.0'f32, measure)
  doAssert minShrunk.fittedText == "Configurações..." and
           abs(minShrunk.fittedFontSize - 10.0'f32) < 0.001'f32

proc runTablesAndFormsTests*() =
  testTableCellFitCacheInvalidation()
  testLargeVirtualTableScrollAndSort()
  testCpuRenderTablesAndOpenSelectPopup()
  testCoreFormSemanticsPins()
  testFormFocusOutlineEmission()
  testStyledBoxEmission()
  echo "test_tables_and_forms.nim passed (multi-column sort, scrollbar drag, forms, open select popup, focus outlines, shadows, CPU render)."

when isMainModule:
  runTablesAndFormsTests()
