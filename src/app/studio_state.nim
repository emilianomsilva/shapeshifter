## Headless controller for Shapeshifter Studio Showcase (Formatted Table, Form Widgets, 2D PixiJS & 3D Three.js).
## Layer 4 (app): pure deterministic state machine + headless Scene2D / Scene3D compilation.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, reactive_types, scene_types]
import core/[animator, draw_builder, flex_solver, interaction, ir_loader, overlay, reactive,
             scene2d, scene3d, widgets_forms, widgets_table]
when not defined(release) or defined(shapeshifterInspector):
  import core/inspector

type
  StudioApp* = object
    screen*: ScreenIR
    store*: ReactiveStore
    input*: UiInputState
    inspector*: InspectorMetrics
    scene2d*: Scene2D
    scene3d*: Scene3D
    particles*: seq[Sprite2DNode]
    listRows*: Table[string, seq[string]]
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    overlayCmds*: seq[DrawCmd]
    animator*: AnimatorState
    overlays*: OverlayState
    bindGeneration*: uint32
    autoOrbit*, wireframe*, useSphere*, orbitingDrag*: bool
    orbitYaw*, orbitPitch*, orbitDist*, lightPct*: float32
    presetIdx*: int32
    lastDragX*, lastDragY*: float32

proc viewportRect*(app: StudioApp): Rect =
  let idx = findNodeIndex(app.screen.nodes, "viewport3D")
  if idx >= 0: app.screen.nodes[idx].rect else: Rect(x: 318.0'f32, y: 74.0'f32, w: 800.0'f32, h: 316.0'f32)

