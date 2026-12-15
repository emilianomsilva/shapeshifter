## Shared styled-box fixtures and emission coverage for tests/test_tables_and_forms.nim.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, nodes, style, typography_types, widget_types]
import core/[draw_builder, draw_primitives, draw_viewport, multiline_text,
             rich_text, widgets_forms, widgets_table]
import backends/[font_stb]
import ./mocks/mock_backends

const
  TestInk* = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  TestPaper* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  TestBlue* = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  TestRed* = Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8)

proc testBaseStyle*(): VisualStyle =
  VisualStyle(bgColor: TestPaper, borderColor: TestInk, textColor: TestInk,
              borderWidth: 1.0'f32, radius: 4.0'f32, fontSize: 13.0'f32,
              lineHeight: 16.0'f32, fontWeight: 400'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 8.0'f32))

proc testFocusStyle*(base: VisualStyle): VisualStyle =
  result = base
  result.bgColor = Color(r: 240'u8, g: 244'u8, b: 255'u8, a: 255'u8)
  result.outlineColor = TestBlue
  result.outlineWidth = 2.0'f32
  result.outlineOffset = 3.0'f32

proc testShadowedStyle*(): VisualStyle =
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

proc findOutlineIndex*(cmds: openArray[DrawCmd]; rect: Rect; color: Color;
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

proc checkStyledBox*(cmds: openArray[DrawCmd]; rect: Rect; sty: VisualStyle;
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


proc runTablesAndFormsTail*() =
  testStyledBoxEmission()
