## Wave P (ADR-013 V2-V4) headless tests: blue token palette, radius/type
## scale, elevation shadows, focus rings, state-layer icon buttons,
## color-scheme surface ramp, and token JSON overrides.
## NOTE on two brief contradictions resolved here:
##  * Dark ramp order follows the exact RGB values (1b), whose true luminance
##    order is bgApp<surfaceLow<bgSurface<surfaceBase<bgElevated<surfaceHigh
##    <surfaceHighest (the brief's parenthetical order disagrees with 1b).
##  * iconButton hover uses the opaque stateLayer blend (1f formula,
##    a = base.a = 255); the brief's "a < 255" expectation conflicts with
##    that formula, so the test asserts the visible lift instead.

import std/[json, math, tables, unicode]
import contracts/[events, geometry, i18n_types, nodes, style, typography_types, widget_types]
import core/[i18n, icon_fallback, interaction]
import widgets/widgets
import ./mocks/mock_backends

const
  InkColG = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperColG = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc plainStyleG(bg, fg: Color; fs = 14.0'f32): VisualStyle =
  VisualStyle(bgColor: bg, borderColor: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8),
              textColor: fg, borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: fs,
              lineHeight: fs * 1.25'f32, fontWeight: 500'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 12.0'f32, bottom: 4.0'f32, left: 12.0'f32))

proc simpleNodeG(id: string; kind: NodeKind; rect: Rect; style: VisualStyle;
                 text = ""): InteractiveNode =
  InteractiveNode(id: id, kind: kind, visible: true, baseVisible: true,
                  rect: rect, baseRect: rect, styleNormal: style,
                  text: text, displayText: text, textVAlign: tvCenter,
                  overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
                  cursor: ckPointer)

proc lumVsBlack(c: Color): float32 =
  contrastRatio(c, Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8))

proc hasNodeText(nodes: seq[InteractiveNode]; txt: string): bool =
  for n in nodes:
    if n.displayText == txt or n.text == txt:
      return true

proc testTokenValues() =
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  doAssert dark.radiusMd == 6.0'f32 and dark.radiusSm == 4.0'f32
  doAssert dark.radiusLg == 10.0'f32 and dark.radiusXl == 16.0'f32
  doAssert dark.fontSizeBase == 14.0'f32 and dark.fontSizeTitle == 20.0'f32
  doAssert dark.spacingMd == 16.0'f32
  doAssert dark.accent == Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  doAssert dark.accentHover == Color(r: 29'u8, g: 78'u8, b: 216'u8, a: 255'u8)
  doAssert dark.accentActive == Color(r: 30'u8, g: 64'u8, b: 175'u8, a: 255'u8)
  doAssert dark.bgApp == Color(r: 9'u8, g: 12'u8, b: 18'u8, a: 255'u8)
  doAssert dark.success.r == 52'u8 and dark.warning.r == 251'u8 and dark.info.r == 56'u8
  doAssert light.accent == Color(r: 29'u8, g: 78'u8, b: 216'u8, a: 255'u8)
  doAssert light.radiusMd == 6.0'f32 and light.radiusXl == 16.0'f32
  doAssert light.fontSizeBase == 14.0'f32 and light.fontSizeTitle == 20.0'f32
  doAssert light.success == Color(r: 4'u8, g: 120'u8, b: 87'u8, a: 255'u8)
  # Dark surface ramp strictly increasing in luminance (true order of 1b).
  let ramp = [dark.bgApp, dark.surfaceLow, dark.bgSurface, dark.surfaceBase,
              dark.bgElevated, dark.surfaceHigh, dark.surfaceHighest]
  for i in 1 ..< ramp.len:
    doAssert lumVsBlack(ramp[i]) > lumVsBlack(ramp[i - 1]),
      "dark ramp not increasing at step " & $i
  doAssert lumVsBlack(dark.textMain) > lumVsBlack(dark.surfaceHighest)
  doAssert lumVsBlack(dark.bgApp) < lumVsBlack(dark.textMuted)
  # Light: app/surface are the bright end of the ramp.
  doAssert lumVsBlack(light.bgApp) > lumVsBlack(light.surfaceHighest)
  doAssert lumVsBlack(light.bgSurface) > lumVsBlack(light.surfaceHighest)
  doAssert lumVsBlack(light.bgApp) > lumVsBlack(light.textMain)
  echo "  token ramp ok; dark lumVsBlack bgApp=", lumVsBlack(dark.bgApp),
       " surfaceHighest=", lumVsBlack(dark.surfaceHighest)

