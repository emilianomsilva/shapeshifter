## Phase 11 Zero-SDL2 Native OS Desktop App: AetherVault Media & Accessibility Studio (-nim).
## Layer 4 (app): wires pure-Nim platform_native (X11/GLX + Xdnd + Clipboard, 0% SDL2),
## OS file/folder/save dialogs, D-Bus accessibility announcement bridge (not an
## AT-SPI2 accessible tree), and the unified render_backend selector (OpenGL 3.3
## Core default, opt-in Vulkan via env).

import std/[os, strformat]
import contracts/[events, os_types]
import core/[animator, draw_builder, flex_solver]
import backends/[a11y_linux, os_services, platform_native, render_backend, render_vulkan]
import ./[bootstrap, vault_state]

const
  VaultIr = staticRead("../../build/media_vault_p11.ssir.json")
  LocaleEn = staticRead("../../locales/en-US.json")

proc handleOsDialogAction(app: var VaultApp; plat: NativePlatform; trayTitle: string) =
  let act = app.pendingAction
  app.pendingAction = poaNone
  case act
  of poaNone: discard
  of poaOpenFiles:
    let res = openFileDialog(FileDialogSpec(
      kind: fdOpenMultiple, title: "Open Media Assets",
      filters: @[FileFilterSpec(label: "All Assets", patterns: @["*"])]
    ))
    if res.accepted:
      app.ingestDroppedOrPickedPaths(res.paths, "OPENED")
      discard sendDesktopNotification(trayTitle, fmt"Loaded {res.paths.len} file(s)")
  of poaSelectFolder:
    let res = openFileDialog(FileDialogSpec(kind: fdSelectFolder, title: "Select Watch Folder"))
    if res.accepted and res.paths.len > 0:
      var found: seq[string] = @[]
      try:
        for kind, path in walkDir(res.paths[0]):
          if kind == pcFile and found.len < 200: found.add(path)
      except CatchableError as e:
        app.syncA11yInspector("Folder read failed: " & e.msg)
      if found.len > 0:
        app.ingestDroppedOrPickedPaths(found, "DIR")
      discard sendDesktopNotification(trayTitle, fmt"Indexed {found.len} files from {res.paths[0]}")
  of poaSaveManifest:
    let res = openFileDialog(FileDialogSpec(
      kind: fdSaveFile, title: "Export Vault Manifest", defaultName: "vault_manifest.json"
    ))
    if res.accepted and res.paths.len > 0:
      try:
        writeFile(res.paths[0], app.buildManifestJson())
        discard sendDesktopNotification(trayTitle, fmt"Saved manifest to {res.paths[0]}")
        app.syncA11yInspector("Saved manifest")
      except CatchableError as e:
        app.syncA11yInspector("Save failed: " & e.msg)
  discard plat

proc runVaultApp() =
  let boot = initAppBootstrap()
  let font = boot.font
  let measure = boot.measure
  var app = initVaultApp(VaultIr, LocaleEn)
  app.animator.reducedMotion = boot.appearance.reducedMotion
  registerAppIcons(app.screen)

  let plat = initNativePlatform(
    title = app.screen.title,
    width = int32(app.screen.refW1), height = int32(app.screen.refH1),
    minW = 480'i32, minH = 520'i32, hidden = false
  )
  defer: plat.destroy()

  let a11y = initA11yBridge()
  defer: a11y.destroy()
  let tray = buildVaultTraySpec()

  let renderer = initRenderBackend(plat, font)
  defer: renderer.destroy()
  renderer.registerImages(app.screen.images)
  let vkLabel =
    if renderer.activeKind == gbVulkan:
      let vk = probeVulkanSupport()
      if vk.available: fmt"Vulkan {vk.apiMajor}.{vk.apiMinor}: {vk.primaryGpuName}"
      else: "Vulkan 1.x"
    else: "OpenGL 3.3 Core"
  let a11yLabel = if a11y.atspiAvailable: "A11y Announcement Bridge (DBus)" else: "A11y Tree (Local Only)"
  app.setHardwareBadges(fmt"Display: {plat.backendSummary}", vkLabel, a11yLabel)
  a11y.publishA11ySnapshot(app.latestA11yTree, app.latestAnnouncement)

  let clipboard = makeClipboardOps(plat)
  var keyEv = TextInputEvent()
  var dt = 0.0'f32
  var hadInput = false
  var prevW = 0'i32; var prevH = 0'i32
  var prevA11yId = app.latestA11yTree.focusedId
  var prevAnnouncement = app.latestAnnouncement
  var needsRedraw = true

  while true:
    let sizes = plat.getSizes()
    if sizes.logicalW != prevW or sizes.logicalH != prevH:
      prevW = sizes.logicalW; prevH = sizes.logicalH
      resolveHybridLayout(app.screen, float32(sizes.logicalW), float32(sizes.logicalH))
      app.syncA11yInspector()
      needsRedraw = true

    if needsRedraw:
      buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                         measure, app.cmds, float32(sizes.logicalW), float32(sizes.logicalH))
      renderer.renderFrame(plat, sizes.logicalW, sizes.logicalH, sizes.drawableW, sizes.drawableH,
                           app.screen.backgroundColor, app.cmds)
      needsRedraw = false

    let timeoutMs =
      if hasActiveAnimations(app.animator) or app.input.mouseDown: 8'i32
      elif app.input.focusedId.len > 0: 100'i32
      else: 500'i32
    if not plat.pollEvents(timeoutMs, app.input, keyEv, dt, hadInput):
      break

    let drops = plat.popDroppedFiles()
    if drops.len > 0:
      for d in drops: app.ingestDroppedOrPickedPaths(d.paths, "DROP")
      needsRedraw = true

    let stepped = stepVaultFrame(app, keyEv, clipboard, measure, dt)
    if app.pendingAction != poaNone:
      handleOsDialogAction(app, plat, tray.tooltip)
      needsRedraw = true

    if app.latestA11yTree.focusedId != prevA11yId or app.latestAnnouncement != prevAnnouncement:
      prevA11yId = app.latestA11yTree.focusedId
      prevAnnouncement = app.latestAnnouncement
      a11y.publishA11ySnapshot(app.latestA11yTree, app.latestAnnouncement)

    plat.syncCursor(app.input.hoveredId, app.screen.nodes)
    plat.syncIme(app.input.focusedId, app.screen.nodes)
    if hadInput or stepped:
      needsRedraw = true

when isMainModule:
  runVaultApp()
