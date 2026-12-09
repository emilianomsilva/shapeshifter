## Universal cross-language conformance runner executing ALL 5 suites in spec/conformance/.
## Must pass 100% headlessly with zero GPU or display server.

import std/[json, tables]
import contracts/[draw_cmd, events, geometry, nodes, style]
import core/[anchor_solver, draw_builder, i18n, interaction, ir_loader, text_input, virtual_list]
import extractor/anchor_infer
import ./mocks/mock_backends

const
  FloatTol = 0.01'f32

proc nearF32(a, b: float32; tol = FloatTol): bool {.inline.} =
  abs(a - b) <= tol

proc jF32(n: JsonNode): float32 {.inline.} =
  if n.kind == JInt: float32(n.getBiggestInt()) else: float32(n.getFloat())

proc jRect(n: JsonNode): Rect =
  Rect(x: jF32(n["x"]), y: jF32(n["y"]), w: jF32(n["w"]), h: jF32(n["h"]))

proc jColor(n: JsonNode): Color =
  Color(r: uint8(n["r"].getInt()), g: uint8(n["g"].getInt()),
        b: uint8(n["b"].getInt()), a: uint8(n["a"].getInt()))

proc assertRectNear(got, exp: Rect; ctx: string) =
  doAssert nearF32(got.x, exp.x), ctx & " x: got " & $got.x & " exp " & $exp.x
  doAssert nearF32(got.y, exp.y), ctx & " y: got " & $got.y & " exp " & $exp.y
  doAssert nearF32(got.w, exp.w), ctx & " w: got " & $got.w & " exp " & $exp.w
  doAssert nearF32(got.h, exp.h), ctx & " h: got " & $got.h & " exp " & $exp.h

proc eventKindStr(k: UiEventKind): string =
  case k
  of evClick: "click"
  of evMouseEnter: "mouseEnter"
  of evMouseLeave: "mouseLeave"
  of evFocus: "focus"
  of evBlur: "blur"
  of evChange: "change"
  of evSubmit: "submit"
  of evListSelect: "listSelect"

proc assertEventsMatch(got: openArray[UiEvent]; expArr: JsonNode; ctx: string) =
  doAssert got.len == expArr.len, ctx & " event count mismatch: got " & $got.len & " exp " & $expArr.len
  for i in 0 ..< got.len:
    let e = expArr[i]
    doAssert eventKindStr(got[i].kind) == e["kind"].getStr(), ctx & " kind mismatch"
    doAssert got[i].targetId == e["targetId"].getStr(), ctx & " targetId mismatch"
    doAssert got[i].rowIndex == int32(e["rowIndex"].getInt()), ctx & " rowIndex mismatch"

proc parseAction(s: string): KeyAction =
  case s
  of "none": kaNone
  of "backspace": kaBackspace
  of "delete": kaDelete
  of "left": kaLeft
  of "right": kaRight
  of "home": kaHome
  of "end": kaEnd
  of "enter": kaEnter
  of "tab": kaTab
  of "copy": kaCopy
  of "cut": kaCut
  of "paste": kaPaste
  of "selectAll": kaSelectAll
  else: raise newException(ValueError, "Unknown keyAction: " & s)

proc runAnchorSuite() =
  let suite = parseJson(readFile("spec/conformance/test_anchor_solver_v1.json"))
  let rw1 = jF32(suite["refW1"]); let rh1 = jF32(suite["refH1"])
  let rw2 = jF32(suite["refW2"]); let rh2 = jF32(suite["refH2"])
  let mw = jF32(suite["minWindowW"]); let mh = jF32(suite["minWindowH"])

  for c in suite["inferenceCases"]:
    let anc = inferAnchor(jRect(c["r1"]), jRect(c["r2"]), rw1, rh1, rw2, rh2,
                          jF32(c["minW"]), jF32(c["minH"]))
    let exp = c["expectedAnchor"]
    let name = c["name"].getStr()
    doAssert nearF32(anc.ax, jF32(exp["ax"])), name & " ax"
    doAssert nearF32(anc.ay, jF32(exp["ay"])), name & " ay"
    doAssert nearF32(anc.aw, jF32(exp["aw"])), name & " aw"
    doAssert nearF32(anc.ah, jF32(exp["ah"])), name & " ah"
    doAssert nearF32(anc.minW, jF32(exp["minW"])), name & " minW"
    doAssert nearF32(anc.minH, jF32(exp["minH"])), name & " minH"

  for c in suite["evaluationCases"]:
    let a = c["anchor"]
    let anc = AnchorSpec(ax: jF32(a["ax"]), ay: jF32(a["ay"]), aw: jF32(a["aw"]),
                         ah: jF32(a["ah"]), minW: jF32(a["minW"]), minH: jF32(a["minH"]))
    let got = evaluateAnchor(jRect(c["baseRect"]), anc, rw1, rh1,
                             jF32(c["windowW"]), jF32(c["windowH"]), mw, mh)
    assertRectNear(got, jRect(c["expectedRect"]), c["name"].getStr())
  echo "  [1/5] anchor_solver_v1 passed"

