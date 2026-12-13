## Headless controller for Phase 9 Rich Typography, Multi-Line Editor & RTL Showcase.
## Layer 4 (app): imports contracts, core, and shared catalog from demo_state cleanly.

import std/[strformat, strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import core/[anchor_solver, animator, bidi, i18n, interaction, ir_loader,
             multiline_text, overlay, rich_text, text_input, virtual_list]
import ./demo_state

type
  ShowcaseApp* = object
    screen*: ScreenIR
    i18n*: I18nStore
    input*: UiInputState
    allItems*, allLower*: seq[string]
    listRows*: Table[string, seq[string]]
    statusOverride*: string
    baseBtnStyles*: Table[string, VisualStyle]
    animator*: AnimatorState
    overlays*: OverlayState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]

const
  BtnActiveFill = Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)
  BtnActiveText = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc currentWindowTitle*(app: ShowcaseApp): string =
  resolveText(app.i18n, app.screen.titleI18nKey, [], app.screen.title)

proc refreshLangHighlights(app: var ShowcaseApp) =
  for id in ["btnLangEn", "btnLangPt", "btnLangAr"]:
    let idx = findNodeIndex(app.screen.nodes, id)
    if idx >= 0 and id in app.baseBtnStyles:
      app.screen.nodes[idx].styleNormal = app.baseBtnStyles[id]
  let actId =
    if app.i18n.activeLocale.startsWith("ar"): "btnLangAr"
    elif app.i18n.activeLocale.startsWith("pt"): "btnLangPt"
    else: "btnLangEn"
  let idx = findNodeIndex(app.screen.nodes, actId)
  if idx >= 0:
    app.screen.nodes[idx].styleNormal.bgColor = BtnActiveFill
    app.screen.nodes[idx].styleNormal.borderColor = BtnActiveFill
    app.screen.nodes[idx].styleNormal.textColor = BtnActiveText

proc applySearchFilter*(app: var ShowcaseApp; resetScroll = true) =
  let sIdx = findNodeIndex(app.screen.nodes, "searchBox")
  let q = if sIdx >= 0: toLower(app.screen.nodes[sIdx].text.strip()) else: ""
  var filtered: seq[string] = @[]
  if q.len == 0:
    filtered = app.allItems
  else:
    for i in 0 .. app.allItems.high:
      if q in app.allLower[i]:
        filtered.add(app.allItems[i])
  app.listRows["itemList"] = filtered
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  if vpIdx >= 0:
    app.screen.nodes[vpIdx].list.itemCount = int32(filtered.len)
    if resetScroll or app.screen.nodes[vpIdx].list.selectedIndex >= int32(filtered.len):
      app.screen.nodes[vpIdx].list.scrollY = 0.0'f32
      app.screen.nodes[vpIdx].list.selectedIndex = NoRow
      app.screen.nodes[vpIdx].list.hoveredIndex = NoRow

proc refreshShowcaseStatus*(app: var ShowcaseApp) =
  let stIdx = findNodeIndex(app.screen.nodes, "statusLabel")
  if stIdx < 0: return
  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  let visCnt = if vpIdx >= 0: int(app.screen.nodes[vpIdx].list.itemCount) else: 0
  let selIdx = if vpIdx >= 0: app.screen.nodes[vpIdx].list.selectedIndex else: NoRow
  let selCnt = if selIdx >= 0'i32: (selIdx mod 5'i32 + 1'i32) else: 0'i32
  let pluralMsg = resolvePlural(app.i18n, "files.selected", selCnt)
  let baseReady = resolveText(app.i18n, "status.ready", [], app.screen.nodes[stIdx].text)
  if app.statusOverride.len > 0:
    app.screen.nodes[stIdx].displayText = fmt"{pluralMsg} | {visCnt} items | {app.statusOverride}"
  else:
    app.screen.nodes[stIdx].displayText = fmt"{pluralMsg} | {visCnt} items | {baseReady}"

proc initShowcaseApp*(irJson, enJson, ptJson, arJson: string): ShowcaseApp =
  var screen = parseScreenIr(irJson)
  var store = initI18nStore(fallbackLocale = "en-US", activeLocale = "en-US")
  store.registerCatalog(parseLocaleCatalog(enJson))
  store.registerCatalog(parseLocaleCatalog(ptJson))
  store.registerCatalog(parseLocaleCatalog(arJson))
  applyLocale(screen, store)
  resolveAnchors(screen, screen.refW1, screen.refH1)

  var baseStyles = initTable[string, VisualStyle]()
  for id in ["btnLangEn", "btnLangPt", "btnLangAr"]:
    let idx = findNodeIndex(screen.nodes, id)
    if idx >= 0: baseStyles[id] = screen.nodes[idx].styleNormal

  let cat = buildDemoCatalog()
  let ov = initOverlays(screen)
  result = ShowcaseApp(
    screen: screen, i18n: store,
    input: UiInputState(caretVisible: false),
    allItems: cat.allItems, allLower: cat.allLower,
    listRows: initTable[string, seq[string]](),
    baseBtnStyles: baseStyles, overlays: ov,
    events: newSeqOfCap[UiEvent](16), cmds: newSeqOfCap[DrawCmd](256)
  )
  result.applySearchFilter(resetScroll = true)
  result.refreshLangHighlights()
  result.animator = initAnimator(result.screen, result.overlays.openIds)
  result.refreshShowcaseStatus()

