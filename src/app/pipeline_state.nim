## Headless controller for Phase 10 Hybrid Dynamic Layout UI (KubePulse CI/CD Pipeline Inspector).
## Layer 4 (app): pure headless core + stateful Flexbox/Grid/Accordion/Chip/@media demo.

import std/[strformat, strutils, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, layout_types, nodes, style]
import core/[animator, flex_solver, i18n, interaction, ir_loader, overlay, text_input, virtual_list]

type
  PipelineApp* = object
    screen*: ScreenIR
    i18n*: I18nStore
    input*: UiInputState
    allPods*, allPodsLower*: seq[string]
    listRows*: Table[string, seq[string]]
    activeChips*: Table[string, bool]
    extraChipsShown*: bool
    stage1Open*, stage2Open*, compactGrid*: bool
    baseChipStyles*: Table[string, VisualStyle]
    baseGridCols*: seq[GridTrack]
    animator*: AnimatorState
    overlays*: OverlayState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    layoutDirty*: bool

const
  AllChipIds = [
    "chipProd", "chipCanary", "chipRust", "chipGpu",
    "chipE2e", "chipCache", "chipZeroDt", "chipHelmSync"
  ]
  ChipActiveFill = Color(r: 37'u8, g: 99'u8, b: 235'u8, a: 255'u8)
  ChipActiveBorder = Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  ChipActiveText = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc buildPodCatalog(): tuple[items, lower: seq[string]] =
  const
    Roles = ["api-gateway", "rust-worker", "cuda-infer", "canary-edge", "zstd-cache", "e2e-runner", "helm-sync", "prod-ingress"]
    Regions = ["us-east-1a", "us-east-1b", "eu-west-1c"]
    Tags = [
      "prod-cluster", "canary-gate", "rust-worker", "cuda-pool-a10",
      "e2e-headless", "zstd-cache", "zero-downtime", "helm-argocd"
    ]
  result.items = newSeqOfCap[string](1000)
  result.lower = newSeqOfCap[string](1000)
  for i in 0 ..< 1000:
    let role = Roles[i mod Roles.len]
    let reg = Regions[(i div 3) mod Regions.len]
    let tag = Tags[i mod Tags.len]
    let lat = 6 + (i * 7) mod 44
    let line = fmt"pod-{role}-{i:03} [{reg}] {lat}ms · {tag}"
    result.items.add(line)
    result.lower.add(toLower(line))

proc setNodeLabel(screen: var ScreenIR; id, label: string) =
  let idx = findNodeIndex(screen.nodes, id)
  if idx >= 0:
    screen.nodes[idx].text = label
    screen.nodes[idx].displayText = label

proc setNodeVisible(screen: var ScreenIR; id: string; vis: bool) =
  let idx = findNodeIndex(screen.nodes, id)
  if idx >= 0:
    screen.nodes[idx].visible = vis
    screen.nodes[idx].baseVisible = vis

proc refreshChipHighlights(app: var PipelineApp) =
  for id in AllChipIds:
    let idx = findNodeIndex(app.screen.nodes, id)
    if idx < 0: continue
    if app.activeChips.getOrDefault(id, false):
      app.screen.nodes[idx].styleNormal.bgColor = ChipActiveFill
      app.screen.nodes[idx].styleNormal.borderColor = ChipActiveBorder
      app.screen.nodes[idx].styleNormal.textColor = ChipActiveText
    elif id in app.baseChipStyles:
      app.screen.nodes[idx].styleNormal = app.baseChipStyles[id]

proc applyPodFilter*(app: var PipelineApp; resetScroll = true) =
  let sIdx = findNodeIndex(app.screen.nodes, "pipelineSearch")
  let q = if sIdx >= 0: toLower(app.screen.nodes[sIdx].text.strip()) else: ""
  var activeTagTerms: seq[string] = @[]
  for id in AllChipIds:
    if app.activeChips.getOrDefault(id, false):
      let cIdx = findNodeIndex(app.screen.nodes, id)
      if cIdx >= 0:
        activeTagTerms.add(toLower(app.screen.nodes[cIdx].text))

  var filtered: seq[string] = @[]
  for i in 0 .. app.allPods.high:
    let low = app.allPodsLower[i]
    if q.len > 0 and not (q in low):
      continue
    if activeTagTerms.len > 0:
      var matched = false
      for t in activeTagTerms:
        if t in low:
          matched = true; break
      if not matched: continue
    filtered.add(app.allPods[i])

  app.listRows["podEventList"] = filtered
  let vpIdx = findNodeIndex(app.screen.nodes, "podEventList")
  if vpIdx >= 0:
    app.screen.nodes[vpIdx].list.itemCount = int32(filtered.len)
    if resetScroll or app.screen.nodes[vpIdx].list.selectedIndex >= int32(filtered.len):
      app.screen.nodes[vpIdx].list.scrollY = 0.0'f32
      app.screen.nodes[vpIdx].list.selectedIndex = NoRow
      app.screen.nodes[vpIdx].list.hoveredIndex = NoRow
  app.screen.setNodeLabel("asideTitle", fmt"Live Pod Stream ({filtered.len} / {app.allPods.len} pods)")

