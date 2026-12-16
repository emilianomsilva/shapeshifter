## Headless Hybrid App State (Baked HTML Shell + Mounted Flutter-Style Widgets + Embedded BakedView).
## Layer 4 (app): compiles cleanly with zero OS/GPU dependencies.

import std/[math, strutils, tables]
import contracts/[events, i18n_types, nodes, style, typography_types]
import core/[animator, art2d, draw_builder, flex_solver, frame_step, i18n, interaction, ir_loader,
             mesh3d_forms, overlay, scene2d]
import widgets/widgets
import ./icon_setup
import ./hybrid_scenes
import ./hybrid_types
export hybrid_types



proc refreshFilteredRows*(app: var HybridApp) =
  let q = toLowerAscii(app.filterQuery.strip())
  var rows: seq[string] = @[]
  app.filteredIndices.setLen(0)
  for idx, it in app.items:
    if app.onlyActive and not it.active: continue
    if q.len == 0 or q in toLowerAscii(it.label):
      app.filteredIndices.add(idx)
      let tag = if it.active: "[Active] " else: "[Idle]   "
      rows.add(tag & it.label)
  app.listRows["widgetItemList"] = rows

proc buildMountedWidgetTree*(app: HybridApp): Widget =
  let th = app.activeTheme()
  scaffold(
    id = "__wScaffold",
    theme = th,
    topBar = container(
      id = "__wBar", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
      radius = th.radiusMd, padding = padXY(12.0'f32, 8.0'f32), theme = th,
      child = row(id = "__wSearchRow", gap = 10.0'f32, children = @[
        text(id = "wTitle", i18nKey = "app.title", text = "Flutter Widget Bar", fontWeight = 700'i32, theme = th),
        expanded(flex = 1'i32, child = textInput(
          id = "wFilterInput", text = app.filterQuery, placeholder = "Filter UTF-8 items (ação, €100)...",
          theme = th
        )),
        checkbox(id = "wChkActive", checked = app.onlyActive, label = "Active Only", theme = th),
        button(id = "wBtnAdd", text = "+ Add Item", variant = bvPrimary, theme = th),
        button(id = "wBtnClear", i18nKey = "search.clear", text = "Clear", variant = bvGhost, theme = th),
        button(id = "wBtnTerm", text = "Terminal", variant = bvGhost, theme = th),
        # AUDIT §3.1: system-first icon resolution (icon_setup now wired).
        iconButton(id = "wIconSearch", spec = resolveIcon(ikSearch), semanticLabel = "Search", tooltip = "Search items", theme = th),
        iconButton(id = "wIconSettings", spec = resolveIcon(ikSettings), semanticLabel = "Settings", tooltip = "Open settings", theme = th)
      ])
    ),
    body = row(id = "__wSplitBody", gap = 12.0'f32, padding = padAll(10.0'f32), crossAlign = caaStretch, children = @[
      expanded(flex = 3'i32, child = container(
        id = "__wListCard", bg = th.bgSurface, border = th.border, borderWidth = 1.0'f32,
        radius = th.radiusMd, padding = padAll(10.0'f32), theme = th,
        child = column(id = "__wListCol", gap = 8.0'f32, children = @[
          text(id = "wListHdr", text = "Virtualized Items + 2D Pixel/Vector/Anime Stage",
               fontWeight = 700'i32, theme = th),
          expanded(child = virtualList(id = "widgetItemList",
                                       itemCount = int32(app.filteredIndices.len),
                                       rowHeight = 28.0'f32, theme = th)),
          scene2dView(id = "hybrid2dArt", scene = app.buildHybridScene2D(), fixedH = 148.0'f32, theme = th)
        ])
      )),
      expanded(flex = 2'i32, child = container(
        id = "__wBakedWrap", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
        radius = th.radiusMd, padding = padAll(8.0'f32), clipChildren = true, theme = th,
        child = column(id = "__wBakedCol", gap = 6.0'f32, children = @[
          text(id = "w3dHdr", text = "3D Three.js Complex Forms Widget", fontWeight = 700'i32, theme = th),
          scene3dView(id = "hybrid3dShowcase", scene = app.buildHybridScene3D(), fixedH = 195.0'f32, theme = th),
          text(id = "wBakedHdr", text = "Embedded BakedView (main.ssir.json)", fontWeight = 700'i32, theme = th),
          expanded(child = bakedView(id = "embeddedMainCard", bakedScreenId = "mainCard"))
        ])
      )),
      expanded(flex = 1'i32, child = container(
        id = "__wFormsCard", bg = th.bgSurface, border = th.border, borderWidth = 1.0'f32,
        radius = th.radiusMd, padding = padAll(8.0'f32), theme = th,
        child = column(id = "__wFormsCol", gap = 6.0'f32, children = @[
          richText(id = "wFormsHdr", spans = @[
            RichSpan(text: "Phase 17", bold: true),
            RichSpan(text: " Widget Forms", code: true)], theme = th),
          wrap(id = "wChips", gap = 4.0'f32, children = @[
            button(id = "wChipA", text = "Ação", theme = th),
            button(id = "wChipB", text = "€100", theme = th),
            button(id = "wChipC", text = "über", theme = th),
            button(id = "wChipD", text = "日本語", theme = th)]),
          radio(id = "wRadioNormal", checked = not app.formsUrgent, label = "Normal", group = "wPrio", theme = th),
          radio(id = "wRadioUrgent", checked = app.formsUrgent, label = "Urgent", group = "wPrio", theme = th),
          select(id = "wPriority", options = @["Low", "Normal", "High"],
                 selectedIndex = app.formsPriority, theme = th),
          slider(id = "wSlider", minValue = 0.0'f32, maxValue = 100.0'f32, step = 25.0'f32,
                 value = app.formsSlider, theme = th),
          spacer(id = "wFormsSpacer"),
          textArea(id = "wNotes", text = app.formsNotes, placeholder = "Notes (ação)...",
                   fixedH = 84.0'f32, theme = th)
        ] & (if app.showTerminal: @[terminalView(id = "wTerminal", fixedH = 180.0'f32, theme = th)] else: @[]))
      ))
    ]),
    statusBar = container(
      id = "__wFooter", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
      radius = th.radiusSm, padding = padXY(12.0'f32, 6.0'f32), theme = th,
      child = row(id = "__wFootRow", gap = 12.0'f32, children = @[
        expanded(child = text(id = "wStatusText", text = app.statusText, overflow = opEllipsis, theme = th)),
        text(id = "wLocaleTag", text = "i18n: " & app.i18n.activeLocale, color = th.accentFg, theme = th)
      ])
    )
  )

proc applyHybridRebuild*(app: var HybridApp; winW, winH: float32; measure: TextMeasurer;
                         metrics: TextMetricsMeasurer = nil) =
  syncRetainedState(app.screen.nodes, app.retained)
  resolveHybridLayout(app.screen, max(320.0'f32, winW), max(240.0'f32, winH))
  let activeTheme = app.activeTheme()
  if not app.hasAppliedTheme or app.appliedTheme != activeTheme:
    applyThemeToScreen(app.screen, activeTheme)
    app.appliedTheme = activeTheme
    app.hasAppliedTheme = true
  app.refreshFilteredRows()
  for iconKind in [ikSearch, ikSettings]:
    discard ensureIconAsset(app.screen, resolveIcon(iconKind))
  let wTree = app.buildMountedWidgetTree()
  let effMetrics = if metrics != nil: metrics else: app.metrics
  mountWidgetsInViewport(app.screen, "dynamicWidgetMount", wTree, app.retained,
                         app.input, app.events, measure, app.i18n, activeTheme, app.bakedCards,
                         metrics = effMetrics)
  let bIdx = findNodeIndex(app.screen.nodes, "btnThemeToggle")
  if bIdx >= 0:
    app.screen.nodes[bIdx].displayText = if app.useLight: "Theme: Light" else: "Theme: Dark"
  let lIdx = findNodeIndex(app.screen.nodes, "btnLangToggle")
  if lIdx >= 0:
    app.screen.nodes[lIdx].displayText = "Locale: " & (if app.i18n.activeLocale == "pt-BR": "PT-BR" else: "EN")
  app.overlays = initOverlays(app.screen)
  app.uiDirty = false

proc initHybridApp*(hybridIrJson, cardIrJson, enCatJson, ptCatJson: string;
                    measure: TextMeasurer; metrics: TextMetricsMeasurer = nil): HybridApp =
  var scr = parseScreenIr(hybridIrJson)
  for a in generateBuiltInPixelAndAnimeAssets(4'i32): scr.images.add(a)
  var card = parseScreenIr(cardIrJson)
  card.nodes[findNodeIndex(card.nodes, "itemList")].list.itemCount = 6'i32
  var store = initI18nStore("en-US", "en-US")
  store.registerCatalog(parseLocaleCatalog(enCatJson))
  store.registerCatalog(parseLocaleCatalog(ptCatJson))
  let darkTh = parseThemeFromJson(hybridIrJson, defaultDarkTheme())
  let lightTh = parseThemeFromJson(hybridIrJson, defaultLightTheme(), useLightKey = true)
  result = HybridApp(
    screen: scr,
    bakedCards: {"mainCard": card}.toTable,
    i18n: store,
    darkTheme: darkTh,
    lightTheme: lightTh,
    orbitYaw: 0.45'f32,
    waveMesh: buildWaveTerrainMesh(12'i32, 0.18'f32),
    retained: initRetainedStore(),
    listRows: initTable[string, seq[string]](),
    items: @[
      HybridItem(label: "Baked HTML + Flutter Shell", active: true),
      HybridItem(label: "Ação UTF-8 / Coração Render", active: true),
      HybridItem(label: "Three.js + PixiJS Scene Graph", active: false),
      HybridItem(label: "Price Feed €100 • über crisp", active: true),
      HybridItem(label: "日本語 Font Fallback Item", active: true),
      HybridItem(label: "Reconciled Keyed Input", active: false)
    ],
    statusText: "Ready - Zero-SDL2 Hybrid Dual Authoring",
    formsPriority: 1'i32, formsSlider: 50.0'f32,
    metrics: metrics, uiDirty: true
  )
  result.listRows["embeddedMainCard__itemList"] = @[
    "Card Row 1", "Card Row 2", "Card Row 3", "Card Row 4", "Card Row 5", "Card Row 6"
  ]
  result.applyHybridRebuild(scr.refW1, scr.refH1, measure)
  result.overlays = initOverlays(result.screen)
  result.animator = initAnimator(result.screen, result.overlays.openIds)

proc stepHybridFrame*(app: var HybridApp; winW, winH: float32; keyEv: TextInputEvent;
                      clipboard: ClipboardOps; dt: float32; measure: TextMeasurer): bool =
  app.events.setLen(0)
  let prevHov = app.input.hoveredId
  let prevCaret = app.input.caretVisible
  let fIdx = findNodeIndex(app.screen.nodes, "wFilterInput")
  let beforeTxt = if fIdx >= 0: app.screen.nodes[fIdx].text else: app.filterQuery
  let stepped = stepCoreFrameWithOverlays(app.screen, app.overlays, app.animator,
                                          app.input, keyEv, clipboard, dt, measure, winH, app.events)
  if stepped.navHandled or stepped.formsChanged or stepped.viewportsChanged or stepped.consumedOverlay:
    result = true
  app.termHosts = stepTerminalWidgets(app.screen.nodes, app.retained, app.input, [keyEv],
                                      app.termOps, clipboard, dt, measure, app.events)
  if app.showTerminal and app.termHosts.len > 0:
    result = true ## live terminal: shell output + cursor blink animate per frame
  if fIdx >= 0 and app.screen.nodes[fIdx].text != beforeTxt:
    app.filterQuery = app.screen.nodes[fIdx].text
    app.uiDirty = true

  # Phase 16 widget forms: textarea prop sync (input processed by stepCoreFrame).
  let taIdx = findNodeIndex(app.screen.nodes, "wNotes")
  if taIdx >= 0 and app.input.focusedId == "wNotes":
    app.formsNotes = app.screen.nodes[taIdx].text
  let priIdx = findNodeIndex(app.screen.nodes, "wPriority")
  if priIdx >= 0: app.formsPriority = app.screen.nodes[priIdx].form.selectedIndex
  let sldIdx = findNodeIndex(app.screen.nodes, "wSlider")
  if sldIdx >= 0: app.formsSlider = app.screen.nodes[sldIdx].form.sliderValue
  let urgIdx = findNodeIndex(app.screen.nodes, "wRadioUrgent")
  let norIdx = findNodeIndex(app.screen.nodes, "wRadioNormal")
  if urgIdx >= 0 and app.screen.nodes[urgIdx].form.checked: app.formsUrgent = true
  elif norIdx >= 0 and app.screen.nodes[norIdx].form.checked: app.formsUrgent = false

  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnThemeToggle":
        app.useLight = not app.useLight; app.uiDirty = true
      elif ev.targetId == "btnLangToggle" or ev.targetId == "embeddedMainCard__btnLangEn" or
           ev.targetId == "embeddedMainCard__btnLangPt":
        if ev.targetId.endsWith("LangEn"): app.i18n.activeLocale = "en-US"
        elif ev.targetId.endsWith("LangPt"): app.i18n.activeLocale = "pt-BR"
        else: app.i18n.activeLocale = if app.i18n.activeLocale == "en-US": "pt-BR" else: "en-US"
        app.uiDirty = true
      elif ev.targetId == "embeddedMainCard__btnExport":
        app.statusText = "Exported from embedded BakedView card"
        app.uiDirty = true
      elif ev.targetId == "embeddedMainCard__btnClearSearch":
        let embIn = findNodeIndex(app.screen.nodes, "embeddedMainCard__searchBox")
        if embIn >= 0:
          app.screen.nodes[embIn].text = ""; app.screen.nodes[embIn].caretRuneIdx = 0'i32
          app.screen.nodes[embIn].selectionAnchor = 0'i32
          result = true
      elif ev.targetId == "wBtnAdd":
        app.items.add(HybridItem(label: "Dynamic Item #" & $(app.items.len + 1) & " (ação)", active: true))
        app.statusText = "Added dynamic Flutter item #" & $app.items.len
        app.uiDirty = true
      elif ev.targetId == "wBtnTerm":
        app.showTerminal = not app.showTerminal
        app.uiDirty = true
      elif ev.targetId == "wBtnClear":
        app.filterQuery = ""
        if fIdx >= 0:
          app.screen.nodes[fIdx].text = ""; app.screen.nodes[fIdx].caretRuneIdx = 0'i32
          app.screen.nodes[fIdx].selectionAnchor = 0'i32
        app.uiDirty = true
      elif ev.targetId == "wIconSearch":
        app.statusText = "Search: type in the filter box"
        app.uiDirty = true
      elif ev.targetId == "wIconSettings":
        app.useLight = not app.useLight
        app.statusText = "Settings: theme " & (if app.useLight: "light" else: "dark")
        app.uiDirty = true
    of evChange:
      if ev.targetId == "wChkActive":
        app.onlyActive = ev.rowIndex != 0'i32
        app.uiDirty = true
    of evListSelect:
      if ev.targetId == "widgetItemList" and ev.rowIndex >= 0'i32 and int(ev.rowIndex) < app.filteredIndices.len:
        let itIdx = app.filteredIndices[int(ev.rowIndex)]
        app.statusText = "Selected: " & app.items[itIdx].label
        app.uiDirty = true
      elif ev.targetId == "embeddedMainCard__itemList":
        app.statusText = "Selected BakedView card row #" & $ev.rowIndex
        app.uiDirty = true
    of evSubmit, evMouseEnter, evMouseLeave, evFocus, evBlur,
       evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard

  applyRetainedWidgetEvents(app.screen.nodes, app.retained, app.events)
  syncRetainedState(app.screen.nodes, app.retained, app.input.hoveredId, dt)
  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if hasActiveAnimations(app.animator):
    result = true
  app.animSec += dt
  app.orbitYaw += dt * 0.75'f32
  let s2Idx = findNodeIndex(app.screen.nodes, "hybrid2dArt")
  if s2Idx >= 0: app.screen.nodes[s2Idx].scene2d = app.buildHybridScene2D()
  let s3Idx = findNodeIndex(app.screen.nodes, "hybrid3dShowcase")
  if s3Idx >= 0: app.screen.nodes[s3Idx].scene3d = app.buildHybridScene3D()
  if app.uiDirty:
    app.applyHybridRebuild(winW, winH, measure)
    result = true
  elif app.input.hoveredId != prevHov or app.input.caretVisible != prevCaret or
       keyEv.textInput.len > 0 or keyEv.keyAction != kaNone:
    result = true
  ## AUDIT #15: scene presence alone no longer forces a redraw every frame
  ## (the 2D/3D showcase still animates whenever animations/UI are active);
  ## idle frames sleep in the platform poll instead of busy-spinning at 60Hz.

proc buildHybridDrawCmds*(app: var HybridApp; measure: TextMeasurer) =
  ## AUDIT #15: full animator + overlay pipeline (the old 5-arg call passed
  ## an empty AnimatorState, disabling CSS transitions and overlays).
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, app.cmds, 0.0'f32, 0.0'f32,
                     initTable[string, DocViewHost](), app.termHosts)
  app.overlayCmds.setLen(0)
  emitDualScene2DOverlayCmds(app.screen.nodes, app.overlayCmds)
