## Shared theme fixtures and reskin coverage for tests/test_widgets_parity_g.nim.

import std/[math]
import contracts/[geometry, nodes, style, typography_types, widget_types]
import widgets/widgets

const
  InkColG* = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperColG* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc plainStyleG*(bg, fg: Color; fs = 14.0'f32): VisualStyle =
  VisualStyle(bgColor: bg, borderColor: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8),
              textColor: fg, borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: fs,
              lineHeight: fs * 1.25'f32, fontWeight: 500'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 12.0'f32, bottom: 4.0'f32, left: 12.0'f32))

proc simpleNodeG*(id: string; kind: NodeKind; rect: Rect; style: VisualStyle;
                 text = ""): InteractiveNode =
  InteractiveNode(id: id, kind: kind, visible: true, baseVisible: true,
                  rect: rect, baseRect: rect, styleNormal: style,
                  text: text, displayText: text, textVAlign: tvCenter,
                  overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
                  cursor: ckPointer)

proc testThemeReskinPillsAndDocs() =
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  let oldBlue = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  let oldRed = Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8)
  let oldPill = Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)
  let ink = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  var rt = simpleNodeG("rtR", nkRichText,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 40.0'f32),
    plainStyleG(PaperColG, dark.textMain))
  rt.spans = @[
    RichSpan(text: "code", code: true, hasColor: true, color: oldBlue),
    RichSpan(text: "danger", hasColor: true, color: oldRed),
    RichSpan(text: "plain", hasBgColor: true, bgColor: oldPill)]
  var sw = simpleNodeG("swR", nkSwitch,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 28.0'f32),
    plainStyleG(PaperColG, dark.textMain))
  sw.form = FormControlSpec(accentColor: dark.accent)
  var pr = simpleNodeG("prR", nkProgress,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 16.0'f32),
    plainStyleG(PaperColG, dark.textMain))
  pr.form = FormControlSpec(accentColor: dark.accent)
  var doc = simpleNodeG("docR", nkDocument,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 80.0'f32),
    plainStyleG(PaperColG, dark.textMain))
  doc.spans = @[RichSpan(text: "doc code", code: true, hasColor: true, color: oldBlue)]
  var scr = ScreenIR(schemaVersion: "2.0.0", screenId: "reskinR",
                     refW1: 400.0'f32, refH1: 300.0'f32, nodes: @[rt, sw, pr, doc])
  applyThemeToScreen(scr, light)
  doAssert scr.nodes[1].form.accentColor == light.accent
  doAssert scr.nodes[2].form.accentColor == light.accent
  doAssert scr.nodes[0].spans[0].hasBgColor and
           scr.nodes[0].spans[0].bgColor == light.bgElevated
  doAssert scr.nodes[0].spans[0].color == light.accent
  doAssert scr.nodes[0].spans[1].color == light.danger
  doAssert scr.nodes[0].spans[2].bgColor == light.bgElevated
  doAssert scr.nodes[3].spans[0].bgColor == light.bgElevated
  doAssert scr.nodes[3].spans[0].color == light.accent
  let baseBody = VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
                             fontWeight: 400'i32, textColor: ink, bgColor: PaperColG)
  let st = DocStyles(
    body: baseBody, heading: baseBody,
    code: VisualStyle(fontSize: 14.0'f32, lineHeight: 18.0'f32,
                      fontWeight: 400'i32, textColor: ink, bgColor: oldPill),
    quote: baseBody, blockGap: 10.0'f32,
    borderColor: ink, hasBorderColor: true,
    tableHeaderBg: oldPill, hasTableHeaderBg: true,
    ruleColor: ink, hasRuleColor: true)
  let stL = reskinDocStyles(st, light)
  doAssert stL.body.textColor == light.textMain and stL.body.bgColor == light.bgSurface
  doAssert stL.code.bgColor == light.bgElevated and stL.code.textColor == light.textMain
  doAssert stL.tableHeaderBg == light.bgElevated
  doAssert stL.borderColor == light.border and stL.ruleColor == light.border
  let stD = reskinDocStyles(st, dark)
  doAssert stD.body.bgColor == dark.bgSurface and
           stD.code.bgColor == dark.bgElevated and
           stD.body.textColor == dark.textMain
  let blocks = @[
    DocBlock(kind: dbParagraph, spans: @[
      RichSpan(text: "x", code: true, hasColor: true, color: oldBlue)]),
    DocBlock(kind: dbTable, rows: @[
      DocTableRow(cells: @[@[RichSpan(text: "cell", hasColor: true, color: oldPill)]])])]
  let rb = reskinDocBlocks(blocks, light)
  doAssert rb[0].spans[0].bgColor == light.bgElevated and
           rb[0].spans[0].color == light.accent
  doAssert rb[1].rows[0].cells[0][0].color == light.textMain
  doAssert blocks[0].spans[0].bgColor.a == 0'u8 # input seq untouched


proc testThemedBakedScreenCache() =
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  let src = ScreenIR(schemaVersion: "2.0.0", screenId: "bakedTh",
                     refW1: 100.0'f32, refH1: 60.0'f32,
                     nodes: @[simpleNodeG("p", nkPanel,
                       Rect(x: 0.0'f32, y: 0.0'f32, w: 50.0'f32, h: 20.0'f32),
                       plainStyleG(PaperColG, InkColG))])
  let c1 = themedBakedScreen(src, light)
  var c2 = themedBakedScreen(src, light)
  c2.nodes[0].styleNormal.bgColor = Color(r: 1'u8, g: 2'u8, b: 3'u8, a: 255'u8)
  let c3 = themedBakedScreen(src, light)
  doAssert c1.nodes[0].styleNormal.bgColor == c3.nodes[0].styleNormal.bgColor
  var direct = src
  applyThemeToScreen(direct, light)
  doAssert c3.nodes[0].styleNormal.bgColor == direct.nodes[0].styleNormal.bgColor
  let cDark = themedBakedScreen(src, dark)
  doAssert cDark.nodes[0].styleNormal.bgColor == dark.bgSurface
  doAssert c1.backgroundColor == light.bgApp and cDark.backgroundColor == dark.bgApp


proc testThemedBakedScreenContentIdentity() =
  let dark = defaultDarkTheme()
  var src = ScreenIR(schemaVersion: "2.0.0", screenId: "bakedContent",
                     refW1: 100.0'f32, refH1: 60.0'f32,
                     nodes: @[simpleNodeG("p", nkPanel,
                       Rect(x: 0.0'f32, y: 0.0'f32, w: 50.0'f32, h: 20.0'f32),
                       plainStyleG(Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8),
                                   InkColG))])
  let a = themedBakedScreen(src, dark)
  doAssert a.nodes[0].styleNormal.bgColor == dark.danger
  # Same buffer address/count/theme, different node content must not hit stale entry.
  src.nodes[0].styleNormal.bgColor = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  let b = themedBakedScreen(src, dark)
  doAssert b.nodes[0].styleNormal.bgColor == dark.bgSurface
  let c = themedBakedScreen(src, dark)
  doAssert c.nodes[0].styleNormal.bgColor == dark.bgSurface


proc runWidgetsParityGTail*() =
  testThemeReskinPillsAndDocs()
  testThemedBakedScreenCache()
  testThemedBakedScreenContentIdentity()
