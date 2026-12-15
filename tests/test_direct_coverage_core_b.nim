## Direct behavioral coverage for core modules previously exercised only
## transitively (part B: meshes/docking/inspector/classes/physics/wrap/doc/scene2d).
## Headless, deterministic, mock measurer (tests/mocks).

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, reactive_types, scene_types,
                   style, typography_types]
import core/[class_deltas, document_view, inspector, mesh3d_forms, mesh_builders,
             multiline_text, physics, scene2d, split_dock, text_wrap]
import ./mocks/mock_backends

const
  Ink = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  Paper = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  Black = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc rectInfo(c: DrawCmd): Rect =
  case c.kind
  of cmdRect: c.rect
  of cmdText, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    Rect()

proc textInfo(c: DrawCmd): string =
  case c.kind
  of cmdText: c.text
  of cmdRect, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    ""

proc imageIdInfo(c: DrawCmd): string =
  case c.kind
  of cmdImage: c.imageId
  of cmdRect, cmdText, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdLayerPush, cmdLayerPop:
    ""

proc testMeshBuildersAndForms() =
  let box = buildBoxMesh()
  doAssert box.verts.len == 24 and box.indices.len == 36
  for v in box.verts:
    doAssert abs(v.px) == 0.5'f32 and abs(v.py) == 0.5'f32 and abs(v.pz) == 0.5'f32
    doAssert near(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1.0'f32)
  let sphere = buildSphereMesh()
  doAssert sphere.verts.len == 315 and sphere.indices.len == 1680
  let clampedSphere = buildSphereMesh(segments = 1'i32, rings = 1'i32)
  doAssert clampedSphere.verts.len == 35
  for v in sphere.verts:
    let r = sqrt(v.px * v.px + v.py * v.py + v.pz * v.pz)
    doAssert near(r, 0.5'f32)
  let plane = buildPlaneMesh(2'i32)
  doAssert plane.verts.len == 9 and plane.indices.len == 24 and plane.verts[4].py == 0.0'f32
  doAssert buildPlaneMesh(0'i32).verts.len == 4
  doAssert resolveGeometryData(Mesh3DNode(geometry: g3Box)).verts.len == 24
  doAssert resolveGeometryData(Mesh3DNode(geometry: g3Cylinder)).verts.len > 0
  let custom = resolveGeometryData(Mesh3DNode(geometry: g3CustomMesh,
    customVerts: @[Vertex3D(px: 1.0'f32)], customIndices: @[0'u32]))
  doAssert custom.verts.len == 1 and custom.indices == @[0'u32]
  let cyl = buildCylinderMesh(segments = 6'i32)
  doAssert cyl.verts.len == 30 and cyl.indices.len == 72
  doAssert near(cyl.verts[0].py, -0.5'f32) and near(cyl.verts[7].py, 0.5'f32)
  doAssert near(cyl.verts[0].nx * cyl.verts[0].nx + cyl.verts[0].nz * cyl.verts[0].nz, 1.0'f32)
  let cone = buildConeMesh(segments = 4'i32)
  doAssert cone.verts.len == 16 and cone.indices.len == 24
  doAssert near(cone.verts[0].py, 0.5'f32) and near(cone.verts[1].py, -0.5'f32)
  let torus = buildTorusMesh(majorSeg = 8'i32, minorSeg = 6'i32)
  doAssert torus.verts.len == 63 and torus.indices.len == 288
  doAssert near(torus.verts[0].px, 0.52'f32) and near(torus.verts[0].py, 0.0'f32)
  let ico = buildIcosphereMesh(subdivisions = 1'i32)
  doAssert ico.verts.len == 240 and ico.indices.len == 240
  for v in ico.verts:
    doAssert near(sqrt(v.px * v.px + v.py * v.py + v.pz * v.pz), 0.5'f32)
  let helix = buildHelixMesh(steps = 12'i32, tubeSeg = 6'i32)
  doAssert helix.verts.len == 91 and helix.indices.len == 432
  doAssert near(helix.verts[0].py, -0.5'f32) and near(helix.verts[^1].py, 0.5'f32)
  let wave = buildWaveTerrainMesh(grid = 4'i32)
  doAssert wave.verts.len == 25 and wave.indices.len == 96
  for v in wave.verts:
    doAssert near(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1.0'f32)
    doAssert v.px >= -0.5'f32 and v.px <= 0.5'f32 and v.pz >= -0.5'f32 and v.pz <= 0.5'f32

proc testSplitDock() =
  var screen = ScreenIR(screenId: "dock", nodes: @[
    InteractiveNode(id: "left", dockZone: dzLeft, splitRatio: 0.2'f32, visible: true),
    InteractiveNode(id: "right", dockZone: dzRight, splitRatio: 0.3'f32, visible: true),
    InteractiveNode(id: "top", dockZone: dzTop, splitRatio: 0.5'f32, dockTitle: "Top", visible: true),
    InteractiveNode(id: "bottom", dockZone: dzBottom, splitRatio: 0.0'f32, visible: true),
    InteractiveNode(id: "c1", dockZone: dzCenter, visible: true),
    InteractiveNode(id: "c2", dockZone: dzCenter, visible: true),
    InteractiveNode(id: "float", dockZone: dzFloating, splitRatio: 0.99'f32, visible: true,
      rect: Rect(x: 7.0'f32, y: 9.0'f32, w: 30.0'f32, h: 20.0'f32)),
    InteractiveNode(id: "plain", dockZone: dzNone, visible: true)])
  var dock = initDockWorkspace(screen, gap = -4.0'f32)
  doAssert dock.gap == 0.0'f32 and dock.panes.len == 7
  doAssert near(dock.panes[0].ratio, 0.2'f32) and near(dock.panes[2].ratio, 0.5'f32)
  doAssert near(dock.panes[3].ratio, 0.25'f32) and dock.panes[2].title == "Top"
  doAssert dock.panes[3].title == "bottom" and near(dock.panes[6].ratio, 0.7'f32) and
           dock.panes[6].detached
  doAssert dock.activeWindowCount() == 2'i32 and dock.isPaneDetached("float")
  doAssert not dock.isPaneDetached("left") and not dock.isPaneDetached("missing")
  doAssert detachDockPane(dock, "left") and not detachDockPane(dock, "left") and
           not detachDockPane(dock, "missing")
  doAssert dock.activeWindowCount() == 3'i32
  doAssert redockPane(dock, "left") and not redockPane(dock, "left")
  doAssert not redockPane(dock, "missing")
  setDockRatio(dock, "left", 0.99'f32)
  doAssert near(dock.panes[0].ratio, 0.70'f32)
  setDockRatio(dock, "left", 0.2'f32)
  dock.gap = 10.0'f32
  resolveSplitDockLayout(screen, dock, Rect(x: 0.0'f32, y: 0.0'f32, w: 1000.0'f32, h: 600.0'f32))
  doAssert near(dock.panes[0].rect.w, 200.0'f32) and near(dock.panes[0].rect.h, 600.0'f32)
  doAssert near(dock.panes[1].rect.x, 700.0'f32) and near(dock.panes[1].rect.w, 300.0'f32)
  doAssert near(dock.panes[2].rect.h, 300.0'f32) and near(dock.panes[3].rect.h, 72.5'f32)
  doAssert near(dock.panes[4].rect.w, 235.0'f32) and near(dock.panes[4].rect.x, 210.0'f32) and
           near(dock.panes[5].rect.x, 455.0'f32) and near(dock.panes[4].rect.y, 310.0'f32)
  var floatNode = screen.nodes[6]
  doAssert not floatNode.visible and not floatNode.baseVisible and
           floatNode.rect.x == 7.0'f32 and floatNode.rect.w == 30.0'f32
  doAssert screen.nodes[0].visible and screen.nodes[3].visible

proc testInspector() =
  var n = InteractiveNode(id: "btn", kind: nkButton, rect: Rect(x: 10.4'f32, y: 20.6'f32, w: 50.0'f32, h: 30.0'f32),
    activeClasses: @["a", "b"], bindKey: "count", visible: true, baseVisible: true,
    styleNormal: VisualStyle(padding: EdgeInsets(top: 4.0'f32, right: 4.0'f32,
      bottom: 4.0'f32, left: 4.0'f32)))
  doAssert inspectNodeSummary(n) == "#btn [10,20 50x30] cls=a,b bind=count"
  n.activeClasses.setLen(0)
  n.bindKey = ""
  doAssert inspectNodeSummary(n) == "#btn [10,20 50x30] cls=none"
  var screen = ScreenIR(screenId: "scr", refW1: 800.0'f32, refH1: 600.0'f32, nodes: @[n])
  var cmds: seq[DrawCmd] = @[]
  emitInspectorOverlay(screen, InspectorMetrics(enabled: false), cmds)
  doAssert cmds.len == 0
  emitInspectorOverlay(screen, InspectorMetrics(enabled: true, hoveredId: "btn",
    nodeCount: 1, drawCmdCount: 42, frameTimeMs: 12.34'f32, windowW: 800.0'f32,
    windowH: 600.0'f32, activeWindowCount: 2, fpsEstimate: 60), cmds)
  doAssert cmds.len == 5 and cmds[0].kind == cmdRect and cmds[1].kind == cmdRect and
           rectInfo(cmds[1]).x == 14.4'f32 and cmds[2].kind == cmdRect and cmds[3].kind == cmdText
  let hudLine = textInfo(cmds[3])
  doAssert "Win:2" in hudLine and "DrawCmd:42" in hudLine and "12.3ms" in hudLine and
           "(60 FPS)" in hudLine and "#btn" in textInfo(cmds[4])
  cmds.setLen(0)
  emitInspectorOverlay(screen, InspectorMetrics(enabled: true, hoveredId: "hidden",
    windowW: 100.0'f32, windowH: 40.0'f32), cmds)
  doAssert cmds.len == 3 and cmds[0].kind == cmdRect and rectInfo(cmds[0]).w == 280.0'f32 and
           "hover: none" in textInfo(cmds[2])
  let tree = describeScreenTree(screen)
  doAssert "screen scr nodes=1 window=800x600" in tree and "#0 btn [nkButton]" in tree

proc testClassDeltas() =
  var n = InteractiveNode(id: "x", visible: true, baseVisible: true,
    baseStyleNormal: VisualStyle(bgColor: Ink, opacity: 1.0'f32),
    styleNormal: VisualStyle(bgColor: Ink, opacity: 1.0'f32),
    classDeltas: @[
      StyleDelta(className: "active", hasBgColor: true, bgColor: Black,
        hasRadius: true, radius: 4.0'f32, hasOpacity: true, opacity: 0.5'f32,
        hasVisible: true, visible: false),
      StyleDelta(className: "shown", hasTextColor: true, textColor: White,
        hasVisible: true, visible: true)])
  doAssert not n.hasClass("active")
  doAssert n.addClass("active") and n.hasClass("active")
  doAssert n.styleNormal.bgColor == Black and near(n.styleNormal.radius, 4.0'f32) and
           near(n.styleNormal.opacity, 0.5'f32) and not n.visible
  doAssert not n.addClass("active") and not n.addClass("")
  doAssert n.addClass("shown") and n.styleNormal.textColor == White and n.visible
  doAssert n.removeClass("shown") and not n.visible and not n.removeClass("shown")
  doAssert n.toggleClass("active") and not n.hasClass("active") and
           n.styleNormal.bgColor == Ink and n.visible
  doAssert n.toggleClass("active") and n.hasClass("active") and not n.visible
  doAssert not n.toggleClass("")
  var style = VisualStyle(bgColor: Paper)
  applyActiveDeltasToStyle(style, n)
  doAssert style.bgColor == Black and near(style.opacity, 0.5'f32)

proc testPhysics() =
  let badMass = initSpring(10.0'f32, mass = -5.0'f32)
  doAssert badMass.mass == 0.01'f32
  var s = initSpring(10.0'f32)
  doAssert s.value == 10.0'f32 and s.target == 10.0'f32 and s.mass == 1.0'f32
  springTo(s, 100.0'f32)
  doAssert s.target == 100.0'f32
  doAssert stepSpring(s, 0.016'f32)
  doAssert s.value > 10.0'f32 and s.velocity > 0.0'f32
  var neg = initSpring(5.0'f32)
  springTo(neg, 50.0'f32)
  discard stepSpring(neg, -1.0'f32)
  doAssert neg.value == 5.0'f32 and neg.velocity == 0.0'f32
  var bigA = initSpring(0.0'f32); springTo(bigA, 1.0'f32)
  var bigB = bigA
  doAssert stepSpring(bigA, 1.0'f32) and stepSpring(bigB, 0.05'f32)
  doAssert near(bigA.value, bigB.value) and near(bigA.velocity, bigB.velocity)
  var moving = true
  var steps = 0
  while moving and steps < 2000:
    moving = stepSpring(s, 0.016'f32)
    inc steps
  doAssert not moving and s.value == 100.0'f32 and s.velocity == 0.0'f32 and steps < 2000
  var vel = 10.0'f32
  let pos = decayFriction(10.0'f32, vel, 2.0'f32, 0.05'f32)
  doAssert near(vel, 10.0'f32 * exp(-0.1'f32)) and near(pos, 10.0'f32 + vel * 0.05'f32)
  var tinyVel = 0.005'f32
  discard decayFriction(1.0'f32, tinyVel, 1.0'f32, 0.05'f32)
  doAssert tinyVel == 0.0'f32
  doAssert near(ballisticPosition(2.0'f32, 10.0'f32, 0.0'f32, 3.0'f32), 32.0'f32)
  doAssert near(ballisticPosition(0.0'f32, 10.0'f32, 2.0'f32, 0.5'f32),
                10.0'f32 * (1.0'f32 - exp(-1.0'f32)) / 2.0'f32)

proc testTextWrap() =
  let measure = makeMockTextMeasurer()
  let lines = wrapTextLines("ab cd", 15.0'f32, 10.0'f32, 400'i32, true, measure)
  doAssert lines.len == 2 and lines[0].text == "ab " and lines[1].text == "cd"
  doAssert lines[0].startRune == 0 and lines[0].endRune == 3 and lines[1].startRune == 3
  let raw = wrapTextLines("ab cd", 15.0'f32, 10.0'f32, 400'i32, false, measure)
  doAssert raw.len == 1 and raw[0].text == "ab cd"
  let multi = wrapTextLines("Ação\n€€\n", 200.0'f32, 10.0'f32, 400'i32, true, measure)
  doAssert multi.len == 3 and multi[0].text == "Ação" and multi[1].startRune == 5 and
           multi[1].text == "€€" and multi[2].text == "" and multi[2].startRune == 8
  var node = InteractiveNode(id: "ta", kind: nkTextArea, text: "Ação coração",
    textArea: TextAreaSpec(wordWrap: true))
  ensureTextAreaWrap(node, 40.0'f32, 10.0'f32, 400'i32, measure)
  doAssert node.taState.wrapCacheValid and node.taState.wrapCacheLines.len > 0 and
           node.taState.wrapCacheTextBytes == 16
  node.text = "Ação\n日本語"
  ensureTextAreaWrap(node, 40.0'f32, 10.0'f32, 400'i32, measure)
  doAssert node.taState.wrapCacheLines.len == 2 and
           node.taState.wrapCacheLines[1].text == "日本語"
  node.textArea.wordWrap = false
  ensureTextAreaWrap(node, 40.0'f32, 10.0'f32, 400'i32, measure)
  doAssert node.taState.wrapCacheLines.len == 2 and node.taState.wrapCacheWordWrap == false
  doAssert visualLineForCaret(node.taState.wrapCacheLines, 0'i32) == 0
  doAssert visualLineForCaret(node.taState.wrapCacheLines, 99'i32) == 1
  doAssert visualLineForCaret(newSeq[VisualLine](), 5'i32) == 0
  let vl = VisualLine(text: "abcd", startRune: 0'i32, endRune: 4'i32, logicalIdx: 0'i32)
  let segs = decorationSegmentsForVisualLine(vl, @[
    DecorationRun(startRune: 1'i32, endRune: 3'i32, hasFgColor: true, fgColor: Black),
    DecorationRun(startRune: 2'i32, endRune: 4'i32, hasBgColor: true, bgColor: Ink)])
  doAssert segs.len == 4 and not segs[0].hasFgColor and not segs[0].hasBgColor
  doAssert segs[1].hasFgColor and segs[1].fgColor == Black and not segs[1].hasBgColor
  doAssert segs[2].hasFgColor and segs[2].hasBgColor and segs[3].hasBgColor and
           not segs[3].hasFgColor
  let emptySegs = decorationSegmentsForVisualLine(
    VisualLine(text: "", startRune: 0'i32, endRune: 0'i32), @[])
  doAssert emptySegs.len == 0
  let noDeco = decorationSegmentsForVisualLine(vl, @[])
  doAssert noDeco.len == 1 and noDeco[0].startRune == 0 and noDeco[0].endRune == 4

proc testTextAreaScrollbars() =
  let measure = makeMockTextMeasurer()
  let style = VisualStyle(fontSize: 10.0'f32, lineHeight: 14.0'f32, fontWeight: 400'i32,
    textColor: White, borderColor: Ink, opacity: 1.0'f32,
    padding: EdgeInsets(top: 4.0'f32, right: 4.0'f32, bottom: 4.0'f32, left: 4.0'f32))
  var state = UiInputState()
  var node = InteractiveNode(id: "ta", kind: nkTextArea, visible: true, disabled: false,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 120.0'f32, h: 50.0'f32),
    text: "line1\nline2\nline3\nline4\nline5\nline6", styleNormal: style,
    textArea: TextAreaSpec(wordWrap: true))
  var cmds: seq[DrawCmd] = @[]
  emitTextAreaDrawCmds(node, state, style, 1.0'f32, measure, cmds)
  var bars = 0
  var trackY = 0.0'f32
  for c in cmds:
    if c.kind == cmdRect and near(rectInfo(c).w, 8.0'f32):
      inc bars
      if bars == 1: trackY = rectInfo(c).y
  doAssert bars == 2 and near(trackY, 4.0'f32)
  node.taState.scrollY = 40.0'f32
  cmds.setLen(0)
  emitTextAreaDrawCmds(node, state, style, 1.0'f32, measure, cmds)
  var thumbMoved = false
  for c in cmds:
    if c.kind == cmdRect and near(rectInfo(c).w, 8.0'f32) and rectInfo(c).y > trackY:
      thumbMoved = true
  doAssert thumbMoved
  node.text = "short"
  node.taState.scrollY = 0.0'f32
  cmds.setLen(0)
  emitTextAreaDrawCmds(node, state, style, 1.0'f32, measure, cmds)
  bars = 0
  for c in cmds:
    if c.kind == cmdRect and near(rectInfo(c).w, 8.0'f32): inc bars
  doAssert bars == 0
  var hNode = InteractiveNode(id: "h", kind: nkTextArea, visible: true, disabled: false,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 60.0'f32, h: 50.0'f32),
    text: "abcdefghijklmnopqrstuvwxyz0123456789", styleNormal: style,
    textArea: TextAreaSpec(wordWrap: false))
  cmds.setLen(0)
  emitTextAreaDrawCmds(hNode, state, style, 1.0'f32, measure, cmds)
  var hBars = 0
  for c in cmds:
    if c.kind == cmdRect and near(rectInfo(c).h, 8.0'f32): inc hBars
  doAssert hBars == 2 and hNode.taState.wrapCacheLines.len == 1

proc testDocumentView() =
  let measure = makeMockTextMeasurer()
  let styles = DocStyles(
    body: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32,
      textColor: Black, bgColor: White),
    heading: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32, fontWeight: 700'i32,
      textColor: Black, bgColor: White),
    code: VisualStyle(fontSize: 14.0'f32, lineHeight: 18.0'f32, fontWeight: 400'i32,
      textColor: Black, bgColor: Paper),
    blockGap: 10.0'f32, tableCellPadding: 4.0'f32, checkboxSize: 16.0'f32,
    quoteBarWidth: 4.0'f32, hasBorderColor: true, borderColor: Ink,
    hasTableHeaderBg: true, tableHeaderBg: Ink, hasRuleColor: true, ruleColor: Ink)
  let blocks = @[
    DocBlock(kind: dbHeading, headingLevel: 2'i32, anchorId: "head",
      spans: @[RichSpan(text: "Título")]),
    DocBlock(kind: dbParagraph, anchorId: "para",
      spans: @[RichSpan(text: "Veja "), RichSpan(text: "aqui", href: "https://x")]),
    DocBlock(kind: dbTaskItem, taskId: "t1", taskChecked: true, listDepth: 0'i32,
      spans: @[RichSpan(text: "Ação")]),
    DocBlock(kind: dbTable, rows: @[
      DocTableRow(cells: @[@[RichSpan(text: "H1")], @[RichSpan(text: "H2")]], isHeader: true),
      DocTableRow(cells: @[@[RichSpan(text: "c1")], @[RichSpan(text: "c2")]])],
      columnWeights: @[1.0'f32, 3.0'f32]),
    DocBlock(kind: dbImage, imageId: "pic", imageAspect: 2.0'f32, anchorId: "head")]
  var state = DocViewState()
  doAssert ensureDocLayout(state, blocks, 400.0'f32, styles, ldLtr, 1'i32, 1'i32, measure)
  doAssert state.valid and state.layoutCount == 1'i32 and state.layout.len == 5 and
           state.prefixHeights.len == 6
  doAssert findDocAnchor(state, "head").found and findDocAnchor(state, "head").y == 0.0'f32
  doAssert findDocAnchor(state, "para").y > 0.0'f32 and
           not findDocAnchor(state, "missing").found
  doAssert not ensureDocLayout(state, blocks, 400.0'f32, styles, ldLtr, 1'i32, 1'i32, measure)
  doAssert state.layoutCount == 1'i32
  var linkHit = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
  for f in state.layout[1].fragments:
    if f.href.len > 0:
      linkHit = hitTestDocLink(state, f.rect.x + 1.0'f32, f.rect.y + 1.0'f32)
  doAssert linkHit.found and linkHit.href == "https://x" and linkHit.blockIdx == 1'i32
  doAssert not hitTestDocLink(state, 0.0'f32, state.totalHeight + 50.0'f32).found
  doAssert state.layout[2].auxRect.w > 0.0'f32 and state.layout[2].taskChecked
  doAssert state.layout[3].tableCols == 2'i32 and state.layout[3].cellRects.len == 4
  doAssert near(state.layout[3].cellRects[0].w, 100.0'f32) and
           near(state.layout[3].cellRects[1].w, 300.0'f32)
  doAssert near(state.layout[4].imageRect.h, 200.0'f32)
  doAssert maxDocScrollY(state, 100.0'f32) == state.totalHeight - 100.0'f32
  doAssert clampDocScrollY(state, 99999.0'f32, 100.0'f32) == state.totalHeight - 100.0'f32
  doAssert clampDocScrollY(state, -5.0'f32, 100.0'f32) == 0.0'f32
  doAssert scrollToDocAnchor(state, "para", 0.0'f32, 100.0'f32) ==
           clampDocScrollY(state, state.anchors["para"], 100.0'f32)
  doAssert scrollToDocAnchor(state, "none", 50.0'f32, 100.0'f32) ==
           clampDocScrollY(state, 50.0'f32, 100.0'f32)
  doAssert docScrollRatio(300.0'f32, 100.0'f32, 100.0'f32) == 0.5'f32
  doAssert docScrollRatio(50.0'f32, 100.0'f32, 20.0'f32) == 0.0'f32
  doAssert near(syncDocScroll(100.0'f32, 100.0'f32, 300.0'f32, 100.0'f32, 500.0'f32), 200.0'f32)
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(state, 10.0'f32, 20.0'f32, 0.0'f32, state.totalHeight, 1.0'f32, cmds)
  var sawImage = false
  var sawText = false
  for c in cmds:
    if c.kind == cmdImage and imageIdInfo(c) == "pic": sawImage = true
    if c.kind == cmdText and ("Título" in textInfo(c) or "H1" in textInfo(c)): sawText = true
  doAssert sawImage and sawText and cmds[0].kind == cmdClipPush and cmds[^1].kind == cmdClipPop
  cmds.setLen(0)
  emitDocumentDrawCmds(state, 0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, cmds)
  doAssert cmds.len > 4
  doAssert ensureDocLayout(state, blocks, 300.0'f32, styles, ldLtr, 1'i32, 1'i32, measure)
  doAssert state.layoutCount == 2'i32

proc testScene2D() =
  let m = mat2DMul(Mat2D(a: 2.0'f32, d: 2.0'f32, tx: 5.0'f32),
    Mat2D(a: 1.0'f32, b: 0.0'f32, c: 0.0'f32, d: 1.0'f32, tx: 3.0'f32, ty: -2.0'f32))
  doAssert near(m.a, 2.0'f32) and near(m.tx, 11.0'f32) and near(m.ty, -4.0'f32)
  let p = mat2DApply(m, 1.0'f32, 1.0'f32)
  doAssert near(p.x, 13.0'f32) and near(p.y, -2.0'f32)
  let inv = mat2DInverse(m)
  doAssert inv.ok
  let back = mat2DApply(inv.inv, p.x, p.y)
  doAssert near(back.x, 1.0'f32) and near(back.y, 1.0'f32)
  let singular = mat2DInverse(Mat2D(a: 1.0'f32, b: 2.0'f32, c: 2.0'f32, d: 4.0'f32))
  doAssert not singular.ok and near(singular.inv.a, 1.0'f32)
  var scene = Scene2D(width: 200.0'f32, height: 100.0'f32, cameraZoom: 1.0'f32,
    cameraX: 100.0'f32, cameraY: 50.0'f32, clearColor: Ink, root: Sprite2DNode(id: "root", kind: s2Container, visible: true,
      scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32, children: @[
        Sprite2DNode(id: "box", kind: s2Rect, visible: true, x: 10.0'f32, y: 10.0'f32,
          width: 40.0'f32, height: 20.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
          color: White, strokeColor: Ink, strokeWidth: 2.0'f32, cornerRadius: 3.0'f32),
        Sprite2DNode(id: "dot", kind: s2Circle, visible: true, x: 80.0'f32, y: 50.0'f32,
          width: 20.0'f32, height: 10.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
          color: Ink),
        Sprite2DNode(id: "poly", kind: s2Polygon, visible: true,
          points: @[0.0'f32, 0.0'f32, 10.0'f32, 0.0'f32, 10.0'f32, 10.0'f32, 0.0'f32, 10.0'f32],
          width: 10.0'f32, height: 10.0'f32, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
          color: White, strokeColor: Ink, strokeWidth: 2.0'f32)]))
  let vp = Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 100.0'f32)
  doAssert hitTestScene2D(scene, vp, 20.0'f32, 20.0'f32) == "box"
  doAssert hitTestScene2D(scene, vp, 90.0'f32, 55.0'f32) == "dot"
  doAssert hitTestScene2D(scene, vp, 95.0'f32, 60.0'f32) == ""
  doAssert hitTestScene2D(scene, vp, 250.0'f32, 20.0'f32) == ""
  doAssert hitTestScene2D(scene, vp, 5.0'f32, 5.0'f32) == "poly"
  scene.root.children[0].visible = false
  doAssert hitTestScene2D(scene, vp, 20.0'f32, 20.0'f32) == ""
  var cmds: seq[DrawCmd] = @[]
  compileScene2DToDrawCmds(scene, Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 10.0'f32), cmds)
  doAssert cmds.len == 0
  compileScene2DToDrawCmds(scene, vp, cmds)
  doAssert cmds.len >= 5 and cmds[0].kind == cmdRect and cmds[1].kind == cmdClipPush and
           cmds[^1].kind == cmdClipPop
  var nonBg: seq[InteractiveNode] = @[
    InteractiveNode(id: "o", visible: true, hasScene2d: true, hasScene3d: true,
      rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 50.0'f32, h: 50.0'f32), scene2d: scene),
    InteractiveNode(id: "skip", visible: true, hasScene2d: true, hasScene3d: false,
      rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 50.0'f32, h: 50.0'f32), scene2d: scene)]
  cmds.setLen(0)
  emitDualScene2DOverlayCmds(nonBg, cmds)
  doAssert cmds.len >= 3 and cmds[0].kind == cmdClipPush and cmds[^1].kind == cmdClipPop
  var particles = @[
    Sprite2DNode(id: "p1", kind: s2Circle, visible: true, life: 0.5'f32, vy: 0.0'f32,
      alpha: 1.0'f32, color: Ink),
    Sprite2DNode(id: "p2", kind: s2Circle, visible: true, life: 0.05'f32, alpha: 1.0'f32,
      color: Ink)]
  stepParticles2D(particles, 0.1'f32)
  doAssert particles.len == 1 and particles[0].id == "p1" and
           near(particles[0].vy, 14.0'f32) and near(particles[0].y, 1.4'f32) and
           near(particles[0].alpha, 0.4'f32)


proc runDirectCoverageCoreBTests*() =
  testMeshBuildersAndForms()
  testSplitDock()
  testInspector()
  testClassDeltas()
  testPhysics()
  testTextWrap()
  testTextAreaScrollbars()
  testDocumentView()
  testScene2D()
  echo "test_direct_coverage_core_b.nim passed (direct core module coverage B)."

when isMainModule:
  runDirectCoverageCoreBTests()
