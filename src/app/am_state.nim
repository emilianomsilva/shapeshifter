## Controller state for Native App Manager wired to shapeshifter baked SolidJS UI.
## Pure headless controller (imports contracts, core, and ManagedApp type only).

import std/[strformat, strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import core/[anchor_solver, i18n, interaction, ir_loader,
             text_input, text_utf8, virtual_list]
import ./am_collectors

type
  FilterKind* = enum
    fkAll
    fkApt
    fkSnap
    fkFlatpak
    fkAppimage
    fkManual

  AppBackendOps* = object
    listApps*: proc (): seq[ManagedApp] {.gcsafe.}
    openApp*: proc (app: ManagedApp) {.gcsafe.}
    removeApp*: proc (app: ManagedApp) {.gcsafe.}
    renameApp*: proc (app: ManagedApp; newName: string): bool {.gcsafe.}
    updateApp*: proc (app: ManagedApp) {.gcsafe.}

  AppManagerState* = object
    screen*: ScreenIR
    i18n*: I18nStore
    input*: UiInputState
    allApps*: seq[ManagedApp]
    filteredApps*: seq[ManagedApp]
    listRows*: Table[string, seq[string]]
    filterKind*: FilterKind
    armedRemoveIdx*: int32
    statusOverride*: string
    baseBtnStyles*: Table[string, VisualStyle]
    backend*: AppBackendOps
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]

const
  ActiveViolet = Color(r: 124'u8, g: 58'u8, b: 237'u8, a: 255'u8)
  ActiveFill = Color(r: 43'u8, g: 34'u8, b: 74'u8, a: 255'u8)
  WhiteColor = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc filterKindStr(fk: FilterKind): string =
  case fk
  of fkAll: "all"
  of fkApt: "apt"
  of fkSnap: "snap"
  of fkFlatpak: "flatpak"
  of fkAppimage: "appimage"
  of fkManual: "manual"

