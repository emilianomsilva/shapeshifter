## Complex animated 3D scene builder for audit_showcase_main.nim (Layer 4).
## Combines procedural wave terrain, metallic torus + orbiting icosphere,
## counter-rotating helix, and cylinder/cone beacons with directional shadows.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, scene_types, style, typography_types]
import core/[animator, document_view, draw_builder, icon_vec_a, mesh3d_forms, overlay]
import backends/[platform_native, render_backend, render_gl]
import widgets/widgets

proc buildShowcaseScene3D*(orbitYaw: float32; waveMesh: BuiltMeshData;
                           th: ThemeData; useLight: bool): Scene3D =
  let dist = 4.6'f32
  let cam = Camera3D(
    px: sin(orbitYaw * 0.45'f32) * dist,
    py: 1.85'f32 + sin(orbitYaw * 0.7'f32) * 0.25'f32,
    pz: cos(orbitYaw * 0.45'f32) * dist,
    targetX: 0.0'f32, targetY: 0.1'f32, targetZ: 0.0'f32,
    upX: 0.0'f32, upY: 1.0'f32, upZ: 0.0'f32,
    fovDeg: 46.0'f32, nearClip: 0.1'f32, farClip: 60.0'f32
  )
  let white = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  let clearC = if useLight: Color(r: 226'u8, g: 232'u8, b: 240'u8, a: 255'u8)
               else: Color(r: 10'u8, g: 14'u8, b: 22'u8, a: 255'u8)
  let gridCol = if useLight: Color(r: 100'u8, g: 116'u8, b: 139'u8, a: 255'u8)
                else: Color(r: 51'u8, g: 65'u8, b: 85'u8, a: 255'u8)
  Scene3D(
    clearColor: clearC,
    camera: cam,
    dirLight: Light3D(dx: -0.45'f32, dy: -0.82'f32, dz: -0.38'f32,
                      color: white, intensity: 1.15'f32),
    ambientColor: if useLight: th.bgSurface else: th.bgElevated,
    meshes: @[
      Mesh3DNode(
        id: "waveTerrain", visible: true, geometry: g3CustomMesh, receiveShadow: true,
        customVerts: waveMesh.verts, customIndices: waveMesh.indices,
        py: -1.05'f32, sx: 5.0'f32, sy: 1.0'f32, sz: 5.0'f32,
        material: Material3D(baseColor: gridCol, specularColor: th.accent,
                             ambientStrength: 0.4'f32, diffuseStrength: 0.6'f32,
                             specularStrength: 0.25'f32, shininess: 16.0'f32, wireframe: true)
      ),
      Mesh3DNode(
        id: "torusCore", visible: true, geometry: g3Torus, castShadow: true, receiveShadow: true,
        py: 0.25'f32, rx: orbitYaw * 0.85'f32, ry: orbitYaw, sx: 1.55'f32, sy: 1.55'f32, sz: 1.55'f32,
        material: Material3D(baseColor: th.accent, specularColor: white,
                             ambientStrength: 0.22'f32, diffuseStrength: 0.82'f32,
                             specularStrength: 0.88'f32, shininess: 96.0'f32,
                             metallic: 0.85'f32, roughness: 0.15'f32),
        children: @[
          Mesh3DNode(
            id: "icoSat", visible: true, geometry: g3Icosphere,
            px: 1.15'f32, py: sin(orbitYaw * 2.0'f32) * 0.25'f32,
            rx: -orbitYaw * 1.4'f32, ry: orbitYaw * 1.8'f32,
            sx: 0.42'f32, sy: 0.42'f32, sz: 0.42'f32,
            material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
                                 specularColor: white, ambientStrength: 0.25'f32,
                                 diffuseStrength: 0.85'f32, specularStrength: 0.65'f32,
                                 shininess: 48.0'f32, metallic: 0.55'f32, roughness: 0.28'f32),
            children: @[
              Mesh3DNode(
                id: "satMoon", visible: true, geometry: g3Box,
                px: 1.35'f32, ry: orbitYaw * 2.6'f32, rz: orbitYaw * 1.7'f32,
                sx: 0.45'f32, sy: 0.45'f32, sz: 0.45'f32,
                material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8),
                                     specularColor: white, ambientStrength: 0.25'f32,
                                     diffuseStrength: 0.85'f32, specularStrength: 0.8'f32,
                                     shininess: 64.0'f32, metallic: 0.9'f32, roughness: 0.12'f32)
              )
            ]
          )
        ]
      ),
      Mesh3DNode(
        id: "helixCoil", visible: true, geometry: g3Helix, castShadow: true,
        px: -1.65'f32, py: 0.1'f32 + sin(orbitYaw * 1.6'f32) * 0.18'f32,
        ry: -orbitYaw * 1.2'f32, sx: 0.85'f32, sy: 1.15'f32, sz: 0.85'f32,
        material: Material3D(baseColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8),
                             specularColor: white, ambientStrength: 0.25'f32,
                             diffuseStrength: 0.85'f32, specularStrength: 0.7'f32,
                             shininess: 40.0'f32, metallic: 0.35'f32, roughness: 0.25'f32)
      ),
      Mesh3DNode(
        id: "beaconBase", visible: true, geometry: g3Cylinder, castShadow: true, receiveShadow: true,
        px: 1.65'f32, py: -0.35'f32, ry: orbitYaw * 0.5'f32, sx: 0.55'f32, sy: 0.65'f32, sz: 0.55'f32,
        material: Material3D(baseColor: th.success, specularColor: white,
                             ambientStrength: 0.25'f32, diffuseStrength: 0.8'f32,
                             specularStrength: 0.5'f32, shininess: 32.0'f32),
        children: @[
          Mesh3DNode(
            id: "beaconTop", visible: true, geometry: g3Cone, castShadow: true,
            py: 0.85'f32, ry: orbitYaw * 1.5'f32, sx: 0.75'f32, sy: 0.75'f32, sz: 0.75'f32,
            material: Material3D(baseColor: Color(r: 244'u8, g: 63'u8, b: 94'u8, a: 255'u8),
                                 specularColor: white, ambientStrength: 0.25'f32,
                                 diffuseStrength: 0.85'f32, specularStrength: 0.65'f32, shininess: 48.0'f32)
          )
        ]
      )
    ]
  )

proc showcaseSection*(id, title: string; th: ThemeData; body: seq[Widget]): Widget =
  var colCh: seq[Widget] = @[]
  var headW = text(id = id & ":head", text = title, theme = th)
  headW.styleNormal.fontWeight = 700'i32
  headW.styleNormal.fontSize = th.fontSizeBase + 2.0'f32
  headW.styleNormal.lineHeight = (th.fontSizeBase + 2.0'f32) * 1.25'f32
  colCh.add(headW)
  for w in body: colCh.add(w)
  container(id = id, bg = th.bgSurface, border = th.border, borderWidth = 1.0'f32,
            radius = th.radiusLg, padding = padAll(12.0'f32), theme = th,
            child = column(id = id & ":col", gap = 8.0'f32, children = colCh))

proc buildLayoutSection*(th: ThemeData): Widget =
  let stext = proc (id, t: string): Widget = text(id = id, text = t, theme = th)
  let posBadge = Widget(id: "stkPos", kind: wkPositioned, posR: 8.0'f32, posT: 8.0'f32,
                        visible: true, children: @[text(id = "stkTxt2", text = "positioned", color = th.onAccent, theme = th)])
  var smallT = text(id = "baseSm", text = "Ag", theme = th)
  smallT.styleNormal.fontSize = 11.0'f32; smallT.styleNormal.lineHeight = 13.75'f32
  var bigT = text(id = "baseBg", text = "Ag", theme = th)
  bigT.styleNormal.fontSize = 20.0'f32; bigT.styleNormal.lineHeight = 25.0'f32
  showcaseSection("secLayout", "Layout primitives & baseline", th, @[
    row(id = "baseRow", gap = 10.0'f32, crossAlign = caaBaseline, children = @[
      stext("baseLbl", "Baseline:"), smallT, bigT,
      fallbackIcon(id = "baseIc", kind = ikStar, size = 18.0'f32, theme = th)]),
    wrap(id = "wrap1", gap = 6.0'f32, children = @[
      chip(id = "wr1", label = "wrap", theme = th), chip(id = "wr2", label = "me", theme = th),
      chip(id = "wr3", label = "around", theme = th), chip(id = "wr4", label = "the", theme = th),
      chip(id = "wr5", label = "edge", theme = th)]),
    row(id = "stackRow", gap = 12.0'f32, children = @[
      stack(id = "stk1", fixedW = 240.0'f32, fixedH = 90.0'f32, children = @[
        container(id = "stkBg", bg = th.accent, radius = th.radiusMd, theme = th,
                  child = text(id = "stkTxt1", text = "stack background", color = th.onAccent, theme = th)),
        posBadge]),
      container(id = "alignBox", bg = th.bgElevated, border = th.border, borderWidth = 1.0'f32,
                radius = th.radiusMd, fixedW = 240.0'f32, fixedH = 90.0'f32, theme = th,
                child = align(0.5'f32, 0.5'f32, child = stext("alignTxt", "centered")))]),
    divider(id = "div1", theme = th),
    stext("layoutNote", "baseline row above: mixed sizes share one baseline")
  ])

proc stepShowcaseNativePopup*(plat: NativePlatform; pop: var NativePopup; wantToggle: var bool;
                              anchorRect: Rect; rb: RenderBackend; measure: TextMeasurer;
                              th: ThemeData) =
  ## Opens, renders, and closes the native OS popup surface inside the showcase app.
  if rb == nil or rb.activeKind == gbVulkan or rb.gl == nil:
    wantToggle = false
    return
  if wantToggle:
    wantToggle = false
    if pop != nil:
      closePopup(pop); pop = nil
    else:
      let r = if anchorRect.w > 0.0'f32: anchorRect
              else: Rect(x: 40.0'f32, y: 120.0'f32, w: 140.0'f32, h: 32.0'f32)
      pop = plat.openPopup(NativePopupSpec(
        anchorRect: r, width: 280'i32, height: 140'i32,
        anchor: paBottomLeft, offsetY: 6'i32, grab: true
      ))
  if pop == nil: return
  if isPopupDismissed(pop):
    closePopup(pop); pop = nil; return
  let ps = getPopupSizes(pop)
  if makeCurrentPopup(pop):
    var ret = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var inp = UiInputState()
    var evs: seq[UiEvent] = @[]
    var rects = initTable[string, Rect]()
    let tree = container(id = "npRoot", bg = th.bgElevated, border = th.accent,
      borderWidth = 1.5'f32, radius = th.radiusMd, padding = padAll(12.0'f32), theme = th,
      child = column(id = "npCol", gap = 6.0'f32, children = @[
        text(id = "npTitle", text = "Native OS Popup (xdg_popup / WS_POPUP / NSPanel)", theme = th),
        text(id = "npSub", text = "Separate compositor surface sharing the OpenGL 3.3 context.", theme = th),
        text(id = "npHint", text = "Click outside or press Esc to dismiss.", theme = th)
      ]))
    reconcileAndLayout(tree, float32(ps.logicalW), float32(ps.logicalH),
                       ret, nodes, inp, evs, measure, theme = th, layoutRects = addr rects)
    var scr = ScreenIR(title: "nativePopup", refW1: float32(ps.logicalW), refH1: float32(ps.logicalH),
                       backgroundColor: th.bgElevated, nodes: nodes)
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, inp, initTable[string, seq[string]](),
                       initAnimator(scr, @[]), initOverlays(scr), measure, cmds,
                       float32(ps.logicalW), float32(ps.logicalH))
    rb.gl.renderFrame(ps.logicalW, ps.logicalH, ps.drawableW, ps.drawableH, th.bgElevated, cmds)
    swapPopupBuffers(pop)
    discard makeCurrentParent(pop)

proc maximizeIconSpec*(maximized: bool): IconSpec =
  ## Standard window maximize (square) and restore (overlapping squares) vector icon.
  let ops =
    if not maximized:
      @[iconPoly(@[5.0'f32, 5.0'f32, 19.0'f32, 5.0'f32, 19.0'f32, 19.0'f32, 5.0'f32, 19.0'f32],
                 closed = true, filled = false)]
    else:
      @[iconPoly(@[5.0'f32, 8.0'f32, 16.0'f32, 8.0'f32, 16.0'f32, 19.0'f32, 5.0'f32, 19.0'f32],
                 closed = true, filled = false),
        iconPoly(@[8.0'f32, 8.0'f32, 8.0'f32, 5.0'f32, 19.0'f32, 5.0'f32, 19.0'f32, 16.0'f32, 16.0'f32, 16.0'f32],
                 closed = false, filled = false)]
  IconSpec(kind: ikNone, source: iksVector, codepoint: 0'i32, fontRole: 0'i32,
           paths: ops, viewBoxW: 24.0'f32, viewBoxH: 24.0'f32,
           imageId: "", useCurrentColor: true, mirrorRtl: false)

proc buildTypographyShowcaseSection*(th: ThemeData; arenaWinner: string): Widget =
  ## Showcases HarfBuzz ligatures, true italic, color emoji, GestureArena, and native popups.
  let italTxt = richText(id = "typoItal",
    spans = @[RichSpan(text: "True italic (or slant fallback): ação €100 日本語", italic: true, color: th.textMain)],
    theme = th)
  var boldTxt = text(id = "typoBold", text = "Weight 700 / Variable wght: fi fl ff ffi — AV To", theme = th)
  boldTxt.styleNormal.fontWeight = 700'i32
  let winnerLbl = if arenaWinner.len > 0: arenaWinner else: "none (tap or drag above)"
  showcaseSection("secTypoAdv", "Advanced typography, GestureArena & native popups", th, @[
    text(id = "typoLig", text = "HarfBuzz shaping + Color Emoji: 🚀 🎨 ✨ 🔥 | fi fl ->", theme = th),
    italTxt,
    boldTxt,
    text(id = "arenaLbl", text = "GestureArena last winner: " & winnerLbl, color = th.accent, theme = th),
    text(id = "npHintLbl", text = "Select, Popup menu, and Tooltip host automatically open as native OS popups.", theme = th)
  ])

proc buildShowcaseScene2D*(t: float32; th: ThemeData): Scene2D =
  ## Animated PixiJS-style 2D scene graph with rotating rect, orbiting circle, star polygon, and sine strip.
  var starPts: seq[float32] = @[]
  for i in 0 ..< 10:
    let a = float32(i) * (PI.float32 / 5.0'f32) - PI.float32 * 0.5'f32
    let r = if (i mod 2) == 0: 32.0'f32 else: 14.0'f32
    starPts.add(cos(a) * r); starPts.add(sin(a) * r)
  var wavePts: seq[float32] = @[]
  for i in 0 .. 24:
    let x = float32(i) * 18.0'f32
    let y = sin(t * 2.4'f32 + float32(i) * 0.45'f32) * 18.0'f32
    wavePts.add(x); wavePts.add(y)
  let root = Sprite2DNode(
    id: "s2Root", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
    children: @[
      Sprite2DNode(id: "s2Wave", kind: s2LineStrip, visible: true, x: 24.0'f32, y: 128.0'f32,
        scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 0.9'f32, points: wavePts,
        strokeColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8), strokeWidth: 2.5'f32),
      Sprite2DNode(id: "s2Rect", kind: s2Rect, visible: true, x: 110.0'f32, y: 74.0'f32,
        scaleX: 1.0'f32, scaleY: 1.0'f32, rotationRad: t * 0.9'f32, anchorX: 0.5'f32, anchorY: 0.5'f32,
        width: 56.0'f32, height: 56.0'f32, alpha: 0.92'f32, cornerRadius: 10.0'f32,
        color: th.accent, strokeColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 180'u8), strokeWidth: 1.5'f32),
      Sprite2DNode(id: "s2Star", kind: s2Polygon, visible: true, x: 260.0'f32, y: 76.0'f32,
        scaleX: 1.0'f32 + 0.15'f32 * sin(t * 2.0'f32), scaleY: 1.0'f32 + 0.15'f32 * sin(t * 2.0'f32),
        rotationRad: -t * 1.1'f32, alpha: 0.95'f32, points: starPts,
        color: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
        strokeColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 220'u8), strokeWidth: 1.5'f32),
      Sprite2DNode(id: "s2Orb", kind: s2Circle, visible: true,
        x: 390.0'f32 + cos(t * 1.8'f32) * 34.0'f32, y: 74.0'f32 + sin(t * 1.8'f32) * 24.0'f32,
        scaleX: 1.0'f32, scaleY: 1.0'f32, width: 34.0'f32, height: 34.0'f32, alpha: 0.95'f32,
        color: Color(r: 244'u8, g: 63'u8, b: 94'u8, a: 255'u8),
        strokeColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 200'u8), strokeWidth: 2.0'f32)
    ])
  Scene2D(width: 520.0'f32, height: 164.0'f32, clearColor: th.bgElevated, cameraZoom: 1.0'f32, root: root)

proc buildAdvancedShowcaseSections*(orbitYaw: float32; pageIdx, carIdx: int32; th: ThemeData;
                                      onPagePrev, onPageNext, onCarPrev, onCarNext: proc () {.closure.}): seq[Widget] =
  let s2Sec = showcaseSection("sec2d", "2D SceneGraph (PixiJS-style vectors & transforms)", th, @[
    scene2dView("showcase2d", buildShowcaseScene2D(orbitYaw, th), fixedH = 164.0'f32, theme = th)
  ])
  let pPages = @[
    container(id = "pv0", bg = th.bgElevated, radius = th.radiusMd, padding = padAll(12.0'f32), theme = th,
      child = text(id = "pvTxt0", text = "Page 1/3: Pure-Nim Vulkan 1.x + OpenGL 3.3 Core fallback", theme = th)),
    container(id = "pv1", bg = th.bgElevated, radius = th.radiusMd, padding = padAll(12.0'f32), theme = th,
      child = text(id = "pvTxt1", text = "Page 2/3: Keyed Flutter-style reconciler + BoxConstraints", theme = th)),
    container(id = "pv2", bg = th.bgElevated, radius = th.radiusMd, padding = padAll(12.0'f32), theme = th,
      child = text(id = "pvTxt2", text = "Page 3/3: HarfBuzz shaping, Color Emoji & Native OS Popups", theme = th))
  ]
  let cPages = @[
    container(id = "car0", bg = th.accent, radius = th.radiusMd, padding = padAll(10.0'f32), theme = th,
      child = text(id = "carT0", text = "Slide A: Deterministic Frame Engine (zero GC churn)", color = th.onAccent, theme = th)),
    container(id = "car1", bg = th.success, radius = th.radiusMd, padding = padAll(10.0'f32), theme = th,
      child = text(id = "carT1", text = "Slide B: 3-Level Hierarchical 3D + Shadow Map", color = th.onAccent, theme = th))
  ]
  let pagerSec = showcaseSection("secPager", "PageView, Carousel & Layered Glass Stack", th, @[
    row(id = "pvCtrls", gap = 8.0'f32, children = @[
      button(id = "btnPvPrev", text = "< Page", theme = th, onPress = onPagePrev),
      button(id = "btnPvNext", text = "Page >", variant = bvPrimary, theme = th, onPress = onPageNext),
      button(id = "btnCarPrev", text = "< Slide", theme = th, onPress = onCarPrev),
      button(id = "btnCarNext", text = "Slide >", variant = bvPrimary, theme = th, onPress = onCarNext)
    ]),
    pageView("showcasePageView", pageIdx, pPages, fixedH = 54.0'f32, theme = th),
    carousel("showcaseCarousel", carIdx, cPages, fixedH = 48.0'f32),
    stack(id = "glassStack", fixedH = 68.0'f32, children = @[
      container(id = "glassBg", bg = Color(r: 99'u8, g: 102'u8, b: 241'u8, a: 255'u8),
        radius = th.radiusMd, padding = padAll(12.0'f32), theme = th,
        child = text(id = "glassBgTxt", text = "Vibrant Backdrop Layer", color = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), theme = th)),
      Widget(id: "glassPos", kind: wkPositioned, posL: 18.0'f32, posT: 16.0'f32, posR: 18.0'f32, visible: true,
        children: @[container(id = "glassCard", bg = Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 195'u8),
          border = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 90'u8), borderWidth = 1.0'f32,
          radius = th.radiusMd, padding = padXY(12.0'f32, 8.0'f32), theme = th,
          child = text(id = "glassFgTxt", text = "Translucent Overlay Surface (Stack + Positioned)", color = Color(r: 248'u8, g: 250'u8, b: 252'u8, a: 255'u8), theme = th))])
    ])
  ])
  let docBlocks = @[
    DocBlock(kind: dbHeading, headingLevel: 2'i32, spans: @[RichSpan(text: "DocumentView Engine", color: th.textMain)]),
    DocBlock(kind: dbParagraph, spans: @[
      RichSpan(text: "Supports rich inline spans, ", color: th.textMain),
      RichSpan(text: "bold highlights", bold: true, color: th.accent),
      RichSpan(text: ", code blocks, tasks, and tables.", color: th.textMain)]),
    DocBlock(kind: dbTaskItem, taskId: "t1", taskChecked: true, spans: @[RichSpan(text: "Vulkan 1.x + OpenGL 3.3 Core unified backend", color: th.textMain)]),
    DocBlock(kind: dbCode, spans: @[RichSpan(text: "SHAPESHIFTER_BACKEND=vulkan ./scripts/showcase.nim", code: true, color: th.accent)]),
    DocBlock(kind: dbTable, rows: @[
      DocTableRow(isHeader: true, cells: @[@[RichSpan(text: "Layer", color: th.textMain)], @[RichSpan(text: "Status", color: th.textMain)]]),
      DocTableRow(cells: @[@[RichSpan(text: "Core + Widgets", color: th.textMain)], @[RichSpan(text: "100% Pure Nim", color: th.success)]])
    ])
  ]
  let docSec = showcaseSection("secDoc", "Structured DocumentView (Rich Flow + Code + Table)", th, @[
    documentView("showcaseDoc", docBlocks, fixedH = 175.0'f32, theme = th)
  ])
  @[s2Sec, pagerSec, docSec]

proc buildShowcaseOverlays*(showDialog, showSheet, showPopup: bool; th: ThemeData;
                            onCloseDlg, onCloseSheet: proc () {.closure.}): seq[Widget] =
  if showDialog:
    result.add(dialog(id = "dlg", theme = th, title = "Audit dialog (ação)",
      child = column(id = "dlgCol", gap = 10.0'f32, children = @[
        text(id = "dlgBody", text = "Modal dialog with scrim, focus trap and Esc/outside-click close.", theme = th),
        button(id = "dlgClose", text = "Close", variant = bvPrimary, theme = th, onPress = onCloseDlg)])))
  if showSheet:
    result.add(bottomSheet(id = "sheet", theme = th,
      child = column(id = "sheetCol", gap = 10.0'f32, children = @[
        text(id = "sheetBody", text = "Bottom sheet with drag handle.", theme = th),
        button(id = "sheetClose", text = "Close sheet", theme = th, onPress = onCloseSheet)])))
  if showPopup:
    result.add(popupMenu(id = "popm", items = @["Open", "Save", "Quit"], theme = th))
