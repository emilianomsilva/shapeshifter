## Phase 11 Advanced Native OS & Accessibility Unit + Stress Tests:
## Scrollbar thumb drag & track click, parent visibility culling, flexbox resize,
## Xdnd URI drop list, Vulkan/Wayland/AT-SPI2 probes, A11y Tab cycle, AetherVault CPU render.

import std/[json, os, posix, strutils, times]
import contracts/[animation_types, draw_cmd, events, geometry, layout_types, nodes, os_types]
import core/[a11y_tree, draw_builder, flex_solver, interaction, overlay, virtual_list]
import backends/[a11y_linux, cocoa_abi, font_stb, os_services, platform_cocoa,
                 platform_native, platform_wayland, wayland_probe, platform_win32, popup_math,
                 render_backend, render_software, render_vulkan, wayland_abi, wayland_clipboard,
                 wayland_descriptors, wayland_keyrepeat, wayland_popup, wayland_text_input, win32_abi]
import app/vault_state
import ./mocks/mock_backends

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

proc testWaylandAndPopupHelpers() =
  ## Wayland DnD URI-list parsing, text-input-v3 UTF-8 byte->rune cursor, and native popup geometry.
  doAssert pickWlDndMime(["text/plain", "text/uri-list"]) == "text/uri-list"
  doAssert pickWlDndMime(["image/png"]) == ""
  let uris = parseUriList("# comment\r\nfile:///tmp/a%C3%A7%C3%A3o%201.png\r\nfile://localhost/home/u/b.txt\n\n")
  doAssert uris == @["/tmp/ação 1.png", "/home/u/b.txt"]
  doAssert parseUriList("").len == 0

  doAssert byteOffsetToRune("ação", 0'i32) == 0'i32
  doAssert byteOffsetToRune("ação", 1'i32) == 1'i32
  doAssert byteOffsetToRune("ação", 3'i32) == 2'i32
  doAssert byteOffsetToRune("日本語", 6'i32) == 2'i32

  # BE-08: text-input-v3 protocol opcodes/descriptors, surrounding text
  # (UTF-8 byte offsets, 4000-byte cap on rune boundaries), delete lengths,
  # and content purpose/hint mapping.
  doAssert TiDestroy == 0'u32 and TiSetSurroundingText == 3'u32
  doAssert TiSetTextChangeCause == 4'u32 and TiCommit == 7'u32
  var libs = WaylandLibs(wl: WlCoreLibs(), xdg: XdgLibs(), cursor: CursorLibs(),
                         frac: FractionalLibs(), egl: EglLibs(), xkb: XkbLibs())
  initWlTextInputDescriptors(libs)
  doAssert libs.textInput.tiReq.len == 8
  doAssert libs.textInput.tiReq[TiSetSurroundingText].name == "set_surrounding_text"
  doAssert libs.textInput.tiReq[TiSetSurroundingText].signature == "sii"
  doAssert libs.textInput.tiReq[TiSetTextChangeCause].name == "set_text_change_cause"
  doAssert libs.textInput.tiReq[TiSetTextChangeCause].signature == "u"
  doAssert libs.textInput.tiReq[TiSetContentType].name == "set_content_type"
  doAssert libs.textInput.tiReq[TiSetCursorRectangle].signature == "iiii"
  doAssert libs.textInput.tiEv[4].name == "delete_surrounding_text"

  doAssert runeIdxToByteOffset("ação", 0'i32) == 0'i32
  doAssert runeIdxToByteOffset("ação", 3'i32) == 5'i32
  doAssert runeIdxToByteOffset("ação", 8'i32) == 6'i32
  let whole = buildSurroundingText("ação €100", 4'i32, 4'i32)
  doAssert whole.text == "ação €100" and whole.cursorBytes == 6'i32 and whole.anchorBytes == 6'i32
  let capped = buildSurroundingText("日本語テスト", 3'i32, 3'i32, 9)
  doAssert capped.text == "本語テ" and capped.text.len <= 9
  doAssert capped.cursorBytes == 6'i32 and capped.anchorBytes == 6'i32
  let anchored = buildSurroundingText("abcdefghij", 8'i32, 0'i32, 6)
  doAssert anchored.text == "fghij" and anchored.cursorBytes == 3'i32 and anchored.anchorBytes == 0'i32
  let dels = bytesAroundCursorToRunes("日本語", 0'i32, 0'u32, 6'u32)
  doAssert dels.beforeRunes == 0'i32 and dels.afterRunes == 2'i32
  let dels2 = bytesAroundCursorToRunes("日本語", 9'i32, 9'u32, 0'u32)
  doAssert dels2.beforeRunes == 3'i32 and dels2.afterRunes == 0'i32
  let dels3 = bytesAroundCursorToRunes("ação", 6'i32, 2'u32, 0'u32)
  doAssert dels3.beforeRunes == 1'i32 and dels3.afterRunes == 0'i32
  let area = wlContentTypeFor(InteractiveNode(id: "ta", kind: nkTextArea, a11yRole: "password"))
  doAssert area.hint == (TiHintMultiline or TiHintSensitiveData)
  doAssert area.purpose == TiPurposePassword
  let search = wlContentTypeFor(InteractiveNode(id: "s", kind: nkTextInput, a11yRole: "search"))
  doAssert search.hint == TiHintCompletion and search.purpose == TiPurposeNormal
  let email = wlContentTypeFor(InteractiveNode(id: "e", kind: nkTextInput, a11yRole: "email"))
  doAssert email.hint == 0'u32 and email.purpose == TiPurposeEmail

  when defined(linux) or defined(bsd):
    # BE-10: X11 does not implement IME preedit/spot sync; capability must be honest.
    let xCaps = NativePlatform(useWayland: false).capabilities()
    doAssert not xCaps.canImeSync and xCaps.canDropFiles
    let wlCaps = NativePlatform(useWayland: true,
      wl: WaylandPlatform(textInputObj: cast[pointer](1))).capabilities()
    doAssert wlCaps.canImeSync
    let wlNoIme = NativePlatform(useWayland: true, wl: WaylandPlatform()).capabilities()
    doAssert not wlNoIme.canImeSync

  doAssert xdgAnchorCode(paTopLeft) == 5'u32
  doAssert xdgAnchorCode(paBottomLeft) == 6'u32
  doAssert xdgAnchorCode(paTopRight) == 7'u32
  doAssert xdgAnchorCode(paBottomRight) == 8'u32
  doAssert xdgGravityCode(paBottomLeft) == 8'u32
  doAssert xdgGravityCode(paTopRight) == 6'u32

  let anc = Rect(x: 100.0'f32, y: 50.0'f32, w: 80.0'f32, h: 30.0'f32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anc, width: 200, height: 120, anchor: paBottomLeft, offsetX: 4, offsetY: 2)) == (104'i32, 82'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anc, width: 200, height: 120, anchor: paBottomRight)) == (-20'i32, 80'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anc, width: 200, height: 120, anchor: paTopLeft)) == (100'i32, 50'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anc, width: 200, height: 120, anchor: paTopRight)) == (-20'i32, 50'i32)
  let caps = PlatformCapabilities(canNativePopup: true, canDropFiles: true, canImeSync: true)
  doAssert caps.canNativePopup and caps.canDropFiles and caps.canImeSync

proc testWaylandKeyRepeatAndClipboardPump() =
  ## BE-12: repeat_info timing state machine (pure, no compositor).
  var st = WlKeyRepeatState()
  setRepeatInfo(st, 25, 400)
  doAssert st.rateHz == 25'i32 and st.delayMs == 400'i32 and not st.active
  startRepeat(st, 42'u32, 1_000_000_000'i64)
  doAssert st.active and st.keyCode == 42'u32 and st.nextNs == 1_400_000_000'i64
  doAssert repeatTimeoutMs(st, 1_000_000_000'i64) == 400'i32
  doAssert repeatTimeoutMs(st, 1_400_000_000'i64) == 0'i32
  doAssert not repeatDue(st, 1_399_999_999'i64)
  doAssert repeatDue(st, 1_400_000_000'i64)
  advanceRepeat(st, 1_400_000_000'i64)
  doAssert st.nextNs == 1_440_000_000'i64
  advanceRepeat(st, 1_500_000_000'i64) # lagging: skips missed ticks, next from now
  doAssert st.nextNs == 1_540_000_000'i64
  stopRepeat(st, 7'u32)
  doAssert st.active
  stopRepeat(st, 42'u32)
  doAssert not st.active
  setRepeatInfo(st, 0, 500)
  doAssert not st.active and st.rateHz == 0'i32
  setRepeatInfo(st, -5, 500)
  doAssert not st.active
  setRepeatInfo(st, 250, 9999)
  doAssert st.rateHz == 100'i32 and st.delayMs == 2000'i32
  startRepeat(st, 9'u32, 0'i64)
  doAssert st.nextNs == 2_000_000_000'i64
  stopAnyRepeat(st)
  doAssert not st.active

  ## BE-15: async clipboard pipe pump (data arrives out-of-band, no dispatch),
  ## and non-blocking source-send queue that survives a full pipe.
  var wp = WaylandPlatform()
  var fds: array[2, cint]
  doAssert pipe(fds) == 0
  let payload = "ação €100 日本語"
  doAssert write(fds[1], unsafeAddr payload[0], payload.len) == payload.len
  discard close(fds[1])
  wp.offerReadActive = true
  wp.offerReadFd = fds[0]
  wp.offerReadDeadlineMs = int64(epochTime() * 1000.0) + 1000
  pumpWlClipboard(wp)
  doAssert not wp.offerReadActive and wp.clipText == payload and wp.redrawn

  var fds2: array[2, cint]
  doAssert pipe(fds2) == 0
  var big = newString(200 * 1024)
  for i in 0 ..< big.len: big[i] = char(ord('a') + (i mod 26))
  wp.redrawn = false
  queueWlSourceSend(wp, fds2[1], big)
  doAssert wp.pendingSends.len == 1, "pipe buffer filled -> remainder stays queued"
  var received = ""
  var chunk = newString(64 * 1024)
  while received.len < big.len:
    let n = read(fds2[0], addr chunk[0], chunk.len)
    if n > 0: received.add(chunk[0 ..< n])
    pumpWlClipboard(wp)
    if n <= 0 and wp.pendingSends.len == 0: break
  discard close(fds2[0])
  doAssert received == big, "queued send must flush the full payload"
  doAssert wp.pendingSends.len == 0
  wp.offerReadActive = true
  wp.offerReadFd = -1
  shutdownWlClipboard(wp)
  doAssert not wp.offerReadActive

proc testVulkanStage1() =
  ## Vulkan Stages 1..5: SPIR-V builders, backend selector, probe, VkInstance/VkDevice/VkBuffer.
  doAssert parseGpuBackend("vulkan") == gbVulkan
  doAssert parseGpuBackend("gl") == gbOpenGl
  doAssert parseGpuBackend("") == gbAuto
  let vSpv = build2DVertSpirv()
  let sSpv = buildSolidFragSpirv()
  let tSpv = buildTexturedFragSpirv()
  doAssert vSpv[0] == SpirvMagic and vSpv[1] == SpirvVer10 and vSpv[3] > 10'u32
  doAssert sSpv[0] == SpirvMagic and tSpv[0] == SpirvMagic
  doAssert makeVkVersion(1'u32, 3'u32, 0'u32) == ((1'u32 shl 22) or (3'u32 shl 12))
  let probe = probeVulkanSupport()
  if probe.available:
    let ctx = initVulkanDevice()
    doAssert ctx != nil and ctx.dev != nil and ctx.graphicsQueue != nil and ctx.cmdPool != 0'u64
    var buf, mem: VkHandle = 0'u64
    doAssert ctx.createBuffer(256'u64, VkBufferUsageVertexBit,
      VkMemoryPropertyHostVisibleBit or VkMemoryPropertyHostCoherentBit, buf, mem)
    var verts = [1.0'f32, 2.0'f32, 3.0'f32, 4.0'f32]
    doAssert ctx.uploadBufferData(mem, uint64(sizeof(verts)), addr verts[0])
    ctx.destroyVulkanBuffer(buf, mem)
    ctx.destroy()

proc runNativeOsP11Tests*() =
  testOsProbesAndDrops()
  testVaultFlowScrollbarDragAndA11y()
  testAuditHardeningRegressions()
  testNativeAbisAndHelpers()
  testWaylandAndPopupHelpers()
  testWaylandKeyRepeatAndClipboardPump()
  testVulkanStage1()
  echo "test_native_os_p11.nim passed (zero-SDL2 probes, Win32/Cocoa/Wayland ABIs, Xdnd drops, A11y, audit)."

when isMainModule:
  runNativeOsP11Tests()
