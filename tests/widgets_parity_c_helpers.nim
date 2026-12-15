## Tail helpers for tests/test_widgets_parity_c.nim (ExpansionTile, PageView/Carousel paging).

import std/[math, tables]
import contracts/[events, geometry, layout_ext_types, nodes]
import core/[interaction, virtual_list]
import widgets/widgets
import ./mocks/mock_backends
import ./widget_tester

proc testExpansionTileInteractive() =
  let meas = makeMockTextMeasurer()
  var t = initWidgetTester(400.0'f32, 300.0'f32)
  var changes = 0
  proc build(): Widget =
    column(id = "expRoot", crossAlign = caaStart, children = @[
      expansionTile(id = "exp1", header = text(id = "expHead", text = "Head"),
                    body = text(id = "expBody", text = "BodyText"),
                    onEvent = proc (ev: UiEvent) {.closure.} =
                      if ev.kind == evChange: inc changes)]) ## initiallyExpanded=false
  t.pumpWidget(build(), meas)
  doAssert t.findNode("expHead") >= 0 and t.findNode("expBody") < 0
  doAssert "exp1" in t.retained and not t.retained["exp1"].expanded
  doAssert t.tapId("exp1:chevron")
  doAssert t.retained["exp1"].expanded
  doAssert t.events.len > 0 and t.events[^1].kind == evChange
  var router = initWidgetEventRouter()
  collectWidgetClosures(build(), router)
  discard dispatchEvents(router, t.events)
  doAssert changes == 1
  t.pumpWidget(build(), meas)
  doAssert t.findNode("expBody") >= 0
  doAssert t.nodes[t.findNode("expBody")].rect.y > t.nodes[t.findNode("expHead")].rect.y
  ## Header click surface toggles back (retained state survives rebuilds).
  doAssert t.tapId("exp1:header")
  doAssert not t.retained["exp1"].expanded
  t.pumpWidget(build(), meas)
  doAssert t.findNode("expBody") < 0