proc syncSceneConfig*(app: var StudioApp) =
  const
    HeroCols = [
      Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8),
      Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
      Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8)
    ]
    AccentCols = [
      Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8),
      Color(r: 239'u8, g: 68'u8, b: 68'u8, a: 255'u8),
      Color(r: 167'u8, g: 139'u8, b: 250'u8, a: 255'u8)
    ]
  let pi = clamp(int(app.presetIdx), 0, 2)
  let heroGeo =
    if app.useSphere:
      if pi == 1: g3Torus elif pi == 2: g3Helix else: g3Sphere
    else:
      if pi == 1: g3Cylinder elif pi == 2: g3Cone else: g3Box
  setOrbitCamera(app.scene3d.camera, app.orbitYaw, app.orbitPitch, app.orbitDist)
  app.scene3d.dirLight = Light3D(
    dx: -0.45'f32, dy: -0.82'f32, dz: -0.38'f32,
    color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
    intensity: clamp(app.lightPct / 100.0'f32, 0.1'f32, 2.0'f32)
  )
  app.scene3d.meshes = @[
    Mesh3DNode(
      id: "ground", visible: true, geometry: g3Plane, py: -0.95'f32, sx: 4.5'f32, sy: 1.0'f32, sz: 4.5'f32, receiveShadow: true, # Phase 20.3
      material: Material3D(
        baseColor: Color(r: 24'u8, g: 34'u8, b: 56'u8, a: 255'u8),
        specularColor: Color(r: 90'u8, g: 110'u8, b: 140'u8, a: 255'u8),
        ambientStrength: 0.30'f32, diffuseStrength: 0.65'f32, specularStrength: 0.25'f32, shininess: 16.0'f32,
        wireframe: true
      )
    ),
    Mesh3DNode(
      id: "hero3d", visible: true, geometry: heroGeo, py: 0.1'f32, rx: 0.25'f32, ry: app.orbitYaw * 0.6'f32, castShadow: true, receiveShadow: true,
      sx: 1.25'f32, sy: 1.25'f32, sz: 1.25'f32,
      material: Material3D(
        baseColor: HeroCols[pi], specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
        ambientStrength: 0.24'f32, diffuseStrength: 0.80'f32, specularStrength: 0.55'f32, shininess: 36.0'f32,
        wireframe: app.wireframe
      ),
      children: @[
        Mesh3DNode(
          id: "satellite3d", visible: true, geometry: g3Icosphere, px: 1.55'f32, py: 0.35'f32, castShadow: true,
          sx: 0.55'f32, sy: 0.55'f32, sz: 0.55'f32,
          material: Material3D(
            baseColor: AccentCols[pi], specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
            ambientStrength: 0.24'f32, diffuseStrength: 0.80'f32, specularStrength: 0.65'f32, shininess: 48.0'f32,
            wireframe: app.wireframe
          )
        )
      ]
    )
  ]
  let vr = app.viewportRect()
  app.scene2d = Scene2D(
    width: vr.w, height: vr.h, clearColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
    cameraX: 0.0'f32, cameraY: 0.0'f32, cameraZoom: 1.0'f32,
    root: Sprite2DNode(
      id: "hudStage", kind: s2Container, visible: true, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
      children: @[
        Sprite2DNode(
          id: "reticleOrb", kind: s2Rect, visible: true,
          x: -vr.w * 0.42'f32, y: -vr.h * 0.36'f32,
          scaleX: 1.0'f32, scaleY: 1.0'f32, rotationRad: app.orbitYaw,
          anchorX: 0.5'f32, anchorY: 0.5'f32, width: 28.0'f32, height: 28.0'f32, alpha: 0.85'f32,
          color: HeroCols[pi], strokeColor: AccentCols[pi], strokeWidth: 2.0'f32, zIndex: 1'i32
        )
      ] & app.particles
    )
  )
  app.store.setReactiveText("slider.caption", "Light: " & $int(round(app.lightPct)) & "% | Drag 3D View")
  app.store.setReactiveText("studio.stats", "3D Mesh=" & (if app.useSphere: "Sphere" else: "Cube") &
    " | Wire=" & (if app.wireframe: "ON" else: "OFF") & " | Yaw=" & $int(round(app.orbitYaw * 57.3'f32)) & "deg")
  discard syncBindings(app.screen, app.store, app.bindGeneration)

proc spawnBurstParticles*(app: var StudioApp; localX, localY: float32) =
  for k in 0 ..< 6:
    let ang = float32(k) * (PI.float32 / 3.0'f32)
    app.particles.add(Sprite2DNode(
      id: "pt_" & $app.particles.len, kind: s2Circle, visible: true,
      x: localX, y: localY, scaleX: 1.0'f32, scaleY: 1.0'f32,
      anchorX: 0.5'f32, anchorY: 0.5'f32, width: 10.0'f32, height: 10.0'f32, alpha: 1.0'f32,
      vx: cos(ang) * 90.0'f32, vy: sin(ang) * 90.0'f32 - 30.0'f32, life: 0.9'f32,
      color: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8), zIndex: 5'i32
    ))

proc initStudioApp*(irJson: string): StudioApp =
  let scr = parseScreenIr(irJson)
  result = StudioApp(
    screen: scr,
    store: initReactiveStore(),
    listRows: initTable[string, seq[string]](),
    inspector: InspectorMetrics(
      nodeCount: int32(scr.nodes.len), windowW: scr.refW1, windowH: scr.refH1,
      activeWindowCount: 1'i32, fpsEstimate: 120'i32, enabled: false
    ),
    scene3d: Scene3D(
      clearColor: Color(r: 8'u8, g: 13'u8, b: 24'u8, a: 255'u8),
      camera: Camera3D(fovDeg: 48.0'f32, nearClip: 0.1'f32, farClip: 100.0'f32)
    ),
    autoOrbit: true, wireframe: false, useSphere: false,
    orbitYaw: 0.55'f32, orbitPitch: 0.42'f32, orbitDist: 4.2'f32, lightPct: 100.0'f32
  )
  resolveHybridLayout(result.screen, scr.refW1, scr.refH1)
  result.overlays = initOverlays(result.screen)
  result.animator = initAnimator(result.screen, result.overlays.openIds)
  result.syncSceneConfig()

proc layoutStudio*(app: var StudioApp; winW, winH: float32) =
  resolveHybridLayout(app.screen, max(320.0'f32, winW), max(240.0'f32, winH))
  app.inspector.windowW = winW; app.inspector.windowH = winH
  app.syncSceneConfig()

proc stepStudioFrame*(app: var StudioApp; keyEv: TextInputEvent; dt: float32): bool =
  app.events.setLen(0)
  let prevHov = app.input.hoveredId
  let prevParticles = app.particles.len
  let popupHit = routeFormPopupPreHit(app.screen.nodes, app.input, app.events, app.inspector.windowH)
  var handledForm = popupHit
  if not popupHit:
    updateInteraction(app.screen.nodes, app.input, app.events)
    if updateFormWidgets(app.screen.nodes, app.input, keyEv, app.events, app.inspector.windowH):
      handledForm = true

  let tblIdx = findNodeIndex(app.screen.nodes, "sceneMetricsTable")
  if tblIdx >= 0 and not popupHit:
    let prevRow = app.screen.nodes[tblIdx].tableState.hoveredRow
    let prevSort = app.screen.nodes[tblIdx].tableState.sortCol
    let prevDesc = app.screen.nodes[tblIdx].tableState.sortDescending
    updateTable(app.screen.nodes[tblIdx], app.input, app.events)
    if app.screen.nodes[tblIdx].tableState.hoveredRow != prevRow or
       app.screen.nodes[tblIdx].tableState.sortCol != prevSort or
       app.screen.nodes[tblIdx].tableState.sortDescending != prevDesc:
      result = true

  let vr = app.viewportRect()
  let inVp = rectContains(vr, app.input.mouseX, app.input.mouseY)
  if app.input.mouseJustPressed and inVp and not handledForm:
    app.orbitingDrag = true
    app.lastDragX = app.input.mouseX; app.lastDragY = app.input.mouseY
    app.spawnBurstParticles(app.input.mouseX - (vr.x + vr.w * 0.5'f32), app.input.mouseY - (vr.y + vr.h * 0.5'f32))
    result = true
  elif app.orbitingDrag:
    if app.input.mouseDown:
      app.orbitYaw += (app.input.mouseX - app.lastDragX) * 0.01'f32
      app.orbitPitch = clamp(app.orbitPitch + (app.input.mouseY - app.lastDragY) * 0.01'f32, -1.35'f32, 1.35'f32)
      app.lastDragX = app.input.mouseX; app.lastDragY = app.input.mouseY
      result = true
    else:
      app.orbitingDrag = false

  if app.autoOrbit and not app.orbitingDrag:
    app.orbitYaw += dt * (app.lightPct / 100.0'f32) * 0.9'f32
    result = true
  if app.particles.len > 0:
    stepParticles2D(app.particles, dt)
    result = true

  for ev in app.events:
    case ev.kind
    of evClick:
      if ev.targetId == "btnStudioInspect":
        when not defined(release) or defined(shapeshifterInspector):
          app.inspector.enabled = not app.inspector.enabled
        result = true
    of evChange:
      if ev.targetId == "chkAutoOrbit": app.autoOrbit = ev.rowIndex != 0'i32
      elif ev.targetId == "chkWireframe": app.wireframe = ev.rowIndex != 0'i32
      elif ev.targetId == "radBoxMesh": app.useSphere = false
      elif ev.targetId == "radSphereMesh": app.useSphere = true
      elif ev.targetId == "selRenderPreset": app.presetIdx = ev.rowIndex
      elif ev.targetId == "sldOrbitSpeed":
        let sIdx = findNodeIndex(app.screen.nodes, "sldOrbitSpeed")
        if sIdx >= 0: app.lightPct = app.screen.nodes[sIdx].form.sliderValue
      result = true
    of evSubmit, evMouseEnter, evMouseLeave, evFocus, evBlur,
       evListSelect, evOverlayOpen, evOverlayClose, evLinkClick, evTap, evDoubleTap, evLongPress, evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard

  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if hasActiveAnimations(app.animator): result = true
  app.inspector.hoveredId = app.input.hoveredId
  app.inspector.focusedId = app.input.focusedId
  if result or app.particles.len != prevParticles or app.input.hoveredId != prevHov:
    app.syncSceneConfig()
    result = true

proc buildStudioDrawPasses*(app: var StudioApp; measure: TextMeasurer) =
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, app.cmds, app.inspector.windowW, app.inspector.windowH)
  app.overlayCmds.setLen(0)
  compileScene2DToDrawCmds(app.scene2d, app.viewportRect(), app.overlayCmds)
  app.inspector.drawCmdCount = int32(app.cmds.len + app.overlayCmds.len)
  when not defined(release) or defined(shapeshifterInspector):
    emitInspectorOverlay(app.screen, app.inspector, app.overlayCmds)

proc compileStudio3DFrame*(app: StudioApp): Scene3DFrame =
  let vp = app.viewportRect()
  compileScene3DFrame(app.scene3d, max(0.1'f32, vp.w / max(1.0'f32, vp.h)))
