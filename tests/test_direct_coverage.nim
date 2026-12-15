## Direct behavioral coverage for core modules previously exercised only
## transitively (part A: breakpoint/easing/grid/icon/IR loaders).
## Headless, deterministic, mock measurer (tests/mocks).

import std/math
import contracts/[animation_types, draw_cmd, geometry, layout_types, nodes, style]
import core/[breakpoint_solver, easing, grid_solver, icon_draw, icon_vec_a, icon_vec_b]
import ./direct_coverage_helpers

proc testBreakpointSolver() =
  doAssert matchesBreakpoint(BreakpointOverride(), 100.0'f32, 100.0'f32)
  doAssert matchesBreakpoint(BreakpointOverride(minWidth: 600.0'f32, maxWidth: 800.0'f32,
    minHeight: 100.0'f32, maxHeight: 200.0'f32), 800.0'f32, 200.0'f32)
  doAssert not matchesBreakpoint(BreakpointOverride(minWidth: 600.0'f32), 599.0'f32, 500.0'f32)
  doAssert not matchesBreakpoint(BreakpointOverride(maxWidth: 800.0'f32), 801.0'f32, 500.0'f32)
  doAssert not matchesBreakpoint(BreakpointOverride(minHeight: 400.0'f32), 500.0'f32, 399.0'f32)
  doAssert not matchesBreakpoint(BreakpointOverride(maxHeight: 400.0'f32), 500.0'f32, 401.0'f32)
  let bp1 = BreakpointOverride(minWidth: 700.0'f32, hasVisible: true, visible: false,
    hasFlexDir: true, flexDirection: fdColumn, hasRowGap: true, rowGap: 12.0'f32)
  let bp2 = BreakpointOverride(minWidth: 1100.0'f32, hasFlexWrap: true, flexWrap: fwWrap,
    hasColumnGap: true, columnGap: 7.0'f32, hasBasis: true, basis: 40.0'f32,
    hasGrow: true, grow: 2.0'f32, hasGridCols: true,
    gridCols: @[GridTrack(kind: gtkFr, value: 2.0'f32)])
  var screen = ScreenIR(screenId: "s", nodes: @[InteractiveNode(id: "n", visible: true,
    baseVisible: true, layout: ContainerLayout(flexDirection: fdRowReverse),
    baseLayout: ContainerLayout(mode: lmFlex, flexDirection: fdRow),
    flexItem: FlexItemSpec(grow: 9.0'f32), baseFlexItem: FlexItemSpec(grow: 1.0'f32),
    breakpoints: @[bp1, bp2])])
  applyBreakpoints(screen, 500.0'f32, 400.0'f32)
  var n = screen.nodes[0]
  doAssert n.visible and n.layout.flexDirection == fdRow and near(n.flexItem.grow, 1.0'f32)
  applyBreakpoints(screen, 800.0'f32, 400.0'f32)
  n = screen.nodes[0]
  doAssert not n.visible and n.baseVisible and n.bpHidNode
  doAssert n.layout.flexDirection == fdColumn and near(n.layout.rowGap, 12.0'f32)
  applyBreakpoints(screen, 1200.0'f32, 400.0'f32)
  n = screen.nodes[0]
  doAssert not n.visible and n.layout.flexWrap == fwWrap and near(n.layout.columnGap, 7.0'f32)
  doAssert near(n.flexItem.basis, 40.0'f32) and near(n.flexItem.grow, 2.0'f32) and
           n.layout.gridCols.len == 1
  applyBreakpoints(screen, 500.0'f32, 400.0'f32)
  n = screen.nodes[0]
  doAssert n.visible and not n.bpHidNode and n.layout.flexDirection == fdRow

proc testEasingAndKeyframes() =
  doAssert solveCubicBezier(BezierLinear, 0.25'f32) == 0.25'f32
  doAssert solveCubicBezier(BezierEase, 0.0'f32) == 0.0'f32
  doAssert solveCubicBezier(BezierEase, 1.0'f32) == 1.0'f32
  let eMid = solveCubicBezier(BezierEase, 0.5'f32)
  doAssert eMid > 0.5'f32 and eMid < 1.0'f32
  doAssert abs(solveCubicBezier(BezierEaseInOut, 0.5'f32) - 0.5'f32) < 0.01'f32
  let c = lerpColor(Black, White, 0.5'f32)
  doAssert abs(int(c.r) - 128) <= 1 and abs(int(c.a) - 255) <= 1
  let comp = composeTransform(
    Transform2D(translateX: 10.0'f32, scaleX: 2.0'f32, scaleY: 2.0'f32),
    Transform2D(translateX: 1.0'f32, translateY: 1.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32))
  doAssert near(comp.translateX, 12.0'f32) and near(comp.translateY, 2.0'f32) and
           near(comp.scaleX, 2.0'f32)
  let rot = Transform2D(scaleX: 1.0'f32, scaleY: 1.0'f32, rotationRad: PI.float32 * 0.5'f32)
  let rr = applyTransformToRect(Rect(x: 0.0'f32, y: 0.0'f32, w: 20.0'f32, h: 10.0'f32), rot)
  doAssert near(rr.w, 10.0'f32) and near(rr.h, 20.0'f32)
  var st = VisualStyle(fontSize: 10.0'f32, lineHeight: 12.0'f32, radius: 2.0'f32,
    borderWidth: 1.0'f32, padding: EdgeInsets(top: 1.0'f32, right: 2.0'f32,
    bottom: 3.0'f32, left: 4.0'f32))
  let scaled = scaleStyleByTransform(st, Transform2D(scaleX: 2.0'f32, scaleY: 2.0'f32))
  doAssert near(scaled.fontSize, 20.0'f32) and near(scaled.padding.left, 8.0'f32) and
           near(scaled.radius, 4.0'f32)
  doAssert not isReversed(adNormal, 0) and isReversed(adReverse, 3)
  doAssert not isReversed(adAlternate, 0) and isReversed(adAlternate, 1)
  doAssert isReversed(adAlternateReverse, 0) and not isReversed(adAlternateReverse, 1)
  let def = KeyframeDef(name: "fade", stops: @[
    KeyframeStop(offset: 0.0'f32, hasBgColor: true, bgColor: Black, hasOpacity: true,
                 opacity: 0.0'f32, hasTransform: true,
                 transform: IdentityTransform),
    KeyframeStop(offset: 1.0'f32, hasBgColor: true, bgColor: White, hasOpacity: true,
                 opacity: 1.0'f32, hasTransform: true,
                 transform: Transform2D(translateX: 20.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32))])
  let spec = AnimationSpec(name: "fade", durationSec: 2.0'f32, iterationCount: 1.0'f32,
    direction: adNormal, fillMode: afBoth, timing: BezierLinear)
  var ks = VisualStyle()
  var kt = IdentityTransform
  var hasT = false
  sampleKeyframes(def, spec, 1.0'f32, ks, kt, hasT)
  doAssert near(ks.opacity, 0.5'f32) and near(kt.translateX, 10.0'f32) and hasT
  doAssert abs(int(ks.bgColor.r) - 128) <= 1
  var endSpec = spec
  endSpec.delaySec = 1.0'f32
  endSpec.durationSec = 1.0'f32
  endSpec.fillMode = afForwards
  var ks2 = VisualStyle()
  var kt2 = IdentityTransform
  var hasT2 = false
  sampleKeyframes(def, endSpec, 5.0'f32, ks2, kt2, hasT2)
  doAssert near(ks2.opacity, 1.0'f32)
  endSpec.fillMode = afNone
  ks2.opacity = 0.25'f32
  sampleKeyframes(def, endSpec, 5.0'f32, ks2, kt2, hasT2)
  doAssert near(ks2.opacity, 0.25'f32)
  var revSpec = spec
  revSpec.direction = adReverse
  var ks3 = VisualStyle()
  sampleKeyframes(def, revSpec, 0.0'f32, ks3, kt2, hasT2)
  doAssert near(ks3.opacity, 1.0'f32)

proc testGridSolver() =
  doAssert resolveTrackSizes([], 120.0'f32, 10.0'f32, 40.0'f32) == @[120.0'f32]
  doAssert resolveTrackSizes([], -5.0'f32, 0.0'f32, 40.0'f32) == @[0.0'f32]
  let tracks = @[
    GridTrack(kind: gtkPx, value: 50.0'f32),
    GridTrack(kind: gtkPercent, value: 25.0'f32),
    GridTrack(kind: gtkAuto, value: 0.0'f32),
    GridTrack(kind: gtkFr, value: 1.0'f32),
    GridTrack(kind: gtkFr, value: 3.0'f32)]
  let sz = resolveTrackSizes(tracks, 400.0'f32, 10.0'f32, 30.0'f32)
  doAssert sz.len == 5 and near(sz[0], 50.0'f32) and near(sz[1], 90.0'f32) and
           near(sz[2], 30.0'f32) and near(sz[3], 47.5'f32) and near(sz[4], 142.5'f32)
  var nodes = @[
    InteractiveNode(id: "grid", kind: nkPanel, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 210.0'f32, h: 100.0'f32),
      styleNormal: VisualStyle(padding: EdgeInsets(top: 5.0'f32, right: 5.0'f32, bottom: 5.0'f32, left: 5.0'f32)),
      layout: ContainerLayout(mode: lmGrid, alignItems: aiStretch, rowGap: 5.0'f32,
        columnGap: 10.0'f32, gridCols: @[GridTrack(kind: gtkFr, value: 1.0'f32),
        GridTrack(kind: gtkFr, value: 1.0'f32)],
        gridRows: @[GridTrack(kind: gtkPx, value: 30.0'f32),
        GridTrack(kind: gtkFr, value: 1.0'f32)])),
    InteractiveNode(id: "a", visible: true, flexItem: FlexItemSpec(colSpan: 2)),
    InteractiveNode(id: "b", visible: true, flexItem: FlexItemSpec(colSpan: 1)),
    InteractiveNode(id: "c", visible: false, flexItem: FlexItemSpec(colSpan: 1)),
    InteractiveNode(id: "d", visible: true, flexItem: FlexItemSpec(colSpan: 1))]
  solveGridContainer(nodes, 0, [1, 2, 3, 4])
  doAssert near(nodes[1].rect.x, 5.0'f32) and near(nodes[1].rect.y, 5.0'f32) and
           near(nodes[1].rect.w, 200.0'f32) and near(nodes[1].rect.h, 30.0'f32)
  doAssert near(nodes[2].rect.x, 5.0'f32) and near(nodes[2].rect.y, 40.0'f32) and
           near(nodes[2].rect.w, 95.0'f32) and near(nodes[2].rect.h, 55.0'f32)
  doAssert near(nodes[4].rect.x, 110.0'f32) and nodes[3].rect == Rect()
  doAssert nodes[0].rect.h == 100.0'f32

proc testIconDrawAndVectors() =
  let red = Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let style = VisualStyle(textColor: red, opacity: 1.0'f32)
  let vecSpec = IconSpec(kind: ikSearch, source: iksVector, paths: iconPathsA(ikSearch),
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, useCurrentColor: true, mirrorRtl: true)
  var node = InteractiveNode(id: "ic", kind: nkIcon, visible: true, styleNormal: style,
    rect: Rect(x: 10.0'f32, y: 20.0'f32, w: 48.0'f32, h: 24.0'f32), icon: vecSpec)
  var cmds: seq[DrawCmd] = @[]
  emitIconDrawCmds(node, style, 0.5'f32, true, cmds)
  doAssert cmds.len == 2 and cmds[0].kind == cmdPath
  let pi0 = pathInfo(cmds[0])
  doAssert pi0.stroke.r == 255'u8 and pi0.stroke.g == 0'u8
  doAssert pi0.stroke.a in 126'u8 .. 129'u8
  doAssert near(pi0.strokeWidth, 1.8'f32)
  doAssert near(pi0.points[0], 29.5'f32) and near(pi0.points[1], 30.0'f32)
  node.icon = IconSpec(kind: ikSearch, source: iksGlyph, codepoint: int32(ord('A')), fontRole: 1)
  cmds.setLen(0)
  emitIconDrawCmds(node, style, 1.0'f32, false, cmds)
  doAssert cmds.len == 1 and cmds[0].kind == cmdText
  let ti0 = textInfo(cmds[0])
  doAssert ti0.text == "A" and ti0.fontRole == 1 and near(ti0.fontSize, 20.4'f32)
  node.icon = IconSpec(kind: ikSearch, source: iksImage, imageId: "logo", mirrorRtl: true)
  cmds.setLen(0)
  emitIconDrawCmds(node, style, 0.5'f32, true, cmds)
  doAssert cmds.len == 1 and cmds[0].kind == cmdImage
  let im0 = imageInfo(cmds[0])
  doAssert im0.srcRect.x == 1.0'f32 and im0.srcRect.w == -1.0'f32 and
           im0.tint.a in 126'u8 .. 129'u8
  node.icon = IconSpec(kind: ikNone)
  cmds.setLen(0)
  emitIconDrawCmds(node, style, 1.0'f32, false, cmds)
  doAssert cmds.len == 0
  node.icon = vecSpec
  node.rect.w = 0.0'f32
  emitIconDrawCmds(node, style, 1.0'f32, false, cmds)
  doAssert cmds.len == 0
  node.rect.w = 48.0'f32
  node.icon = IconSpec(kind: ikSearch, source: iksGlyph, codepoint: 0)
  emitIconDrawCmds(node, style, 1.0'f32, false, cmds)
  doAssert cmds.len == 0

  let line = iconLine(0.0'f32, 0.0'f32, 24.0'f32, 24.0'f32)
  doAssert line.points == @[0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32] and not line.closed
  doAssert near(line.strokeWidth, 0.075'f32) and line.strokeColor.a == 255'u8 and
           line.fillColor.a == 0'u8
  let poly = iconPoly(@[0.0'f32, 0.0'f32, 24.0'f32, 0.0'f32, 24.0'f32, 24.0'f32], true, true)
  doAssert poly.points.len == 6 and poly.closed and poly.fillColor.a == 255'u8 and
           poly.strokeWidth == 0.0'f32
  let circle = iconCircle(12.0'f32, 12.0'f32, 6.0'f32, steps = 4)
  doAssert circle.points.len == 8 and circle.closed and circle.fillColor.a == 255'u8
  let rect = iconRect(2.0'f32, 3.0'f32, 4.0'f32, 5.0'f32, filled = false)
  doAssert rect.points.len == 8 and rect.closed and near(rect.points[0], 2.0'f32 / 24.0'f32) and
           near(rect.points[2], 6.0'f32 / 24.0'f32) and rect.strokeColor.a == 255'u8
  doAssert iconPathsA(ikSettings).len == 10 and iconPathsA(ikSearch).len == 2
  doAssert iconPathsA(ikMenu).len == 0 and iconPathsA(ikNone).len == 0
  doAssert iconPathsB(ikMenu).len == 3 and iconPathsB(ikStar).len == 1
  doAssert iconPathsB(ikFavorite)[0].points.len == 24 and iconPathsB(ikNone).len == 0
  for kind in IconKind:
    if kind == ikNone:
      doAssert iconPathsA(kind).len == 0 and iconPathsB(kind).len == 0
    else:
      doAssert iconPathsA(kind).len + iconPathsB(kind).len > 0

proc runDirectCoverageTests*() =
  testBreakpointSolver()
  testEasingAndKeyframes()
  testGridSolver()
  testIconDrawAndVectors()
  runDirectCoveragePartB()
  echo "test_direct_coverage.nim passed (direct core module coverage A)."

when isMainModule:
  runDirectCoverageTests()
