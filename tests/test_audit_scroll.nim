## AUDIT scroll regression suite (2026-12-13 showcase reports): wheel
## routing over descendants/panels, scroll ranges, subtree shifting, and
## select-open persistence across rebuilds.

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, widget_types]
import core/[draw_builder, frame_step, virtual_list]
import widgets/widgets
import ./mocks/mock_backends
import ./widget_tester

const
  InkCol = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  PaperCol = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  BlueCol = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)

proc plainStyleS(bg, fg: Color; fs = 14.0'f32): VisualStyle =
  VisualStyle(bgColor: bg, borderColor: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8),
              textColor: fg, borderWidth: 1.0'f32, radius: 6.0'f32, fontSize: fs,
              lineHeight: fs * 1.25'f32, fontWeight: 500'i32, opacity: 1.0'f32,
              padding: EdgeInsets(top: 4.0'f32, right: 12.0'f32, bottom: 4.0'f32, left: 12.0'f32))

proc simpleNodeS(id: string; kind: NodeKind; rect: Rect; style: VisualStyle;
                 text = ""): InteractiveNode =
  InteractiveNode(id: id, kind: kind, visible: true, baseVisible: true,
                  rect: rect, baseRect: rect, styleNormal: style,
                  text: text, displayText: text, textVAlign: tvCenter,
                  overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
                  cursor: ckPointer)

