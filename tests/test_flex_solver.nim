## Phase 10 unit & end-to-end UI reflow tests:
## Flexbox (reverse, justify, shrink, order, freeze), Grid (px/fr/auto/% + colSpan/rowSpan),
## @media breakpoints, dynamic chip wrap + accordions, and KubePulse GPU/CPU frame verification.

import std/tables
import contracts/[draw_cmd, events, geometry, layout_types, nodes, style]
import core/[animator, draw_builder, flex_solver, interaction]
import backends/[font_stb, render_software]
import app/pipeline_state
import ./mocks/mock_backends

const
  PipelineIr = staticRead("./fixtures/cloud_pipeline_p10.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

func near(a, b: float32; tol = 0.05'f32): bool {.inline.} =
  abs(a - b) <= tol

proc makeBoxNode(id, parentId: string; w, h: float32;
                 minW = 0.0'f32; minH = 0.0'f32;
                 lay = ContainerLayout(); fi = FlexItemSpec(shrink: 1.0'f32, basis: -1.0'f32, colSpan: 1'i32, rowSpan: 1'i32)): InteractiveNode =
  let c = Color(r: 30'u8, g: 40'u8, b: 60'u8, a: 255'u8)
  let st = VisualStyle(bgColor: c, borderColor: c, textColor: c, selectionColor: c,
                       fontSize: 14.0'f32, lineHeight: 20.0'f32, fontWeight: 400'i32, opacity: 1.0'f32)
  InteractiveNode(
    id: id, kind: nkPanel, parentId: parentId,
    baseRect: Rect(x: 0.0'f32, y: 0.0'f32, w: w, h: h),
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: w, h: h),
    anchor: AnchorSpec(minW: minW, minH: minH),
    baseLayout: lay, layout: lay,
    baseFlexItem: fi, flexItem: fi,
    styleNormal: st, styleHover: st, styleActive: st, styleFocus: st,
    visible: true, baseVisible: true
  )

proc testFlexDirectionsAndJustify() =
  var scr = ScreenIR(refW1: 400.0'f32, refH1: 200.0'f32, refW2: 800.0'f32, refH2: 400.0'f32,
                     minWindowW: 200.0'f32, minWindowH: 100.0'f32)
  let rootLay = ContainerLayout(
    mode: lmFlex, flexDirection: fdRowReverse, flexWrap: fwNowrap,
    justifyContent: jcSpaceBetween, alignItems: aiCenter,
    rowGap: 0.0'f32, columnGap: 10.0'f32, autoHeight: false
  )
  scr.nodes = @[
    makeBoxNode("root", "", 300.0'f32, 100.0'f32, lay = rootLay),
    makeBoxNode("n1", "root", 60.0'f32, 30.0'f32, fi = FlexItemSpec(shrink: 1.0'f32, basis: -1.0'f32, order: 2'i32, colSpan: 1'i32, rowSpan: 1'i32)),
    makeBoxNode("n2", "root", 60.0'f32, 40.0'f32, fi = FlexItemSpec(shrink: 1.0'f32, basis: -1.0'f32, order: 1'i32, colSpan: 1'i32, rowSpan: 1'i32))
  ]
  resolveHybridLayout(scr, 400.0'f32, 200.0'f32)
  # Order puts n2 first then n1; row-reverse reverses to [n1 (left), n2 (right)]
  doAssert near(scr.nodes[1].rect.x, 0.0'f32)
  doAssert near(scr.nodes[2].rect.x, 240.0'f32)
  doAssert near(scr.nodes[1].rect.y, 35.0'f32)

  # Flex shrink respects minW freeze bound
  scr.nodes[0].layout.flexDirection = fdRow
  scr.nodes[0].layout.justifyContent = jcFlexStart
  scr.nodes[0].baseRect.w = 150.0'f32
  scr.nodes[1].anchor.minW = 70.0'f32
  scr.nodes[1].baseRect.w = 100.0'f32
  scr.nodes[2].baseRect.w = 100.0'f32
  resolveHybridLayout(scr, 400.0'f32, 200.0'f32)
  doAssert near(scr.nodes[1].rect.w, 70.0'f32)
  doAssert near(scr.nodes[2].rect.w, 70.0'f32) # 150 - 10 gap - 70 frozen = 70!

  # Space-evenly check (n2 has order 1 -> first at 60, n1 has order 2 -> second at 180)
  scr.nodes[0].layout.justifyContent = jcSpaceEvenly
  scr.nodes[0].layout.columnGap = 0.0'f32
  scr.nodes[0].baseRect.w = 300.0'f32
  scr.nodes[1].anchor.minW = 0.0'f32
  scr.nodes[1].baseRect.w = 60.0'f32
  scr.nodes[2].baseRect.w = 60.0'f32
  resolveHybridLayout(scr, 400.0'f32, 200.0'f32)
  # Free = 180 -> 3 slices of 60 -> n2 x = 60, n1 x = 180
  doAssert near(scr.nodes[2].rect.x, 60.0'f32)
  doAssert near(scr.nodes[1].rect.x, 180.0'f32)

proc testGridTrackKindsAndSpans() =
  var scr = ScreenIR(refW1: 600.0'f32, refH1: 300.0'f32, refW2: 1200.0'f32, refH2: 600.0'f32,
                     minWindowW: 200.0'f32, minWindowH: 100.0'f32)
  let gLay = ContainerLayout(
    mode: lmGrid, flexDirection: fdRow, flexWrap: fwNowrap,
    justifyContent: jcFlexStart, alignItems: aiStretch,
    rowGap: 10.0'f32, columnGap: 10.0'f32, autoHeight: true,
    gridCols: @[
      GridTrack(kind: gtkPx, value: 100.0'f32),
      GridTrack(kind: gtkPercent, value: 25.0'f32),
      GridTrack(kind: gtkAuto, value: 0.0'f32),
      GridTrack(kind: gtkFr, value: 1.0'f32)
    ]
  )
  # Container w = 430 -> 3 gaps of 10 = 30 -> inner usable = 430 -> px=100, 25%=107.5, auto=50, fr=142.5
  scr.nodes = @[
    makeBoxNode("g", "", 430.0'f32, 120.0'f32, lay = gLay),
    makeBoxNode("c0", "g", 80.0'f32, 40.0'f32, fi = FlexItemSpec(colSpan: 1'i32, rowSpan: 2'i32)),
    makeBoxNode("c1", "g", 80.0'f32, 40.0'f32),
    makeBoxNode("c2", "g", 80.0'f32, 40.0'f32),
    makeBoxNode("c3", "g", 80.0'f32, 40.0'f32),
    makeBoxNode("c4", "g", 80.0'f32, 40.0'f32)
  ]
  resolveHybridLayout(scr, 600.0'f32, 300.0'f32)
  doAssert near(scr.nodes[1].rect.w, 100.0'f32)
  doAssert near(scr.nodes[1].rect.h, 90.0'f32) # 2 rows (40 + 10 + 40)
  # c4 must skip occupied col 0 on row 1 and land at col 1
  doAssert near(scr.nodes[5].rect.x, 110.0'f32)
  doAssert near(scr.nodes[5].rect.y, 50.0'f32)

proc clickNode(app: var PipelineApp; id: string; winW, winH: float32) =
  let idx = findNodeIndex(app.screen.nodes, id)
  doAssert idx >= 0, "Missing pipeline node: " & id
  let r = resolveNodeMotion(app.animator, app.screen, idx, app.input).rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true; app.input.mouseJustReleased = false
  discard stepPipelineFrame(app, TextInputEvent(), makeMockClipboard().ops, makeMockTextMeasurer(), 0.016'f32, winW, winH)
  app.input.mouseJustPressed = false; app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepPipelineFrame(app, TextInputEvent(), makeMockClipboard().ops, makeMockTextMeasurer(), 0.016'f32, winW, winH)
  app.input.mouseJustReleased = false

proc testPipelineAppInteractiveReflow() =
  let measure = makeMockTextMeasurer()
  var app = initPipelineApp(PipelineIr, LocaleEn)
  doAssert app.allPods.len == 1000

  let tags0 = app.screen.nodes[findNodeIndex(app.screen.nodes, "tagsBar")].rect
  let stack0 = app.screen.nodes[findNodeIndex(app.screen.nodes, "stagesStack")].rect
  let s2Before = app.screen.nodes[findNodeIndex(app.screen.nodes, "stage2Card")].rect
  let asideDesktop = app.screen.nodes[findNodeIndex(app.screen.nodes, "telemetryAside")]
  doAssert asideDesktop.visible

  # 1. Click + Tag Chip -> 2 extra chips wrap onto row 2 and push stagesStack down
  clickNode(app, "btnAddChip", 1120.0'f32, 740.0'f32)
  let tags1 = app.screen.nodes[findNodeIndex(app.screen.nodes, "tagsBar")].rect
  let stack1 = app.screen.nodes[findNodeIndex(app.screen.nodes, "stagesStack")].rect
  doAssert tags1.h > tags0.h + 20.0'f32
  doAssert stack1.y > stack0.y + 20.0'f32

  # 2. Click Stage 1 Accordion header -> collapses body and pulls Stage 2 up!
  let s2AfterWrap = app.screen.nodes[findNodeIndex(app.screen.nodes, "stage2Card")].rect
  doAssert s2AfterWrap.y > s2Before.y + 20.0'f32
  clickNode(app, "btnAccordion1", 1120.0'f32, 740.0'f32)
  doAssert not app.stage1Open
  let s2Collapsed = app.screen.nodes[findNodeIndex(app.screen.nodes, "stage2Card")].rect
  doAssert s2Collapsed.y < s2AfterWrap.y - 30.0'f32

  # 3. Click chipCanary to filter pods by canary-gate
  clickNode(app, "chipCanary", 1120.0'f32, 740.0'f32)
  doAssert app.listRows["podEventList"].len < 300 and app.listRows["podEventList"].len > 0

  # 4. Resize to 720x740 (< 820px @media breakpoint): telemetryAside hides, clusterGrid stacks 1-col, Stage 1 stays collapsed!
  app.applyStateAndReflow(720.0'f32, 740.0'f32)
  doAssert not app.screen.nodes[findNodeIndex(app.screen.nodes, "telemetryAside")].visible
  let kb = app.screen.nodes[findNodeIndex(app.screen.nodes, "kpiBuilds")].rect
  let kn = app.screen.nodes[findNodeIndex(app.screen.nodes, "kpiNodes")].rect
  doAssert kn.y > kb.y + 20.0'f32
  doAssert not app.screen.nodes[findNodeIndex(app.screen.nodes, "stage1Body")].visible

  # 5. Restore to 1120x740 + Reset
  app.applyStateAndReflow(1120.0'f32, 740.0'f32)
  doAssert app.screen.nodes[findNodeIndex(app.screen.nodes, "telemetryAside")].visible
  clickNode(app, "btnResetLayout", 1120.0'f32, 740.0'f32)
  doAssert app.stage1Open and not app.extraChipsShown
  doAssert app.listRows["podEventList"].len == 1000

  # 6. CPU framebuffer render check on live KubePulse UI
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, cmds, 1120.0'f32, 740.0'f32)
  let cpuFont = initFontEngine(EmbeddedFont)
  let surf = renderToRgba(1120'i32, 740'i32, app.screen.backgroundColor, cmds, cpuFont, app.screen.images)
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != app.screen.backgroundColor.r or
       surf.rgba[i + 1] != app.screen.backgroundColor.g or
       surf.rgba[i + 2] != app.screen.backgroundColor.b:
      inc nonBg
  doAssert nonBg > 1000, "Expected rich KubePulse rendered frame, got nonBg=" & $nonBg

proc runFlexSolverTests*() =
  testFlexDirectionsAndJustify()
  testGridTrackKindsAndSpans()
  testPipelineAppInteractiveReflow()
  echo "test_flex_solver.nim passed (flex reverse/shrink/freeze, grid spans, @media, accordions, chip wrap, KubePulse CPU render)."

when isMainModule:
  runFlexSolverTests()
