## Headless controller for Phase 11 AetherVault (Zero-SDL2 Media Organizer, OS Dropzone & AT-SPI2 Inspector).
## Layer 4 (app): pure headless core + stateful OS dialog/drop/A11y tree synchronization.

import std/[json, os, strformat, strutils, tables]
import contracts/[draw_cmd, events, i18n_types, nodes, os_types, typography_types]
import core/[a11y_tree, animator, flex_solver, i18n, interaction, ir_loader, overlay, text_input, virtual_list]

type
  PendingOsAction* = enum
    poaNone
    poaOpenFiles
    poaSelectFolder
    poaSaveManifest

  VaultApp* = object
    screen*: ScreenIR
    i18n*: I18nStore
    input*: UiInputState
    allAssets*, allLower*: seq[string]
    droppedCount*: int
    listRows*: Table[string, seq[string]]
    animator*: AnimatorState
    overlays*: OverlayState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    pendingAction*: PendingOsAction
    latestA11yTree*: A11yTree
    latestAnnouncement*: string

proc setRichPlainText(screen: var ScreenIR; id, txt: string) =
  let idx = findNodeIndex(screen.nodes, id)
  if idx < 0: return
  screen.nodes[idx].text = txt
  screen.nodes[idx].displayText = txt
  if screen.nodes[idx].kind == nkRichText:
    screen.nodes[idx].spans = @[RichSpan(text: txt, bold: false)]

proc buildInitialCatalog(): tuple[items, lower: seq[string]] =
  const
    Exts = ["png", "wav", "exr", "mp4", "flac", "svg", "webp", "glsl"]
    Prefixes = [
      "hero_banner", "stem_master", "ação_render", "coração_clip",
      "über_shader", "€100_receipt", "studio_raw", "vulkan_pass"
    ]
  result.items = newSeqOfCap[string](1500)
  result.lower = newSeqOfCap[string](1500)
  for i in 0 ..< 1500:
    let ext = Exts[i mod Exts.len]
    let pfx = Prefixes[(i div 2) mod Prefixes.len]
    let kb = 120 + (i * 37) mod 8400
    let entry = fmt"[{toUpperAscii(ext)}] {pfx}_{i:04}.{ext}  ({kb} KB)"
    result.items.add(entry)
    result.lower.add(toLower(entry))

proc applyVaultFilter*(app: var VaultApp; resetScroll = true) =
  let sIdx = findNodeIndex(app.screen.nodes, "searchVault")
  let q = if sIdx >= 0: toLower(app.screen.nodes[sIdx].text.strip()) else: ""
  var filtered: seq[string] = @[]
  if q.len == 0:
    filtered = app.allAssets
  else:
    for i in 0 .. app.allAssets.high:
      if q in app.allLower[i]:
        filtered.add(app.allAssets[i])
  app.listRows["assetViewport"] = filtered
  let vpIdx = findNodeIndex(app.screen.nodes, "assetViewport")
  if vpIdx >= 0:
    app.screen.nodes[vpIdx].list.itemCount = int32(filtered.len)
    if resetScroll or app.screen.nodes[vpIdx].list.selectedIndex >= int32(filtered.len):
      app.screen.nodes[vpIdx].list.scrollY = 0.0'f32
      app.screen.nodes[vpIdx].list.selectedIndex = if filtered.len > 0: 0'i32 else: NoRow
      app.screen.nodes[vpIdx].list.hoveredIndex = NoRow

proc syncA11yInspector*(app: var VaultApp; announcement = "") =
  let msg = if announcement.len > 0: announcement else: app.latestAnnouncement
  app.latestA11yTree = buildA11yTree(app.screen, app.input, app.overlays, app.listRows, msg)
  let desc = describeFocusedA11y(app.latestA11yTree)
  app.latestAnnouncement = desc
  app.screen.setRichPlainText("a11yFocusedBox", "Speech Focus: " & desc)
  let cnt = app.latestA11yTree.nodes.len
  let visRows = app.listRows.getOrDefault("assetViewport", @[]).len
  let dropMsg = if app.droppedCount > 0: fmt" | Imported:{app.droppedCount}" else: ""
  app.screen.setRichPlainText(
    "a11yTreeSummary",
    fmt"A11y Tree: {cnt} live nodes | Assets: {visRows}{dropMsg} | Drag 10px scrollbar thumb or drop OS files | Tab/Shift+Tab navigates."
  )

proc ingestDroppedOrPickedPaths*(app: var VaultApp; paths: openArray[string]; sourceTag: string) =
  if paths.len == 0: return
  var added = 0
  for p in paths:
    let clean = p.strip()
    if clean.len == 0: continue
    let (_, name, ext) = splitFile(clean)
    let line = fmt"[{sourceTag}] {name}{ext}  ({clean})"
    app.allAssets.insert(line, 0)
    app.allLower.insert(toLower(line), 0)
    inc added
    inc app.droppedCount
  if added > 0:
    app.applyVaultFilter(resetScroll = true)
    let firstName = extractFilename(paths[0])
    app.screen.setRichPlainText(
      "dropZoneInfo",
      fmt"{sourceTag}: added {added} item(s) — latest: {firstName} (total imported: {app.droppedCount})"
    )
    app.syncA11yInspector(fmt"{sourceTag} added {added} file(s)")