proc runInteractionSuite() =
  let suite = parseJson(readFile("spec/conformance/test_interaction_v1.json"))
  var nodes: seq[InteractiveNode] = @[]
  for jn in suite["nodes"]:
    let kindStr = jn["kind"].getStr()
    let kind = if kindStr == "panel": nkPanel elif kindStr == "button": nkButton
               elif kindStr == "textInput": nkTextInput else: nkViewport
    var node = InteractiveNode(
      id: jn["id"].getStr(), kind: kind, zOrder: int32(jn["zOrder"].getInt()),
      parentClipId: jn["parentClipId"].getStr(), rect: jRect(jn["rect"]),
      disabled: jn["disabled"].getBool(), visible: jn["visible"].getBool()
    )
    node.styleNormal.fontWeight = 100'i32
    node.styleHover.fontWeight = 200'i32
    node.styleActive.fontWeight = 300'i32
    node.styleFocus.fontWeight = 400'i32
    nodes.add(node)

  var state = UiInputState()
  for step in suite["steps"]:
    let name = step["name"].getStr()
    let inp = step["input"]
    state.mouseX = jF32(inp["mouseX"]); state.mouseY = jF32(inp["mouseY"])
    state.mouseDown = inp["mouseDown"].getBool()
    state.mouseJustPressed = inp["mouseJustPressed"].getBool()
    state.mouseJustReleased = inp["mouseJustReleased"].getBool()
    let evs = updateInteraction(nodes, state)
    assertEventsMatch(evs, step["expectedEvents"], name)
    let expSt = step["expectedState"]
    doAssert state.hoveredId == expSt["hoveredId"].getStr(), name & " hoveredId"
    doAssert state.activeId == expSt["activeId"].getStr(), name & " activeId"
    doAssert state.focusedId == expSt["focusedId"].getStr(), name & " focusedId"
    for n in nodes:
      if step["expectedStyles"].hasKey(n.id):
        let resolved = resolveStyle(n, state)
        let gotName = case resolved.fontWeight
                      of 200'i32: "hover"
                      of 300'i32: "active"
                      of 400'i32: "focus"
                      else: "normal"
        doAssert gotName == step["expectedStyles"][n.id].getStr(), name & " style for " & n.id
  echo "  [2/5] interaction_v1 passed"

