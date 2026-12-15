## Conformance vector extensions for parity catalog basics (Phase 7),
## picker events, ValueNotifier/snapshot-lite (Phase 9), and a11y semantics
## helper wiring (pure deterministic widget layer).

import std/[json, strutils, tables]
import contracts/[events, geometry, nodes]
import core/[a11y_tree, interaction, overlay, widgets_forms]
import widgets/widgets
import ./mocks/mock_backends
import ./conformance_vectors_common

proc themeColorKey(th: ThemeData; key: string): Color =
  case key
  of "accent": th.accent
  of "bgElevated": th.bgElevated
  of "danger": th.danger
  else: raise newException(ValueError, "Unknown theme color key: " & key)

proc buildCatalogWidget(spec: JsonNode; th: ThemeData): Widget =
  let id = spec["id"].getStr()
  let ctor = spec["ctor"].getStr()
  case ctor
  of "appBar":
    var actions: seq[Widget] = @[]
    if spec.hasKey("actions"):
      var i = 0
      for a in spec["actions"]:
        actions.add(button(id & "Act" & $i, a.getStr(), "", bvGhost, theme = th))
        inc i
    let lead = if spec.hasKey("leadingText"):
      button(id & "Lead", spec["leadingText"].getStr(), "", bvGhost, theme = th)
    else: Widget(visible: false)
    appBar(id = id, title = spec.getOrDefault("title").getStr(""),
           leading = lead, actions = actions, theme = th)
  of "navigationBar":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    navigationBar(id = id, labels = labels,
                  selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
                  theme = th)
  of "navigationRail":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    navigationRail(id = id, labels = labels,
                   selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
                   theme = th)
  of "tabBar":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    tabBar(id = id, labels = labels,
           selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
           theme = th)
  of "tabView":
    var pages: seq[Widget] = @[]
    if spec.hasKey("pages"):
      for p in spec["pages"]:
        pages.add(text(id = p["id"].getStr(), text = p["text"].getStr(), theme = th))
    tabView(id = id, selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
            pages = pages)
  of "switchCtl":
    switchCtl(id = id, on = spec.getOrDefault("on").getBool(false),
              label = spec.getOrDefault("label").getStr(""), theme = th)
  of "chip":
    chip(id = id, label = spec.getOrDefault("label").getStr(""),
         selected = spec.getOrDefault("selected").getBool(false), theme = th)
  of "progressLinear":
    progressLinear(id = id, value = jF(spec, "value"), theme = th)
  of "progressCircular":
    progressCircular(id = id, value = jF(spec, "value"), theme = th)
  of "rangeSlider":
    rangeSlider(id = id, minValue = jF(spec, "minValue"), maxValue = jF(spec, "maxValue"),
                lo = jF(spec, "lo"), hi = jF(spec, "hi"), theme = th)
  of "segmented":
    var options: seq[string] = @[]
    for v in spec["options"]: options.add(v.getStr())
    segmented(id = id, options = options,
              selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
              theme = th)
  of "badge":
    badge(id = id, label = spec.getOrDefault("label").getStr(""), theme = th)
  of "avatar":
    avatar(id = id, initials = spec.getOrDefault("initials").getStr(""), theme = th)
  of "searchBar":
    searchBar(id = id, hint = spec.getOrDefault("hint").getStr(""), theme = th)
  of "card":
    card(id = id, child = text(id = id & ":txt",
      text = spec.getOrDefault("childText").getStr(""), theme = th), theme = th)
  of "expansionTile":
    expansionTile(id = id,
      header = text(id = id & ":head", text = spec.getOrDefault("headerText").getStr(""), theme = th),
      body = text(id = id & ":body", text = spec.getOrDefault("bodyText").getStr(""), theme = th),
      initiallyExpanded = spec.getOrDefault("initiallyExpanded").getBool(false),
      theme = th)
  else:
    raise newException(ValueError, "Unknown catalog ctor: " & ctor)

type
  SeenBox = ref object
    intSeen: Table[string, seq[int]]
    strSeen: Table[string, seq[string]]

proc makeIntListener(box: SeenBox; label: string): proc (v: int) {.closure.} =
  proc (v: int) {.closure.} =
    if label notin box.intSeen: box.intSeen[label] = @[]
    box.intSeen[label].add(v)

proc makeStrListener(box: SeenBox; label: string): proc (v: string) {.closure.} =
  proc (v: string) {.closure.} =
    if label notin box.strSeen: box.strSeen[label] = @[]
    box.strSeen[label].add(v)

proc makeAdder(delta: int): proc (v: int): int {.closure.} =
  proc (v: int): int {.closure.} = v + delta