proc buildManifestJson*(app: VaultApp): string =
  let rows = app.listRows.getOrDefault("assetViewport", @[])
  let sample = if rows.len > 50: rows[0 ..< 50] else: rows
  let obj = %*{
    "vault": "AetherVault v11",
    "totalAssets": rows.len,
    "importedCount": app.droppedCount,
    "assetsSample": sample
  }
  result = obj.pretty()

proc initVaultApp*(irJson, enJson: string): VaultApp =
  var screen = parseScreenIr(irJson)
  var store = initI18nStore(fallbackLocale = "en-US", activeLocale = "en-US")
  store.registerCatalog(parseLocaleCatalog(enJson))
  applyLocale(screen, store)
  resolveHybridLayout(screen, screen.refW1, screen.refH1)

  let cat = buildInitialCatalog()
  let ov = initOverlays(screen)
  result = VaultApp(
    screen: screen, i18n: store, input: UiInputState(),
    allAssets: cat.items, allLower: cat.lower, droppedCount: 0,
    listRows: initTable[string, seq[string]](), overlays: ov,
    events: newSeqOfCap[UiEvent](16), cmds: newSeqOfCap[DrawCmd](256),
    pendingAction: poaNone
  )
  result.applyVaultFilter(resetScroll = true)
  result.animator = initAnimator(result.screen, result.overlays.openIds)
  result.syncA11yInspector("AetherVault ready")

proc setHardwareBadges*(app: var VaultApp; displayText, gpuText, a11yText: string) =
  app.screen.setRichPlainText("cardOsBackend", displayText)
  app.screen.setRichPlainText("cardVulkanGpu", gpuText)
  app.screen.setRichPlainText("cardA11yStatus", a11yText)

proc stepVaultFrame*(app: var VaultApp; keyEv: TextInputEvent; clipboard: ClipboardOps;
                     measure: TextMeasurer; dt: float32): bool =
  app.events.setLen(0)
  let prevCaret = app.input.caretVisible
  let hadInput = app.input.mouseJustPressed or app.input.mouseJustReleased or
                 app.input.wheelDeltaY != 0.0'f32 or keyEv.keyAction != kaNone or keyEv.textInput.len > 0

  let ovRes = updateOverlaysAndInteraction(app.screen, app.overlays, app.animator,
                                           app.input, keyEv, dt, app.events)
  var effKey = keyEv
  if ovRes.consumedKey:
    effKey = TextInputEvent()
  elif effKey.keyAction == kaTab:
    discard focusNextA11yNode(app.screen, app.input, app.overlays, effKey.shiftDown, app.events)
    effKey.keyAction = kaNone
    app.syncA11yInspector()
    result = true
  elif handleA11yKeyActivation(app.screen, app.overlays, app.input, effKey, app.events):
    effKey.keyAction = kaNone
    effKey.textInput = ""
    app.syncA11yInspector()
    result = true

  let sIdx = findNodeIndex(app.screen.nodes, "searchVault")
  if sIdx >= 0:
    updateTextMouseSelection(app.screen.nodes[sIdx], app.input,
                             app.screen.nodes[sIdx].styleNormal.padding.left, measure)

  processTextInput(app.screen.nodes, app.input, effKey, clipboard, dt, app.events)

  let vpIdx = findNodeIndex(app.screen.nodes, "assetViewport")
  if vpIdx >= 0:
    if ovRes.consumedClick:
      if not app.input.mouseDown:
        app.screen.nodes[vpIdx].list.draggingScrollbar = false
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

  var a11yDirty = false
  var cycleEvs: seq[UiEvent] = @[]
  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnMenuOpenFiles": app.pendingAction = poaOpenFiles; a11yDirty = true
      elif ev.targetId == "btnMenuSelectDir": app.pendingAction = poaSelectFolder; a11yDirty = true
      elif ev.targetId == "btnMenuExport": app.pendingAction = poaSaveManifest; a11yDirty = true
      elif ev.targetId == "btnCycleFocusA11y":
        discard focusNextA11yNode(app.screen, app.input, app.overlays, false, cycleEvs)
        a11yDirty = true
      elif ev.targetId == "btnClearDrops":
        let initCat = buildInitialCatalog()
        app.allAssets = initCat.items; app.allLower = initCat.lower; app.droppedCount = 0
        if sIdx >= 0:
          app.screen.nodes[sIdx].text = ""; app.screen.nodes[sIdx].caretRuneIdx = 0'i32
          app.screen.nodes[sIdx].selectionAnchor = 0'i32; app.screen.nodes[sIdx].scrollOffsetX = 0.0'f32
        app.applyVaultFilter(resetScroll = true)
        app.screen.setRichPlainText("dropZoneInfo", "OS Dropzone Ready: Drag files onto this window or click Open Files...")
        a11yDirty = true
    of evChange:
      if ev.targetId == "searchVault":
        app.applyVaultFilter(resetScroll = true); a11yDirty = true
    of evFocus, evListSelect:
      a11yDirty = true
    of evSubmit, evMouseEnter, evMouseLeave, evBlur, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard
  if cycleEvs.len > 0:
    app.events.add(cycleEvs)
  if a11yDirty:
    app.syncA11yInspector()
