## Conformance vector extensions for ADR-013 icons, STEP-13 BoxFit widget
## wiring, and widgetHint/documentView hydration (pure deterministic core).

import std/[json, strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, style]
import core/[document_view, draw_builder, icon_fallback, interaction, ir_loader]
import widgets/widgets
import ./mocks/mock_backends
import ./conformance_vectors_common
import ./conformance_vectors_views

proc findWidget(w: Widget; id: string): Widget =
  if w.id == id: return w
  for ch in w.children:
    let hit = findWidget(ch, id)
    if hit.id == id: return hit
  result = Widget(id: "", visible: false)

proc runWidgetLayoutVectorExtensions*(rootDoc: JsonNode) =
  let adr013 = rootDoc["adr013"]
  for c in adr013["fallbackCases"]:
    let kind = parseEnum[IconKind](c["kind"].getStr())
    let spec = fallbackIconSpec(kind)
    doAssert spec.kind == kind and spec.source == iksVector
    doAssert near(spec.viewBoxW, 24.0'f32) and near(spec.viewBoxH, 24.0'f32)
    doAssert spec.useCurrentColor
    doAssert spec.mirrorRtl == c["expectedMirrorRtl"].getBool(), c["kind"].getStr() & " mirror"
    if c.hasKey("expectedPaths"):
      doAssert spec.paths.len == c["expectedPaths"].getInt(), c["kind"].getStr() & " paths"
    if c.hasKey("expectedPathsMin"):
      doAssert spec.paths.len >= c["expectedPathsMin"].getInt()
    for op in spec.paths:
      doAssert op.points.len >= 4 and op.points.len mod 2 == 0
      for v in op.points:
        doAssert v >= -0.01'f32 and v <= 1.01'f32, "icon fallback out of range"

  for c in adr013["drawCases"]:
    let nm = c["name"].getStr()
    let rect = jRect(c["rect"])
    let node = InteractiveNode(id: "iconVec", kind: nkIcon, visible: true,
      baseVisible: true, rect: rect, baseRect: rect,
      styleNormal: VisualStyle(textColor: jColor(c["textColor"]),
        fontSize: 14.0'f32, lineHeight: 18.0'f32, fontWeight: 500'i32,
        opacity: 1.0'f32),
      icon: jIconSpec(c["spec"]))
    var scr = buildScreen(@[node])
    if c["direction"].getStr() == "rtl":
      scr.direction = ldRtl
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](),
                       makeMockTextMeasurer(), cmds)
    assertCmdTags(cmds, c["expectedCommands"], nm)
    if c.hasKey("expectedPath"):
      doAssert cmds[0].kind == cmdPath
      let ep = c["expectedPath"]
      doAssert pathView(cmds[0]).points.len == ep["pointsLen"].getInt()
      doAssert near(pathView(cmds[0]).points[0], jF(ep["firstX"])) and
        near(pathView(cmds[0]).points[1], jF(ep["firstY"])), nm & " first point"
      doAssert near(pathView(cmds[0]).strokeWidth, jF(ep["strokeWidth"]))
      doAssert pathView(cmds[0]).strokeColor == jColor(ep["strokeColor"])
      doAssert pathView(cmds[0]).closed == ep["closed"].getBool()
    if c.hasKey("expectedText"):
      doAssert cmds[0].kind == cmdText
      let et = c["expectedText"]
      doAssert textView(cmds[0]).text == et["text"].getStr()
      doAssert near(textView(cmds[0]).x, jF(et["x"])) and near(textView(cmds[0]).y, jF(et["y"]))
      doAssert near(textView(cmds[0]).lineHeight, jF(et["lineHeight"]))
      doAssert near(textView(cmds[0]).fontSize, jF(et["fontSize"]))
      doAssert textView(cmds[0]).fontWeight == int32(et["fontWeight"].getInt())
      doAssert textView(cmds[0]).fontRole == int32(et["fontRole"].getInt())
      doAssert textView(cmds[0]).monospace == et["monospace"].getBool()
      doAssert near(textView(cmds[0]).letterSpacing, jF(et["letterSpacing"]))
      doAssert textView(cmds[0]).color == jColor(et["color"])
    if c.hasKey("expectedImage"):
      doAssert cmds[0].kind == cmdImage
      let ei = c["expectedImage"]
      doAssert imageView(cmds[0]).imageId == ei["imageId"].getStr()
      assertRectNear(imageView(cmds[0]).imageRect, jRect(ei["rect"]), nm & " image rect")
      doAssert imageView(cmds[0]).hasSrcRect == ei["hasSrcRect"].getBool()
      assertRectNear(imageView(cmds[0]).srcRect, jRect(ei["srcRect"]), nm & " srcRect")
      if ei.hasKey("whiteTint") and ei["whiteTint"].getBool():
        doAssert imageView(cmds[0]).tint == Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()
  for c in rootDoc["boxFitWidgetCases"]:
    let nm = c["name"].getStr()
    let fit = parseBoxFit(c["fit"].getStr())
    var root: Widget
    var nodeId = "img"
    if c["mode"].getStr() == "fittedBox":
      nodeId = "fbImg"
      root = column(id = "fitRoot", crossAlign = caaStart, children = @[
        sizedBox(w = jF(c["boxW"]), h = jF(c["boxH"]), id = "fbBox",
          child = fittedBox(fit = fit, id = "fb",
            child = imageWidget(id = "fbImg", imgId = c["imgId"].getStr(),
              w = 300.0'f32, h = 50.0'f32, fit = bfContain, theme = th)))])
    else:
      root = column(id = "fitRoot", crossAlign = caaStart, children = @[
        imageWidget(id = "img", imgId = c["imgId"].getStr(),
          w = jF(c["w"]), h = jF(c["h"]), fit = fit, theme = th)])
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(root, 400.0'f32, 300.0'f32, retained, nodes, inp, evs, meas, theme = th)
    let idx = findNodeIndex(nodes, nodeId)
    doAssert idx >= 0, nm & " node missing"
    doAssert nodes[idx].fit == fit, nm & " fit"
    assertRectNear(nodes[idx].rect, jRect(c["expectedNodeRect"]), nm & " node rect")
    var images: seq[ImageAsset] = @[]
    let asset = c.getOrDefault("imageAsset")
    if asset != nil and asset.kind == JObject:
      images.add(ImageAsset(id: c["imgId"].getStr(), mimeType: "image/png",
        dataBase64: "", width: int32(asset["width"].getInt()),
        height: int32(asset["height"].getInt())))
    var n = nodes[idx]
    n.parentId = ""; n.parentClipId = ""
    var scr = buildScreen(@[n], images)
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), meas, cmds)
    assertCmdTags(cmds, c["expectedCommands"], nm)
    var imgIdx = -1
    for i in 0 ..< cmds.len:
      if cmds[i].kind == cmdImage: imgIdx = i
    doAssert imgIdx >= 0, nm & " image cmd missing"
    let ei = c["expectedImage"]
    assertRectNear(imageView(cmds[imgIdx]).imageRect, jRect(ei["rect"]), nm & " image rect")
    doAssert imageView(cmds[imgIdx]).hasSrcRect == ei["hasSrcRect"].getBool()
    assertRectNear(imageView(cmds[imgIdx]).srcRect, jRect(ei["srcRect"]), nm & " srcRect")

  let hc = rootDoc["hydrationCase"]
  let exp = hc["expected"]
  let screen = parseScreenIrJson(hc["screen"])
  var saved = 0
  var actions = initTable[string, proc () {.closure.}]()
  let actionId = exp["actionId"].getStr()
  actions[actionId] = proc () {.closure.} = inc saved
  let tree = hydrateWidgetTree(screen, actions, th)
  doAssert tree.kind == parseEnum[WidgetKind](exp["rootKind"].getStr()),
    "hydrate root kind"
  doAssert tree.id == exp["rootId"].getStr()
  let scrollW = findWidget(tree, exp["scrollId"].getStr())
  doAssert scrollW.kind == wkSingleChildScroll, "hydrate scroll wrapper"
  let btnId = exp["buttonId"].getStr()
  let btnW = findWidget(tree, btnId)
  doAssert btnW.kind == wkButton and btnW.text == "Salvar ação"
  let docId = exp["docNodeId"].getStr()
  let docW = findWidget(tree, docId)
  doAssert docW.kind == wkDocument
  doAssert docW.docBlocks.len == exp["docBlockCount"].getInt()
  var router = initWidgetEventRouter()
  collectWidgetClosures(tree, router)
  doAssert dispatchEvents(router, @[UiEvent(kind: evClick, targetId: btnId,
                                            rowIndex: NoRow)]) == 1
  doAssert saved == 1, "hydrated action callback did not fire"

  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 900.0'f32, 700.0'f32, retained, nodes, inp, evs, meas, theme = th)
  let btnIdx = findNodeIndex(nodes, btnId)
  doAssert btnIdx >= 0 and nodes[btnIdx].kind == nkButton
  doAssert nodes[btnIdx].styleNormal.bgColor == th.accent, "primary variant theme"
  let chkId = exp["checkboxId"].getStr()
  let chkIdx = findNodeIndex(nodes, chkId)
  doAssert chkIdx >= 0 and nodes[chkIdx].kind == nkCheckbox
  doAssert nodes[chkIdx].form.checked == exp["checked"].getBool()
  let progId = exp["progressId"].getStr()
  let progIdx = findNodeIndex(nodes, progId)
  doAssert progIdx >= 0 and nodes[progIdx].kind == nkProgress
  doAssert near(nodes[progIdx].form.progressValue, jF(exp["progressValue"]))
  let docIdx = findNodeIndex(nodes, docId)
  doAssert docIdx >= 0 and nodes[docIdx].kind == nkDocument

  var hosts = collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert docId in hosts, "document host not collected"
  let host = hosts[docId]
  doAssert host.blocks.len == exp["docBlockCount"].getInt()
  var docTexts: seq[string] = @[]
  for t in exp["docTexts"]: docTexts.add(t.getStr())
  doAssert host.blocks[0].kind == dbHeading
  doAssert host.blocks[0].spans[0].text == docTexts[0]
  doAssert host.blocks[1].kind == dbParagraph
  doAssert host.blocks[1].spans[0].text == docTexts[1]
  doAssert host.blocks[2].kind == dbTaskItem and
    host.blocks[2].taskId == exp["taskId"].getStr() and
    host.blocks[2].taskChecked == exp["taskChecked"].getBool()
  doAssert host.blocks[3].kind == dbCode
  doAssert host.view.layout.len == exp["docBlockCount"].getInt()
  doAssert host.view.totalHeight > 20.0'f32
  let layoutCount = host.view.layoutCount
  var hosts2 = collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert hosts2[docId].view.layoutCount == layoutCount, "doc layout cache miss"
  var cmds: seq[DrawCmd] = @[]
  emitDocumentDrawCmds(host.view, 0.0'f32, 0.0'f32, 0.0'f32, 120.0'f32, 1.0'f32, cmds)
  doAssert cmds.len >= 2 and cmds[0].kind == cmdClipPush and cmds[^1].kind == cmdClipPop
  var sawDocText = false
  var sawJp = false
  for c in cmds:
    if c.kind == cmdText:
      if "Documenta" in textView(c).text: sawDocText = true
      if "日本語" in textView(c).text: sawJp = true
  doAssert sawDocText and sawJp, "document draw missing UTF-8 text"
  echo "  widget_layout icons/boxfit/hydration vectors passed"
