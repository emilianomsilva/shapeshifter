## Phase 11 Wayland/popup/key-repeat/Vulkan test cases extracted from
## tests/test_native_os_p11.nim.

import std/[posix, times]
import contracts/[geometry, nodes, os_types]
import backends/[platform_native, popup_math, render_backend, render_vulkan,
                 wayland_abi, wayland_clipboard, wayland_descriptors,
                 wayland_keyrepeat, wayland_popup, wayland_text_input]

proc testWaylandAndPopupHelpers*() =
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

proc testWaylandKeyRepeatAndClipboardPump*() =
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

proc testVulkanStage1*() =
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
