## AUDIT scroll regression suite (2026-12-13 showcase reports): wheel
## routing over descendants/panels, scroll ranges, subtree shifting, and
## select-open persistence across rebuilds.

import std/[math, tables]
import contracts/[events, geometry, i18n_types, nodes, style, widget_types]
import core/[frame_step, virtual_list]
import widgets/widgets
import ./mocks/mock_backends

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

proc runAuditScrollTests*() =
  testScrollShiftsSubtree()
  testScrollAndSelectPersistence()
  echo "test_audit_scroll.nim passed (ancestor wheel routing, subtree shift, scroll range, select persistence)."

when isMainModule:
  runAuditScrollTests()
