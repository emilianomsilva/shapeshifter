## Direct behavioral coverage for widget-layer modules previously exercised
## only through the widgets barrel (part B: router/navigator/reconciler/document).

import std/tables
import contracts/[animation_types, events, geometry, nodes, style, typography_types, widget_types]
import core/document_view
import widgets/[document_widget, event_router, navigator, reconciler_mount,
                reconciler_state, widgets_core]
import ./mocks/mock_backends

const
  Ink = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  Paper = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc nodeIndex(nodes: openArray[InteractiveNode]; id: string): int =
  result = -1
  for i, n in nodes:
    if n.id == id: return i

proc testEventRouterAndNavigator() =
  var router = initWidgetEventRouter()
  var exact = 0
  var generic = 0
  var wild = 0
  router.registerEvent("btn", evClick, proc (ev: UiEvent) {.closure.} = inc exact)
  router.registerWidgetEvent("btn", proc (ev: UiEvent) {.closure.} = inc generic)
  router.registerKindEvent(evClick, proc (ev: UiEvent) {.closure.} = inc wild)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "btn")) and
           exact == 1 and generic == 0 and wild == 0
  doAssert router.unregisterEvent("btn", evClick) and not router.unregisterEvent("btn", evClick)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "btn")) and
           generic == 1 and wild == 0
  doAssert router.dispatchEvent(UiEvent(kind: evChange, targetId: "btn")) and generic == 2
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "other")) and wild == 1
  doAssert router.dispatchEvents(@[UiEvent(kind: evClick, targetId: "btn"),
    UiEvent(kind: evClick, targetId: "other"), UiEvent(kind: evChange, targetId: "other")]) == 2
  doAssert generic == 3 and wild == 2
  router.registerEvent("btn", evClick, proc (ev: UiEvent) {.closure.} = exact = 99)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "btn")) and exact == 99
  clearWidgetEvents(router)
  doAssert not router.dispatchEvent(UiEvent(kind: evClick, targetId: "btn"))
  var presses = 0
  var anyEv = 0
  proc onPressB() {.closure.} = inc presses
  proc onEventB(ev: UiEvent) {.closure.} = inc anyEv
  var tree = Widget(id: "root", kind: wkRow, visible: true, children: @[
    button(id = "b1", text = "Ping", onPress = onPressB, onEvent = onEventB)])
  collectWidgetClosures(tree, router)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "b1")) and presses == 1 and
           anyEv == 0
  doAssert router.dispatchEvent(UiEvent(kind: evChange, targetId: "b1")) and anyEv == 1
  var router2 = initWidgetEventRouter()
  router2.registerKindEvent(evClick, proc (ev: UiEvent) {.closure.} = inc wild)
  rebuildWidgetClosures(tree, router2)
  doAssert not router2.dispatchEvent(UiEvent(kind: evClick, targetId: "gone"))
  doAssert router2.dispatchEvent(UiEvent(kind: evClick, targetId: "b1")) and presses == 2
  var stack = initRouteStack("")
  doAssert stack.len == 0 and routeTop(stack) == "" and popRoute(stack) == ""
  stack = initRouteStack("home")
  pushRoute(stack, "settings")
  pushRoute(stack, "")
  doAssert stack == @["home", "settings"] and routeTop(stack) == "settings"
  doAssert popRoute(stack) == "settings" and stack == @["home"]
  replaceRoute(stack, "profile")
  doAssert routeTop(stack) == "profile" and stack.len == 1
  doAssert popRoute(stack) == "profile" and popRoute(stack) == ""
  replaceRoute(stack, "first")
  pushRoute(stack, "detail")
  replaceRoute(stack, "other")
  doAssert stack == @["first", "other"]
  let th = defaultDarkTheme()
  let nav = navigator("nav", "a", @[text(id = "a", text = "A"), text(id = "b", text = "B")])
  doAssert nav.kind == wkNavigator and nav.initialRoute == "a" and nav.children.len == 2 and
           nav.fixedW == -1.0'f32
  let dlg = dialog("dlg", text(id = "body", text = "B"), title = "Ação", triggerId = "btn",
    open = true, theme = th)
  doAssert dlg.kind == wkDialog and dlg.overlayOpen and dlg.hasOverlayOpen and
           dlg.triggerId == "btn" and dlg.children.len == 1 and
           dlg.children[0].kind == wkColumn and dlg.children[0].children[0].id == "dlg:title" and
           dlg.styleNormal.shadow.blurRadius > 0.0'f32
  doAssert dialog("dlg2", text(id = "b2", text = "X")).children[0].id == "b2"
  let sheet = bottomSheet("sh", text(id = "c", text = "C"), open = false, theme = th)
  doAssert sheet.kind == wkBottomSheet and not sheet.overlayOpen and sheet.hasOverlayOpen and
           sheet.children.len == 1 and sheet.styleNormal.shadow.blurRadius > 0.0'f32
  let menu = popupMenu("pm", @["Ação", "€100"], open = true, theme = th)
  doAssert menu.kind == wkPopupMenu and menu.overlayOpen and menu.children.len == 1 and
           menu.children[0].kind == wkColumn and menu.children[0].children.len == 2 and
           menu.children[0].children[0].id == "pm:item:0" and
           menu.children[0].children[0].text == "Ação" and
           menu.children[0].children[0].variant == bvGhost and
           menu.children[0].styleNormal.shadow.blurRadius > 0.0'f32
  let tip = toolTip("tip", text(id = "c", text = "C"), "Dica", triggerId = "trg", open = false)
  doAssert tip.kind == wkTooltip and tip.text == "Dica" and tip.triggerId == "trg" and
           not tip.overlayOpen and tip.hasOverlayOpen and tip.children.len == 1

