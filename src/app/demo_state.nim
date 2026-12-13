## Headless controller & demo state for Flagship Shapeshifter Studio App.
## Layer 4 (app): imports contracts and core ONLY (100% unit-testable without GPU).

import std/[strformat, strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import core/[anchor_solver, animator, i18n, interaction, ir_loader,
             overlay, text_input, text_utf8, virtual_list]

type
  DemoTab* = enum
    dtAll
    dtFavorites
    dtSettings

  DemoApp* = object
    screen*: ScreenIR
    i18n*: I18nStore
    input*: UiInputState
    allItems*: seq[string]
    allLower*: seq[string]
    favoriteItems*: seq[string]
    favoriteLower*: seq[string]
    settingsItems*: seq[string]
    settingsLower*: seq[string]
    listRows*: Table[string, seq[string]]
    activeTab*: DemoTab
    exportCounter*: int32
    statusOverride*: string
    baseBtnStyles*: Table[string, VisualStyle]
    animator*: AnimatorState
    overlays*: OverlayState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]

const
  DemoRowCount* = 10_000
  ActiveTabFill = Color(r: 40'u8, g: 52'u8, b: 71'u8, a: 255'u8)
  ActiveTabBorder = Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  ActiveTextColor = Color(r: 237'u8, g: 242'u8, b: 247'u8, a: 255'u8)
  SampleTemplates = [
    "Ação #$1 - Coração & Configuração (€100)",
    "Über Module #$1 - München / São Paulo",
    "Relatório #$1 - Exportação Nativa (PDF)",
    "Estúdio #$1 - Tipografia & Contraste",
    "Integração #$1 - Índices UTF-8 & Runas"
  ]

proc buildDemoCatalog*(): tuple[
    allItems, allLower, favItems, favLower, settingsItems, settingsLower: seq[string]] =
  var all = newSeqOfCap[string](DemoRowCount)
  var allLow = newSeqOfCap[string](DemoRowCount)
  var fav = newSeqOfCap[string](DemoRowCount div 5 + 1)
  var favLow = newSeqOfCap[string](DemoRowCount div 5 + 1)

  for idx in 1 .. DemoRowCount:
    let numStr = align($idx, 5, '0')
    let tmpl = SampleTemplates[(idx - 1) mod SampleTemplates.len]
    let row = tmpl.replace("$1", numStr)
    let low = toLower(row)
    all.add(row)
    allLow.add(low)
    if idx mod 5 == 0:
      fav.add(row)
      favLow.add(low)

  let settings = @[
    "Engine Target: Nim 2.x Pure Native (Zero WebView / Zero JS)",
    "Renderer: OpenGL 3.3 Core SDF Rounded Rects & R8 Glyph Atlas",
    "Font Rasterizer: vendored stb_truetype.h + Inter-Regular.ttf",
    "Platform Window: SDL2 HiDPI + Event-Driven Sleep + OS IME",
    "Text Engine: Unicode Rune Safe UTF-8 (ação, coração, über, €100)",
    "Layout Solver: Deterministic O(N) 2-Reference Linear Anchors",
    "Locales Embedded: en-US (English US) / pt-BR (Português Brasil)"
  ]
  var settingsLow = newSeqOfCap[string](settings.len)
  for s in settings:
    settingsLow.add(toLower(s))

  result = (all, allLow, fav, favLow, settings, settingsLow)

proc refreshButtonHighlights(app: var DemoApp) =
  const ManagedIds = ["btnTabAll", "btnTabFavorites", "btnTabSettings", "btnLangEn", "btnLangPt"]
  for id in ManagedIds:
    let idx = findNodeIndex(app.screen.nodes, id)
    if idx >= 0 and id in app.baseBtnStyles:
      app.screen.nodes[idx].styleNormal = app.baseBtnStyles[id]

  let activeTabId =
    case app.activeTab
    of dtAll: "btnTabAll"
    of dtFavorites: "btnTabFavorites"
    of dtSettings: "btnTabSettings"
  let tabIdx = findNodeIndex(app.screen.nodes, activeTabId)
  if tabIdx >= 0:
    app.screen.nodes[tabIdx].styleNormal.bgColor = ActiveTabFill
    app.screen.nodes[tabIdx].styleNormal.borderColor = ActiveTabBorder
    app.screen.nodes[tabIdx].styleNormal.textColor = ActiveTextColor

  let activeLangId = if app.i18n.activeLocale.startsWith("pt"): "btnLangPt" else: "btnLangEn"
  let langIdx = findNodeIndex(app.screen.nodes, activeLangId)
  if langIdx >= 0:
    app.screen.nodes[langIdx].styleNormal.bgColor = ActiveTabBorder
    app.screen.nodes[langIdx].styleNormal.borderColor = ActiveTabBorder
    app.screen.nodes[langIdx].styleNormal.textColor = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc applyFilter*(app: var DemoApp; resetScroll = true) =
  let searchIdx = findNodeIndex(app.screen.nodes, "searchBox")
  let query = if searchIdx >= 0: toLower(app.screen.nodes[searchIdx].text.strip()) else: ""

  var filtered = newSeqOfCap[string](if query.len == 0: 1024 else: 128)
  template filterSource(src, lowSrc: seq[string]) =
    if query.len == 0:
      filtered = src
    else:
      for i in 0 .. src.high:
        if query in lowSrc[i]:
          filtered.add(src[i])

  case app.activeTab
  of dtAll: filterSource(app.allItems, app.allLower)
  of dtFavorites: filterSource(app.favoriteItems, app.favoriteLower)
  of dtSettings: filterSource(app.settingsItems, app.settingsLower)

  app.listRows["itemList"] = filtered
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  if vpIdx >= 0:
    app.screen.nodes[vpIdx].list.itemCount = int32(filtered.len)
    if resetScroll:
      app.screen.nodes[vpIdx].list.scrollY = 0.0'f32
      app.screen.nodes[vpIdx].list.selectedIndex = NoRow
      app.screen.nodes[vpIdx].list.hoveredIndex = NoRow
    elif app.screen.nodes[vpIdx].list.selectedIndex >= int32(filtered.len):
      app.screen.nodes[vpIdx].list.selectedIndex = NoRow

