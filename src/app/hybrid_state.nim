## Headless Hybrid App State (Baked HTML Shell + Mounted Flutter-Style Widgets + Embedded BakedView).
## Layer 4 (app): compiles cleanly with zero OS/GPU dependencies.

import std/[strutils, tables]
import contracts/[draw_cmd, events, i18n_types, nodes, style]
import core/[draw_builder, flex_solver, i18n, interaction, ir_loader, text_input, virtual_list, widgets_forms]
import widgets/widgets

type
  HybridItem* = object
    label*: string
    active*: bool

  HybridApp* = object
    screen*: ScreenIR
    bakedCards*: Table[string, ScreenIR]
    i18n*: I18nStore
    darkTheme*: ThemeData
    lightTheme*: ThemeData
    useLight*: bool
    retained*: RetainedStateStore
    input*: UiInputState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    listRows*: Table[string, seq[string]]
    items*: seq[HybridItem]
    filteredIndices*: seq[int]
    filterQuery*: string
    onlyActive*: bool
    uiDirty*: bool
    statusText*: string

proc activeTheme*(app: HybridApp): ThemeData {.inline.} =
  if app.useLight: app.lightTheme else: app.darkTheme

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
        button(id = "wBtnClear", i18nKey = "search.clear", text = "Clear", variant = bvGhost, theme = th)
      ])
    ),
    body = row(id = "__wSplitBody", gap = 12.0'f32, padding = padAll(10.0'f32), crossAlign = caaStretch, children = @[
      expanded(flex = 3'i32, child = container(
        id = "__wListCard", bg = th.bgSurface, border = th.border, borderWidth = 1.0'f32,
        radius = th.radiusMd, padding = padAll(10.0'f32), theme = th,
        child = column(id = "__wListCol", gap = 8.0'f32, children = @[
          text(id = "wListHdr", text = "Virtualized Flutter Items (" & $app.filteredIndices.len & ")",
               fontWeight = 700'i32, theme = th),
          expanded(child = virtualList(id = "widgetItemList",
                                       itemCount = int32(app.filteredIndices.len),
                                       rowHeight = 28.0'f32, theme = th))
        ])
      )),
      expanded(flex = 2'i32, child = container(
        id = "__wBakedWrap", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
        radius = th.radiusMd, padding = padAll(8.0'f32), clipChildren = true, theme = th,
        child = column(id = "__wBakedCol", gap = 6.0'f32, children = @[
          text(id = "wBakedHdr", text = "Embedded BakedView (main.ssir.json)", fontWeight = 700'i32, theme = th),
          expanded(child = bakedView(id = "embeddedMainCard", bakedScreenId = "mainCard"))
        ])
      ))
    ]),
    statusBar = container(
      id = "__wFooter", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
      radius = th.radiusSm, padding = padXY(12.0'f32, 6.0'f32), theme = th,
      child = row(id = "__wFootRow", gap = 12.0'f32, children = @[
        expanded(child = text(id = "wStatusText", text = app.statusText, overflow = opEllipsis, theme = th)),
        text(id = "wLocaleTag", text = "i18n: " & app.i18n.activeLocale, color = th.accentHover, theme = th)
      ])
    )
  )

proc applyHybridRebuild*(app: var HybridApp; winW, winH: float32; measure: TextMeasurer) =
  syncRetainedState(app.screen.nodes, app.retained)
  resolveHybridLayout(app.screen, max(320.0'f32, winW), max(240.0'f32, winH))
  app.refreshFilteredRows()
  let wTree = app.buildMountedWidgetTree()
  mountWidgetsInViewport(app.screen, "dynamicWidgetMount", wTree, app.retained,
                         app.input, app.events, measure, app.i18n, app.activeTheme(), app.bakedCards)
  let bIdx = findNodeIndex(app.screen.nodes, "btnThemeToggle")
  if bIdx >= 0:
    app.screen.nodes[bIdx].displayText = if app.useLight: "Theme: Light" else: "Theme: Dark"
  let lIdx = findNodeIndex(app.screen.nodes, "btnLangToggle")
  if lIdx >= 0:
    app.screen.nodes[lIdx].displayText = "Locale: " & (if app.i18n.activeLocale == "pt-BR": "PT-BR" else: "EN")
  app.uiDirty = false