proc runUtf8TextSuite() =
  let suite = parseJson(readFile("spec/conformance/test_utf8_text_editing_v1.json"))
  let initF = suite["initialField"]
  let padLeft = jF32(initF["paddingLeft"])
  var field = InteractiveNode(
    id: initF["id"].getStr(), kind: nkTextInput, rect: jRect(initF["rect"]),
    text: initF["text"].getStr(), caretRuneIdx: int32(initF["caretRuneIdx"].getInt()),
    selectionAnchor: int32(initF["selectionAnchor"].getInt()),
    scrollOffsetX: jF32(initF["scrollOffsetX"]),
    disabled: initF["disabled"].getBool(), visible: true
  )
  field.styleNormal.fontSize = jF32(initF["fontSize"])
  field.styleNormal.fontWeight = 400'i32
  var nodes = @[field]
  var state = UiInputState(focusedId: field.id, caretVisible: true)
  let (clipOps, clipState) = makeMockClipboard()
  let measure = makeMockTextMeasurer()

  for step in suite["steps"]:
    let name = step["name"].getStr()
    if step.hasKey("presetClipboard"):
      clipState.text = step["presetClipboard"].getStr()
    let jev = step["event"]
    let kev = TextInputEvent(
      textInput: jev["textInput"].getStr(),
      keyAction: parseAction(jev["keyAction"].getStr()),
      shiftDown: jev["shiftDown"].getBool(),
      ctrlDown: jev["ctrlDown"].getBool()
    )
    let evs = processTextInput(nodes, state, kev, clipOps, jF32(step["dt"]))
    doAssert nodes[0].text == step["expectedText"].getStr(), name & " text"
    doAssert nodes[0].caretRuneIdx == int32(step["expectedCaretRuneIdx"].getInt()), name & " caret"
    doAssert nodes[0].selectionAnchor == int32(step["expectedSelectionAnchor"].getInt()), name & " anchor"
    doAssert clipState.text == step["expectedClipboard"].getStr(), name & " clipboard"
    assertEventsMatch(evs, step["expectedEvents"], name)

  for c in suite["clickToCaretCases"]:
    var probe = InteractiveNode(
      id: "probe", kind: nkTextInput,
      rect: Rect(x: jF32(c["rectX"]), y: 0.0'f32, w: 300.0'f32, h: 36.0'f32),
      text: c["text"].getStr(), scrollOffsetX: jF32(c["scrollOffsetX"]), visible: true
    )
    probe.styleNormal.fontSize = jF32(c["fontSize"])
    probe.styleNormal.fontWeight = 400'i32
    let idx = runeIndexAtX(probe, jF32(c["mouseX"]), jF32(c["paddingLeft"]), measure)
    doAssert idx == int32(c["expectedRuneIdx"].getInt()), c["name"].getStr()
  discard padLeft
  echo "  [3/5] utf8_text_editing_v1 passed"

proc runI18nSuite() =
  let suite = parseJson(readFile("spec/conformance/test_i18n_v1.json"))
  let measure = makeMockTextMeasurer()
  var baseStore = initI18nStore()
  for _, catJson in suite["catalogs"].pairs:
    registerCatalog(baseStore, parseLocaleCatalogJson(catJson))

  for c in suite["lookupCases"]:
    var st = baseStore
    st.activeLocale = c["activeLocale"].getStr()
    st.fallbackLocale = c["fallbackLocale"].getStr()
    var params: seq[(string, string)] = @[]
    for pk, pv in c["params"].pairs:
      params.add((pk, pv.getStr()))
    let got = resolveText(st, c["key"].getStr(), params, c["htmlFallback"].getStr())
    doAssert got == c["expected"].getStr(), c["name"].getStr() & ": got " & got

  for c in suite["pluralCases"]:
    var st = baseStore
    st.activeLocale = c["activeLocale"].getStr()
    st.fallbackLocale = c["fallbackLocale"].getStr()
    let got = resolvePlural(st, c["key"].getStr(), int32(c["count"].getInt()))
    doAssert got == c["expected"].getStr(), c["name"].getStr() & ": got " & got

  for c in suite["overflowCases"]:
    let pol = case c["policy"].getStr()
              of "ellipsis": opEllipsis
              of "clip": opClip
              of "shrinkToFit": opShrinkToFit
              else: raise newException(ValueError, "Unknown policy")
    let (ft, fsz, clip) = fitTextToWidth(
      c["text"].getStr(), jF32(c["maxWidth"]), jF32(c["fontSize"]),
      400'i32, pol, jF32(c["minFontSize"]), measure
    )
    let exp = c["expected"]
    let name = c["name"].getStr()
    doAssert ft == exp["fittedText"].getStr(), name & " fittedText: " & ft
    doAssert nearF32(fsz, jF32(exp["fittedFontSize"])), name & " fittedFontSize"
    doAssert clip == exp["needsClip"].getBool(), name & " needsClip"
  echo "  [4/5] i18n_v1 passed"

proc runVirtualListAndDrawSuite() =
  let suite = parseJson(readFile("spec/conformance/test_virtual_list_and_draw_v1.json"))
  let measure = makeMockTextMeasurer()

  for c in suite["virtualListCases"]:
    let name = c["name"].getStr()
    let r = jRect(c["rect"])
    var node = InteractiveNode(
      id: "vl", kind: nkViewport, rect: r, visible: true,
      viewport: ViewportSpec(rowHeight: jF32(c["rowHeight"])),
      list: VirtualListState(itemCount: int32(c["itemCount"].getInt()),
                             scrollY: jF32(c["initialScrollY"]),
                             selectedIndex: NoRow, hoveredIndex: NoRow)
    )
    var st = UiInputState(hoveredId: "vl", wheelDeltaY: jF32(c["wheelDeltaY"]),
                          mouseX: r.x + 1.0'f32, mouseY: r.y - 1.0'f32)
    var evs: seq[UiEvent] = @[]
    updateVirtualList(node, st, evs)
    let m = computeVirtualListMetrics(r, node.viewport.rowHeight, node.list.itemCount, node.list.scrollY)
    let exp = c["expected"]
    doAssert nearF32(m.maxScroll, jF32(exp["maxScroll"])), name & " maxScroll"
    doAssert nearF32(node.list.scrollY, jF32(exp["scrollY"])), name & " scrollY"
    doAssert m.firstIdx == int32(exp["firstVisibleIndex"].getInt()), name & " firstIdx"
    doAssert m.lastIdx == int32(exp["lastVisibleIndex"].getInt()), name & " lastIdx"
    if exp["scrollbarThumb"].kind == JNull:
      doAssert not m.hasScrollbar, name & " expected no scrollbar"
    else:
      doAssert m.hasScrollbar, name & " expected scrollbar"
      assertRectNear(m.thumbRect, jRect(exp["scrollbarThumb"]), name & " thumb")

  let scn = suite["drawFrameScenario"]
  var screen = parseScreenIrJson(scn["screenIR"])
  resolveAnchors(screen, jF32(scn["windowW"]), jF32(scn["windowH"]))
  let inpJ = scn["inputState"]
  let st = UiInputState(
    hoveredId: inpJ["hoveredId"].getStr(),
    activeId: inpJ["activeId"].getStr(),
    focusedId: inpJ["focusedId"].getStr(),
    caretVisible: inpJ["caretVisible"].getBool()
  )
  for i in 0 .. screen.nodes.high:
    let nid = screen.nodes[i].id
    if scn["textInputStates"].hasKey(nid):
      let ti = scn["textInputStates"][nid]
      screen.nodes[i].text = ti["text"].getStr()
      screen.nodes[i].caretRuneIdx = int32(ti["caretRuneIdx"].getInt())
      screen.nodes[i].selectionAnchor = int32(ti["selectionAnchor"].getInt())
      screen.nodes[i].scrollOffsetX = jF32(ti["scrollOffsetX"])
    if scn["virtualListStates"].hasKey(nid):
      let vl = scn["virtualListStates"][nid]
      screen.nodes[i].list.itemCount = int32(vl["rows"].len)
      screen.nodes[i].list.scrollY = jF32(vl["scrollY"])
      screen.nodes[i].list.selectedIndex = int32(vl["selectedIndex"].getInt())
      screen.nodes[i].list.hoveredIndex = int32(vl["hoveredIndex"].getInt())

  var listRows = initTable[string, seq[string]]()
  for k, v in scn["virtualListStates"].pairs:
    var rSeq: seq[string] = @[]
    for item in v["rows"]:
      rSeq.add(item.getStr())
    listRows[k] = rSeq

  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, st, listRows, measure, cmds)
  let expFrame = scn["expectedDrawFrame"]
  doAssert screen.backgroundColor == jColor(expFrame["clearColor"])
  let expCmds = expFrame["commands"]
  doAssert cmds.len == expCmds.len, "DrawCmd len mismatch: got " & $cmds.len & " exp " & $expCmds.len
  for i in 0 ..< cmds.len:
    let cmd = cmds[i]
    let ec = expCmds[i]
    let ctx = "DrawCmd[" & $i & "]"
    case cmd.kind
    of cmdRect:
      doAssert ec["kind"].getStr() == "rect", ctx
      assertRectNear(cmd.rect, jRect(ec["rect"]), ctx)
      doAssert cmd.fillColor == jColor(ec["fillColor"]), ctx & " fill"
      doAssert cmd.borderColor == jColor(ec["borderColor"]), ctx & " border"
      doAssert nearF32(cmd.borderWidth, jF32(ec["borderWidth"])), ctx & " bw"
      doAssert nearF32(cmd.radius, jF32(ec["radius"])), ctx & " rad"
    of cmdText:
      doAssert ec["kind"].getStr() == "text", ctx
      doAssert nearF32(cmd.x, jF32(ec["x"])), ctx & " x"
      doAssert nearF32(cmd.y, jF32(ec["y"])), ctx & " y"
      doAssert nearF32(cmd.lineHeight, jF32(ec["lineHeight"])), ctx & " lh"
      doAssert cmd.text == ec["text"].getStr(), ctx & " text"
      doAssert nearF32(cmd.fontSize, jF32(ec["fontSize"])), ctx & " fs"
      doAssert cmd.fontWeight == int32(ec["fontWeight"].getInt()), ctx & " fw"
      doAssert cmd.color == jColor(ec["color"]), ctx & " color"
    of cmdClipPush:
      doAssert ec["kind"].getStr() == "clipPush", ctx
      assertRectNear(cmd.clipRect, jRect(ec["clipRect"]), ctx)
    of cmdClipPop:
      doAssert ec["kind"].getStr() == "clipPop", ctx
    of cmdShadow:
      doAssert ec["kind"].getStr() == "shadow", ctx
    of cmdGradient:
      doAssert ec["kind"].getStr() == "gradient", ctx
    of cmdImage:
      doAssert ec["kind"].getStr() == "image", ctx
    of cmdPath:
      doAssert ec["kind"].getStr() == "path", ctx
  echo "  [5/6] virtual_list_and_draw_v1 passed"

