## Phase 12 unit & headless rendering tests:
## ReactiveStore bindings, compiled ClassDeltas, Split-Docking multi-window layout,
## built-in Inspector HUD emission, and Meridian Quant Desk CPU framebuffer verification.

import std/[json, strutils, tables, unicode]
import contracts/[animation_types, draw_cmd, events, geometry, i18n_types, nodes, reactive_types, style]
import core/[animator, class_deltas, i18n, interaction, ir_loader, overlay, reactive, split_dock]
import backends/[font_stb, render_software]
import widgets/widgets
import app/desk_state
import ./mocks/mock_backends

const
  QuantIr = staticRead("./fixtures/quant_desk_p12.ssir.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc testReactiveStoreUtf8AndKinds() =
  let suite = parseJson(readFile("spec/conformance/test_phase12_reactive_v2.json"))
  var scr = parseScreenIrJson(suite["screen"])
  scr.nodes.add(InteractiveNode(
    id: "symFilter", kind: nkTextInput, zOrder: 10'i32,
    bindKey: "filter.query", bindAttr: btValue, visible: true, baseVisible: true
  ))
  scr.nodes.add(InteractiveNode(
    id: "hedgeToggle", kind: nkButton, zOrder: 11'i32,
    bindKey: "hedge.locked", bindAttr: btDisabled, visible: true, baseVisible: true
  ))
  scr.nodes.add(InteractiveNode(
    id: "alertPill", kind: nkPanel, zOrder: 12'i32,
    bindKey: "alert.shown", bindAttr: btVisible, visible: true, baseVisible: true
  ))
  scr.nodes.add(InteractiveNode(
    id: "notesBind", kind: nkTextArea, zOrder: 13'i32,
    bindKey: "notes.text", bindAttr: btText, visible: true, baseVisible: true
  ))
  scr.nodes.add(InteractiveNode(
    id: "notesVal", kind: nkTextArea, zOrder: 14'i32,
    bindKey: "notes.val", bindAttr: btValue, visible: true, baseVisible: true
  ))

  var store = initReactiveStore()
  let gen0 = store.generation
  store.setReactiveText("ticker.price", "€100")
  store.setReactiveText("filter.query", "ação 日本語")
  store.setReactiveText("notes.text", "linha um")
  store.setReactiveText("notes.val", "linha dois")
  store.setReactiveBool("hedge.locked", true)
  store.setReactiveBool("alert.shown", false)
  doAssert store.generation > gen0
  doAssert store.getReactiveText("ticker.price") == "€100"
  doAssert store.getReactiveText("missing.key", "fallback") == "fallback"
  doAssert store.getReactiveBool("hedge.locked") and not store.getReactiveBool("alert.shown")
  doAssert store.getReactiveBool("missing.key", true)

  let r1 = syncBindings(scr, store)
  doAssert r1.changed and r1.layoutDirty
  doAssert scr.nodes[0].text == "€100"
  let inpIdx = findNodeIndex(scr.nodes, "symFilter")
  doAssert scr.nodes[inpIdx].text == "ação 日本語"
  doAssert scr.nodes[inpIdx].caretRuneIdx == int32("ação 日本語".runeLen)
  doAssert scr.nodes[findNodeIndex(scr.nodes, "hedgeToggle")].disabled
  doAssert not scr.nodes[findNodeIndex(scr.nodes, "alertPill")].visible
  let notesIdx = findNodeIndex(scr.nodes, "notesBind")
  let notesValIdx = findNodeIndex(scr.nodes, "notesVal")
  doAssert scr.nodes[notesIdx].text == "linha um" and
    scr.nodes[notesIdx].taState.textRevision > 0'i32
  doAssert scr.nodes[notesValIdx].text == "linha dois" and
    scr.nodes[notesValIdx].taState.textRevision > 0'i32
  let revText = scr.nodes[notesIdx].taState.textRevision
  let revVal = scr.nodes[notesValIdx].taState.textRevision
  let r2 = syncBindings(scr, store)
  doAssert not r2.changed and not r2.layoutDirty
  doAssert scr.nodes[notesIdx].taState.textRevision == revText and
    scr.nodes[notesValIdx].taState.textRevision == revVal
  store.setReactiveText("notes.text", "outra linha")
  store.setReactiveText("notes.val", "outra valor")
  discard syncBindings(scr, store)
  doAssert scr.nodes[notesIdx].text == "outra linha" and
    scr.nodes[notesIdx].taState.textRevision > revText
  doAssert scr.nodes[notesValIdx].text == "outra valor" and
    scr.nodes[notesValIdx].taState.textRevision > revVal

proc testCompiledClassDeltasAndDockRatio() =
  var node = InteractiveNode(
    id: "pill", kind: nkPanel, visible: true, baseVisible: true,
    baseStyleNormal: VisualStyle(
      bgColor: Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8),
      borderColor: Color(r: 40'u8, g: 50'u8, b: 60'u8, a: 255'u8),
      textColor: Color(r: 220'u8, g: 220'u8, b: 220'u8, a: 255'u8),
      borderWidth: 1.0'f32, radius: 4.0'f32, opacity: 1.0'f32
    ),
    classDeltas: @[
      StyleDelta(className: "bullish", hasBgColor: true,
                 bgColor: Color(r: 6'u8, g: 78'u8, b: 59'u8, a: 255'u8)),
      StyleDelta(className: "muted", hasOpacity: true, opacity: 0.45'f32),
      StyleDelta(className: "ghost", hasVisible: true, visible: false)
    ]
  )
  node.styleNormal = node.baseStyleNormal
  doAssert node.addClass("bullish")
  doAssert not node.addClass("bullish")
  doAssert node.addClass("muted")
  doAssert node.styleNormal.bgColor.r == 6'u8
  doAssert abs(node.styleNormal.opacity - 0.45'f32) < 0.01'f32
  doAssert node.toggleClass("ghost")
  doAssert not node.visible
  doAssert node.removeClass("ghost")
  doAssert node.visible
  doAssert node.removeClass("bullish") and node.removeClass("muted")
  doAssert node.styleNormal.bgColor.r == 10'u8

  var scr = parseScreenIr(QuantIr)
  var dock = initDockWorkspace(scr, gap = 12.0'f32)
  dock.setDockRatio("leftPane", 0.01'f32)
  for p in dock.panes:
    if p.nodeId == "leftPane":
      doAssert abs(p.ratio - 0.12'f32) < 0.001'f32

proc countNonBg(surf: SoftwareSurface; bg: Color): int =
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != bg.r or surf.rgba[i + 1] != bg.g or surf.rgba[i + 2] != bg.b:
      inc result

proc testDeskAppAndFramebufferParity() =
  let font = initFontEngine(EmbeddedFont)
  let measure = font.makeTextMeasurer()
  let noopClip = ClipboardOps(getText: proc (): string = "", setText: proc (t: string) = discard t)
  var app = initDeskApp(QuantIr)

  let leftW0 = app.screen.nodes[findNodeIndex(app.screen.nodes, "leftPane")].rect.w
  let centerW0 = app.screen.nodes[findNodeIndex(app.screen.nodes, "centerPane")].rect.w
  let rightIdx = findNodeIndex(app.screen.nodes, "rightPane")
  doAssert leftW0 > 180.0'f32 and centerW0 > 400.0'f32
  doAssert app.screen.nodes[rightIdx].visible

  # Scrollbar drag on Order Book
  let vpIdx = findNodeIndex(app.screen.nodes, "orderBookList")
  doAssert vpIdx >= 0 and app.screen.nodes[vpIdx].list.itemCount == 250'i32
  let vr = app.screen.nodes[vpIdx].rect
  app.input.mouseX = vr.x + vr.w - 6.0'f32
  app.input.mouseY = vr.y + 12.0'f32
  app.input.mouseDown = true; app.input.mouseJustPressed = true
  discard stepDeskFrame(app, TextInputEvent(), noopClip, measure, 0.016'f32)
  doAssert app.screen.nodes[vpIdx].list.draggingScrollbar
  app.input.mouseJustPressed = false
  app.input.mouseY = vr.y + vr.h * 0.7'f32
  discard stepDeskFrame(app, TextInputEvent(), noopClip, measure, 0.016'f32)
  doAssert app.screen.nodes[vpIdx].list.scrollY > 500.0'f32
  app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepDeskFrame(app, TextInputEvent(), noopClip, measure, 0.016'f32)

  # Tick, risk alert, detach multi-window, inspector HUD
  app.advanceTick()
  app.selectSymbol(1'i32)
  doAssert "ETH" in app.screen.nodes[findNodeIndex(app.screen.nodes, "livePricePill")].text
  app.toggleRiskAlert()
  doAssert "ALERT" in app.detachedScreen.nodes[findNodeIndex(app.detachedScreen.nodes, "riskAlertBanner")].text

  app.toggleDetachRisk()
  doAssert app.wantDockDetach and app.dock.activeWindowCount() == 2'i32
  doAssert not app.screen.nodes[rightIdx].visible
  doAssert app.screen.nodes[findNodeIndex(app.screen.nodes, "centerPane")].rect.w > centerW0 + 150.0'f32

  # Filter narrows order book cleanly & updates header count; hover preserves active class delta
  let fIdx = findNodeIndex(app.screen.nodes, "filterInput")
  app.screen.nodes[fIdx].text = "ICEBERG"
  app.applyOrderBookFilter(resetScroll = true)
  doAssert app.listRows["orderBookList"].len == 50
  doAssert abs(app.screen.nodes[vpIdx].list.scrollY) < 0.01'f32
  doAssert "(50 Levels)" in app.screen.nodes[findNodeIndex(app.screen.nodes, "centerHeaderBar")].text
  app.screen.nodes[fIdx].text = ""
  app.applyOrderBookFilter(resetScroll = true)

  # Hovering a button with active compiled class delta preserves class styling (no reversion)
  let rExecIdx = findNodeIndex(app.detachedScreen.nodes, "riskExecBtn")
  let hovStyle = resolveStyle(app.detachedScreen.nodes[rExecIdx], UiInputState(hoveredId: "riskExecBtn"))
  doAssert hovStyle.bgColor.r > 120'u8, "Hovered .alert button lost its compiled red delta!"

  # Simulate click inside detached window toggling risk alert back to nominal
  let reRect = app.detachedScreen.nodes[rExecIdx].rect
  app.detachedInput = UiInputState(mouseX: reRect.x + 12.0'f32, mouseY: reRect.y + 12.0'f32,
                                   mouseDown: true, mouseJustPressed: true)
  discard stepDetachedFrame(app)
  app.detachedInput.mouseJustPressed = false; app.detachedInput.mouseDown = false; app.detachedInput.mouseJustReleased = true
  doAssert stepDetachedFrame(app)
  doAssert not app.riskAlert
  doAssert "NOMINAL" in app.screen.nodes[findNodeIndex(app.screen.nodes, "riskAlertBanner")].text

  app.toggleInspector()
  doAssert app.inspector.enabled
  app.buildDeskDrawCmds(measure)
  var hasInspectorCmd = false
  for c in app.cmds:
    case c.kind
    of cmdText:
      if "INSPECTOR [F12]" in c.text: hasInspectorCmd = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert hasInspectorCmd

  let primarySurf = renderToRgba(1140'i32, 700'i32, app.screen.backgroundColor,
                                 app.cmds, font, app.screen.images)
  doAssert primarySurf.countNonBg(app.screen.backgroundColor) > 2500

  app.buildDetachedDrawCmds(measure)
  let detSurf = renderToRgba(340'i32, 600'i32, app.detachedScreen.backgroundColor,
                             app.detachedCmds, font, app.detachedScreen.images)
  doAssert detSurf.countNonBg(app.detachedScreen.backgroundColor) > 600

proc testSnapshotNotifierDirtyAndI18n() =
  var n = newValueNotifier("initial")
  doAssert not n.dirty and n.generation == 0'i32 and not n.consumeDirty()
  n.setValue("ação")
  doAssert n.dirty and n.generation == 1'i32 and n.consumeDirty()
  doAssert not n.consumeDirty()
  var b = newSnapshotBinding(n)
  doAssert b.takeDirty() # initial loading snapshot pending
  doAssert b.bindingSnapshot().kind == skLoading
  n.setValue("€100 日本語")
  doAssert b.takeDirty() and not b.takeDirty()
  let snap = b.bindingSnapshot()
  doAssert snap.kind == skData and snap.data == "€100 日本語"
  doAssert b.generation == 1'i32
  b.setBindingError("falhou")
  doAssert b.takeDirty() and b.bindingSnapshot().kind == skError
  doAssert b.bindingSnapshot().error == "falhou"
  var nilB: SnapshotBinding[string]
  doAssert not nilB.takeDirty() and nilB.bindingSnapshot().kind == skLoading
  ## Snapshot loading label is i18n-first (state.loading).
  let th = defaultDarkTheme()
  let sl = snapshotString("snapI18n", loadingSnapshot[string](), th)
  doAssert sl.children[0].children[1].i18nKey == "state.loading"
  doAssert sl.children[0].children[1].text == "Loading..."
  var store = initI18nStore("pt-BR", "pt-BR")
  store.registerCatalog(parseLocaleCatalog(readFile("locales/pt-BR.json")))
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(sl, 300.0'f32, 100.0'f32, retained, nodes, input, evs,
                     makeMockTextMeasurer(), store = store, theme = th)
  let idx = findNodeIndex(nodes, "snapI18n:loading")
  doAssert idx >= 0 and nodes[idx].displayText == "Carregando..."

proc testSyncBindingsGenerationEarlyOut() =
  let suite = parseJson(readFile("spec/conformance/test_phase12_reactive_v2.json"))
  var scr = parseScreenIrJson(suite["screen"])
  var store = initReactiveStore()
  store.setReactiveText("ticker.price", "€100")
  var lastGen = 0'u32
  let r1 = syncBindings(scr, store, lastGen)
  doAssert r1.changed and lastGen == store.generation
  let tIdx = findNodeIndex(scr.nodes, "tickerPrice")
  doAssert tIdx >= 0 and scr.nodes[tIdx].text == "€100"
  let r2 = syncBindings(scr, store, lastGen)
  doAssert not r2.changed and not r2.layoutDirty
  scr.nodes[tIdx].text = "local"; scr.nodes[tIdx].displayText = "local"
  discard syncBindings(scr, store, lastGen)
  doAssert scr.nodes[tIdx].text == "local", "unchanged generation must skip rescan"
  store.setReactiveText("ticker.price", "US$ 200")
  let r3 = syncBindings(scr, store, lastGen)
  doAssert r3.changed and scr.nodes[tIdx].text == "US$ 200"

proc testDeskPersistentAnimatorAndOverlay() =
  let measure = initFontEngine(EmbeddedFont).makeTextMeasurer()
  let noopClip = ClipboardOps(getText: proc (): string = "", setText: proc (t: string) = discard t)
  var app = initDeskApp(QuantIr)
  let btnIdx = findNodeIndex(app.screen.nodes, "btnTickStream")
  doAssert btnIdx >= 0
  let targetId = app.screen.nodes[btnIdx].id
  app.screen.nodes[btnIdx].transitions = @[
    TransitionSpec(property: tpAll, durationSec: 0.2'f32, delaySec: 0.0'f32, timing: BezierLinear)]
  app.screen.nodes[btnIdx].styleHover.bgColor = Color(r: 240'u8, g: 120'u8, b: 40'u8, a: 255'u8)
  app.animator = initAnimator(app.screen, app.overlays.openIds)
  let r = app.screen.nodes[btnIdx].rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  discard stepDeskFrame(app, TextInputEvent(), noopClip, measure, 0.05'f32)
  let tIdx = findMotionTrackIdx(app.animator, targetId)
  doAssert tIdx >= 0 and app.animator.tracks[tIdx].bg.active
  let midR = app.animator.tracks[tIdx].bg.curVal.r
  app.screen.nodes[btnIdx].overlay = OverlaySpec(kind: okModal, trapFocus: false,
    backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 111'u8),
    openTransform: IdentityTransform, closedTransform: IdentityTransform)
  var ovEvs: seq[UiEvent] = @[]
  openOverlay(app.overlays, app.screen.nodes, targetId, app.input, ovEvs)
  doAssert app.overlays.isOverlayOpen(targetId)
  app.buildDeskDrawCmds(measure)
  var sawBackdrop = false
  for c in app.cmds:
    case c.kind
    of cmdRect:
      if c.fillColor.a == 111'u8: sawBackdrop = true
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath,
       cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawBackdrop, "persistent overlay state must reach draw commands"
  doAssert app.animator.tracks.len == app.screen.nodes.len
  let afterIdx = findMotionTrackIdx(app.animator, targetId)
  doAssert afterIdx >= 0 and app.animator.tracks[afterIdx].bg.active
  doAssert app.animator.tracks[afterIdx].bg.curVal.r >= midR

proc runPhase12ReactiveTests*() =
  testReactiveStoreUtf8AndKinds()
  testCompiledClassDeltasAndDockRatio()
  testSyncBindingsGenerationEarlyOut()
  testSnapshotNotifierDirtyAndI18n()
  testDeskAppAndFramebufferParity()
  testDeskPersistentAnimatorAndOverlay()
  echo "test_phase12_reactive.nim passed (ReactiveStore UTF-8, ClassDeltas, SplitDock, sync generation, snapshot notifier dirty/i18n, Inspector, persistent desk animator/overlay, CPU render)."

when isMainModule:
  runPhase12ReactiveTests()