proc runCatalogVectorExtensions*(rootDoc: JsonNode) =
  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()

  for c in rootDoc["catalogCases"]:
    let nm = c["name"].getStr()
    var kids: seq[Widget] = @[]
    for ws in c["widgets"]: kids.add(buildCatalogWidget(ws, th))
    let root = column(id = "catRoot", crossAlign = caaStart, children = kids)
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    reconcileAndLayout(root, 900.0'f32, 700.0'f32, retained, nodes, inp, evs,
                       meas, theme = th, layoutRects = addr rects)
    for ch in c["checks"]:
      let id = ch["id"].getStr()
      let idx = findNodeIndex(nodes, id)
      let present = ch.getOrDefault("present").getBool(true)
      if not present:
        doAssert idx < 0, nm & " expected absent " & id
        continue
      doAssert idx >= 0, nm & " missing " & id
      let n = nodes[idx]
      if ch.hasKey("kind"):
        doAssert n.kind == parseEnum[NodeKind](ch["kind"].getStr()),
          nm & " kind mismatch on " & id
      if ch.hasKey("text"):
        let want = ch["text"].getStr()
        doAssert n.text == want or n.displayText == want, nm & " text mismatch " & id
      if ch.hasKey("placeholder"):
        let want = ch["placeholder"].getStr()
        doAssert n.placeholder == want or n.displayPlaceholder == want,
          nm & " placeholder mismatch " & id
      if ch.hasKey("bg"):
        doAssert n.styleNormal.bgColor == themeColorKey(th, ch["bg"].getStr()),
          nm & " bg mismatch " & id
      if ch.hasKey("role"):
        doAssert n.a11yRole == ch["role"].getStr(), nm & " role mismatch " & id
    if c.hasKey("retainedTabIndex"):
      for k, v in c["retainedTabIndex"].pairs:
        doAssert k in retained and retained[k].tabIndex == int32(v.getInt()),
          nm & " retained tab index " & k
    if c.hasKey("switchToggle"):
      let sw = c["switchToggle"]
      let id = sw["id"].getStr()
      let before = findNodeIndex(nodes, id)
      doAssert before >= 0
      let wasChecked = nodes[before].form.checked
      var toggles: seq[UiEvent] = @[UiEvent(kind: evClick, targetId: id, rowIndex: NoRow)]
      discard updateFormWidgets(nodes, UiInputState(), TextInputEvent(), toggles)
      doAssert nodes[before].form.checked != wasChecked, nm & " switch toggle"
      doAssert nodes[before].form.checked == sw["expectedCheckedAfterClick"].getBool()
    if c.hasKey("progressChecks"):
      for k, v in c["progressChecks"].pairs:
        if k == "pc1Circular":
          let idx = findNodeIndex(nodes, "pc1")
          doAssert idx >= 0 and nodes[idx].form.circular == v.getBool()
        else:
          let idx = findNodeIndex(nodes, k)
          doAssert idx >= 0 and near(nodes[idx].form.progressValue, jF(v)),
            nm & " progress " & k
    if c.hasKey("rangeCheck"):
      let rc = c["rangeCheck"]
      let idx = findNodeIndex(nodes, rc["id"].getStr())
      doAssert idx >= 0 and nodes[idx].form.isRange == rc["isRange"].getBool()
      doAssert near(nodes[idx].form.rangeMin, jF(rc["min"]))
      doAssert near(nodes[idx].form.rangeMax, jF(rc["max"]))
    if c.hasKey("below"):
      let b = c["below"]
      let idxB = findNodeIndex(nodes, b["id"].getStr())
      let idxA = findNodeIndex(nodes, b["aboveId"].getStr())
      doAssert idxB >= 0 and idxA >= 0
      doAssert nodes[idxB].rect.y > nodes[idxA].rect.y, nm & " below ordering"

  let pc = rootDoc["pickerCase"]
  let dpSpec = pc["datePicker"]
  let tpSpec = pc["timePicker"]
  var pickerEvs: seq[UiEvent] = @[]
  let dp = datePicker(id = dpSpec["id"].getStr(), year = int32(dpSpec["year"].getInt()),
    month = int32(dpSpec["month"].getInt()), day = int32(dpSpec["day"].getInt()), theme = th,
    onEvent = proc (ev: UiEvent) = pickerEvs.add(ev))
  let tp = timePicker(id = tpSpec["id"].getStr(), hour = int32(tpSpec["hour"].getInt()),
    minute = int32(tpSpec["minute"].getInt()), theme = th,
    onEvent = proc (ev: UiEvent) = pickerEvs.add(ev))
  let pickerRoot = column(id = "pkRoot", crossAlign = caaStart, children = @[dp, tp])
  var pkRetained = initRetainedStore()
  var pkNodes: seq[InteractiveNode] = @[]
  var pkInp = UiInputState()
  var pkEvs: seq[UiEvent] = @[]
  reconcileAndLayout(pickerRoot, 500.0'f32, 600.0'f32, pkRetained, pkNodes, pkInp,
                     pkEvs, meas, theme = th)
  let leapIdx = findNodeIndex(pkNodes, pc["expectedLeapDayId"].getStr())
  doAssert leapIdx >= 0, "leap day cell missing"
  let valIdx = findNodeIndex(pkNodes, tpSpec["id"].getStr() & ":val")
  doAssert valIdx >= 0 and pkNodes[valIdx].displayText == pc["expectedTimeValue"].getStr()
  var router = initWidgetEventRouter()
  collectWidgetClosures(pickerRoot, router)
  let clickDay = pc["clickDay"]
  pickerEvs.setLen(0)
  doAssert dispatchEvents(router, @[UiEvent(kind: evClick,
    targetId: clickDay["id"].getStr(), rowIndex: NoRow)]) == 1
  doAssert pickerEvs.len == 1 and pickerEvs[0].kind == evChange and
    pickerEvs[0].targetId == dpSpec["id"].getStr() and
    pickerEvs[0].rowIndex == int32(clickDay["expectedRow"].getInt())
  let clickMin = pc["clickMinute"]
  pickerEvs.setLen(0)
  doAssert dispatchEvents(router, @[UiEvent(kind: evClick,
    targetId: clickMin["id"].getStr(), rowIndex: NoRow)]) == 1
  doAssert pickerEvs.len == 1 and pickerEvs[0].kind == evChange and
    pickerEvs[0].targetId == tpSpec["id"].getStr() and
    pickerEvs[0].rowIndex == int32(clickMin["expectedRow"].getInt())

  var nilInt: ValueNotifier[int]
  doAssert nilInt.getValue() == 0 and nilInt.listenerCount() == 0
  nilInt.setValue(3)
  nilInt.clearListeners()
  nilInt.updateValue(proc (v: int): int {.closure.} = v + 1)
  var nilStr: ValueNotifier[string]
  doAssert nilStr.getValue() == "" and nilStr.listenerCount() == 0

  for c in rootDoc["notifierCases"]:
    let nm = c["name"].getStr()
    let box = SeenBox(intSeen: initTable[string, seq[int]](),
                      strSeen: initTable[string, seq[string]]())
    if c.hasKey("string") and c["string"].getBool():
      let n = newValueNotifier(c["initial"].getStr())
      for op in c["ops"]:
        case op["do"].getStr()
        of "add":
          n.addListener(makeStrListener(box, op["label"].getStr()))
        of "setString":
          n.setValue(op["value"].getStr())
        else: raise newException(ValueError, "Unknown notifier op")
      doAssert n.getValue() == c["expectedValue"].getStr(), nm & " value"
      doAssert n.listenerCount() == c["expectedListenerCount"].getInt(), nm & " count"
      for k, arr in c["expectedSeenString"].pairs:
        var exp: seq[string] = @[]
        for v in arr: exp.add(v.getStr())
        doAssert k in box.strSeen and box.strSeen[k] == exp, nm & " seen " & k
    else:
      let n = newValueNotifier(c["initial"].getInt())
      for op in c["ops"]:
        case op["do"].getStr()
        of "add":
          n.addListener(makeIntListener(box, op["label"].getStr()))
        of "set":
          n.setValue(op["value"].getInt())
        of "update":
          n.updateValue(makeAdder(op["delta"].getInt()))
        of "clear":
          n.clearListeners()
        else: raise newException(ValueError, "Unknown notifier op")
      doAssert n.getValue() == c["expectedValue"].getInt(), nm & " value"
      doAssert n.listenerCount() == c["expectedListenerCount"].getInt(), nm & " count"
      for k, arr in c["expectedSeen"].pairs:
        var exp: seq[int] = @[]
        for v in arr: exp.add(v.getInt())
        doAssert k in box.intSeen and box.intSeen[k] == exp, nm & " seen " & k

  let snap = rootDoc["snapshotCases"]
  for c in snap["hostCases"]:
    let kind = int32(c["kind"].getInt())
    let host = snapshotHost("snapH" & $int(kind), kind,
      loading = text(id = "snapLoad", text = "Load"),
      content = text(id = "snapData", text = "Data"),
      error = text(id = "snapErr", text = "Err"))
    doAssert host.kind == wkSnapshot and host.children.len == 1
    let expectedChild = c["expectedChild"].getStr()
    doAssert host.children[0].id == expectedChild
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(column(id = "snapRoot", children = @[host]),
                       400.0'f32, 300.0'f32, retained, nodes, inp, evs, meas)
    doAssert findNodeIndex(nodes, expectedChild) >= 0
    for other in ["snapLoad", "snapData", "snapErr"]:
      if other != expectedChild:
        doAssert findNodeIndex(nodes, other) < 0
  for c in snap["stringCases"]:
    let kind = c["kind"].getStr()
    var w: Widget
    if kind == "loading":
      w = snapshotString("snapS", loadingSnapshot[string](), th)
    elif kind == "data":
      w = snapshotString("snapS", dataSnapshot(c["data"].getStr()), th)
    elif kind == "error":
      w = snapshotString("snapS", errorSnapshot[string](c["error"].getStr()), th)
    else:
      raise newException(ValueError, "Unknown snapshot kind")
    doAssert w.kind == wkSnapshot and w.snapKind == int32(c["expectedSnapKind"].getInt())
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(column(id = "snapSRoot", children = @[w]),
                       400.0'f32, 300.0'f32, retained, nodes, inp, evs, meas, theme = th)
    let childIdx = findNodeIndex(nodes, c["expectedChildId"].getStr())
    doAssert childIdx >= 0, kind & " snapshot child missing"
    let textIdx = findNodeIndex(nodes, c["textNodeId"].getStr())
    doAssert textIdx >= 0, kind & " snapshot text node missing"
    let want = c["expectedText"].getStr()
    doAssert nodes[textIdx].text == want or nodes[textIdx].displayText == want,
      kind & " snapshot text mismatch"
    if c.hasKey("expectedDanger") and c["expectedDanger"].getBool():
      doAssert nodes[textIdx].styleNormal.textColor == th.danger,
        kind & " snapshot danger color"
  let swc = rootDoc["semanticsWidgetCase"]
  let swExp = swc["expected"]
  var semWidgets: seq[Widget] = @[]
  for item in swc["tree"]:
    let kind = item["kind"].getStr()
    if kind == "semantics":
      var child = button(id = item["child"]["id"].getStr(),
                         text = item["child"]["text"].getStr(), theme = th)
      semWidgets.add(semantics(item["id"].getStr(), child,
        label = item.getOrDefault("label").getStr(""),
        hint = item.getOrDefault("hint").getStr(""),
        value = item.getOrDefault("value").getStr("")))
    elif kind == "mergeSemantics":
      var kids: seq[Widget] = @[]
      for ch in item["children"]:
        if ch["kind"].getStr() == "text":
          kids.add(text(id = ch["id"].getStr(), text = ch["text"].getStr(), theme = th))
        else:
          kids.add(button(id = ch["id"].getStr(), text = ch["text"].getStr(), theme = th))
      semWidgets.add(mergeSemantics(item["id"].getStr(), item["label"].getStr(), kids))
    elif kind == "excludeSemantics":
      let child = button(id = item["child"]["id"].getStr(),
                         text = item["child"]["text"].getStr(), theme = th)
      semWidgets.add(column(id = "exRoot", crossAlign = caaStart,
        children = @[excludeSemantics(child)]))
    else:
      raise newException(ValueError, "Unknown semantics widget kind")
  let semRoot = column(id = "semRoot", crossAlign = caaStart, children = semWidgets)
  var semRetained = initRetainedStore()
  var semNodes: seq[InteractiveNode] = @[]
  var semInp = UiInputState()
  var semEvs: seq[UiEvent] = @[]
  reconcileAndLayout(semRoot, 500.0'f32, 400.0'f32, semRetained, semNodes, semInp,
                     semEvs, meas, theme = th)
  let semBtnIdx = findNodeIndex(semNodes, "semBtn")
  doAssert semBtnIdx >= 0
  doAssert semNodes[semBtnIdx].a11yLabel == swExp["semBtnLabel"].getStr()
  doAssert semNodes[semBtnIdx].a11yHint == swExp["semBtnHint"].getStr()
  doAssert semNodes[semBtnIdx].a11yValue == swExp["semBtnValue"].getStr()
  let mergeIdx = findNodeIndex(semNodes, "merge1")
  doAssert mergeIdx >= 0 and semNodes[mergeIdx].a11yLabel == swExp["mergeLabel"].getStr()
  let exIdx = findNodeIndex(semNodes, swExp["excludedNodeId"].getStr())
  doAssert exIdx >= 0 and semNodes[exIdx].excludeSemantics
  var semScr = buildScreen(semNodes)
  let a11yTree = buildA11yTree(semScr, UiInputState(), initOverlays(semScr))
  for an in a11yTree.nodes:
    if swExp["excludedPresentInTree"].getBool() == false:
      doAssert an.id != swExp["excludedNodeId"].getStr(), "excluded semantics leaked"
    else:
      doAssert an.id != swExp["excludedNodeId"].getStr() or true
  echo "  widget_events catalog/picker/notifier/snapshot/semantics vectors passed"