proc drawCmdKindTag(k: DrawCmdKind): string =
  case k
  of cmdRect: "rect"
  of cmdText: "text"
  of cmdClipPush: "clipPush"
  of cmdClipPop: "clipPop"
  of cmdShadow: "shadow"
  of cmdGradient: "gradient"
  of cmdImage: "image"
  of cmdPath: "path"

proc runPhase7VisualsV2Suite() =
  let suite = parseJson(readFile("spec/conformance/test_phase7_visuals_v2.json"))
  let measure = makeMockTextMeasurer()
  var screen = parseScreenIrJson(suite["screen"])
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)

  var rowsSeq: seq[string] = @[]
  for r in suite["listRows"]:
    rowsSeq.add(r.getStr())
  var listRows = initTable[string, seq[string]]()
  listRows["customList"] = rowsSeq
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id == "customList":
      screen.nodes[i].list.itemCount = int32(rowsSeq.len)

  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), listRows, measure, cmds)
  let expSeq = suite["expectedCommandSequence"]
  doAssert cmds.len == expSeq.len, "v2 DrawCmd count mismatch: " & $cmds.len
  for i in 0 ..< cmds.len:
    doAssert drawCmdKindTag(cmds[i].kind) == expSeq[i].getStr(), "v2 DrawCmd[" & $i & "]"

  let a = suite["assertions"]
  let c0 = cmds[0]
  case c0.kind
  of cmdShadow: doAssert nearF32(c0.blurRadius, jF32(a["shadowBlurRadius"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdGradient, cmdImage, cmdPath: doAssert false
  let c1 = cmds[1]
  case c1.kind
  of cmdGradient:
    doAssert c1.gradient.stops.len == a["gradientStops"].getInt()
    doAssert nearF32(c1.gradient.angleDeg, jF32(a["gradientAngleDeg"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath: doAssert false
  let c4 = cmds[4]
  case c4.kind
  of cmdPath:
    doAssert nearF32(c4.points[0], jF32(a["svgPoint0X"]))
    doAssert nearF32(c4.points[1], jF32(a["svgPoint0Y"]))
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage: doAssert false
  let c10 = cmds[10]
  case c10.kind
  of cmdRect:
    doAssert nearF32(c10.rect.x, jF32(a["scrollbarTrackX"]))
    doAssert nearF32(c10.rect.w, jF32(a["scrollbarTrackW"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath: doAssert false
  let c11 = cmds[11]
  case c11.kind
  of cmdRect: doAssert nearF32(c11.radius, jF32(a["scrollbarThumbRadius"]))
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath: doAssert false
  echo "  [6/6] phase7_visuals_v2 passed"

proc main() =
  echo "Running universal conformance suite (6/6)..."
  runAnchorSuite()
  runInteractionSuite()
  runUtf8TextSuite()
  runI18nSuite()
  runVirtualListAndDrawSuite()
  runPhase7VisualsV2Suite()
  echo "ALL 6 CONFORMANCE SUITES PASSED 100%."

when isMainModule:
  main()
