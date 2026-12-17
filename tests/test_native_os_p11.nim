## Phase 11 Advanced Native OS & Accessibility Unit + Stress Tests:
## Scrollbar thumb drag & track click, parent visibility culling, flexbox resize,
## Xdnd URI drop list, Vulkan/Wayland/AT-SPI2 probes, A11y Tab cycle, AetherVault CPU render.

import std/[json, os, posix, strutils, times]
import contracts/[animation_types, draw_cmd, events, geometry, layout_types, nodes, os_types, style]
import core/[a11y_tree, draw_builder, flex_solver, interaction, overlay, terminal_parser, virtual_list]
import backends/[a11y_atspi, a11y_linux, a11y_uia, cocoa_abi, font_stb, os_services, platform_cocoa,
                 platform_common, platform_native, platform_wayland, wayland_probe,
                 platform_win32, render_software, render_vulkan, wayland_abi,
                 wayland_clipboard, wayland_descriptors, wayland_input, win32_abi]
import app/vault_state
import ./mocks/mock_backends
import ./native_os_p11_wayland_cases
import ./native_os_p11_media_a11y_cases

const
  VaultIr = staticRead("./fixtures/media_vault_p11.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")

proc clickVaultNode(app: var VaultApp; id: string) =
  let idx = findNodeIndex(app.screen.nodes, id)
  doAssert idx >= 0, "Missing vault node: " & id
  let r = app.screen.nodes[idx].rect
  app.input.mouseX = r.x + r.w * 0.5'f32
  app.input.mouseY = r.y + r.h * 0.5'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true; app.input.mouseJustReleased = false
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, makeMockTextMeasurer(), 0.016'f32)
  app.input.mouseJustPressed = false; app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, makeMockTextMeasurer(), 0.016'f32)
  app.input.mouseJustReleased = false

proc testOsProbesAndDrops() =
  let paths = parseUriDropList("# comment\nfile:///home/user/My%20Docs/a%C3%A7%C3%A3o_%E2%82%AC100.png\nfile://localhost/tmp/render_01.exr\n")
  doAssert paths.len == 2
  doAssert paths[0] == "/home/user/My Docs/ação_€100.png"
  doAssert paths[1] == "/tmp/render_01.exr"

  let vk = probeVulkanSupport()
  if vk.available:
    doAssert vk.deviceCount >= 1'i32 and vk.primaryGpuName.len > 0
  else:
    echo "  SKIP vulkan asserts (no Vulkan ICD on this host)"
  let wl = probeWaylandSupport()
  discard wl.available
  # Phase 19.1: clipboard mime preference + cursor-shape enum pins (header-verified).
  doAssert pickWlClipboardMime(@["STRING", "text/plain", "text/plain;charset=utf-8"]) == "text/plain;charset=utf-8"
  doAssert pickWlClipboardMime(@["STRING", "text/plain"]) == "text/plain"
  doAssert pickWlClipboardMime(@["image/png"]) == ""
  doAssert WpCursorShapeDefault == 1'u32 and WpCursorShapePointer == 4'u32 and WpCursorShapeText == 9'u32
  doAssert sizeof(WlDataSourceListener) == 48 # C header: target,send,cancelled,dnd_drop,dnd_finished,action
  if wl.available:
    try:
      let wp = initWaylandPlatform("shapeshifter-clip-test", 320, 240, 100, 100, hidden = true)
      let ops = makeWaylandClipboardOps(wp)
      ops.setText("ação €100")
      var inp = UiInputState()
      var kev = TextInputEvent()
      var dtv = 0.0'f32
      var had = false
      for i in 0 ..< 10:
        discard wp.pollEvents(50, inp, kev, dtv, had)
        sleep(10)
      doAssert ops.getText() == "ação €100"
      wp.destroy()
    except CatchableError:
      echo "  SKIP wayland clipboard live round-trip (no compositor on this host)" # pins above still cover the logic
  doAssert describeWin32Backend().len > 0
  doAssert describeCocoaBackend().len > 0

  let tray = buildVaultTraySpec()
  doAssert tray.menu.items.len >= 4

  let bridge = initA11yBridge()
  defer: bridge.destroy()
  doAssert A11yBridgeKind == "d-bus-announcement-signal"
  bridge.publishA11ySnapshot(A11yTree(rootTitle: "Test", focusedId: "b1", nodes: @[]), "Hello")
  doAssert bridge.lastAnnouncement == "Hello"
  doAssert bridge.publishedNodeCount == 0

