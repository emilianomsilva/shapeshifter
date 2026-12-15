## Button icon slot tests: a widget-supplied vector icon renders in a
## leading icon box on buttons (centered when icon-only, left-inset with a
## label), while buttons without an icon keep byte-identical draw commands
## and other node kinds keep full-rect path scaling.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, nodes, style]
import core/[draw_builder, draw_primitives]
import widgets/widgets
import ./mocks/mock_backends

const
  Ink = Color(r: 16'u8, g: 16'u8, b: 16'u8, a: 255'u8)
  Bg = Color(r: 240'u8, g: 244'u8, b: 248'u8, a: 255'u8)
  Border = Color(r: 90'u8, g: 100'u8, b: 110'u8, a: 255'u8)
  IconFill = Color(r: 200'u8, g: 40'u8, b: 40'u8, a: 255'u8)
  IconStroke = Color(r: 30'u8, g: 30'u8, b: 30'u8, a: 255'u8)

proc sampleIcon(): seq[VectorPathOp] =
  @[VectorPathOp(
    points: @[0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, 0.0'f32, 1.0'f32],
    closed: true, fillColor: IconFill, strokeColor: IconStroke, strokeWidth: 1.5'f32)]

proc makeButtonNode(kind: NodeKind; text: string; icon: seq[VectorPathOp];
                    align: TextAlign): InteractiveNode =
  result = InteractiveNode(
    id: "btnIcon", kind: kind, visible: true, baseVisible: true,
    rect: Rect(x: 10.0'f32, y: 20.0'f32, w: 160.0'f32, h: 40.0'f32),
    baseRect: Rect(x: 10.0'f32, y: 20.0'f32, w: 160.0'f32, h: 40.0'f32),
    styleNormal: VisualStyle(
      bgColor: Bg, borderColor: Border, textColor: Ink,
      borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: 14.0'f32,
      lineHeight: 18.0'f32, fontWeight: 500'i32, opacity: 1.0'f32,
      padding: EdgeInsets(top: 7.0'f32, right: 12.0'f32, bottom: 7.0'f32, left: 12.0'f32),
      textAlign: align),
    text: text, overflowPolicy: opEllipsis, minFontSize: 10.0'f32, textVAlign: tvCenter)
  result.svgPaths = icon

proc emitNode(node: InteractiveNode): seq[DrawCmd] =
  var scr = ScreenIR(refW1: 400.0'f32, refH1: 200.0'f32, backgroundColor: Bg, nodes: @[node])
  var input = UiInputState()
  result = @[]
  buildFrameDrawCmds(scr, input, initTable[string, seq[string]](), makeMockTextMeasurer(), result)

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32

proc pathCmds(cmds: openArray[DrawCmd]): seq[DrawCmd] =
  result = @[]
  for c in cmds:
    case c.kind
    of cmdPath: result.add(c)
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: discard

proc textCmds(cmds: openArray[DrawCmd]): seq[DrawCmd] =
  result = @[]
  for c in cmds:
    case c.kind
    of cmdText: result.add(c)
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard

proc textXOf(cmd: DrawCmd): float32 =
  case cmd.kind
  of cmdText: result = cmd.x
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    result = 0.0'f32

proc textOf(cmd: DrawCmd): string =
  case cmd.kind
  of cmdText: result = cmd.text
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    result = ""

proc firstPathIdx(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdPath:
      if result < 0: result = i
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: discard

proc firstTextIdx(cmds: openArray[DrawCmd]): int =
  result = -1
  for i, c in cmds:
    case c.kind
    of cmdText:
      if result < 0: result = i
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard

proc pathBounds(cmd: DrawCmd): tuple[minX, minY, maxX, maxY: float32] =
  result = (0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32)
  case cmd.kind
  of cmdPath:
    result = (cmd.points[0], cmd.points[1], cmd.points[0], cmd.points[1])
    var pi = 0
    while pi + 1 < cmd.points.len:
      result.minX = min(result.minX, cmd.points[pi])
      result.maxX = max(result.maxX, cmd.points[pi])
      result.minY = min(result.minY, cmd.points[pi + 1])
      result.maxY = max(result.maxY, cmd.points[pi + 1])
      pi += 2
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: discard

proc cmdsEqual(a, b: DrawCmd): bool =
  ## Field-by-field comparison (variant objects have no generated ==).
  result = false
  if a.blend != b.blend:
    return
  case a.kind
  of cmdRect:
    case b.kind
    of cmdRect:
      result = a.rect == b.rect and a.fillColor == b.fillColor and
        a.borderColor == b.borderColor and a.borderWidth == b.borderWidth and
        a.radius == b.radius and a.radii == b.radii and a.hasRadii == b.hasRadii and
        a.edgeWidths == b.edgeWidths and a.edgeColors == b.edgeColors and
        a.hasEdgeBorders == b.hasEdgeBorders
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  of cmdText:
    case b.kind
    of cmdText:
      result = a.x == b.x and a.y == b.y and a.lineHeight == b.lineHeight and
        a.text == b.text and a.fontSize == b.fontSize and
        a.fontWeight == b.fontWeight and a.color == b.color and
        a.italic == b.italic and a.monospace == b.monospace and
        a.letterSpacing == b.letterSpacing
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  of cmdPath:
    case b.kind
    of cmdPath:
      result = a.points == b.points and a.closed == b.closed and
        a.pathFillColor == b.pathFillColor and a.strokeColor == b.strokeColor and
        a.strokeWidth == b.strokeWidth
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop: discard
  of cmdClipPush:
    case b.kind
    of cmdClipPush: result = a.clipRect == b.clipRect
    of cmdRect, cmdText, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop: discard
  of cmdClipPop:
    result = b.kind == cmdClipPop
  of cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
    result = b.kind == a.kind

proc testNoIconUnchanged() =
  ## (a) A button with no icon emits exactly the pre-icon command sequence:
  ## one box rect followed by the label text at the content origin.
  let node = makeButtonNode(nkButton, "Ação", @[], taLeft)
  let cmds = emitNode(node)
  let expected: seq[DrawCmd] = @[
    DrawCmd(kind: cmdRect, rect: node.rect, fillColor: Bg, borderColor: Border,
      borderWidth: 1.0'f32, radius: 6.0'f32,
      radii: CornerRadii(topLeft: 6.0'f32, topRight: 6.0'f32,
                         bottomRight: 6.0'f32, bottomLeft: 6.0'f32),
      edgeWidths: EdgeInsets(top: 1.0'f32, right: 1.0'f32, bottom: 1.0'f32, left: 1.0'f32),
      edgeColors: EdgeColors(top: Border, right: Border, bottom: Border, left: Border)),
    DrawCmd(kind: cmdText, x: 22.0'f32, y: 31.0'f32, lineHeight: 18.0'f32,
      text: "Ação", fontSize: 14.0'f32, fontWeight: 500'i32, color: Ink)]
  doAssert cmds.len == expected.len, "cmd count " & $cmds.len & " != " & $expected.len
  for i in 0 ..< cmds.len:
    doAssert cmdsEqual(cmds[i], expected[i]), "cmd " & $i & " differs"
  doAssert pathCmds(cmds).len == 0

proc testIconOnlyCentered() =
  ## (b) Icon-only: paths land in the centered square icon box
  ## (min(40 * 0.62, 20) = 20 at (80, 30) inside the 160x40 rect at (10, 20)).
  let node = makeButtonNode(nkButton, "", sampleIcon(), taLeft)
  let cmds = emitNode(node)
  let paths = pathCmds(cmds)
  doAssert paths.len == 1 and textCmds(cmds).len == 0
  let b = pathBounds(paths[0])
  doAssert near(b.minX, 80.0'f32) and near(b.maxX, 100.0'f32) and
    near(b.minY, 30.0'f32) and near(b.maxY, 50.0'f32),
    "bounds " & $b.minX & "," & $b.minY & " .. " & $b.maxX & "," & $b.maxY
  ## A panel with paths keeps the full-rect scaling (button-only suppression).
  let panelCmds = emitNode(makeButtonNode(nkPanel, "", sampleIcon(), taLeft))
  let panelBounds = pathBounds(pathCmds(panelCmds)[0])
  doAssert near(panelBounds.minX, 10.0'f32) and near(panelBounds.maxX, 170.0'f32) and
    near(panelBounds.minY, 20.0'f32) and near(panelBounds.maxY, 60.0'f32)

proc testIconWithLabel() =
  ## (c) Icon+label: icon box at the left padding inset, emitted before the
  ## label; the label shifts right by box + gap for start/center alignment
  ## and stays put for end alignment.
  let iconBox = 20.0'f32
  for align in [taLeft, taCenter, taRight]:
    let plain = emitNode(makeButtonNode(nkButton, "Ação", @[], align))
    let withIcon = emitNode(makeButtonNode(nkButton, "Ação", sampleIcon(), align))
    let paths = pathCmds(withIcon)
    doAssert paths.len == 1, "align " & $align
    let b = pathBounds(paths[0])
    ## AUDIT #12: taLeft/taRight anchor the icon at the left padding inset;
    ## taCenter centers the whole [icon+gap+label] unit (icon moves left of
    ## the padding inset by half the unit width).
    let plainTexts0 = textCmds(plain)
    doAssert plainTexts0.len == 1
    let wantIconX = if align == taCenter:
                      textXOf(plainTexts0[0]) - (iconBox + 6.0'f32) * 0.5'f32
                    else: 22.0'f32
    doAssert near(b.minX, wantIconX) and near(b.maxX, wantIconX + iconBox) and
      near(b.minY, 30.0'f32) and near(b.maxY, 50.0'f32), "align " & $align
    doAssert firstPathIdx(withIcon) >= 0 and firstPathIdx(withIcon) < firstTextIdx(withIcon)
    let plainTexts = plainTexts0
    let iconTexts = textCmds(withIcon)
    doAssert plainTexts.len == 1 and iconTexts.len == 1 and textOf(iconTexts[0]) == "Ação"
    let wantShift = case align
                    of taLeft: iconBox + 6.0'f32
                    of taCenter: (iconBox + 6.0'f32) * 0.5'f32
                    of taRight: 0.0'f32
    doAssert near(textXOf(iconTexts[0]) - textXOf(plainTexts[0]), wantShift),
      "align " & $align & " shift " & $(textXOf(iconTexts[0]) - textXOf(plainTexts[0])) &
      " != " & $wantShift

proc nodeIndexById(nodes: openArray[InteractiveNode]; id: string): int =
  result = -1
  for i, n in nodes:
    if n.id == id:
      result = i
      break

proc testReconcilerCarriesIcon() =
  ## (d) Catalog button stores the icon; the reconciler copies it onto the
  ## emitted button node. The default button carries no icon.
  let plain = button(id = "plainBtn", text = "Ação")
  doAssert plain.kind == wkButton and plain.iconPaths.len == 0
  let widget = button(id = "btnIcon", text = "Ação", icon = sampleIcon())
  doAssert widget.iconPaths.len == 1 and widget.iconPaths[0].points.len == 8 and
    widget.iconPaths[0].closed and widget.iconPaths[0].fillColor == IconFill
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(widget, 400.0'f32, 200.0'f32, retained, nodes, input, evs,
                     makeMockTextMeasurer())
  let idx = nodeIndexById(nodes, "btnIcon")
  doAssert idx >= 0 and nodes[idx].kind == nkButton
  doAssert nodes[idx].svgPaths.len == 1 and
    nodes[idx].svgPaths[0].points == sampleIcon()[0].points and
    nodes[idx].svgPaths[0].strokeColor == IconStroke and
    nodes[idx].svgPaths[0].strokeWidth == 1.5'f32

proc layoutPair(withIcon: bool): Table[string, Rect] =
  let icon = if withIcon: sampleIcon() else: @[]
  let root = row(id = "iconRow", gap = 10.0'f32, children = @[
    button(id = "firstBtn", text = "Ação", icon = icon),
    button(id = "secondBtn", text = "Next")])
  var rects = initTable[string, Rect]()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 600.0'f32, 100.0'f32, retained, nodes, input, evs,
                     makeMockTextMeasurer(), layoutRects = addr rects)
  result = rects

proc testFlexIntrinsicGrows() =
  ## (e) A row holding an icon+text button followed by a plain button: adding
  ## the icon grows the first button (and shifts the second) by icon box + gap,
  ## where the box derives from the button's laid-out height.
  let plain = layoutPair(false)
  let withIcon = layoutPair(true)
  let iconBox = min(withIcon["firstBtn"].h * 0.62'f32, 20.0'f32)
  let extra = iconBox + 6.0'f32
  doAssert near(withIcon["firstBtn"].w - plain["firstBtn"].w, extra),
    "first width grew by " & $(withIcon["firstBtn"].w - plain["firstBtn"].w) &
    " != " & $extra
  doAssert near(withIcon["secondBtn"].x - plain["secondBtn"].x, extra),
    "second x shifted by " & $(withIcon["secondBtn"].x - plain["secondBtn"].x) &
    " != " & $extra

proc transformedRef(op: VectorPathOp; ox, oy, sx, sy: float32): seq[float32] =
  let flat = flattenVectorOp(int32(op.opKind), op.points, op.closed)
  var pi = 0
  while pi + 1 < flat.len:
    result.add(ox + flat[pi] * sx)
    result.add(oy + flat[pi + 1] * sy)
    pi += 2

proc pathPointsOf(c: DrawCmd): seq[float32] =
  case c.kind
  of cmdPath: result = c.points
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    result = @[]

proc testCurvedPathFlattenAndGradientReuse() =
  let ops = @[
    VectorPathOp(opKind: voQuad, points: @[0.0'f32, 0.0'f32, 0.5'f32, 0.9'f32, 1.0'f32, 0.0'f32],
                 closed: false, fillColor: IconFill, strokeColor: IconStroke, strokeWidth: 1.5'f32),
    VectorPathOp(opKind: voCubic, points: @[0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32, 0.0'f32],
                 closed: true, fillColor: IconFill, strokeColor: IconStroke, strokeWidth: 1.5'f32),
    VectorPathOp(opKind: voArc, points: @[0.5'f32, 0.5'f32, 0.4'f32, 0.3'f32, 0.0'f32, 360.0'f32],
                 closed: false, fillColor: IconFill, strokeColor: IconStroke, strokeWidth: 1.5'f32),
    VectorPathOp(opKind: voPolyline, points: @[0.0'f32, 1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32, 0.0'f32],
                 closed: false, fillColor: IconFill, strokeColor: IconStroke, strokeWidth: 1.5'f32)]
  let node = makeButtonNode(nkButton, "", ops, taLeft)
  let paths = pathCmds(emitNode(node))
  doAssert paths.len == ops.len
  let box = min(max(0.0'f32, node.rect.h * 0.62'f32), 20.0'f32)
  let ix = node.rect.x + max(0.0'f32, (node.rect.w - box) * 0.5'f32)
  let iy = node.rect.y + max(0.0'f32, (node.rect.h - box) * 0.5'f32)
  for i, op in ops:
    doAssert pathPointsOf(paths[i]) == transformedRef(op, ix, iy, box, box), "curve " & $i
  let panel = makeButtonNode(nkPanel, "", @[ops[1]], taLeft)
  let pPaths = pathCmds(emitNode(panel))
  doAssert pPaths.len == 1 and
    pathPointsOf(pPaths[0]) == transformedRef(ops[1], panel.rect.x, panel.rect.y,
                                              panel.rect.w, panel.rect.h)
  ## Opaque gradients keep the source stops; translucent ones scale alpha.
  var gradNode = makeButtonNode(nkPanel, "", @[], taLeft)
  gradNode.styleNormal.gradient = GradientSpec(kind: gkLinear, angleDeg: 45.0'f32,
    stops: @[GradientStop(offset: 0.0'f32, color: IconFill),
             GradientStop(offset: 1.0'f32, color: IconStroke)])
  var grad: GradientSpec
  var sawGrad = false
  for c in emitNode(gradNode):
    case c.kind
    of cmdGradient:
      sawGrad = true; grad = c.gradient
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop: discard
  doAssert sawGrad and grad.stops.len == 2 and grad.stops[0].color == IconFill and
           grad.stops[1].color == IconStroke
  gradNode.styleNormal.opacity = 0.5'f32
  sawGrad = false
  for c in emitNode(gradNode):
    case c.kind
    of cmdGradient:
      sawGrad = true; grad = c.gradient
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop: discard
  doAssert sawGrad and grad.stops[0].color == scaleAlpha(IconFill, 0.5'f32) and
           grad.stops[1].color == scaleAlpha(IconStroke, 0.5'f32)

proc runButtonIconTests*() =
  testNoIconUnchanged()
  testIconOnlyCentered()
  testIconWithLabel()
  testReconcilerCarriesIcon()
  testFlexIntrinsicGrows()
  testCurvedPathFlattenAndGradientReuse()
  echo "test_button_icons.nim passed (no-icon golden shape, icon box geometry, label shift, reconciler carry, flex intrinsic)."

when isMainModule:
  runButtonIconTests()