proc switchShowcaseLocale(app: var ShowcaseApp; locale: string; dir: LayoutDirection; winW: float32): bool =
  app.i18n.activeLocale = locale
  applyLocale(app.screen, app.i18n)
  syncScreenDirection(app.screen, dir, winW)
  app.statusOverride = fmt"Locale -> {locale} ({dir})"
  app.refreshLangHighlights()
  app.refreshShowcaseStatus()
  result = true

proc stepShowcaseFrame*(app: var ShowcaseApp; keyEv: TextInputEvent; clipboard: ClipboardOps;
                        measure: TextMeasurer; dt, windowW: float32): tuple[localeChanged, needsRedraw: bool] =
  app.events.setLen(0)
  let prevCaret = app.input.caretVisible
  let hadInput = app.input.mouseJustPressed or app.input.mouseJustReleased or
                 app.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or keyEv.textInput.len > 0

  let ovRes = updateOverlaysAndInteraction(app.screen, app.overlays, app.animator,
                                           app.input, keyEv, dt, app.events)
  let taIdx = findNodeIndex(app.screen.nodes, "notesEditor")
  if taIdx >= 0 and not ovRes.consumedClick:
    updateTextAreaMouse(app.screen.nodes[taIdx], app.input, dt, measure)
  for inpId in ["searchBox", "modalInput"]:
    let sIdx = findNodeIndex(app.screen.nodes, inpId)
    if sIdx >= 0:
      updateTextMouseSelection(app.screen.nodes[sIdx], app.input,
                               app.screen.nodes[sIdx].styleNormal.padding.left, measure)

  let focIdx = if app.input.focusedId.len > 0: findNodeIndex(app.screen.nodes, app.input.focusedId) else: -1
  let effKey = if ovRes.consumedKey: TextInputEvent() else: keyEv
  if focIdx >= 0 and app.screen.nodes[focIdx].kind == nkTextArea:
    app.input.caretBlinkTimer += dt
    if app.input.caretBlinkTimer >= CaretBlinkPeriod:
      app.input.caretBlinkTimer = 0.0'f32; app.input.caretVisible = not app.input.caretVisible
    processTextAreaInput(app.screen.nodes[focIdx], app.input, effKey, clipboard, measure, app.events)
  else:
    processTextInput(app.screen.nodes, app.input, effKey, clipboard, dt, app.events)

  let vpIdx = findNodeIndex(app.screen.nodes, "itemList")
  if vpIdx >= 0 and not ovRes.consumedClick:
    let prevHover = app.screen.nodes[vpIdx].list.hoveredIndex
    updateVirtualList(app.screen.nodes[vpIdx], app.input, app.events, dt)
    if app.screen.nodes[vpIdx].list.hoveredIndex != prevHover: result.needsRedraw = true

  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if app.events.len > 0 or hadInput or app.input.caretVisible != prevCaret or hasActiveAnimations(app.animator):
    result.needsRedraw = true

  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnLangEn":
        result.localeChanged = switchShowcaseLocale(app, "en-US", ldLtr, windowW)
      elif ev.targetId == "btnLangPt":
        result.localeChanged = switchShowcaseLocale(app, "pt-BR", ldLtr, windowW)
      elif ev.targetId == "btnLangAr":
        result.localeChanged = switchShowcaseLocale(app, "ar-SA", ldRtl, windowW)
      elif ev.targetId == "btnClear":
        let sIdx = findNodeIndex(app.screen.nodes, "searchBox")
        if sIdx >= 0:
          app.screen.nodes[sIdx].text = ""; app.screen.nodes[sIdx].caretRuneIdx = 0'i32
          app.screen.nodes[sIdx].selectionAnchor = 0'i32; app.screen.nodes[sIdx].scrollOffsetX = 0.0'f32
        app.statusOverride = ""; app.applySearchFilter(resetScroll = true); app.refreshShowcaseStatus()
      elif ev.targetId == "btnUndo" and taIdx >= 0:
        if undoTextArea(app.screen.nodes[taIdx]):
          app.statusOverride = "Undo applied"; app.refreshShowcaseStatus()
      elif ev.targetId == "btnRedo" and taIdx >= 0:
        if redoTextArea(app.screen.nodes[taIdx]):
          app.statusOverride = "Redo applied"; app.refreshShowcaseStatus()
      elif ev.targetId == "btnModalOk":
        closeOverlay(app.overlays, app.screen.nodes, "aboutModal", app.input, app.events)
        app.statusOverride = "Modal closed"; app.refreshShowcaseStatus()
      elif ev.targetId == "richDocs":
        let rIdx = findNodeIndex(app.screen.nodes, "richDocs")
        if rIdx >= 0:
          let url = hitTestRichLink(app.screen.nodes[rIdx], app.screen.nodes[rIdx].styleNormal,
                                    app.screen.direction, measure, app.input.mouseX, app.input.mouseY)
          if url.len > 0:
            app.statusOverride = fmt"Clicked link: {url}"; app.refreshShowcaseStatus()
    of evChange:
      if ev.targetId == "searchBox":
        app.statusOverride = ""; app.applySearchFilter(resetScroll = true); app.refreshShowcaseStatus()
      elif ev.targetId == "notesEditor" and taIdx >= 0:
        let lines = app.screen.nodes[taIdx].text.splitLines().len
        app.statusOverride = fmt"Editor updated ({lines} lines)"; app.refreshShowcaseStatus()
    of evListSelect:
      app.statusOverride = ""; app.refreshShowcaseStatus()
    of evSubmit, evMouseEnter, evMouseLeave, evFocus, evBlur, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard
