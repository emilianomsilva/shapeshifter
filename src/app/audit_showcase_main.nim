## AUDIT widget showcase (2026-12-13): one scrollable inspection page with every
## declarative widget feature — buttons/icons, forms, text, data, chrome, surfaces/pickers, motion + overlays, and layout primitives.
## Layer 4 (app): pure-widget tree over the native GL platform; no baked IR.
import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, scene_types, style,
                  terminal_types, typography_types, widget_types]
import core/[animator, art2d, draw_builder, frame_step, gesture_recognizers, icon_fallback, interaction, mesh3d_forms, overlay, scene3d]
import backends/[font_config, font_stb, platform_native, render_backend, render_gl]
import widgets/widgets
when not defined(shapeshifterTiny):
  import shapeshifter_lucide_icons ## companion package (pkgs/): Lucide fallback vectors (excluded from tiny builds)
import ./[bootstrap, icon_setup, native_popup_host, showcase_3d_ext, showcase_canonical_ext, showcase_frame_ext]
type
  ShowcaseApp = ref object
    screen: ScreenIR
    retained: RetainedStateStore
    input: UiInputState
    events: seq[UiEvent]
    cmds: seq[DrawCmd]
    animator: AnimatorState
    overlays: OverlayState
    router: WidgetEventRouter
    tracker: GestureTracker
    layoutRects: Table[string, Rect]
    docHosts: Table[string, DocViewHost]
    termOps: TerminalPtyOps
    termHosts: Table[string, TerminalHost]
    showTerminal: bool
    currentTree: Widget
    useLight: bool
    prevLight: bool
    counter: int32
    statusText: string
    animOn: bool
    segIdx: int32
    navIdx: int32
    expanded: bool
    showDialog: bool
    showSheet: bool
    showPopup: bool
    snapKind: int32
    animCtrl: AnimationController
    orbitYaw: float32
    anim3d: bool
    waveMesh: BuiltMeshData
    wantMin, wantMaxToggle, wantClose, isMaximized, wantNativePopup: bool
    pageIdx, carIdx: int32
    backendName: string
    fpsSmooth: float32
    nativePop: NativePopup
    popupHost: NativePopupHost
proc themeOf(app: ShowcaseApp): ThemeData = (if app.useLight: defaultLightTheme() else: defaultDarkTheme())
proc section(app: ShowcaseApp; id, title: string; body: seq[Widget]): Widget =
  showcaseSection(id, title, app.themeOf(), body)
include ./audit_showcase_tree_inc
proc stepShowcaseFrame(app: var ShowcaseApp; keyEv: TextInputEvent; clip: ClipboardOps;
                       dt: float32; measure: TextMeasurer; winH: float32): FrameStep =
  app.events.setLen(0)
  let stepped = stepCoreFrameWithOverlays(app.screen, app.overlays, app.animator,
                                          app.input, keyEv, clip, dt, measure, winH, app.events)
  result.structural = stepped.navHandled or stepped.formsChanged or stepped.viewportsChanged or stepped.consumedOverlay
  app.docHosts = stepDocumentWidgets(app.screen.nodes, app.retained, app.input, app.events, measure, keyEv = keyEv)
  app.termHosts = stepTerminalWidgets(app.screen.nodes, app.retained, app.input, [keyEv], app.termOps, clip, dt, measure, app.events)
  if app.showTerminal and app.termHosts.len > 0: result.present = true ## live terminal animates per frame
  applyRetainedWidgetEvents(app.screen.nodes, app.retained, app.events)
  syncRetainedState(app.screen.nodes, app.retained, app.input.hoveredId, dt)
  if hasActiveRetainedAnimations(app.retained):
    ## Retained implicit animations publish their value through a re-emit.
    result.structural = true
  stepAnimations(app.animator, app.screen, app.input, app.overlays.openIds, dt)
  if hasActiveAnimations(app.animator):
    ## Animator transitions are applied at draw time: redraw only.
    result.present = true
  if app.animCtrl.playing:
    ## The AnimatedBuilder reads its controller at reconcile time.
    (discard stepController(app.animCtrl, dt); result.structural = true)
  if app.events.len > 0:
    result.structural = true
  discard dispatchEvents(app.router, app.events)
  discard dispatchGestures(app.currentTree, app.layoutRects, app.tracker, app.input,
                           dt, app.router, app.events)
  if keyEv.keyAction == kaEscape:
    if app.showDialog or app.showSheet or app.showPopup:
      app.showDialog = false; app.showSheet = false; app.showPopup = false
      result.structural = true
  for ev in app.events:
    case ev.kind
    of evClick:
      let tid = ev.targetId
      if tid.startsWith("nav:tab:"):
        try: app.navIdx = int32(parseInt(tid[8 .. ^1]))
        except CatchableError: discard
        result.structural = true
      elif tid.startsWith("seg:opt:"):
        try: app.segIdx = int32(parseInt(tid[8 .. ^1]))
        except CatchableError: discard
        result.structural = true
      elif tid.startsWith("tabs:tab:"):
        try:
          let n = int32(parseInt(tid[9 .. ^1]))
          if "tabs" in app.retained:
            var st = app.retained["tabs"]
            st.tabIndex = n
            app.retained["tabs"] = st
        except CatchableError: discard
        result.structural = true
      elif tid == "btnTerm": app.showTerminal = not app.showTerminal; result.structural = true
      elif tid == "btnInspect":
        let dp = dumpInspector(app.currentTree, app.screen.nodes, app.screen, app.input, app.overlays)
        app.statusText = "Inspector: " & dp.widgetsPath & " + " & dp.nodesPath & " + " & dp.a11yPath; result.structural = true
      elif tid.startsWith("popm:item:"):
        app.statusText = "Popup item: " & tid[10 .. ^1]
        app.showPopup = false
        result.structural = true
    of evOverlayClose:
      if ev.targetId == "dlg": app.showDialog = false elif ev.targetId == "sheet": app.showSheet = false elif ev.targetId == "popm": app.showPopup = false
      result.structural = true
    of evChange, evMouseEnter, evMouseLeave, evFocus, evBlur, evSubmit, evListSelect,
       evOverlayOpen, evLinkClick, evTap, evDoubleTap, evLongPress,
       evPanStart, evPanUpdate, evPanEnd, evScaleUpdate, evPointerMove, evPointerCancel:
      discard
  if requiresRebuild(app.events): result.structural = true
proc runShowcaseApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let fs = queryFontRenderSettings()
  let sr = font.stemDarkeningReport()
  echo "[font] hinting=", fs.hinting, " rgba=", fs.rgba, " gamma=", fs.gamma,
       " filter=", fs.lcdFilter, " source=", fs.source, " lcd=", font.lcdMode, " hb=", font.hbOn,
       " | stem verified=", sr.verified, " delta=", sr.delta, " hintLoad=", sr.hintLoad
  let measure = boot.measure
  let metrics = boot.metrics
  let startLight = not boot.appearance.darkMode
  var app = ShowcaseApp(
    screen: ScreenIR(schemaVersion: "1.0.0", screenId: "auditShowcase",
                     title: "Shapeshifter AUDIT Widget Showcase",
                     refW1: 1100.0'f32, refH1: 760.0'f32,
                     backgroundColor: (if startLight: defaultLightTheme().bgApp else: defaultDarkTheme().bgApp),
                     nodes: @[]),
    useLight: startLight, prevLight: startLight,
    retained: initRetainedStore(), input: UiInputState(caretVisible: true),
    events: newSeqOfCap[UiEvent](32), cmds: newSeqOfCap[DrawCmd](512),
    router: initWidgetEventRouter(), tracker: initGestureTracker(),
    layoutRects: initTable[string, Rect](), docHosts: initTable[string, DocViewHost](), statusText: "Ready — scroll, type, Tab through controls, try the overlays",
    animCtrl: initAnimationController(2.4'f32), anim3d: true, waveMesh: buildWaveTerrainMesh(18'i32, 0.25'f32))
  app.animator.reducedMotion = boot.appearance.reducedMotion
  registerAppIcons(app.screen)
  for asset in generateBuiltInPixelAndAnimeAssets(3'i32): app.screen.images.add(asset) ## wkImage demo assets
  let plat = initNativePlatform(title = app.screen.title, width = 1100'i32, height = 760'i32,
                                minW = 800'i32, minH = 560'i32, hidden = false)
  echo "[platform] ", plat.backendSummary, " caps=", plat.capabilities()
  defer: plat.destroy()
  let clip = plat.makeClipboardOps(); app.termOps = makeTerminalOps() ## ADR-019 embedded terminal PTY service
  when not defined(shapeshifterTiny): initLucideIcons() ## Lucide vectors replace geometric fallbacks (full builds)
  let rb = initRenderBackend(plat, font)
  app.backendName = if rb.activeKind == gbVulkan: "Vulkan 1.x" else: "OpenGL 3.3 Core"
  app.fpsSmooth = 60.0'f32
  echo "[gpu] active backend=", app.backendName
  defer: rb.destroy(); closePopup(app.nativePop); closeNativePopupHost(app.popupHost)
  rb.registerImages(app.screen.images)
  var keyEv = TextInputEvent()
  var dt = 0.016'f32
  var hadInput = false
  var prevW = 0'i32; var prevH = 0'i32
  var needsRebuild = true
  var needsPresent = true
  var nodes: seq[InteractiveNode] = @[]
  var scratch: seq[UiEvent] = @[]
  startController(app.animCtrl, 2'i32) ## AnimatedBuilder demo plays one cycle
  while true:
    let sz = plat.getSizes()
    let resized = sz.logicalW != prevW or sz.logicalH != prevH
    if resized: prevW = sz.logicalW; prevH = sz.logicalH; needsRebuild = true
    var th = app.themeOf(); applyOsAppearance(th, app.animator, boot.appearance)
    if needsRebuild:
      app.currentTree = app.buildTree()
      rebuildWidgetClosures(app.currentTree, app.router)
      scratch.setLen(0)
      app.layoutRects.clear()
      reconcileAndLayout(app.currentTree, float32(sz.logicalW), float32(sz.logicalH),
                         app.retained, nodes, app.input, scratch, measure,
                         theme = th, layoutRects = addr app.layoutRects, metrics = metrics)
      app.screen.nodes = nodes
      app.docHosts = collectDocumentHosts(app.screen.nodes, app.retained, measure, ldLtr)
      app.screen.backgroundColor = th.bgApp
      app.screen.refW1 = float32(sz.logicalW); app.screen.refH1 = float32(sz.logicalH)
      app.overlays = initOverlays(app.screen)
      if app.animator.tracks.len == 0 or app.prevLight != app.useLight:
        (app.animator = initAnimator(app.screen, app.overlays.openIds); app.animator.reducedMotion = boot.appearance.reducedMotion; app.prevLight = app.useLight)
      needsRebuild = false
      needsPresent = true
    if needsPresent:
      refreshAnimatedScenes(app.screen, app.orbitYaw, app.waveMesh, th, app.useLight)
      buildFrameDrawCmds(app.screen, app.input, initTable[string, seq[string]](),
                         app.animator, app.overlays, measure, app.cmds,
                         float32(sz.logicalW), float32(sz.logicalH), docHosts = app.docHosts, termHosts = app.termHosts)
      var sc3d: seq[tuple[frame: Scene3DFrame, clipRect: Rect]] = @[]
      for vp in collectScene3DViewports(app.screen.nodes):
        let clipR = if "pageScrollF" in app.layoutRects: intersectRect(vp.rect, app.layoutRects["pageScrollF"]) else: vp.rect
        if clipR.w > 2.0'f32 and clipR.h > 2.0'f32: sc3d.add((frame: vp.frame, clipRect: clipR))
      rb.renderFrame(plat, sz.logicalW, sz.logicalH, sz.drawableW, sz.drawableH, th.bgApp, app.cmds, sc3d)
      needsPresent = false
    let timeoutMs = if app.anim3d or hasActiveAnimations(app.animator) or app.animCtrl.playing or app.input.focusedId.len > 0 or (app.showTerminal and app.termHosts.len > 0): 16'i32 else: 100'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break
    if dt > 0.0001'f32 and dt < 0.5'f32:
      app.fpsSmooth = app.fpsSmooth * 0.9'f32 + (1.0'f32 / dt) * 0.1'f32
    if app.anim3d and not boot.appearance.reducedMotion: (app.orbitYaw += dt * 0.9'f32; needsPresent = true)
    let step = stepShowcaseFrame(app, keyEv, clip, dt, measure, float32(sz.logicalH))
    ## Motion alone only changes hover/cursor (draw-time): rebuild for
    ## presses, drags, wheel or keyboard; expose/configure just present.
    if step.structural or pointerBusy(app.input, keyEv): needsRebuild = true
    if hadInput or step.present or hasIndeterminateProgress(app.screen.nodes): needsPresent = true
    let drops = plat.popDroppedFiles()
    if drops.len > 0: (app.statusText = "Dropped: " & drops[0].paths.join(", "); needsRebuild = true)
    stepShowcaseNativePopup(plat, app.nativePop, app.wantNativePopup, app.layoutRects.getOrDefault("btnNativePopup"), rb, measure, app.themeOf())
    syncWidgetNativePopups(app.popupHost, plat, app.screen.nodes, app.overlays, rb, measure, app.themeOf())
    if app.wantMin: (app.wantMin = false; plat.minimizeWindow())
    if app.wantMaxToggle: (app.wantMaxToggle = false; app.isMaximized = not app.isMaximized; plat.setWindowMaximized(app.isMaximized))
    if app.wantClose: break
    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)
when isMainModule:
  runShowcaseApp()
