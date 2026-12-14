## Conformance runner helpers for `spec/conformance/test_widget_layout_v1.json` & `test_widget_reconciler_v1.json`.

import std/[json, tables]
import contracts/[events, geometry, nodes, style, typography_types, widget_types]
import core/[interaction, ir_loader]
import widgets/widgets
import ./mocks/mock_backends

const
  SuiteWidgetLayoutJson = staticRead("../spec/conformance/test_widget_layout_v1.json")
  SuiteWidgetReconcileJson = staticRead("../spec/conformance/test_widget_reconciler_v1.json")
  SuiteWidgetFormsJson = staticRead("../spec/conformance/test_widget_forms_v1.json")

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

proc parseTextAlign(s: string): TextAlign =
  case s
  of "center": taCenter
  of "right": taRight
  else: taLeft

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
  of "wrap":
    wrap(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
         mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
         crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("start")),
         fixedW = fw, fixedH = fh, children = ch)
  of "spacer":
    spacer(id = id)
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
  of "table":
    var cols: seq[TableColSpec] = @[]
    if j.hasKey("columns"):
      for ci in 0 ..< j["columns"].len:
        let cj = j["columns"][ci]
        cols.add(TableColSpec(title: cj.getOrDefault("title").getStr(),
                              width: jWFloat(cj.getOrDefault("width")),
                              align: parseTextAlign(cj.getOrDefault("align").getStr("left")),
                              sortable: cj.getOrDefault("sortable").getBool(true)))
    var rows: seq[seq[string]] = @[]
    if j.hasKey("rows"):
      for ri in 0 ..< j["rows"].len:
        var row: seq[string] = @[]
        for vi in 0 ..< j["rows"][ri].len:
          row.add(j["rows"][ri][vi].getStr())
        rows.add(row)
    table(id = id, columns = cols, rows = rows,
          headerHeight = jWFloat(j.getOrDefault("headerHeight"), 30.0'f32),
          rowHeight = jWFloat(j.getOrDefault("rowHeight"), 24.0'f32),
          fixedW = fw, fixedH = fh, theme = theme)
  of "textArea":
    textArea(id = id, text = j.getOrDefault("text").getStr(),
             placeholder = j.getOrDefault("placeholder").getStr(),
             fixedW = fw, fixedH = fh, theme = theme)
  of "richText":
    var spans: seq[RichSpan] = @[]
    if j.hasKey("spans"):
      for si in 0 ..< j["spans"].len:
        let sj = j["spans"][si]
        spans.add(RichSpan(text: sj.getOrDefault("text").getStr(),
                           i18nKey: sj.getOrDefault("i18nKey").getStr(),
                           bold: sj.getOrDefault("bold").getBool(false),
                           italic: sj.getOrDefault("italic").getBool(false),
                           code: sj.getOrDefault("code").getBool(false),
                           underline: sj.getOrDefault("underline").getBool(false),
                           href: sj.getOrDefault("href").getStr()))
    richText(id = id, spans = spans, fixedW = fw, fixedH = fh, theme = theme)
  of "radio":
    radio(id = id, checked = j.getOrDefault("checked").getBool(false),
          label = j.getOrDefault("text").getStr(),
          group = j.getOrDefault("group").getStr(), fixedW = fw, fixedH = fh, theme = theme)
  of "select":
    var opts: seq[string] = @[]
    if j.hasKey("options"):
      for oi in 0 ..< j["options"].len:
        opts.add(j["options"][oi].getStr())
    select(id = id, options = opts,
           selectedIndex = int32(j.getOrDefault("selectedIndex").getInt(0)),
           fixedW = fw, fixedH = fh, theme = theme)
  of "slider":
    slider(id = id, minValue = jWFloat(j.getOrDefault("sliderMin")),
           maxValue = jWFloat(j.getOrDefault("sliderMax"), 100.0'f32),
           step = jWFloat(j.getOrDefault("sliderStep")),
           value = jWFloat(j.getOrDefault("sliderValue")),
           fixedW = fw, fixedH = fh, theme = theme)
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
  echo "  widget_layout_v1 passed"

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

    var retained = initRetainedStore(); var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState(focusedId: "inFilter", hoveredId: "chkRetain"); var evs: seq[UiEvent] = @[]
    reconcileAndLayout(build(true), winW, winH, retained, nodes, input, evs, meas, theme = th)
    let (inIdx, chkIdx, vlIdx) = (findNodeIndex(nodes, "inFilter"), findNodeIndex(nodes, "chkRetain"), findNodeIndex(nodes, "vList"))
    nodes[inIdx].caretRuneIdx = int32(c["initialCaretRuneIdx"].getInt())
    nodes[inIdx].selectionAnchor = int32(c["initialSelectionAnchor"].getInt())
    nodes[inIdx].scrollOffsetX = jWFloat(c["initialScrollOffsetX"])
    nodes[chkIdx].form.checked = true
    nodes[vlIdx].list.scrollY = jWFloat(c["initialScrollY"])
    nodes[vlIdx].list.selectedIndex = int32(c["initialSelectedRow"].getInt())
    syncRetainedState(nodes, retained, "chkRetain", 0.05'f32)
    reconcileAndLayout(build(true), winW + 80.0'f32, winH + 60.0'f32, retained, nodes, input, evs, meas, theme = th)
    let expR = c["expectedRetainedAfterRebuild"]
    let (in2, chk2, vl2) = (findNodeIndex(nodes, "inFilter"), findNodeIndex(nodes, "chkRetain"), findNodeIndex(nodes, "vList"))
    doAssert nodes[in2].caretRuneIdx == int32(expR["caretRuneIdx"].getInt()) and
             nodes[in2].selectionAnchor == int32(expR["selectionAnchor"].getInt()) and
             abs(nodes[in2].scrollOffsetX - jWFloat(expR["scrollOffsetX"])) <= 0.01'f32
    doAssert nodes[chk2].form.checked and retained["chkRetain"].hoverT > 0.1'f32
    doAssert abs(nodes[vl2].list.scrollY - jWFloat(expR["scrollY"])) <= 0.01'f32 and
             nodes[vl2].list.selectedIndex == int32(expR["selectedRow"].getInt()) and
             input.focusedId == expR["focusedId"].getStr()

    evs.setLen(0)
    reconcileAndLayout(build(false), winW + 80.0'f32, winH + 60.0'f32, retained, nodes, input, evs, meas, theme = th)
    let expS = c["expectedAfterSweep"]
    doAssert input.focusedId == expS["focusedId"].getStr()
    doAssert ("inFilter" in retained) == expS["inRetained"].getBool()
    doAssert evs.len == 1 and evs[0].kind == evBlur and evs[0].targetId == "inFilter"
  if rootDoc.hasKey("sliderSelectCases"):
    for sc in rootDoc["sliderSelectCases"]:
      let (winW, winH) = (jWFloat(sc["window"]["w"]), jWFloat(sc["window"]["h"]))
      let tree = column(id = "colForm", gap = 8.0'f32, padding = padAll(10.0'f32), children = @[
        slider(id = "sl1", minValue = 0.0'f32, maxValue = 1.0'f32, value = 0.2'f32, theme = th),
        select(id = "sel1", options = @["A", "B", "C"], selectedIndex = 0'i32, theme = th),
        expanded(child = virtualList(id = "vl1", itemCount = 50'i32, rowHeight = 24.0'f32, theme = th))])
      var ret = initRetainedStore(); var nds: seq[InteractiveNode] = @[]
      var inp = UiInputState(); var fEvs: seq[UiEvent] = @[]
      reconcileAndLayout(tree, winW, winH, ret, nds, inp, fEvs, meas, theme = th)
      nds[findNodeIndex(nds, "sl1")].form.sliderValue = jWFloat(sc["sliderValue"])
      let selIdx = findNodeIndex(nds, "sel1")
      nds[selIdx].form.selectedIndex = int32(sc["selectIndex"].getInt())
      nds[selIdx].form.open = sc["selectOpen"].getBool()
      nds[findNodeIndex(nds, "vl1")].list.scrollY = jWFloat(sc["scrollY"])
      syncRetainedState(nds, ret, "", 0.016'f32)
      reconcileAndLayout(tree, winW + 20.0'f32, winH, ret, nds, inp, fEvs, meas, theme = th)
      let (s2, sel2, v2) = (findNodeIndex(nds, "sl1"), findNodeIndex(nds, "sel1"), findNodeIndex(nds, "vl1"))
      doAssert abs(nds[s2].form.sliderValue - jWFloat(sc["sliderValue"])) < 0.01'f32
      doAssert nds[sel2].form.selectedIndex == int32(sc["selectIndex"].getInt()) and
               nds[sel2].form.open == sc["selectOpen"].getBool()
      doAssert abs(nds[v2].list.scrollY - jWFloat(sc["scrollY"])) < 0.01'f32
  echo "  widget_reconciler_v1 passed"

proc nodeKindName(k: NodeKind): string =
  case k
  of nkPanel: "nkPanel"
  of nkButton: "nkButton"
  of nkTextInput: "nkTextInput"
  of nkViewport: "nkViewport"
  of nkTextArea: "nkTextArea"
  of nkRichText: "nkRichText"
  of nkTable: "nkTable"
  of nkCheckbox: "nkCheckbox"
  of nkRadio: "nkRadio"
  of nkSelect: "nkSelect"
  of nkSlider: "nkSlider"
  of nkSwitch: "nkSwitch"
  of nkProgress: "nkProgress"
  of nkIcon: "nkIcon"
  of nkDocument: "nkDocument"

proc runWidgetFormsV1Suite*() =
  let rootDoc = parseJson(SuiteWidgetFormsJson)
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    let wRoot = parseWidgetNode(c["root"], th)
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    reconcileAndLayout(wRoot, jWFloat(c["window"]["w"]), jWFloat(c["window"]["h"]),
                       retained, nodes, input, evs, meas,
                       theme = th, layoutRects = addr rects)
    for k, expR in c["expectedRects"].pairs:
      let got = if k in rects: rects[k] else: nodes[findNodeIndex(nodes, k)].rect
      doAssert abs(got.x - jWFloat(expR["x"])) <= 0.01'f32, cname & "." & k & " x: " & $got.x
      doAssert abs(got.y - jWFloat(expR["y"])) <= 0.01'f32, cname & "." & k & " y: " & $got.y
      doAssert abs(got.w - jWFloat(expR["w"])) <= 0.01'f32, cname & "." & k & " w: " & $got.w
      doAssert abs(got.h - jWFloat(expR["h"])) <= 0.01'f32, cname & "." & k & " h: " & $got.h
    if c.hasKey("expectedNodes"):
      for k, expN in c["expectedNodes"].pairs:
        let idx = findNodeIndex(nodes, k)
        doAssert idx >= 0, cname & "." & k & " node missing"
        let n = nodes[idx]
        doAssert nodeKindName(n.kind) == expN["kind"].getStr(), cname & "." & k & " kind"
        if expN.hasKey("rowCount"):
          doAssert n.tableState.rows.len == expN["rowCount"].getInt(), cname & "." & k & " rows"
          doAssert n.table.columns.len == expN["columnCount"].getInt(), cname & "." & k & " cols"
          doAssert abs(n.table.headerHeight - jWFloat(expN["headerHeight"])) <= 0.01'f32
          doAssert abs(n.table.rowHeight - jWFloat(expN["rowHeight"])) <= 0.01'f32
        if expN.hasKey("checked"):
          doAssert n.form.checked == expN["checked"].getBool(), cname & "." & k & " checked"
        if expN.hasKey("radioGroup"):
          doAssert n.form.radioGroup == expN["radioGroup"].getStr(), cname & "." & k & " group"
        if expN.hasKey("selectedIndex"):
          doAssert n.form.selectedIndex == int32(expN["selectedIndex"].getInt()), cname & "." & k & " selIdx"
        if expN.hasKey("optionCount"):
          doAssert n.form.options.len == expN["optionCount"].getInt(), cname & "." & k & " options"
        if expN.hasKey("sliderValue"):
          doAssert abs(n.form.sliderValue - jWFloat(expN["sliderValue"])) <= 0.01'f32, cname & "." & k & " sliderValue: " & $n.form.sliderValue
          doAssert abs(n.form.sliderMin - jWFloat(expN["sliderMin"])) <= 0.01'f32
          doAssert abs(n.form.sliderMax - jWFloat(expN["sliderMax"])) <= 0.01'f32
          doAssert abs(n.form.sliderStep - jWFloat(expN["sliderStep"])) <= 0.01'f32
        if expN.hasKey("text"):
          doAssert n.text == expN["text"].getStr(), cname & "." & k & " text: " & n.text
        if expN.hasKey("spanCount"):
          doAssert n.spans.len == expN["spanCount"].getInt(), cname & "." & k & " spans"
  echo "  widget_forms_v1 passed"

const SuiteWidgetEventsJson = staticRead("../spec/conformance/test_widget_events_v1.json")

proc parseUiEventKind(s: string): UiEventKind =
  case s
  of "click": evClick
  of "mouseEnter": evMouseEnter
  of "mouseLeave": evMouseLeave
  of "focus": evFocus
  of "blur": evBlur
  of "change": evChange
  of "submit": evSubmit
  of "listSelect": evListSelect
  of "overlayOpen": evOverlayOpen
  of "overlayClose": evOverlayClose
  of "linkClick": evLinkClick
  else: evClick

type FiredRef = ref object
  items: seq[string]

proc labelHandler(label: string; fired: FiredRef): WidgetEventHandler =
  let lab = label
  result = proc (ev: UiEvent) {.closure.} =
    fired.items.add(lab)

proc runWidgetEventsV1Suite*() =
  ## ADR-008 portable router semantics (Phase 17): exact > kind wildcard,
  ## replace-on-register, unregister, unhandled fires nothing.
  let rootDoc = parseJson(SuiteWidgetEventsJson)
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    var router = initWidgetEventRouter()
    let fired = FiredRef(items: @[])
    for si in 0 ..< c["steps"].len:
      let step = c["steps"][si]
      let op = step["do"].getStr()
      case op
      of "register", "registerKind":
        let handler = labelHandler(step["label"].getStr(), fired)
        if op == "register":
          router.registerEvent(step.getOrDefault("id").getStr(),
                               parseUiEventKind(step["kind"].getStr()), handler)
        else:
          router.registerKindEvent(parseUiEventKind(step["kind"].getStr()), handler)
      of "unregister":
        let removed = router.unregisterEvent(step.getOrDefault("id").getStr(),
                                             parseUiEventKind(step["kind"].getStr()))
        doAssert removed == step.getOrDefault("expectRemoved").getBool(),
          cname & " unregister mismatch"
      of "dispatch":
        let ev = UiEvent(kind: parseUiEventKind(step["kind"].getStr()),
                         targetId: step.getOrDefault("targetId").getStr(),
                         rowIndex: NoRow)
        doAssert router.dispatchEvent(ev) == step.getOrDefault("expectHandled").getBool(),
          cname & " dispatch handled mismatch at step " & $si
      of "expectFired":
        var expFired: seq[string] = @[]
        for fi in 0 ..< step["labels"].len:
          expFired.add(step["labels"][fi].getStr())
        doAssert fired.items == expFired, cname & " fired mismatch: " & $fired.items & " vs " & $expFired
      else:
        doAssert false, cname & " unknown op " & op
  echo "  widget_events_v1 passed"

const SuiteWidgetWrapJson = staticRead("../spec/conformance/test_widget_wrap_v1.json")

proc runWidgetWrapV1Suite*() =
  ## Phase 17 wkWrap greedy flow layout rects.
  let rootDoc = parseJson(SuiteWidgetWrapJson)
  let meas = makeMockTextMeasurer()
  let th = defaultDarkTheme()
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    reconcileAndLayout(parseWidgetNode(c["root"], th), jWFloat(c["window"]["w"]), jWFloat(c["window"]["h"]),
                       retained, nodes, input, evs, meas,
                       theme = th, layoutRects = addr rects)
    for k, expR in c["expectedRects"].pairs:
      let got = if k in rects: rects[k] else: nodes[findNodeIndex(nodes, k)].rect
      doAssert abs(got.x - jWFloat(expR["x"])) <= 0.01'f32, cname & "." & k & " x: " & $got.x
      doAssert abs(got.y - jWFloat(expR["y"])) <= 0.01'f32, cname & "." & k & " y: " & $got.y
      doAssert abs(got.w - jWFloat(expR["w"])) <= 0.01'f32, cname & "." & k & " w: " & $got.w
      doAssert abs(got.h - jWFloat(expR["h"])) <= 0.01'f32, cname & "." & k & " h: " & $got.h
  echo "  widget_wrap_v1 passed"
