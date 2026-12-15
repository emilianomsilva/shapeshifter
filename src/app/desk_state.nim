## Headless controller for Phase 12 Meridian Quant & Telemetry Workbench (-nim).
## Wires ReactiveStore data-bindings, compiled CSS ClassDeltas, Split-Docking multi-window,
## VirtualList Order Book with draggable scrollbar, and Inspector HUD metrics.

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, reactive_types]
import core/[anchor_solver, animator, breakpoint_solver, class_deltas, draw_builder, flex_solver,
             interaction, ir_loader, overlay, reactive, split_dock, text_input, virtual_list]
when not defined(release) or defined(shapeshifterInspector):
  import core/inspector

type
  DeskApp* = object
    screen*: ScreenIR
    detachedScreen*: ScreenIR
    store*: ReactiveStore
    dock*: DockWorkspace
    input*: UiInputState
    detachedInput*: UiInputState
    inspector*: InspectorMetrics
    listRows*: Table[string, seq[string]]
    allRows*: seq[string]
    allRowsLower*: seq[string]
    events*: seq[UiEvent]
    detachedEvents*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    detachedCmds*: seq[DrawCmd]
    animator*: AnimatorState
    overlays*: OverlayState
    detachedAnimator*: AnimatorState
    detachedOverlays*: OverlayState
    bindGeneration*: uint32
    detachedBindGeneration*: uint32
    symbolIdx*: int32
    tickCount*: int32
    riskAlert*: bool
    lastFrameW*, lastFrameH*: float32
    wantDockDetach*: bool

