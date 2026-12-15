## Shared helpers and document/scene coverage for tests/test_direct_coverage_core_b.nim.

import std/[math, strutils, tables]
import contracts/[draw_cmd, geometry, nodes, scene_types,
                   style, typography_types]
import core/[document_view, multiline_text, scene2d]
import ./mocks/mock_backends

const
  Ink* = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  Paper* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  Black* = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc near*(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc rectInfo*(c: DrawCmd): Rect =
  case c.kind
  of cmdRect: c.rect
  of cmdText, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    Rect()

proc textInfo*(c: DrawCmd): string =
  case c.kind
  of cmdText: c.text
  of cmdRect, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    ""

proc imageIdInfo*(c: DrawCmd): string =
  case c.kind
  of cmdImage: c.imageId
  of cmdRect, cmdText, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdLayerPush, cmdLayerPop:
    ""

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



proc runDirectCoverageCoreBTail*() =
  testDocumentView()
  testScene2D()