proc testVaultFlowScrollbarDragAndA11y() =
  let measure = makeMockTextMeasurer()
  var app = initVaultApp(VaultIr, LocaleEn)
  doAssert app.allAssets.len == 1500

  # 1. Tab keyboard navigation cycles accessible controls & updates live A11y inspector
  discard stepVaultFrame(app, TextInputEvent(keyAction: kaTab), makeMockClipboard().ops, measure, 0.016'f32)
  doAssert app.input.focusedId == "btnMenuOpenFiles"
  doAssert "Open Media Files" in app.latestAnnouncement
  clickVaultNode(app, "btnCycleFocusA11y")
  doAssert app.input.focusedId != "btnMenuOpenFiles"

  # 2. Scrollbar thumb drag + track jump on assetViewport
  let vpIdx = findNodeIndex(app.screen.nodes, "assetViewport")
  doAssert vpIdx >= 0
  let r = app.screen.nodes[vpIdx].rect
  app.input.mouseX = r.x + r.w - 6.0'f32
  app.input.mouseY = r.y + 12.0'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  doAssert app.screen.nodes[vpIdx].list.draggingScrollbar
  # Drag thumb even with slight horizontal pointer slip outside right border
  app.input.mouseJustPressed = false; app.input.mouseX = r.x + r.w - 40.0'f32; app.input.mouseY = r.y + r.h - 20.0'f32
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  doAssert app.screen.nodes[vpIdx].list.scrollY > 30000.0'f32
  app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  doAssert not app.screen.nodes[vpIdx].list.draggingScrollbar

  # 3. OS Drag-and-Drop ingestion prepends files cleanly & builds manifest JSON
  app.ingestDroppedOrPickedPaths(@["/tmp/test_a11y_shot.png", "/tmp/coração_mix.wav"], "DROP")
  doAssert app.droppedCount == 2 and app.allAssets.len == 1502
  let manJson = parseJson(app.buildManifestJson())
  doAssert manJson["totalAssets"].getInt() == 1502

  # 4. Mobile resize (< 820px) hides a11yInspectorPanel AND culls all its descendants from DrawCmds!
  resolveHybridLayout(app.screen, 720.0'f32, 700.0'f32)
  var cmdsMobile: seq[DrawCmd] = @[]
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, cmdsMobile, 720.0'f32, 700.0'f32)
  for c in cmdsMobile:
    case c.kind
    of cmdText:
      doAssert "AT-SPI2 Accessibility Live" notin c.text, "Hidden parent leaked descendant text DrawCmd!"
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard

  # 5. Desktop restore + CPU framebuffer render with SVG drop icon + gradient + bold text
  resolveHybridLayout(app.screen, 1140.0'f32, 740.0'f32)
  var cmdsDesk: seq[DrawCmd] = @[]
  buildFrameDrawCmds(app.screen, app.input, app.listRows, app.animator, app.overlays,
                     measure, cmdsDesk, 1140.0'f32, 740.0'f32)
  let cpuFont = initFontEngine(EmbeddedFont)
  let surf = renderToRgba(1140'i32, 740'i32, app.screen.backgroundColor, cmdsDesk, cpuFont, app.screen.images)
  var nonBg = 0
  for i in countup(0, surf.rgba.len - 4, 16):
    if surf.rgba[i] != app.screen.backgroundColor.r or
       surf.rgba[i + 1] != app.screen.backgroundColor.g or
       surf.rgba[i + 2] != app.screen.backgroundColor.b:
      inc nonBg
  doAssert nonBg > 1200