proc refreshStatusLabel*(app: var DemoApp) =
  let statusIdx = findNodeIndex(app.screen.nodes, "statusLabel")
  if statusIdx < 0:
    return
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  let visibleCount = if vpIdx >= 0: int(app.screen.nodes[vpIdx].list.itemCount) else: 0
  let selectedIdx = if vpIdx >= 0: app.screen.nodes[vpIdx].list.selectedIndex else: NoRow
  let selCount = if selectedIdx >= 0'i32: 1'i32 else: 0'i32
  let selMsg = resolvePlural(app.i18n, "files.selected", selCount)
  let baseReady = resolveText(app.i18n, "status.ready", [], app.screen.nodes[statusIdx].text)
  if app.statusOverride.len > 0:
    app.screen.nodes[statusIdx].displayText =
      fmt"{selMsg}  |  {visibleCount} items  |  {app.statusOverride}"
  else:
    app.screen.nodes[statusIdx].displayText =
      fmt"{selMsg}  |  {visibleCount} items  |  {baseReady}"

proc keepSearchCaretVisible(field: var InteractiveNode; measure: TextMeasurer) =
  let contentW = max(1.0'f32, field.rect.w - field.styleNormal.padding.left - field.styleNormal.padding.right)
  let caretPrefix = runeSlice(field.text, 0'i32, field.caretRuneIdx)
  let caretPx = measure(caretPrefix, field.styleNormal.fontSize, field.styleNormal.fontWeight)
  if caretPx - field.scrollOffsetX > contentW - 4.0'f32:
    field.scrollOffsetX = max(0.0'f32, caretPx - (contentW - 4.0'f32))
  elif caretPx < field.scrollOffsetX:
    field.scrollOffsetX = caretPx

proc currentWindowTitle*(app: DemoApp): string =
  resolveText(app.i18n, app.screen.titleI18nKey, [], app.screen.title)

proc initDemoApp*(irJson, enJson, ptJson: string): DemoApp =
  var screen = parseScreenIr(irJson)
  var store = initI18nStore(fallbackLocale = "en-US", activeLocale = "en-US")
  store.registerCatalog(parseLocaleCatalog(enJson))
  store.registerCatalog(parseLocaleCatalog(ptJson))
  applyLocale(screen, store)
  resolveAnchors(screen, screen.refW1, screen.refH1)

  var baseStyles = initTable[string, VisualStyle]()
  for id in ["btnTabAll", "btnTabFavorites", "btnTabSettings", "btnLangEn", "btnLangPt"]:
    let idx = findNodeIndex(screen.nodes, id)
    if idx >= 0:
      baseStyles[id] = screen.nodes[idx].styleNormal

  let cat = buildDemoCatalog()
  let ov = initOverlays(screen)
  result = DemoApp(
    screen: screen,
    i18n: store,
    input: UiInputState(hoveredId: "", activeId: "", focusedId: "",
                        caretBlinkTimer: 0.0'f32, caretVisible: false),
    allItems: cat.allItems,
    allLower: cat.allLower,
    favoriteItems: cat.favItems,
    favoriteLower: cat.favLower,
    settingsItems: cat.settingsItems,
    settingsLower: cat.settingsLower,
    listRows: initTable[string, seq[string]](),
    activeTab: dtAll,
    exportCounter: 0'i32,
    statusOverride: "",
    baseBtnStyles: baseStyles,
    overlays: ov,
    events: newSeqOfCap[UiEvent](16),
    cmds: newSeqOfCap[DrawCmd](256)
  )
  result.applyFilter(resetScroll = true)
  result.refreshButtonHighlights()
  result.animator = initAnimator(result.screen, result.overlays.openIds)
  result.refreshStatusLabel()

proc stepAppFrame*(app: var DemoApp; keyEv: TextInputEvent; clipboard: ClipboardOps;
                   measure: TextMeasurer; dt: float32): tuple[localeChanged, needsRedraw: bool] =
  app.events.setLen(0)
  let prevCaret = app.input.caretVisible
  let hadPointerOrKey =
    app.input.mouseJustPressed or app.input.mouseJustReleased or
    app.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or
    keyEv.textInput.len > 0

  let ovRes = updateOverlaysAndInteraction(app.screen, app.overlays, app.animator,
                                           app.input, keyEv, dt, app.events)
  let searchIdx = findNodeIndex(app.screen.nodes, "searchBox")
  if searchIdx >= 0 and not ovRes.consumedClick:
    let padLeft = app.screen.nodes[searchIdx].styleNormal.padding.left
    let prevAnchor = app.screen.nodes[searchIdx].selectionAnchor
    let prevCaretIdx = app.screen.nodes[searchIdx].caretRuneIdx
    updateTextMouseSelection(app.screen.nodes[searchIdx], app.input, padLeft, measure)
    if app.screen.nodes[searchIdx].selectionAnchor != prevAnchor or
       app.screen.nodes[searchIdx].caretRuneIdx != prevCaretIdx:
      result.needsRedraw = true

  let effectiveKey = if ovRes.consumedKey: TextInputEvent() else: keyEv
  processTextInput(app.screen.nodes, app.input, effectiveKey, clipboard, dt, app.events)
  if searchIdx >= 0:
    keepSearchCaretVisible(app.screen.nodes[searchIdx], measure)

  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  let prevHoverRow = if vpIdx >= 0: app.screen.nodes[vpIdx].list.hoveredIndex else: NoRow
  if vpIdx >= 0 and not ovRes.consumedClick:
    updateVirtualList(app.screen.nodes[vpIdx], app.input, app.events, dt)
    if app.screen.nodes[vpIdx].list.hoveredIndex != prevHoverRow:
      result.needsRedraw = true

  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if app.events.len > 0 or hadPointerOrKey or app.input.caretVisible != prevCaret or
     hasActiveAnimations(app.animator):
    result.needsRedraw = true

  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnTabAll":
        app.activeTab = dtAll
        app.statusOverride = ""
        app.applyFilter(resetScroll = true)
        app.refreshButtonHighlights()
        app.refreshStatusLabel()
      elif ev.targetId == "btnTabFavorites":
        app.activeTab = dtFavorites
        app.statusOverride = ""
        app.applyFilter(resetScroll = true)
        app.refreshButtonHighlights()
        app.refreshStatusLabel()
      elif ev.targetId == "btnTabSettings":
        app.activeTab = dtSettings
        app.statusOverride = ""
        app.applyFilter(resetScroll = true)
        app.refreshButtonHighlights()
        app.refreshStatusLabel()
      elif ev.targetId == "btnLangEn":
        app.i18n.activeLocale = "en-US"
        applyLocale(app.screen, app.i18n)
        app.statusOverride = ""
        app.refreshButtonHighlights()
        app.refreshStatusLabel()
        result.localeChanged = true
      elif ev.targetId == "btnLangPt":
        app.i18n.activeLocale = "pt-BR"
        applyLocale(app.screen, app.i18n)
        app.statusOverride = ""
        app.refreshButtonHighlights()
        app.refreshStatusLabel()
        result.localeChanged = true
      elif ev.targetId == "btnClearSearch":
        if searchIdx >= 0:
          app.screen.nodes[searchIdx].text = ""
          app.screen.nodes[searchIdx].caretRuneIdx = 0'i32
          app.screen.nodes[searchIdx].selectionAnchor = 0'i32
          app.screen.nodes[searchIdx].scrollOffsetX = 0.0'f32
        app.statusOverride = ""
        app.applyFilter(resetScroll = true)
        app.refreshStatusLabel()
      elif ev.targetId == "btnExport":
        inc app.exportCounter
        let vis = if "itemList" in app.listRows: app.listRows["itemList"].len else: 0
        let payload =
          if vpIdx >= 0 and app.screen.nodes[vpIdx].list.selectedIndex >= 0'i32 and
             "itemList" in app.listRows and
             int(app.screen.nodes[vpIdx].list.selectedIndex) < app.listRows["itemList"].len:
            app.listRows["itemList"][int(app.screen.nodes[vpIdx].list.selectedIndex)]
          else:
            fmt"{vis} visible rows (shapeshifter export #{app.exportCounter})"
        if clipboard.setText != nil:
          clipboard.setText(payload)
        app.statusOverride =
          if app.i18n.activeLocale.startsWith("pt"):
            fmt"Exportado #{app.exportCounter} -> Área de transferência"
          else:
            fmt"Exported #{app.exportCounter} -> Clipboard"
        app.refreshStatusLabel()
    of evChange:
      if ev.targetId == "searchBox":
        app.statusOverride = ""
        app.applyFilter(resetScroll = true)
        app.refreshStatusLabel()
    of evListSelect:
      app.statusOverride = ""
      app.refreshStatusLabel()
    of evSubmit:
      if ev.targetId == "searchBox" and vpIdx >= 0 and app.screen.nodes[vpIdx].list.itemCount > 0'i32:
        app.screen.nodes[vpIdx].list.selectedIndex = 0'i32
        app.statusOverride = ""
        app.refreshStatusLabel()
    of evMouseEnter, evMouseLeave, evFocus, evBlur, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard
