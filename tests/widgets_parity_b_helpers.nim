## Tail scroll-constructor and UTF-8 tests for tests/test_widgets_parity_b.nim.

import std/[math, tables, unicode]
import contracts/[events, geometry, layout_ext_types, nodes, style]
import core/[i18n, interaction]
import widgets/widgets
import ./mocks/mock_backends

proc testScrollConstructors() =
  let meas = makeMockTextMeasurer()
  let lv = listView(id = "lvB", itemCount = 20'i32, rowHeight = 28.0'f32,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert lv.kind == wkListView and lv.listItemCount == 20'i32
  doAssert abs(lv.listRowHeight - 28.0'f32) < 0.001'f32 and lv.scrollPhys == spClamping
  let gv = gridView(id = "gvB", itemCount = 24'i32, crossCount = 4'i32,
                    childAspect = 1.5'f32, spacing = 8.0'f32, axis = axHorizontal,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert gv.kind == wkGridView and gv.crossCount == 4'i32
  doAssert abs(gv.childAspect - 1.5'f32) < 0.001'f32
  doAssert abs(gv.crossSpacing - 8.0'f32) < 0.001'f32 and abs(gv.gap - 8.0'f32) < 0.001'f32
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var reconEvs: seq[UiEvent] = @[]
  var rects = initTable[string, Rect]()
  let tree = column(id = "scrollRootB", crossAlign = caaStart, children = @[lv, gv])
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, reconEvs,
                     meas, layoutRects = addr rects)
  let lvIdx = findNodeIndex(nodes, "lvB")
  let gvIdx = findNodeIndex(nodes, "gvB")
  doAssert lvIdx >= 0 and nodes[lvIdx].kind == nkViewport
  doAssert nodes[lvIdx].list.itemCount == 20'i32 and not nodes[lvIdx].list.axisHorizontal
  doAssert abs(nodes[lvIdx].viewport.rowHeight - 28.0'f32) < 0.001'f32
  doAssert gvIdx >= 0 and nodes[gvIdx].list.crossCount == 4'i32
  doAssert nodes[gvIdx].list.axisHorizontal and nodes[gvIdx].list.itemCount == 24'i32
  # PageView constructor selects only pageIndex; frozen flex_leaf lays
  # wkPageView out as a leaf, so neither page subtree reaches the node stream.
  let pages = @[text(id = "page0Txt", text = "P0"), text(id = "page1Txt", text = "P1")]
  let pv = pageView(id = "pvB", pageIndex = 1'i32, pages = pages,
                    fixedW = 200.0'f32, fixedH = 100.0'f32)
  doAssert pv.kind == wkPageView and pv.listItemCount == 2'i32
  doAssert pv.children.len == 1 and pv.children[0].id == "page1Txt"
  var retained2 = initRetainedStore()
  var nodes2: seq[InteractiveNode] = @[]
  var input2 = UiInputState()
  var reconEvs2: seq[UiEvent] = @[]
  var rects2 = initTable[string, Rect]()
  let pvTree = column(id = "pvRootB", crossAlign = caaStart, children = @[pv])
  reconcileAndLayout(pvTree, 400.0'f32, 300.0'f32, retained2, nodes2, input2,
                     reconEvs2, meas, layoutRects = addr rects2)
  let pvIdx = findNodeIndex(nodes2, "pvB")
  doAssert pvIdx >= 0 and nodes2[pvIdx].kind == nkViewport
  doAssert nodes2[pvIdx].list.itemCount == 2'i32 and nodes2[pvIdx].list.axisHorizontal
  doAssert findNodeIndex(nodes2, "page0Txt") < 0
  doAssert findNodeIndex(nodes2, "page1Txt") >= 0  ## selected page subtree reaches node stream (orchestrator integration fix) # frozen leaf: no child recursion
  # SingleChildScroll passthrough: rect equals the child's size.
  let sc = singleChildScroll(id = "scB",
      child = sizedBox(w = 120.0'f32, h = 60.0'f32, id = "scChildB"))
  doAssert sc.kind == wkSingleChildScroll and sc.children.len == 1
  var retained3 = initRetainedStore()
  var nodes3: seq[InteractiveNode] = @[]
  var input3 = UiInputState()
  var reconEvs3: seq[UiEvent] = @[]
  var rects3 = initTable[string, Rect]()
  let scTree = column(id = "scRootB", crossAlign = caaStart, children = @[sc])
  reconcileAndLayout(scTree, 400.0'f32, 300.0'f32, retained3, nodes3, input3,
                     reconEvs3, meas, layoutRects = addr rects3)
  doAssert "scB" in rects3 and "scChildB" in rects3
  doAssert abs(rects3["scB"].w - rects3["scChildB"].w) < 0.001'f32
  doAssert abs(rects3["scB"].h - rects3["scChildB"].h) < 0.001'f32
  doAssert abs(rects3["scB"].w - 120.0'f32) < 0.001'f32
  doAssert abs(rects3["scB"].h - 60.0'f32) < 0.001'f32
  # MouseRegion/FocusScope constructor payloads.
  let mr = mouseRegion(id = "mrB", child = sizedBox(w = 10.0'f32, h = 10.0'f32),
                       cursor = ckPointer)
  doAssert mr.kind == wkMouseRegion and mr.cursor == ckPointer
  let fs1 = focusScope(id = "fsB1", child = sizedBox(w = 10.0'f32, h = 10.0'f32),
                       group = "grpB")
  doAssert fs1.kind == wkFocusScope and fs1.focusGroup == "grpB"
  let fs2 = focusScope(id = "fsB2", child = sizedBox(w = 10.0'f32, h = 10.0'f32))
  doAssert fs2.focusGroup == "fsB2"

proc testUtf8Sanity() =
  let meas = makeMockTextMeasurer()
  let store = initI18nStore()
  doAssert "coração".runeLen == 7 and "€100".runeLen == 4 and "日本語".runeLen == 3
  doAssert abs(intrinsicWidth(text(id = "uCorB", text = "coração"), meas, store) - 49.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uEurB", text = "€100"), meas, store) - 28.0'f32) < 0.01'f32
  doAssert abs(intrinsicWidth(text(id = "uJpnB", text = "日本語"), meas, store) - 21.0'f32) < 0.01'f32


proc runWidgetsParityBTail*() =
  testScrollConstructors()
  testUtf8Sanity()
