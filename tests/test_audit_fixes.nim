## AUDIT.md regression suite (2026-12-13): Tier-0 defect fixes + Tier-1
## rendering/theme/motion upgrades, each pinned by a headless assertion.

import std/[math, tables, times]
import contracts/[animation_types, draw_cmd, events, geometry, i18n_types, nodes, os_types, style, widget_types]
import core/[animator, draw_builder, draw_viewport, i18n, interaction, text_input,
             widgets_forms]
import backends/[font_stb, render_software, svg_path, visual_math]
when defined(linux) or defined(bsd):
  import backends/[platform_x11, x11_clipboard_dnd]
when not defined(windows) and not defined(macosx):
  import backends/os_services
import widgets/widgets
import ./mocks/mock_backends

const
  InkCol = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperCol = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  BlueCol = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  RedCol = Color(r: 220'u8, g: 38'u8, b: 38'u8, a: 255'u8)

proc nearF(a, b: float32): bool {.inline.} = abs(a - b) < 0.6'f32

proc plainStyle(bg, fg: Color; fs = 14.0'f32): VisualStyle =
  VisualStyle(bgColor: bg, borderColor: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8),
              textColor: fg, borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: fs,
              lineHeight: fs * 1.25'f32, fontWeight: 500'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 12.0'f32, bottom: 4.0'f32, left: 12.0'f32))

proc simpleNode(id: string; kind: NodeKind; rect: Rect; style: VisualStyle;
                text = ""): InteractiveNode =
  InteractiveNode(id: id, kind: kind, visible: true, baseVisible: true,
                  rect: rect, baseRect: rect, styleNormal: style,
                  text: text, displayText: text, textVAlign: tvCenter,
                  overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
                  cursor: ckPointer)

proc testShadowIntegral() =
  ## AUDIT bug #3/#8: tall-box shadow no longer bands/vanishes; inset works.
  let radii = CornerRadii(topLeft: 6.0'f32, topRight: 6.0'f32,
                          bottomRight: 6.0'f32, bottomLeft: 6.0'f32)
  let topEdge = boxShadowCoverage2(0.0'f32, -100.0'f32, 0.0'f32, 0.0'f32,
                                   50.0'f32, 100.0'f32, radii, 10.0'f32, false)
  doAssert topEdge > 0.15'f32, "tall card top shadow vanished: " & $topEdge
  let center = boxShadowCoverage2(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32,
                                  50.0'f32, 100.0'f32, radii, 10.0'f32, false)
  doAssert center < 0.02'f32, "outset shadow must cut out the interior: " & $center
  let insetEdge = boxShadowCoverage2(0.0'f32, -95.0'f32, 0.0'f32, 0.0'f32,
                                     50.0'f32, 100.0'f32, radii, 10.0'f32, true)
  let insetMid = boxShadowCoverage2(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32,
                                    50.0'f32, 100.0'f32, radii, 10.0'f32, true)
  doAssert insetEdge > 0.15'f32 and insetMid < 0.05'f32,
    "inset shadow wrong: edge=" & $insetEdge & " mid=" & $insetMid

proc testFocusRings() =
  ## AUDIT bug #5: styleFocus applies to buttons/checkboxes/viewports on
  ## keyboard focus (:focus-visible), not only text inputs.
  var btn = simpleNode("b1", nkButton, Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 32.0'f32),
                       plainStyle(PaperCol, InkCol), "OK")
  btn.styleFocus = plainStyle(BlueCol, PaperCol)
  let kbState = UiInputState(focusedId: "b1", focusVisible: true)
  doAssert resolveStyle(btn, kbState).bgColor == BlueCol
  let mouseState = UiInputState(focusedId: "b1", focusVisible: false)
  doAssert resolveStyle(btn, mouseState).bgColor == PaperCol
  var chk = simpleNode("c1", nkCheckbox, Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 24.0'f32),
                       plainStyle(PaperCol, InkCol), "LIC")
  chk.styleFocus = plainStyle(BlueCol, PaperCol)
  doAssert resolveStyle(chk, UiInputState(focusedId: "c1", focusVisible: true)).bgColor == BlueCol
  var vp = simpleNode("v1", nkViewport, Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 80.0'f32),
                      plainStyle(PaperCol, InkCol))
  vp.styleFocus = plainStyle(BlueCol, PaperCol)
  doAssert resolveStyle(vp, UiInputState(focusedId: "v1", focusVisible: true)).bgColor == BlueCol

proc testThemeTokens() =
  ## AUDIT §4.2/§4.3: AA fills, visible accentFg, 3:1 borders, 6px radii.
  for th in [defaultDarkTheme(), defaultLightTheme()]:
    doAssert contrastRatio(th.onAccent, th.accent) >= 4.5'f32
    doAssert contrastRatio(th.onAccent, th.accentHover) >= 4.5'f32
    doAssert contrastRatio(th.onAccent, th.accentActive) >= 4.5'f32
    doAssert contrastRatio(th.onDanger, th.danger) >= 4.5'f32
    doAssert contrastRatio(th.onDanger, th.dangerHover) >= 4.5'f32
    doAssert contrastRatio(th.accentFg, th.bgSurface) >= 4.5'f32
    doAssert contrastRatio(th.border, th.bgSurface) >= 3.0'f32
    doAssert th.radiusMd == 6.0'f32 and th.radiusSm == 4.0'f32
    doAssert th.dangerActive != th.danger and th.accentActive != th.accent
  let (norm, hov, act) = buttonThemeStyles(defaultDarkTheme(), bvPrimary)
  doAssert norm.bgColor != hov.bgColor and hov.bgColor != act.bgColor and
           norm.bgColor != act.bgColor

proc testLetterSpacingAndIconStroke() =
  ## AUDIT §1.5/#4: letterSpacing reaches cmdText; normalized button icon
  ## stroke fractions scale by the icon box (was 0.075px).
  var btn = simpleNode("b1", nkButton, Rect(x: 10.0'f32, y: 10.0'f32, w: 160.0'f32, h: 40.0'f32),
                       plainStyle(PaperCol, InkCol), "Ação")
  btn.styleNormal.letterSpacing = 2.5'f32
  btn.svgPaths = @[VectorPathOp(opKind: voPolyline,
      points: @[0.1'f32, 0.1'f32, 0.9'f32, 0.9'f32], closed: false,
      fillColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
      strokeColor: InkCol, strokeWidth: 0.075'f32)]
  var scr = ScreenIR(schemaVersion: "1.0.0", screenId: "t", refW1: 400.0'f32,
                     refH1: 200.0'f32, backgroundColor: PaperCol, nodes: @[btn])
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](),
                     makeMockTextMeasurer(), cmds)
  var sawText = false
  var sawPath = false
  for c in cmds:
    case c.kind
    of cmdText:
      sawText = true
      doAssert nearF(c.letterSpacing, 2.5'f32)
    of cmdPath:
      sawPath = true
      doAssert nearF(c.strokeWidth, 1.5'f32) ## 0.075 * 20px icon box
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawText and sawPath

proc pxAt(surf: SoftwareSurface; x, y: int32): tuple[r, g, b, a: uint8] =
  let off = (int(y) * int(surf.width) + int(x)) * 4
  result = (surf.rgba[off], surf.rgba[off + 1], surf.rgba[off + 2], surf.rgba[off + 3])

proc testLayersAndRoundedClip() =
  ## AUDIT Tier 1: group opacity (no X-ray double blend) + rounded clip.
  var cmds: seq[DrawCmd] = @[]
  cmds.add(DrawCmd(kind: cmdLayerPush, layerRect: Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 40.0'f32),
                   layerOpacity: 0.5'f32))
  cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 40.0'f32),
                   fillColor: RedCol, borderColor: Color(), borderWidth: 0.0'f32, radius: 0.0'f32))
  cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 20.0'f32, h: 40.0'f32),
                   fillColor: Color(r: 0'u8, g: 200'u8, b: 0'u8, a: 255'u8),
                   borderColor: Color(), borderWidth: 0.0'f32, radius: 0.0'f32))
  cmds.add(DrawCmd(kind: cmdLayerPop))
  let surf = renderToRgba(40'i32, 40'i32, PaperCol, cmds, nil, [])
  let greenPx = pxAt(surf, 10'i32, 20'i32)
  ## Phase 3 linear: 50% group over white -> r/b = encode(0.5)=188, g=230.
  doAssert int(greenPx.g) > 200 and int(greenPx.r) in 180 .. 195 and int(greenPx.b) in 180 .. 195,
    "group opacity wrong at overlap: " & $greenPx.r & "," & $greenPx.g & "," & $greenPx.b
  let redPx = pxAt(surf, 30'i32, 20'i32)
  doAssert int(redPx.r) > 200 and int(redPx.g) in 180 .. 195

  var cmds2: seq[DrawCmd] = @[]
  let rr = CornerRadii(topLeft: 20.0'f32, topRight: 20.0'f32,
                       bottomRight: 20.0'f32, bottomLeft: 20.0'f32)
  cmds2.add(DrawCmd(kind: cmdClipPush,
                    clipRect: Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 40.0'f32),
                    clipRadii: rr, hasClipRadii: true))
  cmds2.add(DrawCmd(kind: cmdRect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 40.0'f32),
                    fillColor: RedCol, borderColor: Color(), borderWidth: 0.0'f32, radius: 0.0'f32))
  cmds2.add(DrawCmd(kind: cmdClipPop))
  let surf2 = renderToRgba(40'i32, 40'i32, Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), cmds2, nil, [])
  doAssert pxAt(surf2, 1'i32, 1'i32).r < 40'u8, "rounded clip corner leaked"
  doAssert pxAt(surf2, 20'i32, 20'i32).r > 200'u8

proc testProgressAndSelectPopup() =
  ## AUDIT §5.1/#10: indeterminate progress moves with animator time;
  ## select popup derives colors from the theme (no emerald), with shadow.
  let meas = makeMockTextMeasurer()
  let sty = plainStyle(PaperCol, InkCol)
  var prog = simpleNode("p1", nkProgress, Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 16.0'f32), sty)
  prog.form = FormControlSpec(progressValue: 0.0'f32, indeterminate: true,
                              accentColor: BlueCol)
  var c0: seq[DrawCmd] = @[]
  var c1: seq[DrawCmd] = @[]
  emitFormWidgetDrawCmds(prog, sty, UiInputState(), 1.0'f32, meas, c0, 0.0'f32)
  emitFormWidgetDrawCmds(prog, sty, UiInputState(), 1.0'f32, meas, c1, 0.7'f32)
  proc fillRectX(cmds: seq[DrawCmd]): float32 =
    result = -999.0'f32
    for c in cmds:
      case c.kind
      of cmdRect:
        if c.rect.w > 0.0'f32 and c.rect.w < 199.0'f32:
          return c.rect.x
      of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
        discard
  doAssert fillRectX(c1) > 90.0'f32, "indeterminate segment should sweep: " & $fillRectX(c1)
  var circ = prog
  circ.rect = Rect(x: 0.0'f32, y: 0.0'f32, w: 40.0'f32, h: 40.0'f32)
  circ.form.circular = true
  var cc0: seq[DrawCmd] = @[]
  var cc1: seq[DrawCmd] = @[]
  emitFormWidgetDrawCmds(circ, sty, UiInputState(), 1.0'f32, meas, cc0, 0.0'f32)
  emitFormWidgetDrawCmds(circ, sty, UiInputState(), 1.0'f32, meas, cc1, 1.0'f32)
  proc firstPathPt(cmds: seq[DrawCmd]): tuple[x, y: float32] =
    ## Last path's first point: the rotating arc emitted after the track.
    for c in cmds:
      case c.kind
      of cmdPath:
        if c.points.len >= 2:
          result = (c.points[0], c.points[1])
      of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
        discard
  let p0 = firstPathPt(cc0); let p1 = firstPathPt(cc1)
  doAssert abs(p0.x - p1.x) + abs(p0.y - p1.y) > 4.0'f32, "circular spinner must rotate"

  var sel = simpleNode("s1", nkSelect, Rect(x: 0.0'f32, y: 0.0'f32, w: 160.0'f32, h: 32.0'f32), sty, "Alpha")
  sel.form = FormControlSpec(options: @["Alpha", "Beta"], selectedIndex: 0'i32,
                             open: true, accentColor: BlueCol)
  var pop: seq[DrawCmd] = @[]
  emitSelectPopupDrawCmds(sel, sty, UiInputState(), 1.0'f32, meas, 900.0'f32, pop)
  doAssert pop.len > 2 and pop[0].kind == cmdShadow
  var sawClip = false
  for c in pop:
    case c.kind
    of cmdRect:
      doAssert c.fillColor != Color(r: 209'u8, g: 250'u8, b: 229'u8, a: 245'u8)
      doAssert c.fillColor != Color(r: 6'u8, g: 78'u8, b: 59'u8, a: 235'u8)
    of cmdClipPush:
      sawClip = c.hasClipRadii
    of cmdText, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawClip

proc findWidgetById(w: Widget; id: string): Widget =
  if w.id == id: return w
  for ch in w.children:
    let hit = findWidgetById(ch, id)
    if hit.id == id: return hit
  result = Widget(visible: false)

proc testCatalogAndLayoutFixes() =
  ## AUDIT #13/§5.2/§7: datePicker cells fit their labels, weekday header,
  ## icon intrinsic sizes are square, baseline alignment aligns baselines.
  let dp = datePicker("dp", 2024, 6, 15, defaultDarkTheme())
  let day15 = findWidgetById(dp, "dp:day:15")
  doAssert day15.id == "dp:day:15"
  doAssert day15.styleNormal.padding.left <= 4.0'f32 and
           day15.styleNormal.padding.right <= 4.0'f32
  doAssert findWidgetById(dp, "dp:wd:Su").id == "dp:wd:Su"
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  doAssert nearF(intrinsicWidth(fallbackIcon("ic1", ikSearch), meas, store), 24.0'f32)
  doAssert nearF(intrinsicHeight(fallbackIcon("ic1", ikSearch), meas, store), 24.0'f32)
  doAssert nearF(intrinsicWidth(fallbackIconButton("ib1", ikSearch, "Search"), meas, store), 48.0'f32)
  doAssert nearF(intrinsicHeight(fallbackIconButton("ib1", ikSearch, "Search"), meas, store), 48.0'f32)

  var small = text(id = "sm", text = "Ag", theme = defaultDarkTheme())
  small.styleNormal.fontSize = 11.0'f32
  small.styleNormal.lineHeight = 13.75'f32
  var big = text(id = "bg", text = "Ag", theme = defaultDarkTheme())
  big.styleNormal.fontSize = 20.0'f32
  big.styleNormal.lineHeight = 25.0'f32
  let metrics: TextMetricsMeasurer = proc (t: string; fs: float32; w: int32; mono = false): TextMetrics =
    TextMetrics(width: meas(t, fs, w, mono), ascent: fs * 0.97'f32, descent: -0.24'f32 * fs,
                capHeight: fs * 0.72'f32)
  let root = row(id = "brow", crossAlign = caaBaseline, children = @[small, big])
  let laid = layoutWidgetTree(root, tight(300.0'f32, 100.0'f32), meas, metrics = metrics)
  doAssert laid.children.len == 2
  let b0 = baselineOf(laid.children[0].widget, laid.children[0].rect.h, store) + laid.children[0].rect.y
  let b1 = baselineOf(laid.children[1].widget, laid.children[1].rect.h, store) + laid.children[1].rect.y
  doAssert abs(b0 - b1) < 1.0'f32, "baselines misaligned: " & $b0 & " vs " & $b1

proc testSvgParser() =
  ## AUDIT Tier 1 §3: pure-Nim SVG parsing to normalized vector ops.
  let (ops, vbw, _) = parseSvgIcon(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M4 4h16v16H4z\" fill=\"#ff0000\"/>" &
    "<circle cx=\"12\" cy=\"12\" r=\"3\" fill=\"none\" stroke=\"#000000\" stroke-width=\"2\"/></svg>")
  doAssert vbw == 24.0'f32
  doAssert ops.len >= 2
  doAssert ops[0].closed and ops[0].fillColor == Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  doAssert ops[0].points.len >= 8
  for op in ops:
    var pi = 0
    while pi + 1 < op.points.len:
      doAssert op.points[pi] >= -0.01'f32 and op.points[pi] <= 1.01'f32
      doAssert op.points[pi + 1] >= -0.01'f32 and op.points[pi + 1] <= 1.01'f32
      pi += 2
  let (curveOps, _, _) = parseSvgIcon(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M2 12C2 6 22 6 22 12\" stroke=\"black\" fill=\"none\"/></svg>")
  doAssert curveOps.len >= 1 and curveOps[0].points.len >= 20
  ## Elliptical arc with packed flags "01": endpoint must land exactly.
  let (arcOps, _, _) = parseSvgIcon(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M4 12 A8 8 0 0116 12\" stroke=\"black\" fill=\"none\"/></svg>")
  doAssert arcOps.len >= 1 and arcOps[0].points.len >= 16
  let nPts = arcOps[0].points.len
  doAssert nearF(arcOps[0].points[nPts - 2], 16.0'f32 / 24.0'f32) and
           nearF(arcOps[0].points[nPts - 1], 12.0'f32 / 24.0'f32)
  doAssert arcOps[0].points[0] == 4.0'f32 / 24.0'f32
  ## Transform attribute: translate shifts the whole path by (6, 0).
  let (trOps, _, _) = parseSvgIcon(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M2 2L6 2\" stroke=\"black\" fill=\"none\" transform=\"translate(6 -2)\"/></svg>")
  doAssert trOps.len >= 1
  doAssert nearF(trOps[0].points[0], 8.0'f32 / 24.0'f32) and
           nearF(trOps[0].points[1], 0.0'f32)
  doAssert nearF(trOps[0].points[2], 12.0'f32 / 24.0'f32)

proc testGridViewport() =
  ## AUDIT §5.2: wkGridView crossCount renders columns (not 1-col list).
  let meas = makeMockTextMeasurer()
  var node = simpleNode("g1", nkViewport, Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 100.0'f32),
                        plainStyle(PaperCol, InkCol))
  node.viewport = ViewportSpec(rowHeight: 30.0'f32, rowPaddingX: 8.0'f32,
                               rowHoverColor: PaperCol, rowSelectedColor: PaperCol,
                               scrollbarThumbColor: InkCol, scrollbarTrackColor: PaperCol,
                               scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32)
  node.list = VirtualListState(itemCount: 6'i32, selectedIndex: NoRow, hoveredIndex: NoRow,
                               crossCount: 3'i32)
  var cmds: seq[DrawCmd] = @[]
  emitViewport(node, node.styleNormal, 1.0'f32, @["a", "b", "c", "d", "e", "f"], meas, cmds)
  var sawSecondCol = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.x > 100.0'f32:
        sawSecondCol = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawSecondCol

proc testReadOnlyAndUndo() =
  ## AUDIT §5.1/§5.2: readOnly blocks edits (not copy); single-line undo/redo.
  let (clipOps, _) = makeMockClipboard("seed")
  var node = simpleNode("in1", nkTextInput, Rect(x: 0.0'f32, y: 0.0'f32, w: 160.0'f32, h: 32.0'f32),
                        plainStyle(PaperCol, InkCol), "abc")
  node.caretRuneIdx = 3'i32
  node.selectionAnchor = 3'i32
  node.readOnly = true
  var nodes: seq[InteractiveNode] = @[node]
  var st = UiInputState(focusedId: "in1", caretVisible: true)
  var evs: seq[UiEvent] = @[]
  processTextInput(nodes, st, TextInputEvent(textInput: "x"), clipOps, 0.016'f32, evs)
  doAssert nodes[0].text == "abc"
  processTextInput(nodes, st, TextInputEvent(keyAction: kaSelectAll), clipOps, 0.016'f32, evs)
  processTextInput(nodes, st, TextInputEvent(keyAction: kaCopy), clipOps, 0.016'f32, evs)
  doAssert clipOps.getText() == "abc"
  nodes[0].readOnly = false
  nodes[0].caretRuneIdx = 3'i32
  nodes[0].selectionAnchor = 3'i32
  processTextInput(nodes, st, TextInputEvent(textInput: "x"), clipOps, 0.016'f32, evs)
  doAssert nodes[0].text == "abcx"
  processTextInput(nodes, st, TextInputEvent(keyAction: kaUndo), clipOps, 0.016'f32, evs)
  doAssert nodes[0].text == "abc", "undo failed: " & nodes[0].text
  processTextInput(nodes, st, TextInputEvent(keyAction: kaRedo), clipOps, 0.016'f32, evs)
  doAssert nodes[0].text == "abcx", "redo failed: " & nodes[0].text

proc testAnimatorIdKeyingAndOpacity() =
  ## AUDIT §6.1: tracks survive tree-size changes (id-keyed); ancestor
  ## opacity cascades even without an animator (widget-only apps).
  let trans = @[TransitionSpec(property: tpAll, durationSec: 0.16'f32, delaySec: 0.0'f32,
                                timing: BezierEaseOut)]
  var n1 = simpleNode("a1", nkButton, Rect(x: 0.0'f32, y: 0.0'f32, w: 80.0'f32, h: 30.0'f32),
                      plainStyle(PaperCol, InkCol), "A")
  n1.transitions = trans
  var n2 = simpleNode("b1", nkButton, Rect(x: 0.0'f32, y: 40.0'f32, w: 80.0'f32, h: 30.0'f32),
                      plainStyle(PaperCol, InkCol), "B")
  n2.transitions = trans
  var scr = ScreenIR(schemaVersion: "1.0.0", screenId: "t", refW1: 200.0'f32,
                     refH1: 200.0'f32, backgroundColor: PaperCol, nodes: @[n1, n2])
  var anim = initAnimator(scr)
  stepAnimations(anim, scr, UiInputState(), @[], 0.016'f32)
  doAssert anim.elapsed > 0.0'f32
  scr.nodes.delete(0)
  stepAnimations(anim, scr, UiInputState(), @[], 0.016'f32)
  doAssert findMotionTrackIdx(anim, "b1") >= 0
  doAssert anim.elapsed > 0.03'f32

  var parent = simpleNode("p1", nkPanel, Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 100.0'f32),
                          plainStyle(PaperCol, InkCol))
  parent.styleNormal.opacity = 0.5'f32
  var child = simpleNode("c1", nkButton, Rect(x: 10.0'f32, y: 10.0'f32, w: 100.0'f32, h: 30.0'f32),
                         plainStyle(PaperCol, InkCol), "Kid")
  child.parentId = "p1"
  var scr2 = ScreenIR(schemaVersion: "1.0.0", screenId: "t", refW1: 200.0'f32,
                      refH1: 200.0'f32, backgroundColor: PaperCol, nodes: @[parent, child])
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr2, UiInputState(), initTable[string, seq[string]](),
                     makeMockTextMeasurer(), cmds)
  var sawKid = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "Kid":
        sawKid = true
        doAssert int(c.color.a) < 200, "ancestor opacity not cascaded: " & $int(c.color.a)
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawKid

proc testPlatformResourceHardening() =
  when defined(linux) or defined(bsd):
    ## X11 cursor mapping/cache helper and bounded clipboard poll slice.
    doAssert x11CursorGlyph(ckDefault) == 0'u32
    doAssert x11CursorGlyph(ckPointer) == 0'u32 and x11CursorGlyph(ckText) == 0'u32
    doAssert x11CursorGlyph(ckResizeEW) == 108'u32
    doAssert x11CursorGlyph(ckResizeNS) == 116'u32
    doAssert x11CursorGlyph(ckResizeNWSE) == 134'u32
    doAssert x11CursorGlyph(ckResizeNESW) == 136'u32
    doAssert x11CursorGlyph(ckGrab) == 52'u32 and x11CursorGlyph(ckMove) == 52'u32
    doAssert x11CursorGlyph(ckNotAllowed) == 92'u32
    doAssert x11CursorGlyph(ckWait) == 150'u32 and x11CursorGlyph(ckCrosshair) == 34'u32
    doAssert x11CursorFor(nil, ckDefault) == 0'u64
    doAssert x11ClipboardWaitMs(0.0) == 0'i32
    doAssert x11ClipboardWaitMs(-1.0) == 0'i32
    doAssert x11ClipboardWaitMs(0.001) == 1'i32
    doAssert x11ClipboardWaitMs(0.5) == 20'i32
  when not defined(windows) and not defined(macosx):
    var app = OsAppearance(darkMode: false, accentColor: Color(), hasAccent: false,
                           fontScale: 1.0'f32, fontFamily: "", reducedMotion: false,
                           highContrast: false)
    var darkKnown = false
    applyGsInterfaceOutput(app,
      "org.gnome.desktop.interface color-scheme 'prefer-dark'\n" &
      "org.gnome.desktop.interface gtk-theme 'Yaru'\n" &
      "org.gnome.desktop.interface text-scaling-factor 1.25\n" &
      "org.gnome.desktop.interface enable-animations false\n" &
      "org.gnome.desktop.interface font-name 'Noto Sans 12'\n", darkKnown)
    doAssert darkKnown and app.darkMode and app.reducedMotion
    doAssert app.fontScale == 1.25'f32 and app.fontFamily == "Noto Sans"
    var app2 = OsAppearance(darkMode: true, accentColor: Color(), hasAccent: false,
                            fontScale: 1.0'f32, fontFamily: "", reducedMotion: false,
                            highContrast: false)
    var darkKnown2 = false
    applyGsInterfaceOutput(app2,
      "org.gnome.desktop.interface color-scheme 'default'\n" &
      "org.gnome.desktop.interface gtk-theme 'Adwaita-dark'\n", darkKnown2)
    doAssert darkKnown2 and not app2.darkMode
    ## runCmdCapture drains large stdout (no pipe-full deadlock), bounds
    ## timeouts, and closes its Process handle.
    let big = runCmdCapture("sh", @["-c", "head -c 200000 /dev/zero"], 2000)
    doAssert big.len == 200000, "expected drained 200000 bytes, got " & $big.len
    let t0 = epochTime()
    let timed = runCmdCapture("sleep", @["5"], 150)
    doAssert timed.len == 0 and epochTime() - t0 < 1.5
    clearOsAppearanceCache()
    let a1 = queryOsAppearance()
    let a2 = queryOsAppearance()
    doAssert a1.darkMode == a2.darkMode and a1.fontFamily == a2.fontFamily
    doAssert a1.fontScale == a2.fontScale and a1.reducedMotion == a2.reducedMotion

proc runAuditFixTests*() =
  testShadowIntegral()
  testFocusRings()
  testThemeTokens()
  testLetterSpacingAndIconStroke()
  testLayersAndRoundedClip()
  testProgressAndSelectPopup()
  testCatalogAndLayoutFixes()
  testSvgParser()
  testGridViewport()
  testReadOnlyAndUndo()
  testAnimatorIdKeyingAndOpacity()
  testPlatformResourceHardening()
  echo "test_audit_fixes.nim passed (shadow integral/inset, focus-visible, theme AA, letterSpacing/icon stroke, layers/rounded clip, progress/select, catalog/layout/baseline, SVG parser, grid viewport, readOnly/undo, animator id-keying/opacity)."

when isMainModule:
  runAuditFixTests()