proc refreshPipelineSummary*(app: var PipelineApp; winW: float32) =
  let bpTag = if winW <= 820.0'f32: "MOBILE @media(<=820px) 1-col" else: "DESKTOP 3-col Grid"
  let chipCnt = if app.extraChipsShown: 8 else: 6
  let s1 = if app.stage1Open: "Open" else: "Collapsed"
  let s2 = if app.stage2Open: "Open" else: "Collapsed"
  app.screen.setNodeLabel(
    "stageSummary",
    fmt"{bpTag} · Tags:{chipCnt} · Stage1:{s1} · Stage2:{s2} — Click stages or tags for live reflow"
  )

proc applyStateAndReflow*(app: var PipelineApp; winW, winH: float32) =
  app.screen.setNodeVisible("stage1Body", app.stage1Open)
  app.screen.setNodeVisible("stage2Body", app.stage2Open)
  app.screen.setNodeVisible("chipZeroDt", app.extraChipsShown)
  app.screen.setNodeVisible("chipHelmSync", app.extraChipsShown)

  app.screen.setNodeLabel(
    "btnAccordion1",
    (if app.stage1Open: "[-] " else: "[+] ") & "Stage 1: Container Build & Layer Cache (14.2s)"
  )
  app.screen.setNodeLabel(
    "btnAccordion2",
    (if app.stage2Open: "[-] " else: "[+] ") & "Stage 2: Canary Smoke & Traffic Shift (4.2s)"
  )
  app.screen.setNodeLabel("btnAddChip", if app.extraChipsShown: "- Extra Tags" else: "+ Tag Chip")
  app.screen.setNodeLabel("btnCompact", if app.compactGrid: "Full Grid" else: "Compact Grid")

  let gIdx = findNodeIndex(app.screen.nodes, "clusterGrid")
  if gIdx >= 0:
    if app.compactGrid:
      app.screen.nodes[gIdx].baseLayout.gridCols = @[
        GridTrack(kind: gtkFr, value: 1.0'f32),
        GridTrack(kind: gtkFr, value: 1.0'f32)
      ]
    else:
      app.screen.nodes[gIdx].baseLayout.gridCols = app.baseGridCols
  app.screen.setNodeVisible("canaryBanner", not app.compactGrid)
  app.screen.setNodeVisible("slaCard", not app.compactGrid)

  app.refreshChipHighlights()
  app.refreshPipelineSummary(winW)
  resolveHybridLayout(app.screen, winW, winH)
  app.layoutDirty = false

proc initPipelineApp*(irJson, enJson: string): PipelineApp =
  var screen = parseScreenIr(irJson)
  var store = initI18nStore(fallbackLocale = "en-US", activeLocale = "en-US")
  store.registerCatalog(parseLocaleCatalog(enJson))
  applyLocale(screen, store)

  var baseStyles = initTable[string, VisualStyle]()
  for id in AllChipIds:
    let idx = findNodeIndex(screen.nodes, id)
    if idx >= 0: baseStyles[id] = screen.nodes[idx].styleNormal

  var baseCols: seq[GridTrack] = @[]
  let gIdx = findNodeIndex(screen.nodes, "clusterGrid")
  if gIdx >= 0: baseCols = screen.nodes[gIdx].baseLayout.gridCols

  let cat = buildPodCatalog()
  let ov = initOverlays(screen)
  result = PipelineApp(
    screen: screen, i18n: store,
    input: UiInputState(caretVisible: false),
    allPods: cat.items, allPodsLower: cat.lower,
    listRows: initTable[string, seq[string]](),
    activeChips: initTable[string, bool](),
    extraChipsShown: false,
    stage1Open: true,
    stage2Open: true,
    compactGrid: false,
    baseChipStyles: baseStyles,
    baseGridCols: baseCols,
    overlays: ov,
    events: newSeqOfCap[UiEvent](16),
    cmds: newSeqOfCap[DrawCmd](256),
    layoutDirty: true
  )
  result.applyPodFilter(resetScroll = true)
  result.applyStateAndReflow(screen.refW1, screen.refH1)
  result.animator = initAnimator(result.screen, result.overlays.openIds)

proc stepPipelineFrame*(app: var PipelineApp; keyEv: TextInputEvent; clipboard: ClipboardOps;
                        measure: TextMeasurer; dt, winW, winH: float32): bool =
  app.events.setLen(0)
  let prevCaret = app.input.caretVisible
  let hadInput = app.input.mouseJustPressed or app.input.mouseJustReleased or
                 app.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or keyEv.textInput.len > 0

  let ovRes = updateOverlaysAndInteraction(app.screen, app.overlays, app.animator,
                                           app.input, keyEv, dt, app.events)
  let sIdx = findNodeIndex(app.screen.nodes, "pipelineSearch")
  if sIdx >= 0:
    updateTextMouseSelection(app.screen.nodes[sIdx], app.input,
                             app.screen.nodes[sIdx].styleNormal.padding.left, measure)

  let effKey = if ovRes.consumedKey: TextInputEvent() else: keyEv
  processTextInput(app.screen.nodes, app.input, effKey, clipboard, dt, app.events)

  let vpIdx = findNodeIndex(app.screen.nodes, "podEventList")
  if vpIdx >= 0:
    if ovRes.consumedClick:
      if not app.input.mouseDown: app.screen.nodes[vpIdx].list.draggingScrollbar = false
    else:
      let prevHover = app.screen.nodes[vpIdx].list.hoveredIndex
      let prevBarHov = app.screen.nodes[vpIdx].list.scrollbarHovered
      let prevDrag = app.screen.nodes[vpIdx].list.draggingScrollbar
      let prevScroll = app.screen.nodes[vpIdx].list.scrollY
      updateVirtualList(app.screen.nodes[vpIdx], app.input, app.events, dt)
      if app.screen.nodes[vpIdx].list.hoveredIndex != prevHover or
         app.screen.nodes[vpIdx].list.scrollbarHovered != prevBarHov or
         app.screen.nodes[vpIdx].list.draggingScrollbar != prevDrag or
         abs(app.screen.nodes[vpIdx].list.scrollY - prevScroll) > 0.01'f32:
        result = true

  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if app.events.len > 0 or hadInput or app.input.caretVisible != prevCaret or hasActiveAnimations(app.animator):
    result = true

  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnAccordion1":
        app.stage1Open = not app.stage1Open; app.layoutDirty = true
      elif ev.targetId == "btnAccordion2":
        app.stage2Open = not app.stage2Open; app.layoutDirty = true
      elif ev.targetId == "btnAddChip":
        app.extraChipsShown = not app.extraChipsShown; app.layoutDirty = true
      elif ev.targetId == "btnCompact":
        app.compactGrid = not app.compactGrid; app.layoutDirty = true
      elif ev.targetId == "btnResetLayout":
        app.stage1Open = true; app.stage2Open = true; app.extraChipsShown = false; app.compactGrid = false
        app.activeChips.clear()
        if sIdx >= 0:
          app.screen.nodes[sIdx].text = ""; app.screen.nodes[sIdx].caretRuneIdx = 0'i32
          app.screen.nodes[sIdx].selectionAnchor = 0'i32; app.screen.nodes[sIdx].scrollOffsetX = 0.0'f32
        app.applyPodFilter(resetScroll = true); app.layoutDirty = true
      else:
        for id in AllChipIds:
          if ev.targetId == id:
            app.activeChips[id] = not app.activeChips.getOrDefault(id, false)
            app.refreshChipHighlights()
            app.applyPodFilter(resetScroll = true)
            break
    of evChange:
      if ev.targetId == "pipelineSearch":
        app.applyPodFilter(resetScroll = true)
    of evSubmit, evMouseEnter, evMouseLeave, evFocus, evBlur, evListSelect, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard

  if app.layoutDirty:
    app.applyStateAndReflow(winW, winH)
    result = true