proc testPagePagingRetainedAndBounce() =
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  let pages = @[text(id = "pg0", text = "P0"), text(id = "pg1", text = "P1"),
                text(id = "pg2", text = "P2")]
  let pv = pageView(id = "pv1", pageIndex = 0'i32, pages = pages,
                    fixedW = 300.0'f32, fixedH = 100.0'f32, theme = th)
  proc pvRoot(): Widget = column(id = "pvRootC", crossAlign = caaStart, children = @[pv])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(pvRoot(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas, theme = th)
  var idx = findNodeIndex(nodes, "pv1")
  doAssert idx >= 0 and nodes[idx].list.isPageView and nodes[idx].list.axisHorizontal
  doAssert nodes[idx].list.pageIndex == 0'i32 and findNodeIndex(nodes, "pg0") >= 0
  doAssert findNodeIndex(nodes, "pg1") < 0
  doAssert abs(nodes[idx].rect.w - 300.0'f32) < 0.01'f32
  ## Retained pageIdx is read/write across rebuilds.
  retained["pv1"].pageIdx = 2'i32
  reconcileAndLayout(pvRoot(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas, theme = th)
  idx = findNodeIndex(nodes, "pv1")
  doAssert nodes[idx].list.pageIndex == 2'i32 and
    abs(nodes[idx].list.scrollX - 600.0'f32) < 0.01'f32
  doAssert findNodeIndex(nodes, "pg2") >= 0 and findNodeIndex(nodes, "pg0") < 0
  retained["pv1"].pageIdx = 0'i32
  reconcileAndLayout(pvRoot(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas, theme = th)
  idx = findNodeIndex(nodes, "pv1")
  var vn = nodes[idx]
  ## Swipe/drag left by 200px on the 300px page changes page 0 -> 1.
  var pevs: seq[UiEvent] = @[]
  updateVirtualList(vn, UiInputState(mouseX: 250.0'f32, mouseY: 50.0'f32,
    mouseDown: true, mouseJustPressed: true), pevs, 0.016'f32)
  doAssert vn.list.draggingPage
  updateVirtualList(vn, UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32,
    mouseDown: true), pevs, 0.016'f32)
  doAssert abs(vn.list.scrollX - 200.0'f32) < 0.01'f32 and vn.list.pageIndex == 1'i32
  updateVirtualList(vn, UiInputState(mouseX: 50.0'f32, mouseY: 50.0'f32),
                    pevs, 0.016'f32)
  doAssert not vn.list.draggingPage and vn.list.hasScrollTarget and
    abs(vn.list.scrollTargetX - 300.0'f32) < 0.01'f32
  doAssert vn.list.pageIndex == 1'i32
  nodes[idx] = vn
  syncRetainedState(nodes, retained, "", 0.016'f32)
  doAssert retained["pv1"].pageIdx == 1'i32
  reconcileAndLayout(pvRoot(), 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas, theme = th)
  doAssert findNodeIndex(nodes, "pg1") >= 0 and findNodeIndex(nodes, "pg0") < 0
  ## Carousel is horizontal page geometry too and reads retained pageIdx.
  let car = carousel(id = "car1", pageIndex = 1'i32,
                     pages = @[text(id = "c0", text = "C0"), text(id = "c1", text = "C1")],
                     fixedW = 200.0'f32, fixedH = 60.0'f32)
  doAssert car.axis == axHorizontal and car.pages.len == 2
  proc carRoot(): Widget = column(id = "carRootC", crossAlign = caaStart, children = @[car])
  var r2 = initRetainedStore()
  var n2: seq[InteractiveNode] = @[]
  reconcileAndLayout(carRoot(), 400.0'f32, 300.0'f32, r2, n2, input, evs, meas)
  let ci = findNodeIndex(n2, "car1")
  doAssert ci >= 0 and n2[ci].list.isPageView and n2[ci].list.axisHorizontal
  doAssert n2[ci].list.pageIndex == 1'i32 and findNodeIndex(n2, "c1") >= 0
  r2["car1"].pageIdx = 0'i32
  reconcileAndLayout(carRoot(), 400.0'f32, 300.0'f32, r2, n2, input, evs, meas)
  doAssert findNodeIndex(n2, "c0") >= 0 and findNodeIndex(n2, "c1") < 0
  ## spBouncing overscroll survives rebuild and uses the unified 64px envelope.
  let vl = Widget(id: "bvl", kind: wkVirtualList, fixedW: 200.0'f32, fixedH: 100.0'f32,
                  listItemCount: 50'i32, listRowHeight: 20.0'f32,
                  scrollPhys: spBouncing, visible: true)
  proc bvlRoot(): Widget = column(id = "bvlRootC", crossAlign = caaStart, children = @[vl])
  var rb = initRetainedStore()
  var nb: seq[InteractiveNode] = @[]
  reconcileAndLayout(bvlRoot(), 400.0'f32, 300.0'f32, rb, nb, input, evs, meas)
  nb[findNodeIndex(nb, "bvl")].list.scrollY = -40.0'f32
  syncRetainedState(nb, rb, "", 0.0'f32)
  reconcileAndLayout(bvlRoot(), 400.0'f32, 300.0'f32, rb, nb, input, evs, meas)
  doAssert abs(nb[findNodeIndex(nb, "bvl")].list.scrollY - (-40.0'f32)) < 0.01'f32
  var bnode = nb[findNodeIndex(nb, "bvl")]
  bnode.list.scrollTargetY = -60.0'f32
  updateVirtualList(bnode, UiInputState(hoveredId: "bvl", wheelDeltaY: 1.0'f32),
                    evs, 0.0'f32)
  doAssert abs(bnode.list.scrollTargetY - (-BounceOverscroll)) < 0.01'f32


proc runWidgetsParityCTail*() =
  testExpansionTileInteractive()
  testPagePagingRetainedAndBounce()