proc testContrastRatios() =
  let dark = defaultDarkTheme()
  let light = defaultLightTheme()
  let white = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  let c1 = contrastRatio(dark.textMain, dark.bgApp)
  let c2 = contrastRatio(dark.textMuted, dark.bgSurface)
  let c3 = contrastRatio(dark.textMuted, dark.bgApp)
  let c4 = contrastRatio(light.textMain, light.bgApp)
  let c5 = contrastRatio(light.textMuted, light.bgSurface)
  let c6 = contrastRatio(white, dark.accentActive)
  let c7 = contrastRatio(white, light.accentActive)
  echo "  contrast dark textMain/bgApp=", c1, " textMuted/bgSurface=", c2,
       " textMuted/bgApp=", c3, " | light textMain/bgApp=", c4,
       " textMuted/bgSurface=", c5, " | white/darkAccentActive=", c6,
       " white/lightAccentActive=", c7
  doAssert c1 >= 7.0'f32, "dark textMain on bgApp < 7.0: " & $c1
  doAssert c2 >= 4.5'f32, "dark textMuted on bgSurface < 4.5: " & $c2
  doAssert c3 >= 4.5'f32, "dark textMuted on bgApp < 4.5: " & $c3
  doAssert c4 >= 7.0'f32, "light textMain on bgApp < 7.0: " & $c4
  doAssert c5 >= 4.5'f32, "light textMuted on bgSurface < 4.5: " & $c5
  doAssert c6 >= 4.5'f32, "white on dark accentActive < 4.5: " & $c6
  doAssert c7 >= 4.5'f32, "white on light accentActive < 4.5: " & $c7
  ## AUDIT §4.2: every primary/danger state fill and accentFg/border pair AA.
  for th in [dark, light]:
    doAssert contrastRatio(white, th.accent) >= 4.5'f32, "accent AA"
    doAssert contrastRatio(white, th.accentHover) >= 4.5'f32, "accentHover AA"
    doAssert contrastRatio(white, th.accentActive) >= 4.5'f32, "accentActive AA"
    doAssert contrastRatio(white, th.danger) >= 4.5'f32, "danger AA"
    doAssert contrastRatio(white, th.dangerHover) >= 4.5'f32, "dangerHover AA"
    doAssert contrastRatio(th.accentFg, th.bgSurface) >= 4.5'f32, "accentFg on bgSurface AA"
    doAssert contrastRatio(th.accentFg, th.bgApp) >= 4.5'f32, "accentFg on bgApp AA"
    doAssert contrastRatio(th.border, th.bgSurface) >= 3.0'f32, "border UI 3:1"
    doAssert contrastRatio(th.border, th.bgApp) >= 3.0'f32, "border UI 3:1 app"
    doAssert contrastRatio(th.onSuccess, th.success) >= 4.5'f32, "onSuccess AA"
    doAssert contrastRatio(th.onWarning, th.warning) >= 4.5'f32, "onWarning AA"
    doAssert contrastRatio(th.onInfo, th.info) >= 4.5'f32, "onInfo AA"
  # Symmetry + white/black extremes sanity.
  doAssert abs(contrastRatio(dark.bgApp, dark.textMain) - c1) < 0.001'f32
  doAssert contrastRatio(white, Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)) > 20.0'f32

