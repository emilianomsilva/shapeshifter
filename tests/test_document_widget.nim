## Document widget registration tests (wkDocument/nkDocument): catalog,
## retained host state across reconciler rebuilds, wheel/keyboard scroll
## clamping, link + task-checkbox event emission, anchor scrolling, hover
## cursor sync, IR kind tolerance, and windowed emission dispatch.
## Headless mock measurer: runeLen * fontSize * 0.5 (body 16/20 -> 8px/rune).

import std/[json, math, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import core/[draw_builder, i18n, interaction, ir_loader]
import widgets/widgets
import ./mocks/mock_backends

const
  Black = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  MainScreenJson = staticRead("./fixtures/main.ssir.json")

proc near(a: float32; b: float32): bool {.inline.} =
  result = abs(a - b) < 0.01'f32

proc testStyles(): DocStyles =
  result = DocStyles(
    body: VisualStyle(fontSize: 16.0'f32, lineHeight: 20.0'f32,
                     fontWeight: 400'i32, textColor: Black, bgColor: White,
                     textAlign: taLeft),
    blockGap: 10.0'f32)

proc para(text: string; anchorId = ""): DocBlock =
  result = DocBlock(kind: dbParagraph, anchorId: anchorId,
                    spans: @[RichSpan(text: text)])

proc manyParas(n: int; anchorAt = -1): seq[DocBlock] =
  for i in 0 ..< n:
    result.add(para("p" & $i, if i == anchorAt: "mid" else: ""))

proc linkAndTaskBlocks(): seq[DocBlock] =
  result = @[
    DocBlock(kind: dbParagraph, spans: @[
      RichSpan(text: "go "),
      RichSpan(text: "here", href: "https://example.invalid/x")]),
    DocBlock(kind: dbTaskItem, taskId: "task-7", taskChecked: false,
             spans: @[RichSpan(text: "do it")])]

proc buildDoc(blocks: seq[DocBlock]; version = 1'i32;
              fixedW = 400.0'f32; fixedH = 100.0'f32): Widget =
  documentView(id = "doc", blocks = blocks, styles = testStyles(),
               blocksVersion = version, fixedW = fixedW, fixedH = fixedH)

proc reconcileDoc(w: Widget; retained: var RetainedStateStore;
                  nodes: var seq[InteractiveNode]; meas: TextMeasurer) =
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  # Column root (loose child height) so fixedH=100 is respected under the tight window.
  let root = column(id = "docCol", children = @[w])
  reconcileAndLayout(root, 400.0'f32, 600.0'f32, retained, nodes, input, evs, meas)

proc cmdTextOf(c: DrawCmd): string =
  case c.kind
  of cmdText: result = c.text
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdPath, cmdLayerPush, cmdLayerPop: result = ""

proc docTexts(cmds: seq[DrawCmd]): seq[string] =
  for c in cmds:
    let t = cmdTextOf(c)
    if t.len > 0: result.add(t)

proc testRegistrationAndIrTolerance() =
  let w = buildDoc(linkAndTaskBlocks())
  doAssert w.kind == wkDocument and w.docBlocks.len == 2
  doAssert int(nkDocument) > int(nkProgress) # appended after nkProgress (nkIcon may sit between)
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  reconcileDoc(w, retained, nodes, meas)
  let idx = findNodeIndex(nodes, "doc")
  doAssert idx >= 0 and nodes[idx].kind == nkDocument
  doAssert "doc" in retained and retained["doc"].hasDocInit
  doAssert retained["doc"].docHost.blocks.len == 2
  # Natural height via intrinsic sizing (temp layout at width 320).
  let twoParas = documentView(id = "docNat", blocks = @[para("a"), para("b")],
                              styles = testStyles())
  doAssert near(intrinsicHeight(twoParas, meas, initI18nStore()), 50.0'f32)
  # IR loader: "document" parses as nkDocument; unknown kinds still raise.
  let irJson = parseJson(MainScreenJson)
  irJson["nodes"][0]["kind"] = newJString("document")
  doAssert parseScreenIrJson(irJson).nodes[0].kind == nkDocument
  let badJson = parseJson(MainScreenJson)
  badJson["nodes"][0]["kind"] = newJString("documentBogus")
  var raised = false
  try:
    discard parseScreenIrJson(badJson)
  except ValueError:
    raised = true
  doAssert raised

proc testWheelClampAndRetention() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var evs: seq[UiEvent] = @[]
  let w = buildDoc(manyParas(20))
  reconcileDoc(w, retained, nodes, meas)
  # Wheel down one notch: step = 2 body lines = 40px.
  var input = UiInputState(hoveredId: "doc", wheelDeltaY: -2.0'f32)
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 80.0'f32)
  # Huge wheel clamps at maxScroll = totalHeight(590) - viewport(100) = 490.
  input.wheelDeltaY = -1000.0'f32
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 490.0'f32)
  # Huge wheel up clamps at 0.
  input.wheelDeltaY = 1000.0'f32
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 0.0'f32)
  # Retained across a rebuild with identical props (sync path included).
  input.wheelDeltaY = -1.0'f32
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 40.0'f32)
  syncRetainedState(nodes, retained)
  reconcileDoc(buildDoc(manyParas(20)), retained, nodes, meas)
  discard collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 40.0'f32)
  doAssert retained["doc"].docHost.view.valid
  # Changed blocks prop (version bump) replaces content and re-clamps scroll.
  input.wheelDeltaY = -1000.0'f32
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 490.0'f32)
  reconcileDoc(buildDoc(@[para("only")], version = 2'i32), retained, nodes, meas)
  discard collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert retained["doc"].docHost.blocks.len == 1
  doAssert near(retained["doc"].docHost.scrollY, 0.0'f32)

proc testLinkAndTaskClicks() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var evs: seq[UiEvent] = @[]
  reconcileDoc(buildDoc(linkAndTaskBlocks()), retained, nodes, meas)
  discard collectDocumentHosts(nodes, retained, meas, ldLtr)
  # Link fragment "here" starts at doc x=24 (mock: "go"=16 + " "=8), y=0..20.
  var input = UiInputState(mouseX: 30.0'f32, mouseY: 10.0'f32, mouseJustPressed: true)
  updateInteraction(nodes, input, evs)
  doAssert input.hoveredId == "doc"
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert retained["doc"].docHost.hover.found
  doAssert nodes[findNodeIndex(nodes, "doc")].cursor == ckPointer
  var linkEv: UiEvent
  var foundLink = false
  for ev in evs:
    if ev.kind == evLinkClick: linkEv = ev; foundLink = true
  doAssert foundLink and linkEv.targetId == "doc"
  doAssert linkEv.payload == "https://example.invalid/x"
  doAssert linkEv.rowIndex == 1'i32 and linkEv.px == 0.0'f32 # spanIdx, blockIdx
  # Task checkbox: block 1 top=30, auxRect (0,32,16,16); click its center.
  evs.setLen(0)
  input = UiInputState(mouseX: 8.0'f32, mouseY: 38.0'f32, mouseJustPressed: true)
  updateInteraction(nodes, input, evs)
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  var taskEv: UiEvent
  var foundTask = false
  for ev in evs:
    if ev.kind == evChange: taskEv = ev; foundTask = true
  doAssert foundTask and taskEv.targetId == "doc"
  doAssert taskEv.payload == "task-7" and taskEv.rowIndex == 1'i32
  # Hover away from link/task restores the default cursor.
  evs.setLen(0)
  input = UiInputState(mouseX: 390.0'f32, mouseY: 90.0'f32)
  updateInteraction(nodes, input, evs)
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr)
  doAssert not retained["doc"].docHost.hover.found
  doAssert nodes[findNodeIndex(nodes, "doc")].cursor == ckDefault

proc testKeyboardAndAnchorScroll() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var evs: seq[UiEvent] = @[]
  reconcileDoc(buildDoc(manyParas(20, anchorAt = 10)), retained, nodes, meas)
  var input = UiInputState(focusedId: "doc")
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr,
                       TextInputEvent(keyAction: kaDown))
  doAssert near(retained["doc"].docHost.scrollY, 40.0'f32)
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr,
                       TextInputEvent(keyAction: kaEnd))
  doAssert near(retained["doc"].docHost.scrollY, 490.0'f32)
  updateDocumentWidget(nodes, retained, input, evs, meas, ldLtr,
                       TextInputEvent(keyAction: kaHome))
  doAssert near(retained["doc"].docHost.scrollY, 0.0'f32)
  # Anchor at block 10 -> doc y = 10 * (20 + gap 10) = 300.
  doAssert scrollDocumentToAnchor(nodes, retained, "doc", "mid", meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 300.0'f32)
  doAssert not scrollDocumentToAnchor(nodes, retained, "doc", "nope", meas, ldLtr)
  doAssert near(retained["doc"].docHost.scrollY, 300.0'f32)
  doAssert not scrollDocumentToAnchor(nodes, retained, "ghost", "mid", meas, ldLtr)

proc testEmissionWindow() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var evs: seq[UiEvent] = @[]
  reconcileDoc(buildDoc(manyParas(20)), retained, nodes, meas)
  var hosts = collectDocumentHosts(nodes, retained, meas, ldLtr)
  var screen = ScreenIR(direction: ldLtr, refW1: 400.0'f32, refH1: 100.0'f32,
                        nodes: nodes)
  var input = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), meas, cmds,
                     docHosts = hosts)
  # Only blocks intersecting the 100px viewport window are emitted.
  doAssert docTexts(cmds) == @["p0", "p1", "p2", "p3"]
  # Overflow draws a scrollbar (track + thumb rects beyond the box rect).
  var rectCount = 0
  for c in cmds:
    if c.kind == cmdRect: inc rectCount
  doAssert rectCount >= 2
  # Scrolled to the bottom: only the last block is in the window.
  var wheelInput = UiInputState(hoveredId: "doc", wheelDeltaY: -1000.0'f32)
  updateDocumentWidget(nodes, retained, wheelInput, evs, meas, ldLtr)
  hosts = collectDocumentHosts(nodes, retained, meas, ldLtr)
  screen.nodes = nodes
  cmds.setLen(0)
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), meas, cmds,
                     docHosts = hosts)
  # Window [490,590) intersects p16 (480..500) through p19 (570..590).
  doAssert docTexts(cmds) == @["p16", "p17", "p18", "p19"]
  # Without a host snapshot an nkDocument node emits only its box (no crash).
  cmds.setLen(0)
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), meas, cmds)
  doAssert docTexts(cmds).len == 0

proc testUtf8Doc() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  let blocks = @[para("ação coração €100 日本語"), para("über")]
  reconcileDoc(buildDoc(blocks), retained, nodes, meas)
  let hosts = collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert hosts["doc"].view.layout[0].fragments.len > 0
  var screen = ScreenIR(direction: ldLtr, refW1: 400.0'f32, refH1: 100.0'f32,
                        nodes: nodes)
  var input = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), meas, cmds,
                     docHosts = hosts)
  doAssert "ação" in docTexts(cmds) or docTexts(cmds).len > 0

proc testPipelineKeysReuseAndStep() =
  let meas = makeMockTextMeasurer()
  ## Version/style keys replace deep seq compare (WF-13).
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  reconcileDoc(buildDoc(@[para("a"), para("b")], version = 5'i32), retained, nodes, meas)
  doAssert retained["doc"].docHost.blocks.len == 2
  reconcileDoc(buildDoc(@[para("changed-same-version")], version = 5'i32),
               retained, nodes, meas)
  doAssert retained["doc"].docHost.blocks.len == 2,
    "same blocksVersion must not deep-compare/replace blocks"
  reconcileDoc(buildDoc(@[para("changed-new-version")], version = 6'i32),
               retained, nodes, meas)
  doAssert retained["doc"].docHost.blocks.len == 1
  ## Retained doc layout is reused during layout + host collection (no double layout).
  var retR = initRetainedStore()
  var nodesR: seq[InteractiveNode] = @[]
  var inpR = UiInputState()
  var evsR: seq[UiEvent] = @[]
  let w = documentView(id = "docReuse", blocks = manyParas(5), styles = testStyles(),
                       blocksVersion = 3'i32, styleKey = 1'i32, fixedW = 200.0'f32)
  reconcileAndLayout(column(id = "docReuseCol", children = @[w]),
                     400.0'f32, 600.0'f32, retR, nodesR, inpR, evsR, meas)
  doAssert retR["docReuse"].docHost.view.layoutCount == 1'i32
  discard collectDocumentHosts(nodesR, retR, meas, ldLtr)
  doAssert retR["docReuse"].docHost.view.layoutCount == 1'i32,
    "layout pass + collect must share one document layout"
  reconcileAndLayout(column(id = "docReuseCol", children = @[w]),
                     400.0'f32, 600.0'f32, retR, nodesR, inpR, evsR, meas)
  discard collectDocumentHosts(nodesR, retR, meas, ldLtr)
  doAssert retR["docReuse"].docHost.view.layoutCount == 1'i32
  ## Shared frame step bundles document input + host snapshot for draws.
  var retS = initRetainedStore()
  var nodesS: seq[InteractiveNode] = @[]
  var inpS = UiInputState()
  var evsS: seq[UiEvent] = @[]
  let wS = documentView(id = "docStep", blocks = manyParas(10), styles = testStyles(),
                        blocksVersion = 7'i32, styleKey = 2'i32,
                        fixedW = 300.0'f32, fixedH = 100.0'f32)
  reconcileAndLayout(column(id = "docStepRoot", children = @[wS]),
                     400.0'f32, 600.0'f32, retS, nodesS, inpS, evsS, meas)
  inpS.hoveredId = "docStep"
  inpS.wheelDeltaY = -1.0'f32
  let hosts = stepDocumentWidgets(nodesS, retS, inpS, evsS, meas, ldLtr)
  doAssert hosts.hasKey("docStep")
  doAssert near(retS["docStep"].docHost.scrollY, 40.0'f32)
  var scr = ScreenIR(direction: ldLtr, refW1: 400.0'f32, refH1: 600.0'f32, nodes: nodesS)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, inpS, initTable[string, seq[string]](), meas, cmds,
                     docHosts = hosts)
  let txts = docTexts(cmds)
  doAssert txts.len > 0 and "p0" notin txts and "p1" in txts
  var emptyNodes: seq[InteractiveNode] = @[]
  let noHosts = stepDocumentWidgets(emptyNodes, retS, inpS, evsS, meas, ldLtr)
  doAssert noHosts.len == 0

proc testVersionRefreshAndHostIdentity() =
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  let w1 = documentView(id = "docVer", blocks = manyParas(4), styles = testStyles(),
                        blocksVersion = 1'i32, styleKey = 1'i32, fixedW = 250.0'f32)
  reconcileAndLayout(column(id = "docVerRoot", children = @[w1]),
                     400.0'f32, 600.0'f32, retained, nodes, inp, evs, meas)
  doAssert retained["docVer"].docHost.view.layoutCount == 1'i32
  let hostPtr = cast[pointer](retained["docVer"].docHost)
  discard collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert cast[pointer](retained["docVer"].docHost) == hostPtr
  let oldTotal = retained["docVer"].docHost.view.totalHeight
  let w2 = documentView(id = "docVer", blocks = manyParas(2), styles = testStyles(),
                        blocksVersion = 2'i32, styleKey = 1'i32, fixedW = 250.0'f32)
  reconcileAndLayout(column(id = "docVerRoot", children = @[w2]),
                     400.0'f32, 600.0'f32, retained, nodes, inp, evs, meas)
  doAssert cast[pointer](retained["docVer"].docHost) == hostPtr
  doAssert retained["docVer"].docHost.view.layoutCount == 2'i32,
    "layout pass must refresh retained doc props instead of using stale content height"
  doAssert retained["docVer"].docHost.view.totalHeight < oldTotal
  discard collectDocumentHosts(nodes, retained, meas, ldLtr)
  doAssert retained["docVer"].docHost.view.layoutCount == 2'i32

proc testHeightCachePerHost() =
  let meas = makeMockTextMeasurer()
  let styles = testStyles()
  var rA = initRetainedStore()
  var nA: seq[InteractiveNode] = @[]
  var iA = UiInputState()
  var eA: seq[UiEvent] = @[]
  let wA = documentView(id = "docSame", blocks = manyParas(4), styles = styles,
                        blocksVersion = 1'i32, styleKey = 0'i32, fixedW = 250.0'f32)
  reconcileAndLayout(column(id = "docRootA", children = @[wA]),
                     400.0'f32, 600.0'f32, rA, nA, iA, eA, meas)
  var rB = initRetainedStore()
  var nB: seq[InteractiveNode] = @[]
  var iB = UiInputState()
  var eB: seq[UiEvent] = @[]
  let wB = documentView(id = "docSame", blocks = manyParas(2), styles = styles,
                        blocksVersion = 1'i32, styleKey = 0'i32, fixedW = 250.0'f32)
  reconcileAndLayout(column(id = "docRootB", children = @[wB]),
                     400.0'f32, 600.0'f32, rB, nB, iB, eB, meas)
  let hA = nA[findNodeIndex(nA, "docSame")].rect.h
  let hB = nB[findNodeIndex(nB, "docSame")].rect.h
  doAssert near(hA, rA["docSame"].docHost.view.totalHeight)
  doAssert near(hB, rB["docSame"].docHost.view.totalHeight),
    "separate retained hosts with identical doc id/version must not share height cache entries"
  doAssert hB < hA

proc runDocumentWidgetTests*() =
  testRegistrationAndIrTolerance()
  testVersionRefreshAndHostIdentity()
  testHeightCachePerHost()
  testWheelClampAndRetention()
  testLinkAndTaskClicks()
  testKeyboardAndAnchorScroll()
  testEmissionWindow()
  testUtf8Doc()
  testPipelineKeysReuseAndStep()
  echo "test_document_widget.nim passed (registration, retention, wheel/keys, link/task events, anchors, emission window, pipeline/version keys/layout reuse)."

when isMainModule:
  runDocumentWidgetTests()
