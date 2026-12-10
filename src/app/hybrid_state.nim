## Headless Hybrid App State (Baked HTML Shell + Mounted Flutter-Style Widgets + Embedded BakedView).
## Layer 4 (app): compiles cleanly with zero OS/GPU dependencies.

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, scene_types, style]
import core/[art2d, draw_builder, flex_solver, i18n, interaction, ir_loader,
             scene2d, scene3d, text_input, virtual_list, widgets_forms]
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
    overlayCmds*: seq[DrawCmd]
    waveMesh*: BuiltMeshData
    listRows*: Table[string, seq[string]]
    items*: seq[HybridItem]
    filteredIndices*: seq[int]
    filterQuery*: string
    onlyActive*: bool
    uiDirty*: bool
    statusText*: string
    animSec*: float32
    orbitYaw*: float32

proc activeTheme*(app: HybridApp): ThemeData {.inline.} =
  if app.useLight: app.lightTheme else: app.darkTheme

proc buildHybridScene2D*(app: HybridApp): Scene2D =
  let th = app.activeTheme()
  var rootSprite = Sprite2DNode(
    id: "hybrid2dRoot", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
    children: @[
      Sprite2DNode(id: "pixelHeroSprite", kind: s2Image, visible: true, x: -125.0'f32, y: 0.0'f32,
                   scaleX: 1.0'f32, scaleY: 1.0'f32, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 72.0'f32, height: 72.0'f32, alpha: 1.0'f32,
                   color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                   imageId: "pixel_knight_0", zIndex: 2'i32),
      buildVectorCompassSprites(0.0'f32, 0.0'f32),
      buildAnimeCharacterSprites(125.0'f32, 0.0'f32, 0.92'f32)
    ]
  )
  stepAnimeScene2D(rootSprite, app.animSec)
  Scene2D(width: 480.0'f32, height: 148.0'f32, clearColor: th.bgElevated,
          cameraX: 0.0'f32, cameraY: 0.0'f32, cameraZoom: 1.0'f32, root: rootSprite)

proc buildHybridScene3D*(app: HybridApp): Scene3D =
  let th = app.activeTheme()
  var cam = Camera3D(fovDeg: 46.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
  setOrbitCamera(cam, app.orbitYaw, 0.44'f32, 4.35'f32)
  Scene3D(
    clearColor: if app.useLight: Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8) else: th.bgApp,
    camera: cam,
    dirLight: Light3D(dx: -0.45'f32, dy: -0.82'f32, dz: -0.38'f32,
                      color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.05'f32),
    ambientColor: if app.useLight: th.bgSurface else: th.bgElevated,
    meshes: @[
      Mesh3DNode(id: "terrain", visible: true, geometry: g3CustomMesh, customVerts: app.waveMesh.verts,
                 customIndices: app.waveMesh.indices, py: -0.95'f32, sx: 4.2'f32, sy: 1.0'f32, sz: 4.2'f32,
                 material: Material3D(baseColor: if app.useLight: th.textMuted else: th.border, specularColor: th.accent,
                                      ambientStrength: 0.35'f32, diffuseStrength: 0.65'f32, specularStrength: 0.3'f32,
                                      shininess: 16.0'f32, wireframe: true)),
      Mesh3DNode(id: "torusCore", visible: true, geometry: g3Torus, py: 0.2'f32, rx: app.orbitYaw * 0.8'f32,
                 ry: app.orbitYaw, sx: 1.45'f32, sy: 1.45'f32, sz: 1.45'f32,
                 material: Material3D(baseColor: th.accent, specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.25'f32, diffuseStrength: 0.82'f32, specularStrength: 0.65'f32, shininess: 48.0'f32),
                 children: @[
                   Mesh3DNode(id: "icoSat", visible: true, geometry: g3Icosphere, px: 1.05'f32, sx: 0.42'f32, sy: 0.42'f32, sz: 0.42'f32,
                              material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
                                                   specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                                   ambientStrength: 0.25'f32, diffuseStrength: 0.82'f32, specularStrength: 0.55'f32, shininess: 32.0'f32))
                 ]),
      Mesh3DNode(id: "helixCoil", visible: true, geometry: g3Helix, px: -1.35'f32, py: 0.1'f32, ry: -app.orbitYaw,
                 sx: 0.85'f32, sy: 1.1'f32, sz: 0.85'f32,
                 material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8),
                                      specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.26'f32, diffuseStrength: 0.80'f32, specularStrength: 0.60'f32, shininess: 42.0'f32)),
      Mesh3DNode(id: "spireCone", visible: true, geometry: g3Cone, px: 1.35'f32, py: 0.35'f32, sx: 0.65'f32, sy: 0.9'f32, sz: 0.65'f32,
                 material: Material3D(baseColor: Color(r: 244'u8, g: 63'u8, b: 94'u8, a: 255'u8),
                                      specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
                                      ambientStrength: 0.24'f32, diffuseStrength: 0.78'f32, specularStrength: 0.50'f32, shininess: 28.0'f32))
    ]
  )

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

proc applyHybridRebuild*(app: var HybridApp; winW, winH: float32; measure: TextMeasurer) =
  syncRetainedState(app.screen.nodes, app.retained)
  resolveHybridLayout(app.screen, max(320.0'f32, winW), max(240.0'f32, winH))
  applyThemeToScreen(app.screen, app.activeTheme())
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
  app.animSec += dt
  app.orbitYaw += dt * 0.75'f32
  let s2Idx = findNodeIndex(app.screen.nodes, "hybrid2dArt")
  if s2Idx >= 0: app.screen.nodes[s2Idx].scene2d = app.buildHybridScene2D()
  let s3Idx = findNodeIndex(app.screen.nodes, "hybrid3dShowcase")
  if s3Idx >= 0: app.screen.nodes[s3Idx].scene3d = app.buildHybridScene3D()
  if app.uiDirty:
    app.applyHybridRebuild(winW, winH, measure)
    result = true
  elif s2Idx >= 0 or s3Idx >= 0 or app.input.hoveredId != prevHov or app.input.caretVisible != prevCaret or
       keyEv.textInput.len > 0 or keyEv.keyAction != kaNone:
    result = true

proc buildHybridDrawCmds*(app: var HybridApp; measure: TextMeasurer) =
  buildFrameDrawCmds(app.screen, app.input, app.listRows, measure, app.cmds)
  app.overlayCmds.setLen(0)
  emitDualScene2DOverlayCmds(app.screen.nodes, app.overlayCmds)