func clipTextCol(s: string; maxRunes: int): string =
  if s.runeLen <= maxRunes: s
  else: runeSlice(s, 0'i32, int32(maxRunes - 1)) & "~"

proc formatAppRow*(app: ManagedApp): string =
  let nm = if app.name.len > 0: clipTextCol(app.name, 26) else: "(Unnamed)"
  let kd = app.kind.toUpperAscii()
  let dt = if app.detail.len > 0: clipTextCol(app.detail, 18) else: "-"
  result = alignLeft(nm, 28) & alignLeft(kd, 11) & alignLeft(dt, 20) & app.source

proc refreshHighlights(st: var AppManagerState) =
  const Managed = [
    "btnFilterAll", "btnFilterApt", "btnFilterSnap",
    "btnFilterFlatpak", "btnFilterAppImage", "btnFilterManual",
    "btnLangEn", "btnLangPt"
  ]
  for id in Managed:
    let idx = findNodeIndex(st.screen.nodes, id)
    if idx >= 0 and id in st.baseBtnStyles:
      st.screen.nodes[idx].styleNormal = st.baseBtnStyles[id]

  let activeFilterId =
    case st.filterKind
    of fkAll: "btnFilterAll"
    of fkApt: "btnFilterApt"
    of fkSnap: "btnFilterSnap"
    of fkFlatpak: "btnFilterFlatpak"
    of fkAppimage: "btnFilterAppImage"
    of fkManual: "btnFilterManual"
  let fIdx = findNodeIndex(st.screen.nodes, activeFilterId)
  if fIdx >= 0:
    st.screen.nodes[fIdx].styleNormal.bgColor = ActiveFill
    st.screen.nodes[fIdx].styleNormal.borderColor = ActiveViolet
    st.screen.nodes[fIdx].styleNormal.textColor = WhiteColor

  let langId = if st.i18n.activeLocale.startsWith("pt"): "btnLangPt" else: "btnLangEn"
  let lIdx = findNodeIndex(st.screen.nodes, langId)
  if lIdx >= 0:
    st.screen.nodes[lIdx].styleNormal.bgColor = ActiveFill
    st.screen.nodes[lIdx].styleNormal.borderColor = ActiveViolet
    st.screen.nodes[lIdx].styleNormal.textColor = WhiteColor

proc applyAppFilter*(st: var AppManagerState; resetScroll = true) =
  let searchIdx = findNodeIndex(st.screen.nodes, "searchBox")
  let qLower = if searchIdx >= 0: toLower(st.screen.nodes[searchIdx].text.strip()) else: ""
  let wantKind = filterKindStr(st.filterKind)

  st.filteredApps.setLen(0)
  var rows: seq[string] = @[]
  for app in st.allApps:
    if wantKind != "all" and app.kind != wantKind:
      continue
    if qLower.len > 0:
      let hay = toLower(app.name & " " & app.kind & " " & app.detail & " " & app.source & " " & app.path)
      if qLower notin hay:
        continue
    st.filteredApps.add(app)
    rows.add(formatAppRow(app))

  st.listRows["appsList"] = rows
  let vpIdx = findNodeIndex(st.screen.nodes, "appsList")
  if vpIdx >= 0:
    st.screen.nodes[vpIdx].list.itemCount = int32(rows.len)
    if resetScroll:
      st.screen.nodes[vpIdx].list.scrollY = 0.0'f32
      st.screen.nodes[vpIdx].list.selectedIndex = NoRow
      st.screen.nodes[vpIdx].list.hoveredIndex = NoRow
      st.armedRemoveIdx = NoRow
    elif st.screen.nodes[vpIdx].list.selectedIndex >= int32(rows.len):
      st.screen.nodes[vpIdx].list.selectedIndex = NoRow
      st.armedRemoveIdx = NoRow

proc refreshStatus*(st: var AppManagerState) =
  let statusIdx = findNodeIndex(st.screen.nodes, "statusLabel")
  if statusIdx < 0:
    return
  if st.statusOverride.len > 0:
    st.screen.nodes[statusIdx].displayText = st.statusOverride
  else:
    let cnt = int32(st.filteredApps.len)
    st.screen.nodes[statusIdx].displayText = resolvePlural(st.i18n, "status.count", cnt)

proc selectedApp*(st: AppManagerState): tuple[ok: bool, idx: int32, app: ManagedApp] =
  let vpIdx = findNodeIndex(st.screen.nodes, "appsList")
  if vpIdx < 0:
    return (false, NoRow, ManagedApp())
  let sel = st.screen.nodes[vpIdx].list.selectedIndex
  if sel < 0'i32 or int(sel) >= st.filteredApps.len:
    return (false, NoRow, ManagedApp())
  result = (true, sel, st.filteredApps[int(sel)])

proc currentTitle*(st: AppManagerState): string =
  resolveText(st.i18n, st.screen.titleI18nKey, [], st.screen.title)

proc keepCaretVisible(field: var InteractiveNode; measure: TextMeasurer) =
  let contentW = max(1.0'f32, field.rect.w - field.styleNormal.padding.left - field.styleNormal.padding.right)
  let prefix = runeSlice(field.text, 0'i32, field.caretRuneIdx)
  let caretPx = measure(prefix, field.styleNormal.fontSize, field.styleNormal.fontWeight)
  if caretPx - field.scrollOffsetX > contentW - 4.0'f32:
    field.scrollOffsetX = max(0.0'f32, caretPx - (contentW - 4.0'f32))
  elif caretPx < field.scrollOffsetX:
    field.scrollOffsetX = caretPx

proc initAppManagerState*(irJson, enJson, ptJson: string;
                          initialApps: seq[ManagedApp];
                          backend: AppBackendOps;
                          initialLocale = "en-US"): AppManagerState =
  var screen = parseScreenIr(irJson)
  var store = initI18nStore(fallbackLocale = "en-US", activeLocale = initialLocale)
  store.registerCatalog(parseLocaleCatalog(enJson))
  store.registerCatalog(parseLocaleCatalog(ptJson))
  applyLocale(screen, store)
  resolveAnchors(screen, screen.refW1, screen.refH1)

  var baseStyles = initTable[string, VisualStyle]()
  for id in ["btnFilterAll", "btnFilterApt", "btnFilterSnap", "btnFilterFlatpak",
             "btnFilterAppImage", "btnFilterManual", "btnLangEn", "btnLangPt"]:
    let idx = findNodeIndex(screen.nodes, id)
    if idx >= 0:
      baseStyles[id] = screen.nodes[idx].styleNormal

  result = AppManagerState(
    screen: screen,
    i18n: store,
    input: UiInputState(hoveredId: "", activeId: "", focusedId: "",
                        caretBlinkTimer: 0.0'f32, caretVisible: false),
    allApps: initialApps,
    filteredApps: @[],
    listRows: initTable[string, seq[string]](),
    filterKind: fkAll,
    armedRemoveIdx: NoRow,
    statusOverride: "",
    baseBtnStyles: baseStyles,
    backend: backend,
    events: newSeqOfCap[UiEvent](16),
    cmds: newSeqOfCap[DrawCmd](128)
  )
  result.applyAppFilter(resetScroll = true)
  result.refreshHighlights()
  result.refreshStatus()

proc pickLocaleStr(st: AppManagerState; enMsg, ptMsg: string): string {.inline.} =
  if st.i18n.activeLocale.startsWith("pt"): ptMsg else: enMsg

proc switchLocale(st: var AppManagerState; loc: string; localeChanged: var bool) =
  st.i18n.activeLocale = loc
  applyLocale(st.screen, st.i18n)
  st.statusOverride = ""
  st.armedRemoveIdx = NoRow
  st.refreshHighlights()
  st.refreshStatus()
  localeChanged = true

proc reloadAppsList(st: var AppManagerState; resetScroll: bool) =
  if st.backend.listApps != nil:
    st.allApps = st.backend.listApps()
  st.applyAppFilter(resetScroll = resetScroll)

proc handleRowAction(st: var AppManagerState; actionId: string; clipboard: ClipboardOps) =
  if actionId != "btnRemove":
    st.armedRemoveIdx = NoRow
  let sel = st.selectedApp()
  if not sel.ok:
    st.statusOverride = resolveText(st.i18n, "status.selectFirst")
    st.refreshStatus()
    return
  try:
    case actionId
    of "btnOpen":
      if st.backend.openApp != nil: st.backend.openApp(sel.app)
      st.statusOverride = st.pickLocaleStr(fmt"Launched {sel.app.name}", fmt"Abrindo {sel.app.name}...")
    of "btnUpdate":
      if sel.app.kind != "appimage":
        st.statusOverride = st.pickLocaleStr("Update applies only to AppImages.", "Atualizar disponível apenas para AppImages.")
      else:
        if st.backend.updateApp != nil: st.backend.updateApp(sel.app)
        st.statusOverride = st.pickLocaleStr(fmt"Update started for '{sel.app.name}'.", fmt"Atualização iniciada para '{sel.app.name}'.")
    of "btnRename":
      if sel.app.kind != "appimage" or sel.app.desktop.len == 0:
        st.statusOverride = st.pickLocaleStr("Rename applies only to integrated AppImages.", "Renomear disponível apenas para AppImages integrados.")
      else:
        let clipName = if clipboard.getText != nil: clipboard.getText().strip() else: ""
        if clipName.len == 0:
          st.statusOverride = st.pickLocaleStr("Copy new name to clipboard, then click Rename.", "Copie o novo nome na área de transferência e clique em Renomear.")
        elif st.backend.renameApp != nil and st.backend.renameApp(sel.app, clipName):
          st.reloadAppsList(resetScroll = false)
          st.statusOverride = fmt"Renamed -> {clipName}"
        else:
          st.statusOverride = "Rename skipped."
    of "btnRemove":
      if st.armedRemoveIdx != sel.idx:
        st.armedRemoveIdx = sel.idx
        st.statusOverride = st.pickLocaleStr(
          fmt"Click Remove again to uninstall '{sel.app.name}' ({sel.app.kind}).",
          fmt"Clique em Remover novamente para excluir '{sel.app.name}' ({sel.app.kind}).")
      else:
        st.armedRemoveIdx = NoRow
        if st.backend.removeApp != nil: st.backend.removeApp(sel.app)
        st.reloadAppsList(resetScroll = true)
        st.statusOverride = st.pickLocaleStr(fmt"Removed: {sel.app.name}", fmt"Removido: {sel.app.name}")
    else: discard
  except CatchableError as e:
    st.statusOverride = e.msg
  st.refreshStatus()

proc handleButtonClick(st: var AppManagerState; targetId: string;
                       clipboard: ClipboardOps; localeChanged: var bool) =
  case targetId
  of "btnLangEn": st.switchLocale("en-US", localeChanged)
  of "btnLangPt": st.switchLocale("pt-BR", localeChanged)
  of "btnRefresh":
    st.reloadAppsList(resetScroll = true)
    st.statusOverride = ""
    st.refreshStatus()
  of "btnFilterAll", "btnFilterApt", "btnFilterSnap",
     "btnFilterFlatpak", "btnFilterAppImage", "btnFilterManual":
    st.filterKind =
      case targetId
      of "btnFilterApt": fkApt
      of "btnFilterSnap": fkSnap
      of "btnFilterFlatpak": fkFlatpak
      of "btnFilterAppImage": fkAppimage
      of "btnFilterManual": fkManual
      else: fkAll
    st.statusOverride = ""
    st.applyAppFilter(resetScroll = true)
    st.refreshHighlights()
    st.refreshStatus()
  of "btnOpen", "btnRename", "btnUpdate", "btnRemove":
    st.handleRowAction(targetId, clipboard)
  else:
    discard

proc stepAppManager*(st: var AppManagerState; keyEv: TextInputEvent;
                     clipboard: ClipboardOps; measure: TextMeasurer;
                     dt: float32): tuple[localeChanged, needsRedraw: bool] =
  st.events.setLen(0)
  let prevCaret = st.input.caretVisible
  let hadPointerOrKey =
    st.input.mouseJustPressed or st.input.mouseJustReleased or
    st.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or
    keyEv.textInput.len > 0

  updateInteraction(st.screen.nodes, st.input, st.events)

  let searchIdx = findNodeIndex(st.screen.nodes, "searchBox")
  if searchIdx >= 0:
    let padLeft = st.screen.nodes[searchIdx].styleNormal.padding.left
    let prevAnchor = st.screen.nodes[searchIdx].selectionAnchor
    let prevCaretIdx = st.screen.nodes[searchIdx].caretRuneIdx
    updateTextMouseSelection(st.screen.nodes[searchIdx], st.input, padLeft, measure)
    if st.screen.nodes[searchIdx].selectionAnchor != prevAnchor or
       st.screen.nodes[searchIdx].caretRuneIdx != prevCaretIdx:
      result.needsRedraw = true

  processTextInput(st.screen.nodes, st.input, keyEv, clipboard, dt, st.events)
  if searchIdx >= 0:
    keepCaretVisible(st.screen.nodes[searchIdx], measure)

  let vpIdx = findNodeIndex(st.screen.nodes, "appsList")
  let prevHover = if vpIdx >= 0: st.screen.nodes[vpIdx].list.hoveredIndex else: NoRow
  if vpIdx >= 0:
    updateVirtualList(st.screen.nodes[vpIdx], st.input, st.events)
    if st.screen.nodes[vpIdx].list.hoveredIndex != prevHover:
      result.needsRedraw = true

  if st.events.len > 0 or hadPointerOrKey or st.input.caretVisible != prevCaret:
    result.needsRedraw = true

  for ev in st.events:
    case ev.kind
    of evClick:
      handleButtonClick(st, ev.targetId, clipboard, result.localeChanged)
    of evChange:
      if ev.targetId == "searchBox":
        st.statusOverride = ""
        st.applyAppFilter(resetScroll = true)
        st.refreshStatus()
    of evListSelect:
      st.armedRemoveIdx = NoRow
      let sel = st.selectedApp()
      if sel.ok:
        st.statusOverride = fmt"{st.filteredApps.len} item(s)  |  {sel.app.name} [{sel.app.kind.toUpperAscii()}]  {sel.app.path}"
      else:
        st.statusOverride = ""
      st.refreshStatus()
    of evSubmit:
      if ev.targetId == "searchBox" and st.filteredApps.len > 0:
        handleButtonClick(st, "btnOpen", clipboard, result.localeChanged)
    of evMouseEnter, evMouseLeave, evFocus, evBlur:
      discard