proc testFocusAndElevation() =
  let th = defaultDarkTheme()
  let btn = button(id = "gBtn", text = "OK", theme = th)
  doAssert btn.styleFocus.borderWidth == 2.0'f32
  doAssert btn.styleFocus.borderColor == th.accent
  doAssert btn.styleNormal.padding.top == 8.0'f32 and
    btn.styleNormal.padding.right == 16.0'f32
  doAssert btn.styleNormal.radius == th.radiusMd
  let ti = textInput(id = "gIn", theme = th)
  doAssert ti.fixedH == 40.0'f32
  doAssert ti.styleFocus.borderWidth == 2.0'f32
  doAssert ti.styleNormal.padding.right == 12.0'f32
  doAssert checkbox(id = "gChk", theme = th).fixedH == 32.0'f32
  let cd = card(id = "gCard", child = text(id = "gCardTxt", text = "coração"), theme = th)
  doAssert cd.styleNormal.radius == th.radiusLg
  doAssert cd.styleNormal.shadow.blurRadius > 0.0'f32 and cd.styleNormal.shadow.color.a > 0'u8
  doAssert cd.children[0].padding.top == 16.0'f32
  let dlg = dialog(id = "gDlg", child = text(id = "gDlgTxt", text = "Body"),
                   title = "coração", theme = th)
  doAssert dlg.styleNormal.radius == th.radiusXl
  doAssert dlg.styleNormal.shadow.blurRadius > cd.styleNormal.shadow.blurRadius
  let sheet = bottomSheet(id = "gSheet", child = text(id = "gSheetTxt", text = "S"), theme = th)
  doAssert sheet.styleNormal.shadow.blurRadius > 0.0'f32
  doAssert sheet.styleNormal.radius == th.radiusLg
  let pm = popupMenu(id = "gPm", items = @["Open", "Save"], theme = th)
  doAssert pm.children.len == 1
  doAssert pm.children[0].styleNormal.shadow.blurRadius > 0.0'f32
  doAssert pm.children[0].styleNormal.shadow.color.a > 0'u8
  doAssert pm.children[0].hasExplicitStyle
  doAssert shadowForElevation(0'i32).blurRadius == 0.0'f32
  doAssert shadowForElevation(1'i32).blurRadius == 8.0'f32
  doAssert shadowForElevation(2'i32).offsetY == 4.0'f32
  doAssert shadowForElevation(9'i32).blurRadius == 24.0'f32

proc testIconButtonStateLayer() =
  let th = defaultDarkTheme()
  let ib = iconButton("gIb", fallbackIconSpec(ikSettings), "Settings", theme = th)
  doAssert ib.styleHover.bgColor != ib.styleNormal.bgColor
  doAssert lumVsBlack(ib.styleHover.bgColor) > lumVsBlack(th.bgApp)
  doAssert lumVsBlack(ib.styleActive.bgColor) >= lumVsBlack(ib.styleHover.bgColor)
  doAssert ib.styleFocus.borderWidth == 2.0'f32
  doAssert ib.styleFocus.borderColor == th.accent
  doAssert ib.styleNormal.radius == th.radiusMd

proc testColorSchemeRamp() =
  doAssert defaultSeedColor() == Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  let applied = applyColorScheme(colorSchemeFromSeed(defaultSeedColor(), true),
                                 defaultDarkTheme())
  doAssert lumVsBlack(applied.surfaceHigh) > lumVsBlack(applied.surfaceBase)
  doAssert lumVsBlack(applied.surfaceBase) > lumVsBlack(applied.surfaceLow)
  doAssert applied.radiusLg == 10.0'f32 and applied.radiusXl == 16.0'f32
  doAssert applied.success == defaultDarkTheme().success
  doAssert applied.warning == defaultDarkTheme().warning
  doAssert applied.info == defaultDarkTheme().info

proc testTokenJsonOverrides() =
  let doc = parseJson("""{"themeTokens": {
    "success": {"r": 1, "g": 2, "b": 3, "a": 255},
    "successHover": {"r": 4, "g": 5, "b": 6, "a": 255},
    "warning": {"r": 7, "g": 8, "b": 9, "a": 255},
    "warningHover": {"r": 10, "g": 11, "b": 12, "a": 255},
    "info": {"r": 13, "g": 14, "b": 15, "a": 255},
    "infoHover": {"r": 16, "g": 17, "b": 18, "a": 255},
    "radiusLg": 20, "radiusXl": 99}}""")
  let th = parseThemeTokensNode(doc["themeTokens"], defaultDarkTheme())
  doAssert th.success == Color(r: 1'u8, g: 2'u8, b: 3'u8, a: 255'u8)
  doAssert th.successHover == Color(r: 4'u8, g: 5'u8, b: 6'u8, a: 255'u8)
  doAssert th.warning == Color(r: 7'u8, g: 8'u8, b: 9'u8, a: 255'u8)
  doAssert th.warningHover == Color(r: 10'u8, g: 11'u8, b: 12'u8, a: 255'u8)
  doAssert th.info == Color(r: 13'u8, g: 14'u8, b: 15'u8, a: 255'u8)
  doAssert th.infoHover == Color(r: 16'u8, g: 17'u8, b: 18'u8, a: 255'u8)
  doAssert th.radiusLg == 20.0'f32
  doAssert th.radiusXl == 40.0'f32 # clamped to 0..40

proc testUtf8DialogTitle() =
  let meas = makeMockTextMeasurer()
  doAssert "coração".runeLen == 7
  let tree = column(id = "gOvRoot", crossAlign = caaStart, children = @[
    dialog(id = "gDlgU", child = text(id = "gDlgUTxt", text = "BodyU"), title = "coração")])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  doAssert findNodeIndex(nodes, "gDlgUTxt") >= 0
  doAssert hasNodeText(nodes, "coração")

proc testBaselineMetricsAndPadding() =
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  let store = initI18nStore()
  var small = text(id = "bmSmall", text = "Ag", theme = th)
  small.styleNormal.fontSize = 11.0'f32
  small.styleNormal.lineHeight = 13.75'f32
  var big = text(id = "bmBig", text = "Ag", theme = th)
  big.styleNormal.fontSize = 20.0'f32
  big.styleNormal.lineHeight = 25.0'f32
  var calls = 0
  let metrics: TextMetricsMeasurer = proc (t: string; fs: float32; w: int32;
                                           mono = false): TextMetrics =
    inc calls
    TextMetrics(width: meas(t, fs, w, mono), ascent: fs * 0.97'f32,
                descent: -0.24'f32 * fs, capHeight: fs * 0.72'f32)
  let root = row(id = "bmRow", crossAlign = caaBaseline, children = @[small, big])
  var ret = initRetainedStore()
  var ns: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 300.0'f32, 100.0'f32, ret, ns, inp, evs, meas,
                     metrics = metrics)
  doAssert calls > 0
  proc baselineFor(n: InteractiveNode; ascK, descK: float32): float32 =
    let fs = n.styleNormal.fontSize
    let lh = n.styleNormal.lineHeight
    let asc = fs * ascK
    let desc = descK * fs
    n.rect.y + (n.rect.h - lh) * 0.5'f32 + (lh - (asc - desc)) * 0.5'f32 + asc
  let sN = ns[findNodeIndex(ns, "bmSmall")]
  let bN = ns[findNodeIndex(ns, "bmBig")]
  doAssert abs(baselineFor(sN, 0.97'f32, -0.24'f32) -
               baselineFor(bN, 0.97'f32, -0.24'f32)) < 1.0'f32
  ## Default nil metrics uses the EM-proportion fallback and still aligns.
  var ret2 = initRetainedStore()
  var ns2: seq[InteractiveNode] = @[]
  reconcileAndLayout(root, 300.0'f32, 100.0'f32, ret2, ns2, inp, evs, meas)
  let sN2 = ns2[findNodeIndex(ns2, "bmSmall")]
  let bN2 = ns2[findNodeIndex(ns2, "bmBig")]
  doAssert abs(baselineFor(sN2, 0.97'f32, -0.24'f32) -
               baselineFor(bN2, 0.97'f32, -0.24'f32)) < 1.0'f32
  ## wkBaseline applies padding consistently with baselineOf.
  var bl = baselineBox(child = text(id = "blTxtP", text = "Ag", theme = th),
                       id = "blPad")
  bl.padding = padTRBL(10.0'f32, 4.0'f32, 5.0'f32, 6.0'f32)
  let r2 = row(id = "blRow", crossAlign = caaBaseline, children = @[
    bl, text(id = "blSib", text = "Hello", theme = th)])
  var ret3 = initRetainedStore()
  var ns3: seq[InteractiveNode] = @[]
  var rects = initTable[string, Rect]()
  reconcileAndLayout(r2, 300.0'f32, 100.0'f32, ret3, ns3, inp, evs, meas,
                     layoutRects = addr rects)
  doAssert abs(rects["blTxtP"].x - (rects["blPad"].x + 6.0'f32)) < 0.01'f32
  doAssert abs(rects["blTxtP"].y - (rects["blPad"].y + 10.0'f32)) < 0.01'f32
  doAssert abs(rects["blPad"].h - (rects["blTxtP"].h + 15.0'f32)) < 0.01'f32
  let kidN = ns3[findNodeIndex(ns3, "blTxtP")]
  let sibN = ns3[findNodeIndex(ns3, "blSib")]
  doAssert abs(baselineFor(kidN, 0.97'f32, -0.24'f32) -
               baselineFor(sibN, 0.97'f32, -0.24'f32)) < 1.0'f32
  ## mountWidgetsInViewport threads TextMetricsMeasurer.
  var mountCalls = 0
  let mountMetrics: TextMetricsMeasurer = proc (t: string; fs: float32; w: int32;
                                                mono = false): TextMetrics =
    inc mountCalls
    TextMetrics(width: meas(t, fs, w, mono), ascent: fs * 0.97'f32,
                descent: -0.24'f32 * fs, capHeight: fs * 0.72'f32)
  let vpNode = simpleNodeG("vpM", nkViewport,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 100.0'f32),
    plainStyleG(PaperColG, InkColG))
  var screen = ScreenIR(schemaVersion: "2.0.0", screenId: "mountM",
                        refW1: 300.0'f32, refH1: 100.0'f32, nodes: @[vpNode])
  var retM = initRetainedStore()
  var inpM = UiInputState()
  var evsM: seq[UiEvent] = @[]
  mountWidgetsInViewport(screen, "vpM", root, retM, inpM, evsM, meas,
                         metrics = mountMetrics)
  doAssert mountCalls > 0 and findNodeIndex(screen.nodes, "bmSmall") >= 0
  doAssert store.catalogs.len == 0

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

proc runWidgetsParityGTests*() =
  testTokenValues()
  testContrastRatios()
  testFocusAndElevation()
  testIconButtonStateLayer()
  testColorSchemeRamp()
  testTokenJsonOverrides()
  testUtf8DialogTitle()
  testBaselineMetricsAndPadding()
  testThemeReskinPillsAndDocs()
  testThemedBakedScreenCache()
  echo "test_widgets_parity_g.nim passed (Wave P tokens, contrast, focus/elevation, state layers, scheme ramp, JSON overrides, UTF-8 dialog, baseline metrics/padding, theme reskin, baked theme cache)."

when isMainModule:
  runWidgetsParityGTests()