proc testAuditHardeningRegressions() =
  # 1. OS escaping helpers
  doAssert escapeAppleScriptStr("""A "quoted" \path""") == """A \"quoted\" \\path"""
  doAssert encodePowerShellUtf16B64("AB") == "QQBCAA=="
  doAssert escapePsSingleQuoted("a'b") == "a''b"

  # 2. Modal focus trap in focusNextA11yNode + Enter/Space button activation & Up/Down list nav
  var scr = ScreenIR(refW1: 800.0'f32, refH1: 600.0'f32, refW2: 800.0'f32, refH2: 600.0'f32,
                     minWindowW: 200.0'f32, minWindowH: 200.0'f32)
  scr.nodes = @[
    InteractiveNode(id: "bgBtn", kind: nkButton, visible: true, baseVisible: true,
                    rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 80.0'f32, h: 30.0'f32)),
    InteractiveNode(id: "dlg", kind: nkPanel, visible: true, baseVisible: true,
                    overlay: OverlaySpec(kind: okModal, trapFocus: true),
                    rect: Rect(x: 50.0'f32, y: 50.0'f32, w: 300.0'f32, h: 200.0'f32)),
    InteractiveNode(id: "dlgOk", kind: nkButton, parentId: "dlg", visible: true, baseVisible: true,
                    rect: Rect(x: 70.0'f32, y: 80.0'f32, w: 90.0'f32, h: 30.0'f32))
  ]
  var ov = initOverlays(scr)
  var inp = UiInputState()
  var evs: seq[UiEvent] = @[]
  openOverlay(ov, scr.nodes, "dlg", inp, evs)
  doAssert focusNextA11yNode(scr, inp, ov, false, evs) == "dlgOk"
  doAssert focusNextA11yNode(scr, inp, ov, false, evs) == "dlgOk" # trapped inside modal!
  doAssert handleA11yKeyActivation(scr, ov, inp, TextInputEvent(keyAction: kaEnter), evs)
  doAssert evs[^1].kind == evClick and evs[^1].targetId == "dlgOk"

  # 3. Stationary scrollbar drag must NOT dirty-redraw & track<=thumb travel guards against 0-div jump
  let measure = makeMockTextMeasurer()
  var app = initVaultApp(VaultIr, LocaleEn)
  let vpIdx = findNodeIndex(app.screen.nodes, "assetViewport")
  let vr = app.screen.nodes[vpIdx].rect
  app.input.mouseX = vr.x + vr.w - 6.0'f32; app.input.mouseY = vr.y + 12.0'f32
  app.input.mouseJustPressed = true; app.input.mouseDown = true
  doAssert stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  app.input.mouseJustPressed = false
  # Stationary frame with unchanged mouseY -> must not force continuous redraw!
  doAssert not stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  app.input.mouseDown = false; app.input.mouseJustReleased = true
  discard stepVaultFrame(app, TextInputEvent(), makeMockClipboard().ops, measure, 0.016'f32)
  app.input.mouseJustReleased = false
  # Focused list keyboard Down selects next row
  app.input.focusedId = "assetViewport"
  doAssert stepVaultFrame(app, TextInputEvent(keyAction: kaDown), makeMockClipboard().ops, measure, 0.016'f32)

  # Tight viewport where trackH == thumbH must keep scrollY == 0 without jump
  var tightList = InteractiveNode(
    id: "tight", kind: nkViewport, visible: true, baseVisible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 120.0'f32, h: 30.0'f32),
    viewport: ViewportSpec(rowHeight: 20.0'f32),
    list: VirtualListState(itemCount: 2'i32)
  )
  var listEvs: seq[UiEvent] = @[]
  var dragSt = UiInputState(hoveredId: "tight", mouseX: 115.0'f32, mouseY: 10.0'f32,
                            mouseDown: true, mouseJustPressed: true)
  updateVirtualList(tightList, dragSt, listEvs)
  dragSt.mouseJustPressed = false; dragSt.mouseY = 25.0'f32
  updateVirtualList(tightList, dragSt, listEvs)
  doAssert tightList.list.scrollY == 0.0'f32

  # 4. Breakpoint visible:true revert + cyclic flex parentId safety
  var bpScr = ScreenIR(
    refW1: 900.0'f32, refH1: 600.0'f32, refW2: 1200.0'f32, refH2: 800.0'f32,
    minWindowW: 200.0'f32, minWindowH: 200.0'f32,
    nodes: @[
      InteractiveNode(id: "c", kind: nkPanel, parentId: "c", visible: false, baseVisible: false,
                      layout: ContainerLayout(mode: lmFlex), baseLayout: ContainerLayout(mode: lmFlex),
                      breakpoints: @[BreakpointOverride(maxWidth: 700.0'f32, hasVisible: true, visible: true)])
    ]
  )
  resolveHybridLayout(bpScr, 650.0'f32, 600.0'f32)
  doAssert bpScr.nodes[0].visible == true
  resolveHybridLayout(bpScr, 900.0'f32, 600.0'f32)
  doAssert bpScr.nodes[0].visible == false

proc testNativeAbisAndHelpers() =
  let utf16 = utf8ToUtf16Le("🚀 ação €100 日本語")
  doAssert utf16[^1] == 0'u16
  doAssert utf16LeToUtf8(utf16) == "🚀 ação €100 日本語"
  # BE-01: window title/class conversion must decode UTF-8 runes, not ASCII bytes.
  doAssert utf8ToUtf16Le("") == @[0'u16]
  doAssert utf8ToUtf16Le("café") == @[0x63'u16, 0x61'u16, 0x66'u16, 0xE9'u16, 0'u16]
  doAssert utf8ToUtf16Le("€100")[0] == 0x20AC'u16
  when defined(windows):
    doAssert PfdTypeRgba == 0'u8
  doAssert winSignedWord(0xFFFF'u64) == -1'i32
  doAssert winSignedWord(0x7FFF'u64) == 32767'i32
  doAssert winSignedWord(0x8000'u64) == -32768'i32
  ## Windows command-line quoting + default shell resolution (ConPTY argv).
  doAssert quoteWin32Arg("") == "\"\""
  doAssert quoteWin32Arg("cmd.exe") == "cmd.exe"
  doAssert quoteWin32Arg("/c") == "/c"
  doAssert quoteWin32Arg("C:\\Program Files\\Shapeshifter\\app.exe") ==
    "\"C:\\Program Files\\Shapeshifter\\app.exe\""
  doAssert quoteWin32Arg("say \"hi\"") == "\"say \\\"hi\\\"\""
  doAssert quoteWin32Arg("a\\\"b") == "\"a\\\\\\\"b\""
  doAssert quoteWin32Arg("C:\\dir with space\\") == "\"C:\\dir with space\\\\\""
  doAssert quoteWin32Arg("trail\\") == "trail\\"
  doAssert buildWin32CommandLine(@["C:\\Program Files\\cmd.exe", "/c", "echo aç"]) ==
    "\"C:\\Program Files\\cmd.exe\" /c \"echo aç\""
  doAssert resolveWin32Argv(@[], "") == @["cmd.exe"]
  doAssert resolveWin32Argv(@[], "C:\\Windows\\system32\\cmd.exe") ==
    @["C:\\Windows\\system32\\cmd.exe"]
  doAssert resolveWin32Argv(@[], "\"C:\\Windows\\cmd.exe\"") == @["C:\\Windows\\cmd.exe"]
  doAssert resolveWin32Argv(@["pwsh.exe", "-NoLogo"], "cmd.exe") == @["pwsh.exe", "-NoLogo"]
  ## WM_CHAR UTF-16 streaming: surrogate pairs, lone/stray surrogates,
  ## and control filtering (no silently dropped following character).
  var high: uint16 = 0'u16
  var text = ""
  doAssert not feedWin32CharUnit(high, 0xD83D'u16, text) and high == 0xD83D'u16
  doAssert feedWin32CharUnit(high, 0xDE80'u16, text)
  doAssert text == "🚀" and high == 0'u16
  doAssert not feedWin32CharUnit(high, 0xD83D'u16, text)
  doAssert feedWin32CharUnit(high, 0x41'u16, text)
  doAssert text == "�A" and high == 0'u16
  doAssert not feedWin32CharUnit(high, 0xDE80'u16, text) # stray low surrogate
  doAssert text.len == 0
  doAssert not feedWin32CharUnit(high, 0x09'u16, text) and text.len == 0
  doAssert mapWinVkToKeyAction(0x43'u32, true, false) == kaCopy
  doAssert mapWinVkToKeyAction(0x5A'u32, true, true) == kaRedo
  doAssert mapMacKeyCode(0x08'u16, true, false) == kaCopy
  doAssert mapMacKeyCode(0x33'u16, false, false) == kaBackspace
  ## Cocoa pixel format: 24-bit color + 8-bit alpha + 24-bit depth.
  doAssert CocoaPixelFormatAttrs.len == 11
  doAssert CocoaPixelFormatAttrs[0] == NsPfaOpenGlProfile
  doAssert CocoaPixelFormatAttrs[1] == NsProfileVersion32Core
  doAssert CocoaPixelFormatAttrs[2] == NsPfaColorSize
  doAssert CocoaPixelFormatAttrs[3] == 24'u32
  doAssert CocoaPixelFormatAttrs[4] == NsPfaAlphaSize
  doAssert CocoaPixelFormatAttrs[5] == 8'u32
  doAssert CocoaPixelFormatAttrs[6] == NsPfaDepthSize
  doAssert CocoaPixelFormatAttrs[7] == 24'u32
  doAssert CocoaPixelFormatAttrs[8] == NsPfaDoubleBuffer


proc testPtyPosixRoundTrip() =
  ## ADR-019 T2 live PTY: real /bin/sh echo round-trip via forkpty backend.
  ## Skips loudly when no PTY ops are available on this OS (Windows stub).
  let ops = makeTerminalOps()
  if ops.spawn == nil:
    echo "  SKIP PTY live round-trip (no PTY backend on this OS)"
    return
  let id = ops.spawn(["/bin/sh"], "", 40'i32, 5'i32)
  doAssert id > 0'i32, "PTY spawn failed"
  ops.write(id, "echo héllo-pty\n")
  var got = ""
  for _ in 0 ..< 50:
    for chunk in ops.poll():
      if chunk.id == id:
        got.add(chunk.data)
    if "héllo-pty" in got and "$ héllo-pty" in got:
      break
    sleep(50)
  doAssert "héllo-pty" in got, "PTY echo round-trip missing output: " & got
  # Stress: flood ~220KB of shell output through the PTY drain path.
  ops.write(id, "yes abcdefghij | head -n 20000; echo FLOOD-DONE-$((6*7))\n")
  var floodGot = ""
  let floodStart = epochTime()
  for _ in 0 ..< 200:
    for chunk in ops.poll():
      if chunk.id == id:
        floodGot.add(chunk.data)
    if "FLOOD-DONE-42" in floodGot:
      break
    sleep(50)
  doAssert "FLOOD-DONE-42" in floodGot, "PTY flood marker missing"
  doAssert floodGot.len > 100_000
  echo "  PTY flood drained ", floodGot.len, " bytes in ", int((epochTime() - floodStart) * 1000.0), " ms"
  ops.resize(id, 80'i32, 10'i32)
  ops.write(id, "exit\n")
  sleep(150)
  discard ops.poll()
  ops.kill(id)
  echo "  PTY live round-trip ok"

proc testCursorFallbackAndKeyMapping() =
  ## The cursor resolver always yields a usable arrow, and Wayland maps every
  ## KeyAction-bearing keysym (keypad/ISO variants included).
  var lastIdx = -1
  let nodes = @[
    InteractiveNode(id: "plain"),
    InteractiveNode(id: "link", cursor: ckPointer),
    InteractiveNode(id: "edit", cursor: ckText)]
  doAssert hoveredCursor("", nodes, lastIdx) == ckDefault
  doAssert hoveredCursor("missing", nodes, lastIdx) == ckDefault
  doAssert hoveredCursor("link", nodes, lastIdx) == ckPointer
  doAssert hoveredCursor("edit", nodes, lastIdx) == ckText
  doAssert hoveredCursor("plain", nodes, lastIdx) == ckDefault
  doAssert waylandSymAction(0xFF0D'u32, false, false) == kaEnter
  doAssert waylandSymAction(0xFF8D'u32, false, false) == kaEnter    # KP_Enter
  doAssert waylandSymAction(0xFF09'u32, false, true) == kaTab
  doAssert waylandSymAction(0xFE20'u32, false, true) == kaTab       # ISO_Left_Tab
  doAssert waylandSymAction(0xFF96'u32, false, false) == kaLeft     # KP_Left
  doAssert waylandSymAction(0xFF9F'u32, false, false) == kaDelete   # KP_Delete
  doAssert waylandSymAction(0xFF57'u32, false, false) == kaEnd
  doAssert waylandSymAction(0xFF9C'u32, false, false) == kaEnd      # KP_End
  doAssert waylandSymAction(0xFF63'u32, false, false) == kaInsert   # Insert
  doAssert waylandSymAction(0xFF9E'u32, false, false) == kaInsert   # KP_Insert
  doAssert waylandSymAction(0xFF55'u32, false, false) == kaPageUp   # Prior
  doAssert waylandSymAction(0xFF9A'u32, false, false) == kaPageUp   # KP_Prior
  doAssert waylandSymAction(0xFF56'u32, false, false) == kaPageDown # Next
  doAssert waylandSymAction(0xFF9B'u32, false, false) == kaPageDown # KP_Next
  doAssert mapWinVkToKeyAction(0x21'u32, false, false) == kaPageUp
  doAssert mapWinVkToKeyAction(0x22'u32, false, false) == kaPageDown
  doAssert mapWinVkToKeyAction(0x2D'u32, false, false) == kaInsert
  doAssert mapMacKeyCode(0x74'u16, false, false) == kaPageUp
  doAssert mapMacKeyCode(0x79'u16, false, false) == kaPageDown
  doAssert mapMacKeyCode(0x72'u16, false, false) == kaInsert
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaPageUp)) == "\x1B[5~"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaPageDown)) == "\x1B[6~"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaInsert)) == "\x1B[2~"
  doAssert encodeTerminalKey(TextInputEvent(textInput: "x", altDown: true)) == "\x1Bx"
  doAssert waylandSymAction(uint32(ord('c')), true, false) == kaCopy
  doAssert waylandSymAction(uint32(ord('z')), true, true) == kaRedo
  doAssert waylandSymAction(uint32(ord('a')), false, false) == kaNone
  doAssert isModifierSym(0xFFE1'u32)                                 # Shift_L
  doAssert isModifierSym(0xFFE3'u32)                                 # Control_L
  doAssert isModifierSym(0xFF7F'u32)                                 # Num_Lock
  doAssert not isModifierSym(0xFE20'u32)                             # ISO_Left_Tab
  doAssert touchPointerState([false, false]).count == 0'i32
  doAssert touchPointerState([true, false, true]).primary == 0
  doAssert touchPointerState([true, false, true]).second == 2
  doAssert touchPointerState([true, false, true]).count == 2'i32
  doAssert touchPointerState([false, true]).count == 1'i32
  doAssert wheelDelta(2560.0'f32, 0.0'f32, false) == 1.0'f32  # one classic notch
  doAssert wheelDelta(0.0'f32, 120.0'f32, true) == 1.0'f32    # one high-res notch
  doAssert wheelDelta(0.0'f32, 15.0'f32, true) == 0.125'f32   # touchpad sub-notch
  ## AT-SPI2 projection: stable paths, role names, parent/child links.
  doAssert a11yObjectPath("") == AtSpiRootPath
  doAssert a11yObjectPath("Save Button") == AtSpiRootPath & "/save_button"
  doAssert a11yObjectPath("save_button") == a11yObjectPath("Save Button")
  doAssert atSpiRoleName(arButton) == "push button"
  doAssert atSpiRoleName(arProgress) == "progress bar"
  let proj = projectA11yTree(A11yTree(nodes: @[
    A11yNode(id: "root", role: arGroup, children: @["ok"]),
    A11yNode(id: "ok", parentId: "root", role: arButton, name: "OK", focusable: true)]))
  doAssert proj.len == 2
  doAssert proj[1].path == a11yObjectPath("ok")
  doAssert proj[1].parentPath == a11yObjectPath("root")
  doAssert proj[0].childPaths == @[a11yObjectPath("ok")]
  doAssert proj[1].roleName == "push button" and proj[1].name == "OK" and proj[1].focusable
  doAssert focusedA11yDescription(A11yTree(focusedId: "ok", nodes: @[
    A11yNode(id: "ok", role: arButton, name: "OK", value: "pressed")])) == "push button: OK (pressed)"
  doAssert focusedA11yDescription(A11yTree()) == ""
  ## UIA projection: control types, patterns, element descriptors.
  doAssert uiaControlType(arButton) == "Button" and uiaControlType(arTextBox) == "Edit"
  doAssert uiaPatterns(arSlider) == @["RangeValue"]
  let uia = projectA11yTreeUia(A11yTree(nodes: @[
    A11yNode(id: "win", role: arWindow, children: @["ok"]),
    A11yNode(id: "ok", parentId: "win", role: arButton, name: "OK", focusable: true)]))
  doAssert uia.len == 2 and uia[1].elementId == "ok" and uia[1].parentId == "win"
  doAssert uia[1].controlType == "Button" and uia[1].patterns == @["Invoke"]
  doAssert uia[0].childIds == @["ok"]
  doAssert not requiresRebuild([UiEvent(kind: evMouseEnter), UiEvent(kind: evMouseLeave)])
  doAssert requiresRebuild([UiEvent(kind: evMouseEnter), UiEvent(kind: evClick)])
  doAssert not requiresRebuild(newSeq[UiEvent]())

proc runNativeOsP11Tests*() =
  testOsProbesAndDrops()
  testVaultFlowScrollbarDragAndA11y()
  testAuditHardeningRegressions()
  testNativeAbisAndHelpers()
  testWaylandAndPopupHelpers()
  testWaylandKeyRepeatAndClipboardPump()
  testCursorFallbackAndKeyMapping()
  testAtspiExporterDispatch()
  testWebpDecoding()
  testVulkanStage1()
  testPtyPosixRoundTrip()
  echo "test_native_os_p11.nim passed (zero-SDL2 probes, Win32/Cocoa/Wayland ABIs, Xdnd drops, A11y, audit)."

when isMainModule:
  runNativeOsP11Tests()