const
  SymCodes = ["BTC", "ETH", "SOL"]
  BaseCents = [6421050'i32, 341820'i32, 18465'i32]

proc fmtCents(cents: int32): string =
  let c = max(0'i32, cents)
  let whole = c div 100'i32
  let frac = c mod 100'i32
  let fracStr = if frac < 10'i32: "0" & $frac else: $frac
  let wStr = $whole
  if wStr.len > 3:
    result = "$" & wStr[0 ..< wStr.len - 3] & "," & wStr[wStr.len - 3 .. ^1] & "." & fracStr
  else:
    result = "$" & wStr & "." & fracStr

proc fmtDeltaPct(bp: int32): string =
  let a = abs(bp)
  let whole = a div 100'i32
  let frac = a mod 100'i32
  let sign = if bp >= 0'i32: "+" else: "-"
  let fracStr = if frac < 10'i32: "0" & $frac else: $frac
  result = sign & $whole & "." & fracStr & "%"

proc syncBothScreens(app: var DeskApp) =
  discard syncBindings(app.screen, app.store, app.bindGeneration)
  discard syncBindings(app.detachedScreen, app.store, app.detachedBindGeneration)

proc setClassBoth(app: var DeskApp; nodeId, cls: string; active: bool) =
  let sIdx = findNodeIndex(app.screen.nodes, nodeId)
  if sIdx >= 0:
    if active: discard app.screen.nodes[sIdx].addClass(cls)
    else: discard app.screen.nodes[sIdx].removeClass(cls)
  let dIdx = findNodeIndex(app.detachedScreen.nodes, nodeId)
  if dIdx >= 0:
    if active: discard app.detachedScreen.nodes[dIdx].addClass(cls)
    else: discard app.detachedScreen.nodes[dIdx].removeClass(cls)

proc isInRightSubtree(nodes: openArray[InteractiveNode]; n: InteractiveNode): bool =
  if n.id == "rightPane": return true
  var pid = n.parentId
  var steps = 0
  while pid.len > 0 and steps <= nodes.len:
    if pid == "rightPane": return true
    let pIdx = findNodeIndex(nodes, pid)
    if pIdx < 0: return false
    pid = nodes[pIdx].parentId
    inc steps
  result = false

proc buildDetachedSubtree(src: ScreenIR): ScreenIR =
  ## Builds a standalone ScreenIR containing rightPane + all its descendants for secondary OS window.
  result = src
  result.nodes = @[]
  for n in src.nodes:
    if isInRightSubtree(src.nodes, n):
      var copyNode = n
      if copyNode.id == "rightPane":
        copyNode.dockZone = dzNone
        copyNode.visible = true
        copyNode.baseVisible = true
        copyNode.rect = Rect(x: 10.0'f32, y: 10.0'f32, w: 320.0'f32, h: 600.0'f32)
      result.nodes.add(copyNode)

proc updateSparkline(app: var DeskApp) =
  let idx = findNodeIndex(app.screen.nodes, "sparkCard")
  if idx < 0: return
  let bullish = (app.tickCount mod 3'i32) != 2'i32
  let strokeCol =
    if bullish: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8)
    else: Color(r: 239'u8, g: 68'u8, b: 68'u8, a: 255'u8)
  var pts: seq[float32] = @[]
  for k in 0 ..< 16:
    let x = float32(k) / 15.0'f32
    let phase = float32(k + int(app.tickCount) + int(app.symbolIdx) * 3) * 0.55'f32
    let trend = if bullish: 0.72'f32 - x * 0.45'f32 else: 0.30'f32 + x * 0.42'f32
    let y = clamp(trend + sin(phase) * 0.14'f32, 0.10'f32, 0.88'f32)
    pts.add(0.03'f32 + x * 0.94'f32)
    pts.add(y)
  app.screen.nodes[idx].svgPaths = @[
    VectorPathOp(points: @[0.02'f32, 0.25'f32, 0.98'f32, 0.25'f32], closed: false,
                 fillColor: Color(a: 0'u8), strokeColor: Color(r: 30'u8, g: 41'u8, b: 59'u8, a: 255'u8), strokeWidth: 1.0'f32),
    VectorPathOp(points: @[0.02'f32, 0.50'f32, 0.98'f32, 0.50'f32], closed: false,
                 fillColor: Color(a: 0'u8), strokeColor: Color(r: 30'u8, g: 41'u8, b: 59'u8, a: 255'u8), strokeWidth: 1.0'f32),
    VectorPathOp(points: @[0.02'f32, 0.75'f32, 0.98'f32, 0.75'f32], closed: false,
                 fillColor: Color(a: 0'u8), strokeColor: Color(r: 30'u8, g: 41'u8, b: 59'u8, a: 255'u8), strokeWidth: 1.0'f32),
    VectorPathOp(points: pts, closed: false, fillColor: Color(a: 0'u8),
                 strokeColor: strokeCol, strokeWidth: 2.5'f32)
  ]

proc applyOrderBookFilter*(app: var DeskApp; resetScroll = true) =
  let fIdx = findNodeIndex(app.screen.nodes, "filterInput")
  let q = if fIdx >= 0: toLowerAscii(app.screen.nodes[fIdx].text.strip()) else: ""
  var filtered: seq[string] = @[]
  if q.len == 0:
    filtered = app.allRows
  else:
    for i in 0 .. app.allRows.high:
      if q in app.allRowsLower[i]:
        filtered.add(app.allRows[i])
  app.listRows["orderBookList"] = filtered
  let vpIdx = findNodeIndex(app.screen.nodes, "orderBookList")
  if vpIdx >= 0:
    app.screen.nodes[vpIdx].list.itemCount = int32(filtered.len)
    if resetScroll:
      app.screen.nodes[vpIdx].list.scrollY = 0.0'f32
    if app.screen.nodes[vpIdx].list.selectedIndex >= int32(filtered.len):
      app.screen.nodes[vpIdx].list.selectedIndex = NoRow
  app.store.setReactiveText("orderbook.header",
    SymCodes[app.symbolIdx] & "-USD Perpetual | L2 Depth (" & $filtered.len & " Levels)")
  app.syncBothScreens()

proc rebuildOrderBook*(app: var DeskApp) =
  app.allRows.setLen(0)
  app.allRowsLower.setLen(0)
  let baseC = BaseCents[app.symbolIdx] + (app.tickCount mod 7'i32) * 35'i32
  let code = SymCodes[app.symbolIdx]
  for i in 0 ..< 250:
    let lvl = int32(i + 1)
    let isAsk = (i mod 2) == 0
    let stepC = if isAsk: baseC + lvl * 25'i32 else: max(100'i32, baseC - lvl * 25'i32)
    let side = if isAsk: "ASK" else: "BID"
    let qtyTenths = 4'i32 + int32((i * 19 + int(app.tickCount) * 7) mod 85)
    let row = "#" & align($lvl, 3, '0') & " " & code & "  " & side & "  " &
              fmtCents(stepC) & "  |  Qty: " & $(qtyTenths div 10) & "." & $(qtyTenths mod 10) &
              "  |  " & (if (i mod 5) == 0: "ICEBERG" else: "L2-DMA")
    app.allRows.add(row)
    app.allRowsLower.add(toLowerAscii(row))
  app.applyOrderBookFilter()

proc refreshMarketBindings(app: var DeskApp) =
  let tickOff = (app.tickCount mod 5'i32) * 42'i32 - 64'i32
  let bps = [242'i32 + (app.tickCount mod 4'i32) * 18'i32,
             118'i32 - (app.tickCount mod 3'i32) * 95'i32,
             -84'i32 + (app.tickCount mod 3'i32) * 75'i32]
  let actC = BaseCents[app.symbolIdx] + tickOff * (app.symbolIdx + 1'i32)
  let actBp = bps[app.symbolIdx]
  let bullish = actBp >= 0'i32
  app.store.setReactiveText("ticker.price", SymCodes[app.symbolIdx] & " " & fmtCents(actC) & " " & fmtDeltaPct(actBp))
  let visCount = app.listRows.getOrDefault("orderBookList", app.allRows).len
  app.store.setReactiveText("orderbook.header", SymCodes[app.symbolIdx] & "-USD Perpetual | L2 Depth (" & $visCount & " Levels)")
  app.store.setReactiveText("watchlist.stats", "3 Feeds | Tick #" & $app.tickCount & " | Win: " & $app.dock.activeWindowCount())
  app.store.setReactiveText("watch.btc", "BTC " & fmtCents(BaseCents[0] + tickOff) & " " & fmtDeltaPct(bps[0]))
  app.store.setReactiveText("watch.eth", "ETH " & fmtCents(BaseCents[1] + tickOff div 2) & " " & fmtDeltaPct(bps[1]))
  app.store.setReactiveText("watch.sol", "SOL " & fmtCents(BaseCents[2] + tickOff div 5) & " " & fmtDeltaPct(bps[2]))
  app.setClassBoth("livePricePill", "bullish", bullish)
  app.setClassBoth("livePricePill", "bearish", not bullish)
  app.syncBothScreens()

proc layoutDesk*(app: var DeskApp; winW, winH: float32) =
  app.lastFrameW = max(320.0'f32, winW)
  app.lastFrameH = max(240.0'f32, winH)
  resolveAnchors(app.screen, app.lastFrameW, app.lastFrameH, applyMirror = false)
  applyBreakpoints(app.screen, app.lastFrameW, app.lastFrameH)
  let wsBounds = Rect(x: 16.0'f32, y: 76.0'f32,
                      w: max(280.0'f32, app.lastFrameW - 32.0'f32),
                      h: max(180.0'f32, app.lastFrameH - 92.0'f32))
  resolveSplitDockLayout(app.screen, app.dock, wsBounds)
  resolveContainerTree(app.screen, app.lastFrameW)
  app.inspector.windowW = app.lastFrameW
  app.inspector.windowH = app.lastFrameH
  app.inspector.activeWindowCount = app.dock.activeWindowCount()

proc layoutDetached*(app: var DeskApp; winW, winH: float32) =
  let effW = max(200.0'f32, winW)
  let effH = max(200.0'f32, winH)
  applyBreakpoints(app.detachedScreen, effW, effH)
  let rIdx = findNodeIndex(app.detachedScreen.nodes, "rightPane")
  if rIdx >= 0:
    app.detachedScreen.nodes[rIdx].rect = Rect(
      x: 10.0'f32, y: 10.0'f32,
      w: max(180.0'f32, effW - 20.0'f32),
      h: max(180.0'f32, effH - 20.0'f32)
    )
    app.detachedScreen.nodes[rIdx].visible = true
  resolveContainerTree(app.detachedScreen, effW)

proc selectSymbol*(app: var DeskApp; idx: int32) =
  app.symbolIdx = clamp(idx, 0'i32, 2'i32)
  const TabIds = ["btnSymBtc", "btnSymEth", "btnSymSol"]
  const WatchIds = ["btnWatchBtc", "btnWatchEth", "btnWatchSol"]
  for i in 0 .. 2:
    let on = (int32(i) == app.symbolIdx)
    app.setClassBoth(TabIds[i], "selected", on)
    app.setClassBoth(WatchIds[i], "selected", on)
  app.rebuildOrderBook()
  app.updateSparkline()
  app.refreshMarketBindings()

proc advanceTick*(app: var DeskApp) =
  inc app.tickCount
  app.rebuildOrderBook()
  app.updateSparkline()
  app.refreshMarketBindings()

proc toggleRiskAlert*(app: var DeskApp) =
  app.riskAlert = not app.riskAlert
  if app.riskAlert:
    app.store.setReactiveText("risk.status", "ALERT: VAR BREACH (84.2%)")
    app.store.setReactiveText("risk.var", "99% VaR (1d): $418,920 [HIGH]")
    app.store.setReactiveText("risk.sharpe", "Sharpe 30d: 1.42 | MaxDD -6.8%")
  else:
    app.store.setReactiveText("risk.status", "MARGIN: NOMINAL (31.4%)")
    app.store.setReactiveText("risk.var", "99% VaR (1d): $142,850")
    app.store.setReactiveText("risk.sharpe", "Sharpe 30d: 2.84 | MaxDD -1.4%")
  app.setClassBoth("riskAlertBanner", "nominal", not app.riskAlert)
  app.setClassBoth("riskAlertBanner", "alert", app.riskAlert)
  app.setClassBoth("riskExecBtn", "alert", app.riskAlert)
  app.syncBothScreens()

proc toggleDetachRisk*(app: var DeskApp) =
  if app.dock.isPaneDetached("rightPane"):
    discard app.dock.redockPane("rightPane")
    app.wantDockDetach = false
    app.store.setReactiveText("dock.btnLabel", "Float Risk Window")
  else:
    discard app.dock.detachDockPane("rightPane")
    app.wantDockDetach = true
    app.store.setReactiveText("dock.btnLabel", "Re-dock Risk Pane")
  app.setClassBoth("btnDetachRisk", "selected", app.wantDockDetach)
  app.syncBothScreens()
  app.refreshMarketBindings()
  app.layoutDesk(app.lastFrameW, app.lastFrameH)

proc toggleInspector*(app: var DeskApp) =
  when not defined(release) or defined(shapeshifterInspector):
    app.inspector.enabled = not app.inspector.enabled
    app.setClassBoth("btnToggleInspector", "selected", app.inspector.enabled)
  else:
    discard app

proc initDeskApp*(irJson: string): DeskApp =
  var scr = parseScreenIr(irJson)
  result = DeskApp(
    screen: scr,
    detachedScreen: buildDetachedSubtree(scr),
    store: initReactiveStore(),
    dock: initDockWorkspace(scr, gap = 12.0'f32),
    listRows: initTable[string, seq[string]](),
    inspector: InspectorMetrics(
      nodeCount: int32(scr.nodes.len), windowW: scr.refW1, windowH: scr.refH1,
      activeWindowCount: 1'i32, fpsEstimate: 60'i32, enabled: false
    ),
    lastFrameW: scr.refW1, lastFrameH: scr.refH1
  )
  result.overlays = initOverlays(result.screen)
  result.animator = initAnimator(result.screen, result.overlays.openIds)
  result.detachedOverlays = initOverlays(result.detachedScreen)
  result.detachedAnimator = initAnimator(result.detachedScreen, result.detachedOverlays.openIds)
  result.store.setReactiveText("risk.status", "MARGIN: NOMINAL (31.4%)")
  result.store.setReactiveText("risk.var", "99% VaR (1d): $142,850")
  result.store.setReactiveText("risk.sharpe", "Sharpe 30d: 2.84 | MaxDD -1.4%")
  result.store.setReactiveText("dock.btnLabel", "Float Risk Window")
  result.selectSymbol(0'i32)
  result.layoutDesk(scr.refW1, scr.refH1)
  result.layoutDetached(340.0'f32, 600.0'f32)

proc handleButtonAction(app: var DeskApp; id: string) =
  if id == "btnSymBtc" or id == "btnWatchBtc": app.selectSymbol(0'i32)
  elif id == "btnSymEth" or id == "btnWatchEth": app.selectSymbol(1'i32)
  elif id == "btnSymSol" or id == "btnWatchSol": app.selectSymbol(2'i32)
  elif id == "btnTickStream": app.advanceTick()
  elif id == "btnToggleRisk" or id == "riskExecBtn": app.toggleRiskAlert()
  elif id == "btnDetachRisk" or id == "btnDockBack": app.toggleDetachRisk()
  elif id == "btnToggleInspector": app.toggleInspector()

proc stepDeskFrame*(app: var DeskApp; keyEv: TextInputEvent; clipboard: ClipboardOps;
                    measure: TextMeasurer; dt: float32): bool =
  app.events.setLen(0)
  let hadInput = app.input.mouseJustPressed or app.input.mouseJustReleased or
                 app.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or keyEv.textInput.len > 0
  let prevHov = app.input.hoveredId
  let prevCaret = app.input.caretVisible
  updateInteraction(app.screen.nodes, app.input, app.events)
  let fIdx = findNodeIndex(app.screen.nodes, "filterInput")
  if fIdx >= 0:
    updateTextMouseSelection(app.screen.nodes[fIdx], app.input,
                             app.screen.nodes[fIdx].styleNormal.padding.left, measure)
  processTextInput(app.screen.nodes, app.input, keyEv, clipboard, dt, app.events)
  let vpIdx = findNodeIndex(app.screen.nodes, "orderBookList")
  for ev in app.events:
    case ev.kind
    of evClick: app.handleButtonAction(ev.targetId)
    of evChange:
      if ev.targetId == "filterInput": app.applyOrderBookFilter(resetScroll = true)
    of evSubmit, evMouseEnter, evMouseLeave, evFocus, evBlur,
       evListSelect, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard
  if vpIdx >= 0:
    let prevScroll = app.screen.nodes[vpIdx].list.scrollY
    let prevBar = app.screen.nodes[vpIdx].list.scrollbarHovered
    let prevDrag = app.screen.nodes[vpIdx].list.draggingScrollbar
    updateVirtualList(app.screen.nodes[vpIdx], app.input, app.events, dt)
    if abs(app.screen.nodes[vpIdx].list.scrollY - prevScroll) > 0.01'f32 or
       app.screen.nodes[vpIdx].list.scrollbarHovered != prevBar or
       app.screen.nodes[vpIdx].list.draggingScrollbar != prevDrag:
      result = true
  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if hasActiveAnimations(app.animator): result = true
  app.inspector.hoveredId = app.input.hoveredId
  app.inspector.focusedId = app.input.focusedId
  if app.events.len > 0 or hadInput or app.input.hoveredId != prevHov or app.input.caretVisible != prevCaret:
    result = true

proc stepDetachedFrame*(app: var DeskApp): bool =
  app.detachedEvents.setLen(0)
  let prevHov = app.detachedInput.hoveredId
  updateInteraction(app.detachedScreen.nodes, app.detachedInput, app.detachedEvents)
  for ev in app.detachedEvents:
    if ev.kind == evClick: app.handleButtonAction(ev.targetId)
  result = app.detachedEvents.len > 0 or app.detachedInput.hoveredId != prevHov

proc buildDeskDrawCmds*(app: var DeskApp; measure: TextMeasurer) =
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, app.cmds)
  app.inspector.drawCmdCount = int32(app.cmds.len)
  when not defined(release) or defined(shapeshifterInspector):
    emitInspectorOverlay(app.screen, app.inspector, app.cmds)

proc buildDetachedDrawCmds*(app: var DeskApp; measure: TextMeasurer) =
  buildFrameDrawCmds(app.detachedScreen, app.detachedInput, app.listRows,
                     app.detachedAnimator, app.detachedOverlays,
                     measure, app.detachedCmds)
