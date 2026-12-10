## Conformance runner helpers for `spec/conformance/test_widget_layout_v1.json` & `test_widget_reconciler_v1.json`.

import std/[json, tables]
import contracts/[events, geometry, nodes]
import core/[interaction, ir_loader]
import widgets/widgets
import ./mocks/mock_backends

const
  SuiteWidgetLayoutJson = staticRead("../spec/conformance/test_widget_layout_v1.json")
  SuiteWidgetReconcileJson = staticRead("../spec/conformance/test_widget_reconciler_v1.json")

proc jWFloat(n: JsonNode; def = 0.0'f32): float32 =
  if n == nil: def
  elif n.kind == JInt: float32(n.getBiggestInt())
  elif n.kind == JFloat: float32(n.getFloat())
  else: def

proc parseMainAlign(s: string): MainAxisAlignment =
  case s
  of "start": maaStart
  of "center": maaCenter
  of "end": maaEnd
  of "spaceBetween": maaSpaceBetween
  of "spaceAround": maaSpaceAround
  of "spaceEvenly": maaSpaceEvenly
  else: maaStart

proc parseCrossAlign(s: string): CrossAxisAlignment =
  case s
  of "start": caaStart
  of "center": caaCenter
  of "end": caaEnd
  of "stretch": caaStretch
  else: caaCenter

proc parseWidgetNode(j: JsonNode; theme: ThemeData): Widget =
  let kindStr = j["kind"].getStr()
  let id = j.getOrDefault("id").getStr()
  let fw = if j.hasKey("fixedW"): jWFloat(j["fixedW"]) else: -1.0'f32
  let fh = if j.hasKey("fixedH"): jWFloat(j["fixedH"]) else: -1.0'f32
  var pad = EdgeInsets()
  if j.hasKey("padding"):
    let pj = j["padding"]
    pad = padTRBL(jWFloat(pj.getOrDefault("top")), jWFloat(pj.getOrDefault("right")),
                  jWFloat(pj.getOrDefault("bottom")), jWFloat(pj.getOrDefault("left")))
  var ch: seq[Widget] = @[]
  if j.hasKey("children"):
    for idx in 0 ..< j["children"].len: ch.add(parseWidgetNode(j["children"][idx], theme))
  elif j.hasKey("child"):
    ch.add(parseWidgetNode(j["child"], theme))

  case kindStr
  of "row":
    row(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
        mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
        crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("center")),
        fixedW = fw, fixedH = fh, children = ch)
  of "column":
    column(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
           mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
           crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("stretch")),
           fixedW = fw, fixedH = fh, children = ch)
  of "stack":
    stack(id = id, padding = pad, alignX = jWFloat(j.getOrDefault("alignX")),
          alignY = jWFloat(j.getOrDefault("alignY")), fixedW = fw, fixedH = fh, children = ch)
  of "expanded":
    expanded(flex = int32(j.getOrDefault("flex").getInt(1)),
             child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "flexible":
    flexible(flex = int32(j.getOrDefault("flex").getInt(1)),
             child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "padding":
    padding(pad = pad, child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "align":
    align(alignX = jWFloat(j.getOrDefault("alignX"), 0.5'f32),
          alignY = jWFloat(j.getOrDefault("alignY"), 0.5'f32),
          child = if ch.len > 0: ch[0] else: sizedBox(), id = id, fixedW = fw, fixedH = fh)
  of "sizedBox":
    sizedBox(w = fw, h = fh, child = if ch.len > 0: ch[0] else: Widget(visible: false), id = id)
  of "container":
    container(id = id, padding = pad, fixedW = fw, fixedH = fh, theme = theme,
              child = if ch.len > 0: ch[0] else: Widget(visible: false))
  of "divider":
    divider(id = id, thickness = if fh > 0.0'f32: fh else: 1.0'f32, theme = theme)
  of "text":
    text(id = id, text = j.getOrDefault("text").getStr(),
         fontSize = jWFloat(j.getOrDefault("fontSize"), 13.0'f32),
         fixedW = fw, fixedH = fh, theme = theme)
  of "button":
    button(id = id, text = j.getOrDefault("text").getStr(), fixedW = fw, fixedH = fh, theme = theme)
  of "textInput":
    textInput(id = id, text = j.getOrDefault("text").getStr(), fixedW = fw,
              fixedH = if fh >= 0.0'f32: fh else: 34.0'f32, theme = theme)
  of "checkbox":
    checkbox(id = id, checked = j.getOrDefault("checked").getBool(false),
             label = j.getOrDefault("text").getStr(), fixedW = fw,
             fixedH = if fh >= 0.0'f32: fh else: 28.0'f32, theme = theme)
  of "virtualList":
    virtualList(id = id, itemCount = int32(j.getOrDefault("itemCount").getInt(0)),
                rowHeight = jWFloat(j.getOrDefault("rowHeight"), 28.0'f32), fixedW = fw, fixedH = fh, theme = theme)
  of "customViewport":
    customViewport(id = id, fixedW = fw, fixedH = fh, theme = theme)
  of "scaffold":
    let topW = if ch.len > 0: ch[0] else: Widget(visible: false)
    let sideW = if ch.len > 1: ch[1] else: Widget(visible: false)
    let bodyW = if ch.len > 2: ch[2] else: Widget(visible: false)
    let stW = if ch.len > 3: ch[3] else: Widget(visible: false)
    scaffold(id = id, theme = theme, topBar = topW, sidebar = sideW, body = bodyW, statusBar = stW)
  of "bakedView":
    bakedView(id = id, bakedScreenId = j.getOrDefault("bakedScreenId").getStr(), fixedW = fw, fixedH = fh)
  else:
    sizedBox(w = fw, h = fh, id = id)

proc runWidgetLayoutV1Suite*() =
  let rootDoc = parseJson(SuiteWidgetLayoutJson)
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    let winW = jWFloat(c["window"]["w"])
    let winH = jWFloat(c["window"]["h"])
    var bakedMap = initTable[string, ScreenIR]()
    if c.hasKey("bakedScreens"):
      for bk, bv in c["bakedScreens"].pairs:
        bakedMap[bk] = parseScreenIr($bv)
    let wRoot = parseWidgetNode(c["root"], th)
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    reconcileAndLayout(wRoot, winW, winH, retained, nodes, input, evs, meas,
                       theme = th, bakedScreens = bakedMap, layoutRects = addr rects)
    for k, expR in c["expectedRects"].pairs:
      let got = if k in rects: rects[k] else: nodes[findNodeIndex(nodes, k)].rect
      doAssert abs(got.x - jWFloat(expR["x"])) <= 0.01'f32, cname & "." & k & " x mismatch: " & $got.x
      doAssert abs(got.y - jWFloat(expR["y"])) <= 0.01'f32, cname & "." & k & " y mismatch: " & $got.y
      doAssert abs(got.w - jWFloat(expR["w"])) <= 0.01'f32, cname & "." & k & " w mismatch: " & $got.w
      doAssert abs(got.h - jWFloat(expR["h"])) <= 0.01'f32, cname & "." & k & " h mismatch: " & $got.h
    if c.hasKey("expectedZBefore"):
      for pi in 0 ..< c["expectedZBefore"].len:
        let pair = c["expectedZBefore"][pi]
        let iA = findNodeIndex(nodes, pair[0].getStr())
        let iB = findNodeIndex(nodes, pair[1].getStr())
        doAssert iA >= 0 and iB >= 0 and nodes[iA].zOrder < nodes[iB].zOrder, cname & " zOrder mismatch"
  echo "  [13/14] widget_layout_v1 passed"

proc runWidgetReconcilerV1Suite*() =
  let rootDoc = parseJson(SuiteWidgetReconcileJson)
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let winW = jWFloat(c["window"]["w"])
    let winH = jWFloat(c["window"]["h"])
    let txt = c["initialText"].getStr()
    let rowCnt = int32(c["listItemCount"].getInt())
    let rowH = jWFloat(c["listRowHeight"])
    proc build(withInput: bool): Widget =
      var items: seq[Widget] = @[]
      if withInput: items.add(textInput(id = "inFilter", text = txt, theme = th))
      items.add(checkbox(id = "chkRetain", checked = false, label = "Opt", theme = th))
      items.add(expanded(child = virtualList(id = "vList", itemCount = rowCnt, rowHeight = rowH, theme = th)))
      column(id = "colRec", gap = 8.0'f32, padding = padAll(10.0'f32), children = items)

    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState(focusedId: "inFilter", hoveredId: "chkRetain")
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(build(true), winW, winH, retained, nodes, input, evs, meas, theme = th)
    let inIdx = findNodeIndex(nodes, "inFilter")
    let chkIdx = findNodeIndex(nodes, "chkRetain")
    let vlIdx = findNodeIndex(nodes, "vList")
    nodes[inIdx].caretRuneIdx = int32(c["initialCaretRuneIdx"].getInt())
    nodes[inIdx].selectionAnchor = int32(c["initialSelectionAnchor"].getInt())
    nodes[inIdx].scrollOffsetX = jWFloat(c["initialScrollOffsetX"])
    nodes[chkIdx].form.checked = true
    nodes[vlIdx].list.scrollY = jWFloat(c["initialScrollY"])
    nodes[vlIdx].list.selectedIndex = int32(c["initialSelectedRow"].getInt())
    syncRetainedState(nodes, retained, "chkRetain", 0.05'f32)

    reconcileAndLayout(build(true), winW + 80.0'f32, winH + 60.0'f32, retained, nodes, input, evs, meas, theme = th)
    let expR = c["expectedRetainedAfterRebuild"]
    let in2 = findNodeIndex(nodes, "inFilter")
    let chk2 = findNodeIndex(nodes, "chkRetain")
    let vl2 = findNodeIndex(nodes, "vList")
    doAssert nodes[in2].caretRuneIdx == int32(expR["caretRuneIdx"].getInt())
    doAssert nodes[in2].selectionAnchor == int32(expR["selectionAnchor"].getInt())
    doAssert abs(nodes[in2].scrollOffsetX - jWFloat(expR["scrollOffsetX"])) <= 0.01'f32
    doAssert nodes[chk2].form.checked and retained["chkRetain"].hoverT > 0.1'f32
    doAssert abs(nodes[vl2].list.scrollY - jWFloat(expR["scrollY"])) <= 0.01'f32
    doAssert nodes[vl2].list.selectedIndex == int32(expR["selectedRow"].getInt())
    doAssert input.focusedId == expR["focusedId"].getStr()

    evs.setLen(0)
    reconcileAndLayout(build(false), winW + 80.0'f32, winH + 60.0'f32, retained, nodes, input, evs, meas, theme = th)
    let expS = c["expectedAfterSweep"]
    doAssert input.focusedId == expS["focusedId"].getStr()
    doAssert ("inFilter" in retained) == expS["inRetained"].getBool()
    doAssert evs.len == 1 and evs[0].kind == evBlur and evs[0].targetId == "inFilter"
  echo "  [14/14] widget_reconciler_v1 passed"
