## Complex animated 3D scene builder for audit_showcase_main.nim (Layer 4).
## Combines procedural wave terrain, metallic torus + orbiting icosphere,
## counter-rotating helix, and cylinder/cone beacons with directional shadows.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, scene_types, style, typography_types]
import core/[animator, draw_builder, icon_vec_a, mesh3d_forms, overlay]
import backends/[platform_native, render_gl]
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
                             specularStrength: 0.78'f32, shininess: 64.0'f32,
                             metallic: 0.65'f32, roughness: 0.22'f32),
        children: @[
          Mesh3DNode(
            id: "icoSat", visible: true, geometry: g3Icosphere,
            px: 1.15'f32, py: sin(orbitYaw * 2.0'f32) * 0.25'f32,
            rx: -orbitYaw * 1.4'f32, ry: orbitYaw * 1.8'f32,
            sx: 0.42'f32, sy: 0.42'f32, sz: 0.42'f32,
            material: Material3D(baseColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
                                 specularColor: white, ambientStrength: 0.25'f32,
                                 diffuseStrength: 0.85'f32, specularStrength: 0.65'f32,
                                 shininess: 48.0'f32, metallic: 0.45'f32, roughness: 0.3'f32)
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
                              anchorRect: Rect; ren: GlRenderer; measure: TextMeasurer;
                              th: ThemeData) =
  ## Opens, renders, and closes the native OS popup surface inside the showcase app.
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
    ren.renderFrame(ps.logicalW, ps.logicalH, ps.drawableW, ps.drawableH, th.bgElevated, cmds)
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