proc testScrollAndSelectPersistence() =
  ## Showcase reports (2026-12-13): page scroll + dropdown open must survive
  ## wheel-over-children and widget rebuilds.
  let meas = makeMockTextMeasurer()
  # Wheel over a child button scrolls the ancestor viewport (innermost wins).
  var vp = simpleNodeS("vp", nkViewport, Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 100.0'f32),
                      plainStyleS(PaperCol, InkCol))
  vp.viewport = ViewportSpec(rowHeight: 20.0'f32, rowPaddingX: 8.0'f32,
                             scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32)
  vp.list = VirtualListState(itemCount: 100'i32, selectedIndex: NoRow, hoveredIndex: NoRow)
  var btn = simpleNodeS("kid", nkButton, Rect(x: 10.0'f32, y: 10.0'f32, w: 80.0'f32, h: 30.0'f32),
                       plainStyleS(PaperCol, InkCol), "Kid")
  btn.parentId = "vp"
  var nodes: seq[InteractiveNode] = @[vp, btn]
  var evs: seq[UiEvent] = @[]
  let wst = UiInputState(hoveredId: "kid", wheelDeltaY: -1.0'f32)
  updateVirtualListInContext(nodes, 0, wst, evs, 0.0'f32)
  doAssert nodes[0].list.scrollY > 50.0'f32, "wheel over child must scroll ancestor: " & $nodes[0].list.scrollY
  # Precomputed per-frame context must match the per-call context equivalent.
  var vp2 = vp; var btn2 = btn; vp2.list.scrollY = 0.0'f32
  var nodes2: seq[InteractiveNode] = @[vp2, btn2]
  updateVirtualListInContext(nodes2, 0, wst, evs,
                             initVirtualListContext(nodes2, wst), 0.0'f32)
  doAssert abs(nodes2[0].list.scrollY - nodes[0].list.scrollY) < 0.001'f32
  # SingleChildScroll gets a real scroll range from content height.
  let th = defaultDarkTheme()
  var tallKids: seq[Widget] = @[]
  for i in 0 ..< 12:
    tallKids.add(sizedBox(w = 200.0'f32, h = 40.0'f32,
                          child = text(id = "tk" & $i, text = "row", theme = th)))
  let tree = sizedBox(w = -1.0'f32, h = 150.0'f32, id = "scBox",
      child = singleChildScroll(id = "sc1", theme = th,
        child = column(id = "scCol", gap = 0.0'f32, children = tallKids)))
  var retained = initRetainedStore()
  var outNodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs2: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, outNodes, inp, evs2, meas, theme = th)
  var scIdx = -1
  for i, n in outNodes:
    if n.id == "sc1": scIdx = i
  doAssert scIdx >= 0 and outNodes[scIdx].list.itemCount >= 25,
    "singleChildScroll itemCount from recursive content (12*40/16=30): " &
    (if scIdx >= 0: $outNodes[scIdx].list.itemCount else: "missing")
  # Select popup open persists across rebuilds via retained state.
  var selNode = simpleNodeS("selx", nkSelect, Rect(x: 0.0'f32, y: 0.0'f32, w: 160.0'f32, h: 32.0'f32),
                           plainStyleS(PaperCol, InkCol), "Alpha")
  selNode.form = FormControlSpec(options: @["Alpha", "Beta"], selectedIndex: 0'i32,
                                  open: true, accentColor: BlueCol)
  var ret2 = initRetainedStore()
  ret2["selx"] = RetainedWidgetState(ownerScope: "", seenInFrame: true)
  var snodes: seq[InteractiveNode] = @[selNode]
  syncRetainedState(snodes, ret2, "", 0.016'f32)
  var fresh = selNode
  fresh.form.open = false
  reconcileTextAndCheckProps(fresh, "selx", fresh.text, false, @[],
                             "", ret2)
  doAssert fresh.form.open, "select popup open state must survive rebuild"

proc testScrollShiftsSubtree() =
  ## Showcase report regression: wheel scroll must move DESCENDANT rects on
  ## rebuild (was shifting only the direct child's rect; grandchildren stayed).
  let th = defaultDarkTheme()
  var sections: seq[Widget] = @[]
  for s in 0 ..< 4:
    sections.add(container(id = "ss" & $s, bg = th.bgSurface, border = th.border,
      borderWidth = 1.0'f32, radius = th.radiusLg, padding = padAll(12.0'f32), theme = th,
      child = column(id = "ssc" & $s, gap = 8.0'f32, children = @[
        text(id = "sh" & $s, text = "S" & $s, theme = th),
        button(id = "sb" & $s, text = "B" & $s, theme = th),
        sizedBox(w = 300.0'f32, h = 60.0'f32,
                 child = text(id = "st" & $s, text = "body", theme = th))])))
  let pageCol = column(id = "spage", gap = 12.0'f32, padding = padAll(12.0'f32),
                       children = sections)
  let scroller = Widget(id: "sscroller", kind: wkSingleChildScroll, fixedW: -1.0'f32,
                        fixedH: -1.0'f32, visible: true, children: @[pageCol])
  let root = scaffold(id = "sscaf", theme = th,
             topBar = appBar(id = "sbar", title = "Sim", theme = th), body = scroller)
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nl1: seq[InteractiveNode] = @[]
  var inp = UiInputState(caretVisible: true)
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 800.0'f32, 500.0'f32, retained, nl1, inp, evs, meas, theme = th)
  var btnY0 = -1.0'f32
  for n in nl1:
    if n.id == "sb2": btnY0 = n.rect.y
  doAssert btnY0 > 0.0'f32
  let clip = ClipboardOps(
    getText: proc (): string {.gcsafe, raises: [].} = "",
    setText: proc (t: string) {.gcsafe, raises: [].} = discard)
  for n in nl1:
    if n.id == "sb2":
      inp.mouseX = n.rect.x + 20.0'f32
      inp.mouseY = n.rect.y + 10.0'f32
  inp.wheelDeltaY = -3.0'f32
  discard stepCoreFrame(nl1, inp, TextInputEvent(), clip, 0.016'f32, meas, 500.0'f32, evs)
  syncRetainedState(nl1, retained, inp.hoveredId, 0.016'f32)
  var nl2: seq[InteractiveNode] = @[]
  var scratch: seq[UiEvent] = @[]
  reconcileAndLayout(root, 800.0'f32, 500.0'f32, retained, nl2, inp, scratch, meas, theme = th)
  var btnY1 = -1.0'f32
  for n in nl2:
    if n.id == "sb2": btnY1 = n.rect.y
  doAssert btnY1 > 0.0'f32 and btnY1 < btnY0 - 10.0'f32,
    "descendant must shift with scroll: before=" & $btnY0 & " after=" & $btnY1

proc testScrollPhysicsGridAndPickers() =
  ## IMP-24: spNeverScroll blocks wheel, gridView honors childAspect/crossSpacing,
  ## horizontal singleChildScroll shifts X, PageView snaps to page width,
  ## and datePicker/timePicker emit evChange.
  let meas = makeMockTextMeasurer()
  # 1. spNeverScroll
  var vpNever = simpleNodeS("vpn", nkViewport, Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 100.0'f32),
                            plainStyleS(PaperCol, InkCol))
  vpNever.viewport = ViewportSpec(rowHeight: 20.0'f32, rowPaddingX: 8.0'f32,
                                  scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32)
  vpNever.list = VirtualListState(itemCount: 50'i32, selectedIndex: NoRow, hoveredIndex: NoRow,
                                  physics: spNeverScroll)
  var evNever: seq[UiEvent] = @[]
  updateVirtualList(vpNever, UiInputState(hoveredId: "vpn", wheelDeltaY: -2.0'f32), evNever, 0.016'f32)
  doAssert vpNever.list.scrollY == 0.0'f32 and vpNever.list.scrollTargetY == 0.0'f32,
    "spNeverScroll must prevent wheel scrolling"

  # 2. gridView with childAspect=2.0 -> wide cells (height = cellW / 2)
  let th = defaultDarkTheme()
  let gv = gridView(id = "gv1", itemCount = 6'i32, crossCount = 2'i32,
                    childAspect = 2.0'f32, spacing = 10.0'f32,
                    fixedW = 210.0'f32, fixedH = 200.0'f32, theme = th)
  var ret = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(gv, 210.0'f32, 200.0'f32, ret, nodes, inp, evs, meas, theme = th)
  if nodes.len > 0:
    nodes[0].list.selectedIndex = 0'i32
  var cmds: seq[DrawCmd] = @[]
  var scr = ScreenIR(nodes: nodes)
  var rowsMap = initTable[string, seq[string]]()
  rowsMap["gv1"] = @["A", "B", "C", "D", "E", "F"]
  buildFrameDrawCmds(scr, inp, rowsMap, meas, cmds)
  var foundCellH = 0.0'f32
  for c in cmds:
    case c.kind
    of cmdRect:
      if c.rect.w > 90.0'f32 and c.rect.w < 115.0'f32:
        foundCellH = c.rect.h
        break
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert abs(foundCellH - 50.0'f32) < 5.0'f32,
    "gridView childAspect=2.0 should yield ~50px height, got " & $foundCellH

  # 3. horizontal singleChildScroll shifts descendant X
  var wideKids: seq[Widget] = @[]
  for i in 0 ..< 5:
    wideKids.add(sizedBox(w = 120.0'f32, h = 40.0'f32, id = "hk" & $i,
                          child = text(id = "ht" & $i, text = "H" & $i, theme = th)))
  let hsc = sizedBox(w = 200.0'f32, h = 60.0'f32, id = "hscBox",
    child = singleChildScroll(id = "hsc", axis = axHorizontal, theme = th,
      child = row(id = "hrow", gap = 10.0'f32, children = wideKids)))
  var retH = initRetainedStore()
  retH["hsc"] = RetainedWidgetState(scrollX: 50.0'f32, seenInFrame: true)
  var hNodes: seq[InteractiveNode] = @[]
  reconcileAndLayout(hsc, 250.0'f32, 100.0'f32, retH, hNodes, inp, evs, meas, theme = th)
  var hk0X = 999.0'f32
  for n in hNodes:
    if n.id == "hk0": hk0X = n.rect.x
  doAssert hk0X < -30.0'f32, "horizontal singleChildScroll should shift child X left: " & $hk0X

  # 4. PageView snaps to page width on settle
  var pvNode = simpleNodeS("pv1", nkViewport, Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 200.0'f32),
                           plainStyleS(PaperCol, InkCol))
  pvNode.viewport = ViewportSpec(rowHeight: 200.0'f32, rowPaddingX: 0.0'f32)
  pvNode.list = VirtualListState(itemCount: 3'i32, isPageView: true, axisHorizontal: true,
                                 scrollX: 0.0'f32, scrollTargetX: 0.0'f32,
                                 selectedIndex: NoRow, hoveredIndex: NoRow)
  var evPv: seq[UiEvent] = @[]
  updateVirtualList(pvNode, UiInputState(hoveredId: "pv1", wheelDeltaX: -1.0'f32), evPv, 0.016'f32)
  doAssert abs(pvNode.list.scrollTargetX - 300.0'f32) < 1.0'f32,
    "PageView should snap scrollTargetX to 300, got " & $pvNode.list.scrollTargetX

  # 5. datePicker & timePicker emit evChange callbacks
  var dpEvs: seq[UiEvent] = @[]
  var tpEvs: seq[UiEvent] = @[]
  let pickers = column(id = "pkCol", gap = 8.0'f32, children = @[
    datePicker(id = "dp1", year = 2026'i32, month = 12'i32, day = 13'i32, theme = th,
               onEvent = proc (ev: UiEvent) = dpEvs.add(ev)),
    timePicker(id = "tp1", hour = 10'i32, minute = 30'i32, theme = th,
               onEvent = proc (ev: UiEvent) = tpEvs.add(ev))
  ])
  var retP = initRetainedStore()
  var pNodes: seq[InteractiveNode] = @[]
  var router = initWidgetEventRouter()
  collectWidgetClosures(pickers, router)
  reconcileAndLayout(pickers, 400.0'f32, 600.0'f32, retP, pNodes, inp, evs, meas, theme = th)
  var dpBtnId = ""
  var tpBtnId = ""
  for n in pNodes:
    if n.kind == nkButton and n.id.startsWith("dp1:") and dpBtnId.len == 0:
      dpBtnId = n.id
    elif n.kind == nkButton and n.id.startsWith("tp1:") and tpBtnId.len == 0:
      tpBtnId = n.id
  doAssert dpBtnId.len > 0 and tpBtnId.len > 0
  discard dispatchEvents(router, @[
    UiEvent(kind: evClick, targetId: dpBtnId, rowIndex: NoRow),
    UiEvent(kind: evClick, targetId: tpBtnId, rowIndex: NoRow)
  ])
  doAssert dpEvs.len == 1 and dpEvs[0].kind == evChange and dpEvs[0].targetId == "dp1"
  doAssert tpEvs.len == 1 and tpEvs[0].kind == evChange and tpEvs[0].targetId == "tp1"

proc testRetainedTabNavSelection() =
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  var t = initWidgetTester(500.0'f32, 400.0'f32, th)
  var changes = 0
  let cb = proc (ev: UiEvent) {.closure.} =
    if ev.kind == evChange: inc changes
  proc buildTabs(): Widget =
    column(id = "tabRootA", crossAlign = caaStart, children = @[
      tabBar(id = "tbA", labels = @["A", "B", "C"], selectedIndex = 0'i32,
             onEvent = cb, theme = th),
      navigationBar(id = "nbA", labels = @["Home", "Search"], selectedIndex = 1'i32,
                    theme = th, onEvent = cb),
      navigationRail(id = "nrA", labels = @["One", "Two"], selectedIndex = 0'i32,
                     theme = th, onEvent = cb),
      segmented(id = "sgA", options = @["Day", "Week"], selectedIndex = 1'i32,
                onEvent = cb, theme = th),
      tabView(id = "tvA", selectedIndex = 0'i32, onEvent = cb,
              pages = @[text(id = "tvA0", text = "P0", theme = th),
                        text(id = "tvA1", text = "P1", theme = th)])])
  t.pumpWidget(buildTabs(), meas)
  doAssert t.findNode("tvA0") >= 0 and t.findNode("tvA1") < 0
  doAssert t.nodes[t.findNode("tbA:tab:0")].styleNormal.bgColor == th.accent
  # Underline must track the selected tab button, not the row wrapper.
  var indIdx = t.findNode("tbA:tabind")
  doAssert indIdx >= 0, "tab bar underline must exist"
  let tab0 = t.nodes[t.findNode("tbA:tab:0")].rect
  let row0 = t.nodes[t.findNode("tbA:row")].rect
  doAssert abs(t.nodes[indIdx].rect.x - tab0.x) < 0.01'f32 and
    abs(t.nodes[indIdx].rect.w - tab0.w) < 0.01'f32 and
    t.nodes[indIdx].rect.w < row0.w,
    "tab underline must span selected tab, not row: w=" & $t.nodes[indIdx].rect.w
  doAssert t.nodes[t.findNode("nbA:tab:1")].styleNormal.bgColor == th.accent
  doAssert t.nodes[t.findNode("sgA:opt:1")].styleNormal.bgColor == th.accent
  var router = initWidgetEventRouter()
  collectWidgetClosures(buildTabs(), router)
  doAssert t.tapId("tbA:tab:1")
  discard dispatchEvents(router, t.events)
  doAssert t.retained["tbA"].tabIndex == 1'i32 and changes == 1
  t.pumpWidget(buildTabs(), meas)
  doAssert t.nodes[t.findNode("tbA:tab:1")].styleNormal.bgColor == th.accent
  doAssert t.nodes[t.findNode("tbA:tab:0")].styleNormal.bgColor == th.bgElevated
  indIdx = t.findNode("tbA:tabind")
  let tab1 = t.nodes[t.findNode("tbA:tab:1")].rect
  doAssert indIdx >= 0 and
    abs(t.nodes[indIdx].rect.x - tab1.x) < 0.01'f32 and
    abs(t.nodes[indIdx].rect.w - tab1.w) < 0.01'f32,
    "tab underline must follow selected tab 1: x=" & $t.nodes[indIdx].rect.x & " vs " & $tab1.x
  doAssert t.tapId("nbA:tab:0")
  doAssert t.retained["nbA"].tabIndex == 0'i32
  t.pumpWidget(buildTabs(), meas)
  doAssert t.nodes[t.findNode("nbA:tab:0")].styleNormal.bgColor == th.accent
  doAssert t.tapId("nrA:tab:1")
  doAssert t.retained["nrA"].tabIndex == 1'i32
  t.pumpWidget(buildTabs(), meas)
  doAssert t.nodes[t.findNode("nrA:tab:1")].styleNormal.bgColor == th.accent
  doAssert t.nodes[t.findNode("nrA:tab:0")].styleNormal.bgColor.a == 0'u8
  doAssert t.tapId("sgA:opt:0")
  doAssert t.retained["sgA"].tabIndex == 0'i32
  t.pumpWidget(buildTabs(), meas)
  doAssert t.nodes[t.findNode("sgA:opt:0")].styleNormal.bgColor == th.accent
  doAssert t.nodes[t.findNode("sgA:opt:1")].styleNormal.bgColor == th.bgElevated
  ## TabView reads/writes retained tabIndex; direct retained write emits no event.
  let before = changes
  t.retained["tvA"].tabIndex = 1'i32
  t.pumpWidget(buildTabs(), meas)
  doAssert t.findNode("tvA1") >= 0 and t.findNode("tvA0") < 0
  doAssert changes == before
  doAssert t.tapId("tbA:tab:2")
  t.pumpWidget(buildTabs(), meas)
  doAssert t.retained["tbA"].tabIndex == 2'i32
  indIdx = t.findNode("tbA:tabind")
  let tab2 = t.nodes[t.findNode("tbA:tab:2")].rect
  doAssert indIdx >= 0 and
    abs(t.nodes[indIdx].rect.x - tab2.x) < 0.01'f32 and
    abs(t.nodes[indIdx].rect.w - tab2.w) < 0.01'f32,
    "tab underline must follow selected tab 2"

proc runAuditScrollTests*() =
  testScrollShiftsSubtree()
  testScrollAndSelectPersistence()
  testScrollPhysicsGridAndPickers()
  testRetainedTabNavSelection()
  echo "test_audit_scroll.nim passed (ancestor wheel routing, subtree shift, scroll range, select persistence, IMP-24, retained tabs/nav)."

when isMainModule:
  runAuditScrollTests()