proc initHybridApp*(hybridIrJson, cardIrJson, enCatJson, ptCatJson: string;
                    measure: TextMeasurer): HybridApp =
  let scr = parseScreenIr(hybridIrJson)
  var card = parseScreenIr(cardIrJson)
  card.nodes[findNodeIndex(card.nodes, "itemList")].list.itemCount = 6'i32
  var store = initI18nStore("en-US", "en-US")
  store.registerCatalog(parseLocaleCatalog(enCatJson))
  store.registerCatalog(parseLocaleCatalog(ptCatJson))
  let darkTh = parseThemeFromJson(hybridIrJson, defaultDarkTheme())
  result = HybridApp(
    screen: scr,
    bakedCards: {"mainCard": card}.toTable,
    i18n: store,
    darkTheme: darkTh,
    lightTheme: defaultLightTheme(),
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
    uiDirty: true
  )
  result.listRows["embeddedMainCard__itemList"] = @[
    "Card Row 1", "Card Row 2", "Card Row 3", "Card Row 4", "Card Row 5", "Card Row 6"
  ]
  result.applyHybridRebuild(scr.refW1, scr.refH1, measure)

proc stepHybridFrame*(app: var HybridApp; winW, winH: float32; keyEv: TextInputEvent;
                      clipboard: ClipboardOps; dt: float32; measure: TextMeasurer): bool =
  app.events.setLen(0)
  let prevHov = app.input.hoveredId
  let prevCaret = app.input.caretVisible
  updateInteraction(app.screen.nodes, app.input, app.events)
  let navHandled = stepFocusNavigation(app.screen.nodes, app.input, keyEv, app.events)
  if navHandled: result = true

  for i in 0 .. app.screen.nodes.high:
    if app.screen.nodes[i].kind == nkTextInput:
      updateTextMouseSelection(app.screen.nodes[i], app.input, app.screen.nodes[i].styleNormal.padding.left, measure)

  if updateFormWidgets(app.screen.nodes, app.input, keyEv, app.events, winH):
    result = true

  let fIdx = findNodeIndex(app.screen.nodes, "wFilterInput")
  let beforeTxt = if fIdx >= 0: app.screen.nodes[fIdx].text else: app.filterQuery
  if not navHandled:
    processTextInput(app.screen.nodes, app.input, keyEv, clipboard, dt, app.events)
  if fIdx >= 0 and app.screen.nodes[fIdx].text != beforeTxt:
    app.filterQuery = app.screen.nodes[fIdx].text
    app.uiDirty = true

  for i in 0 .. app.screen.nodes.high:
    if app.screen.nodes[i].kind == nkViewport:
      let ps = app.screen.nodes[i].list.scrollY
      let pr = app.screen.nodes[i].list.selectedIndex
      let ph = app.screen.nodes[i].list.hoveredIndex
      let pb = app.screen.nodes[i].list.scrollbarHovered
      updateVirtualList(app.screen.nodes[i], app.input, app.events)
      if app.screen.nodes[i].list.scrollY != ps or app.screen.nodes[i].list.selectedIndex != pr or
         app.screen.nodes[i].list.hoveredIndex != ph or app.screen.nodes[i].list.scrollbarHovered != pb:
        result = true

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
      elif ev.targetId == "wBtnClear":
        app.filterQuery = ""
        if fIdx >= 0:
          app.screen.nodes[fIdx].text = ""; app.screen.nodes[fIdx].caretRuneIdx = 0'i32
          app.screen.nodes[fIdx].selectionAnchor = 0'i32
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
       evOverlayOpen, evOverlayClose, evLinkClick:
      discard

  syncRetainedState(app.screen.nodes, app.retained, app.input.hoveredId, dt)
  if app.uiDirty:
    app.applyHybridRebuild(winW, winH, measure)
    result = true
  elif app.input.hoveredId != prevHov or app.input.caretVisible != prevCaret or
       keyEv.textInput.len > 0 or keyEv.keyAction != kaNone:
    result = true

proc buildHybridDrawCmds*(app: var HybridApp; measure: TextMeasurer) =
  buildFrameDrawCmds(app.screen, app.input, app.listRows, measure, app.cmds)