proc testReconcilerStateMountAndDocument() =
  var ret = initRetainedStore()
  let empty = emptyIconSpec()
  doAssert ret.len == 0 and empty.kind == ikNone and empty.source == iksVector and
           empty.paths.len == 0 and empty.viewBoxW == 1.0'f32
  var mounts = 0
  var inp = InteractiveNode(id: "in", kind: nkTextInput, text: "Ação", visible: true)
  reconcileTextAndCheckProps(inp, "in", "Ação", false, @[], "", ret,
    mountHook = proc () {.closure.} = inc mounts)
  doAssert mounts == 1 and inp.caretRuneIdx == 4'i32 and ret["in"].hasTextInit and
           ret["in"].textValue == "Ação" and ret["in"].caretRuneIdx == 4'i32
  inp.text = "Ação editada"
  inp.caretRuneIdx = 7'i32
  inp.selectionAnchor = 2'i32
  syncRetainedState([inp], ret)
  doAssert ret["in"].textValue == "Ação editada" and ret["in"].caretRuneIdx == 7'i32 and
           ret["in"].selectionAnchor == 2'i32
  var inp2 = InteractiveNode(id: "in", kind: nkTextInput, text: "Ação", visible: true)
  reconcileTextAndCheckProps(inp2, "in", "Ação", false, @[], "", ret,
    mountHook = proc () {.closure.} = inc mounts)
  doAssert inp2.text == "Ação editada" and inp2.caretRuneIdx == 7'i32 and
           inp2.selectionAnchor == 2'i32 and mounts == 1
  var chk = InteractiveNode(id: "chk", kind: nkCheckbox, visible: true)
  reconcileTextAndCheckProps(chk, "chk", "", false, @[], "", ret)
  chk.form.checked = true
  syncRetainedState([chk], ret)
  var chk2 = InteractiveNode(id: "chk", kind: nkCheckbox, visible: true)
  reconcileTextAndCheckProps(chk2, "chk", "", false, @[], "", ret)
  doAssert chk2.form.checked
  var sel = InteractiveNode(id: "sel", kind: nkSelect, visible: true,
    form: FormControlSpec(options: @["A", "B"], selectedIndex: 0'i32))
  reconcileTextAndCheckProps(sel, "sel", "", false, @[], "", ret)
  sel.form.selectedIndex = 1'i32
  sel.form.open = true
  syncRetainedState([sel], ret)
  var sel2 = InteractiveNode(id: "sel", kind: nkSelect, visible: true,
    form: FormControlSpec(options: @["A", "B"], selectedIndex: 0'i32))
  reconcileTextAndCheckProps(sel2, "sel", "", false, @[], "", ret)
  doAssert sel2.form.selectedIndex == 1'i32 and sel2.form.open and
           sel2.text == "B" and sel2.displayText == "B"
  var hoverRet = initRetainedStore()
  hoverRet["hb"] = RetainedWidgetState(ownerScope: "", seenInFrame: true)
  var hbn = InteractiveNode(id: "hb", kind: nkButton, visible: true)
  syncRetainedState([hbn], hoverRet, hoveredId = "hb", dt = 0.1'f32)
  doAssert near(hoverRet["hb"].hoverT, 0.8'f32)
  let trans = defaultWidgetTransitions()
  doAssert trans.len == 7 and trans[0].property == tpBackgroundColor and
           near(trans[0].durationSec, 0.16'f32) and near(trans[0].timing.x2, 0.58'f32)
  var baked = ScreenIR(screenId: "b", nodes: @[
    InteractiveNode(id: "b", kind: nkButton, visible: true, text: "Ação",
      rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 100.0'f32, h: 50.0'f32),
      styleNormal: VisualStyle(fontSize: 20.0'f32, lineHeight: 25.0'f32,
        padding: EdgeInsets(top: 4.0'f32, right: 4.0'f32, bottom: 4.0'f32, left: 4.0'f32)))])
  var bakedRet = initRetainedStore()
  var outNodes: seq[InteractiveNode] = @[]
  offsetBakedNodes(baked, "host", Rect(x: 50.0'f32, y: 60.0'f32, w: 100.0'f32, h: 50.0'f32),
    200.0'f32, 100.0'f32, "", bakedRet, outNodes)
  doAssert outNodes.len == 1 and outNodes[0].id == "host__b" and
           outNodes[0].parentId == "host" and outNodes[0].parentClipId == "host"
  doAssert near(outNodes[0].rect.x, 55.0'f32) and near(outNodes[0].rect.y, 65.0'f32) and
           near(outNodes[0].rect.w, 50.0'f32) and near(outNodes[0].rect.h, 25.0'f32)
  doAssert near(outNodes[0].styleNormal.fontSize, 10.0'f32) and
           near(outNodes[0].styleNormal.padding.left, 2.0'f32) and
           outNodes[0].zOrder == 0'i32 and "host__b" in bakedRet
  var seenRet = initRetainedStore()
  seenRet["hidden"] = RetainedWidgetState(ownerScope: "", seenInFrame: false)
  let hiddenTree = Widget(id: "root", kind: wkRow, visible: true, children: @[
    Widget(id: "hidden", kind: wkText, visible: false)])
  markTreeRetainedSeen(hiddenTree, "__w", "", seenRet)
  doAssert seenRet["hidden"].seenInFrame
  let meas = makeMockTextMeasurer()
  let styles = DocStyles(body: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
    fontWeight: 400'i32, textColor: Ink, bgColor: Paper), blockGap: 4.0'f32)
  let blocks = @[
    DocBlock(kind: dbParagraph, anchorId: "top", spans: @[
      RichSpan(text: "Veja "), RichSpan(text: "link", href: "https://x")]),
    DocBlock(kind: dbTaskItem, taskId: "t1", taskChecked: false,
      spans: @[RichSpan(text: "Tarefa")]),
    DocBlock(kind: dbParagraph, anchorId: "end", spans: @[RichSpan(text: "fim")])]
  var docRet = initRetainedStore()
  var docMounts = 0
  let docW = Widget(id: "doc", kind: wkDocument, visible: true, docBlocks: blocks,
    docStyles: styles, docBlocksVersion: 1'i32, docStyleKey: 1'i32,
    onMountHook: proc () {.closure.} = inc docMounts)
  adoptDocumentProps(docRet, "doc", "", docW)
  doAssert docMounts == 1 and docRet["doc"].hasDocInit and
           docRet["doc"].docHost.blocks.len == 3
  var drec = docRet["doc"]
  drec.docHost.scrollY = 5.0'f32
  drec.docHost.hover = DocLinkHit(found: true, blockIdx: 0'i32, spanIdx: 1'i32)
  docRet["doc"] = drec
  adoptDocumentProps(docRet, "doc", "", docW)
  drec = docRet["doc"]
  doAssert drec.docHost.scrollY == 5.0'f32 and drec.docHost.hover.found
  var docW2 = docW
  docW2.docBlocksVersion = 2'i32
  adoptDocumentProps(docRet, "doc", "", docW2)
  drec = docRet["doc"]
  doAssert not drec.docHost.hover.found and drec.docHost.scrollY == 5.0'f32 and
           drec.docHost.blocksVersion == 2'i32 and docMounts == 1
  var docNode = InteractiveNode(id: "doc", kind: nkDocument,
    rect: Rect(x: 10.0'f32, y: 20.0'f32, w: 200.0'f32, h: 60.0'f32),
    styleNormal: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
      fontWeight: 400'i32, textColor: Ink, bgColor: Paper),
    visible: true, disabled: false)
  var nodes = @[docNode]
  var hosts = collectDocumentHosts(nodes, docRet, meas, ldLtr)
  doAssert "doc" in hosts and hosts["doc"].view.valid and
           hosts["doc"].view.totalHeight > 60.0'f32
  var evs: seq[UiEvent] = @[]
  let layout = docRet["doc"].docHost.view.layout
  updateDocumentWidget(nodes, docRet, UiInputState(hoveredId: "doc", wheelDeltaY: -2.0'f32),
    evs, meas, ldLtr)
  let maxScroll = maxDocScrollY(docRet["doc"].docHost.view, 60.0'f32)
  doAssert near(docRet["doc"].docHost.scrollY, maxScroll) and maxScroll > 0.0'f32
  updateDocumentWidget(nodes, docRet,
    UiInputState(focusedId: "doc"), evs, meas, ldLtr, TextInputEvent(keyAction: kaHome))
  doAssert docRet["doc"].docHost.scrollY == 0.0'f32
  updateDocumentWidget(nodes, docRet,
    UiInputState(focusedId: "doc"), evs, meas, ldLtr, TextInputEvent(keyAction: kaDown))
  doAssert near(docRet["doc"].docHost.scrollY, maxScroll)
  updateDocumentWidget(nodes, docRet,
    UiInputState(focusedId: "doc", hoveredId: "doc"), evs, meas, ldLtr,
    TextInputEvent(keyAction: kaHome))
  var linkFrag = layout[0].fragments[0]
  for f in layout[0].fragments:
    if f.href.len > 0: linkFrag = f
  evs.setLen(0)
  updateDocumentWidget(nodes, docRet, UiInputState(hoveredId: "doc",
    mouseX: 10.0'f32 + linkFrag.rect.x + 1.0'f32,
    mouseY: 20.0'f32 + linkFrag.rect.y + 1.0'f32, mouseJustPressed: true),
    evs, meas, ldLtr)
  doAssert nodes[0].cursor == ckPointer and evs.len == 1 and evs[0].kind == evLinkClick and
           evs[0].payload == "https://x" and evs[0].rowIndex == linkFrag.spanIdx and
           near(evs[0].px, 0.0'f32)
  evs.setLen(0)
  let taskRect = layout[1].auxRect
  updateDocumentWidget(nodes, docRet, UiInputState(hoveredId: "doc",
    mouseX: 10.0'f32 + taskRect.x + 2.0'f32,
    mouseY: 20.0'f32 + taskRect.y + 2.0'f32, mouseJustPressed: true),
    evs, meas, ldLtr)
  doAssert nodes[0].cursor == ckPointer and evs.len == 1 and evs[0].kind == evChange and
           evs[0].payload == "t1" and evs[0].rowIndex == 1'i32
  doAssert scrollDocumentToAnchor(nodes, docRet, "doc", "end", meas, ldLtr) and
           near(docRet["doc"].docHost.scrollY, maxScroll)
  doAssert not scrollDocumentToAnchor(nodes, docRet, "doc", "missing", meas, ldLtr)
  var mountScreen = ScreenIR(screenId: "mount", refW1: 400.0'f32, refH1: 300.0'f32, nodes: @[
    InteractiveNode(id: "before", kind: nkPanel, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32), visible: true),
    InteractiveNode(id: "vp", kind: nkPanel, rect: Rect(x: 50.0'f32, y: 60.0'f32, w: 200.0'f32, h: 100.0'f32), visible: true),
    InteractiveNode(id: "old", kind: nkPanel, parentId: "vp", rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 5.0'f32, h: 5.0'f32), visible: true),
    InteractiveNode(id: "after", kind: nkPanel, rect: Rect(x: 0.0'f32, y: 200.0'f32, w: 10.0'f32, h: 10.0'f32), visible: true)])
  var mountRet = initRetainedStore()
  var mountInput = UiInputState()
  var mountEvs: seq[UiEvent] = @[]
  mountWidgetsInViewport(mountScreen, "vp", column(id = "mountRoot", children = @[
    text(id = "mtxt", text = "Olá")]), mountRet, mountInput, mountEvs, meas)
  doAssert nodeIndex(mountScreen.nodes, "old") < 0 and
           nodeIndex(mountScreen.nodes, "mountRoot") >= 0 and
           nodeIndex(mountScreen.nodes, "mtxt") >= 0
  let rootNode = mountScreen.nodes[nodeIndex(mountScreen.nodes, "mountRoot")]
  let txtNode = mountScreen.nodes[nodeIndex(mountScreen.nodes, "mtxt")]
  doAssert rootNode.parentId == "vp" and rootNode.parentClipId == "vp" and
           txtNode.rect.x >= 50.0'f32 and txtNode.rect.y >= 60.0'f32 and
           nodeIndex(mountScreen.nodes, "after") > nodeIndex(mountScreen.nodes, "mtxt")
  for i, n in mountScreen.nodes: doAssert n.zOrder == int32(i)
  mountInput.focusedId = "mtxt"
  mountWidgetsInViewport(mountScreen, "vp", column(id = "mountRoot", children = @[
    text(id = "mtxt2", text = "Novo")]), mountRet, mountInput, mountEvs, meas)
  doAssert nodeIndex(mountScreen.nodes, "mtxt") < 0 and
           nodeIndex(mountScreen.nodes, "mtxt2") >= 0 and mountScreen.nodes.len == 5
  var sawBlur = false
  for e in mountEvs:
    if e.kind == evBlur and e.targetId == "mtxt": sawBlur = true
  doAssert sawBlur and mountInput.focusedId == ""

proc runDirectCoverageWidgetsBTests*() =
  testEventRouterAndNavigator()
  testReconcilerStateMountAndDocument()
  echo "test_direct_coverage_widgets_b.nim passed (direct widgets coverage B)."

when isMainModule:
  runDirectCoverageWidgetsBTests()
