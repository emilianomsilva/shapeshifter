## Direct headless coverage for backend helpers (no display, GPU, or network).

import std/[math, os, strutils]
import contracts/[draw_cmd, geometry, nodes, os_types, scene_types]
import core/icon_fallback
import backends/[font_stb, font_system, gl_loader, icon_system, native_popup,
                 platform_sdl, popup_math, render_gl_3d, render_software, render_vulkan,
                 sdl_abi, svg_path, visual_math, vulkan_shapes, wayland_abi, wayland_descriptors]

const
  EmbeddedRegular = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

proc testSdlAndPopups() =
  doAssert SdlInitVideo == 0x00000020'u32 and SdlWindowOpenGl == 0x00000002'u32 and
           SdlWindowBorderless == 0x00000010'u32 and SdlWindowHidden == 0x00000008'u32 and
           SdlWindowResizable == 0x00000020'u32 and SdlWindowAllowHighDpi == 0x00002000'u32 and
           SdlWindowMinimized == 0x00000040'u32 and SdlWindowMaximized == 0x00000080'u32
  doAssert SdlGlContextMajorVersion == 17'i32 and SdlGlContextMinorVersion == 18'i32 and
           SdlGlContextProfileMask == 21'i32 and SdlGlFramebufferSrgbCapable == 23'i32
  doAssert SdlWindowEvent == 0x200'u32 and SdlKeyDown == 0x300'u32 and
           SdlTextInput == 0x303'u32 and SdlMouseButtonDown == 0x401'u32 and
           SdlDropFile == 0x1000'u32 and SdlWindowEvResized == 5'u8 and
           SdlButtonLeft == 1'u8 and SdlkReturn == 13'i32 and SdlkEscape == 27'i32 and
           SdlkHome == ((1'i32 shl 30) or 74'i32) and KmodShift == 0x0003'u16
  var p: SdlPlatform = nil
  setWindowTitle(p, "x")
  setWindowBordered(p, true)
  showWindow(p)
  minimizeWindow(p)
  toggleMaximizeWindow(p)
  doAssert not isMaximized(p)
  moveWindowTo(p, 10, 20)
  doAssert getWindowPosition(p) == (x: 0'i32, y: 0'i32)
  doAssert popDroppedFiles(p).len == 0
  destroy(p)
  var empty = SdlPlatform()
  destroy(empty)
  destroy(empty)
  let ops = makeClipboardOps()
  doAssert ops.getText != nil and ops.setText != nil
  let anchor = Rect(x: 100.0'f32, y: 50.0'f32, w: 200.0'f32, h: 40.0'f32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paTopLeft, offsetX: 4'i32, offsetY: 2'i32)) == (104'i32, 52'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paBottomLeft, offsetX: 4'i32, offsetY: 2'i32)) == (104'i32, 92'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paTopRight, offsetX: 4'i32, offsetY: 2'i32)) == (224'i32, 52'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 80'i32,
    height: 60'i32, anchor: paBottomRight, offsetX: 4'i32, offsetY: 2'i32)) == (224'i32, 92'i32)
  doAssert computePopupOrigin(NativePopupSpec(anchorRect: anchor, width: 1'i32,
    anchor: paTopRight)) == (284'i32, 50'i32)
  var pop: NativePopup = nil
  doAssert getPopupSizes(pop) == (logicalW: 1'i32, logicalH: 1'i32,
    drawableW: 1'i32, drawableH: 1'i32)
  doAssert not makeCurrentPopup(pop) and not makeCurrentParent(pop)
  swapPopupBuffers(pop)
  doAssert isPopupDismissed(pop)
  closePopup(pop)
  let emptyPop = NativePopup()
  doAssert isPopupDismissed(emptyPop)

proc testWaylandAndSvg() =
  doAssert pickWlClipboardMime(@["STRING", "text/plain", "text/plain;charset=utf-8"]) ==
           "text/plain;charset=utf-8"
  doAssert pickWlClipboardMime(@["TEXT", "STRING"]) == "STRING"
  doAssert pickWlClipboardMime(@["image/png"]) == "" and pickWlClipboardMime([]) == ""
  doAssert pickWlDndMime(@["text/plain", "text/uri-list", "application/x-moz-file"]) ==
           "text/uri-list"
  doAssert pickWlDndMime(@["text/plain"]) == "text/plain"
  doAssert pickWlDndMime(@["image/png"]) == "" and pickWlDndMime([]) == ""
  let uris = parseUriList("# comment\r\nfile:///tmp/a%C3%A7%C3%A3o%201.png\r\n" &
    "file://localhost/home/u/b.txt\n/tmp/bare\nhttps://x/y\n\n/tmp/%ZZ%2")
  doAssert uris == @["/tmp/ação 1.png", "/home/u/b.txt", "/tmp/bare", "/tmp/%ZZ%2"]
  doAssert parseUriList("").len == 0 and parseUriList("#only\n").len == 0
  var libs = WaylandLibs(wl: WlCoreLibs(), xdg: XdgLibs(), cursor: CursorLibs(),
                         frac: FractionalLibs(), egl: EglLibs(), xkb: XkbLibs())
  initWlDataProtocolDescriptors(libs)
  doAssert libs.cursor.cursorMgrReq.len == 3 and
           libs.cursor.cursorMgrReq[0].name == "destroy" and
           libs.cursor.cursorMgrReq[1].name == "get_pointer" and
           libs.cursor.cursorMgrReq[1].signature == "no" and
           libs.cursor.cursorDevReq.len == 2 and libs.cursor.cursorDevReq[1].name == "set_shape" and
           libs.cursor.cursorDevReq[1].signature == "uu" and
           libs.cursor.ifaceCursorManagerObj.name == "wp_cursor_shape_manager_v1" and
           libs.cursor.ifaceCursorManagerObj.methodCount == 3'i32
  initWlFracProtocolDescriptors(libs)
  doAssert libs.frac.fracMgrReq.len == 2 and libs.frac.fracMgrReq[1].signature == "no" and
           libs.frac.fracScaleEv.len == 1 and libs.frac.fracScaleEv[0].name == "preferred_scale" and
           libs.frac.fracScaleEv[0].signature == "u" and
           libs.frac.viewportReq.len == 3 and libs.frac.viewportReq[2].name == "set_destination" and
           libs.frac.viewportReq[2].signature == "ii" and
           libs.frac.decorMgrReq.len == 2 and
           libs.frac.ifaceDecorationMgrObj.name == "zxdg_decoration_manager_v1"
  initXdgProtocolDescriptors(libs)
  doAssert libs.xdg.xdgWmReq.len == 4 and libs.xdg.xdgWmReq[2].signature == "no" and
           libs.xdg.xdgSurfReq.len == 5 and libs.xdg.xdgSurfReq[2].name == "get_popup" and
           libs.xdg.xdgSurfReq[2].signature == "n?oo" and
           libs.xdg.xdgTopReq.len == 14 and libs.xdg.xdgTopReq[2].name == "set_title" and
           libs.xdg.xdgTopReq[2].signature == "s" and
           libs.xdg.xdgPopupEv.len == 3 and libs.xdg.xdgPopupEv[1].name == "popup_done" and
           libs.xdg.xdgTopIfaceObj.name == "xdg_toplevel" and
           libs.xdg.xdgWmIfaceObj.version == 3'i32
  let parsed = parseSvgIcon("""<svg viewBox="0 0 48 24">
    <g fill="#ff0000" stroke="blue" stroke-width="4" opacity="0.5">
      <rect x="0" y="0" width="24" height="12"/></g>
    <circle cx="12" cy="12" r="6" fill="rgb(0,128,0)" fill-opacity="0.5"/>
    <line x1="0" y1="0" x2="24" y2="24" stroke="black"/>
    <polygon points="0,0 10,0 10,10" fill="green"/></svg>""")
  doAssert near(parsed.viewBoxW, 48.0'f32) and near(parsed.viewBoxH, 24.0'f32) and
           parsed.ops.len == 4
  let rectOp = parsed.ops[0]
  doAssert rectOp.closed and rectOp.points.len == 8
  doAssert rectOp.fillColor.r == 255'u8 and rectOp.fillColor.g == 0'u8 and
           rectOp.fillColor.a in 126'u8 .. 129'u8
  doAssert rectOp.strokeColor.b == 255'u8 and rectOp.strokeColor.a in 126'u8 .. 129'u8
  doAssert near(rectOp.points[2], 0.5'f32) and near(rectOp.points[3], 0.0'f32) and
           near(rectOp.points[5], 0.5'f32) and near(rectOp.strokeWidth, 4.0'f32 / 48.0'f32)
  let circleOp = parsed.ops[1]
  doAssert circleOp.closed and circleOp.points.len == 96 and
           circleOp.fillColor.g == 128'u8 and circleOp.fillColor.a in 126'u8 .. 129'u8 and
           circleOp.strokeColor.a == 0'u8
  let lineOp = parsed.ops[2]
  doAssert not lineOp.closed and lineOp.points.len == 4 and
           lineOp.fillColor.a == 0'u8 and lineOp.strokeColor.a == 255'u8
  let polyOp = parsed.ops[3]
  doAssert polyOp.closed and polyOp.points.len == 6 and polyOp.fillColor.g == 128'u8
  let transformed = parseSvgIcon("""<svg viewBox="0 0 24 24">
    <rect x="0" y="0" width="12" height="12" transform="translate(12 0)" fill="#00ff00"/>
    <path d="M0 0 L12 0 L12 12 Z" fill="none" stroke="red"/></svg>""")
  doAssert transformed.ops.len == 2
  doAssert near(transformed.ops[0].points[0], 0.5'f32) and
           near(transformed.ops[0].points[2], 1.0'f32)
  let pathOp = transformed.ops[1]
  doAssert pathOp.closed and pathOp.points.len == 8 and pathOp.fillColor.a == 0'u8 and
           pathOp.strokeColor.r == 255'u8
  doAssert parseSvgIcon("not svg").ops.len == 0 and
           near(parseSvgIcon("").viewBoxW, 24.0'f32)
  doAssert svgHasCurrentColor("""<svg><path fill="currentColor"/></svg>""") and
           not svgHasCurrentColor("<svg></svg>")
proc testVisualMathAndSoftware() =
  let f4 = colorF4(Color(r: 255'u8, g: 0'u8, b: 128'u8, a: 255'u8))
  doAssert f4[0] == 1.0'f32 and f4[1] == 0.0'f32 and near(f4[2], 128.0'f32 / 255.0'f32) and
           f4[3] == 1.0'f32
  let radii0 = CornerRadii()
  doAssert near(sdBox4(0.0'f32, 0.0'f32, 10.0'f32, 5.0'f32, radii0), -5.0'f32)
  doAssert near(sdBox4(0.0'f32, 10.0'f32, 10.0'f32, 5.0'f32, radii0), 5.0'f32)
  doAssert near(sdBox4(12.0'f32, 0.0'f32, 10.0'f32, 5.0'f32, radii0), 2.0'f32)
  doAssert near(sdBox4(0.0'f32, 0.0'f32, 10.0'f32, 5.0'f32,
    CornerRadii(topLeft: 3.0'f32, topRight: 3.0'f32, bottomRight: 3.0'f32, bottomLeft: 3.0'f32)),
    -5.0'f32)
  let shCenter = boxShadowCoverage2(0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32,
    10.0'f32, 5.0'f32, radii0, 4.0'f32, false)
  let shOut = boxShadowCoverage2(0.0'f32, 6.0'f32, 0.0'f32, 0.0'f32,
    10.0'f32, 5.0'f32, radii0, 4.0'f32, false)
  let shInset = boxShadowCoverage2(0.0'f32, 4.5'f32, 0.0'f32, 0.0'f32,
    10.0'f32, 5.0'f32, radii0, 4.0'f32, true)
  doAssert shCenter < 0.02'f32 and shOut > 0.05'f32 and shOut < 0.9'f32 and shInset > 0.05'f32
  doAssert boxShadowCoverage(0.0'f32, 0.0'f32, 10.0'f32, 5.0'f32, 2.0'f32, 4.0'f32) > 0.9'f32
  doAssert boxShadowCoverage(0.0'f32, 50.0'f32, 10.0'f32, 5.0'f32, 2.0'f32, 4.0'f32) < 0.05'f32
  let square = [0.0'f32, 0.0'f32, 10.0'f32, 0.0'f32, 10.0'f32, 10.0'f32, 0.0'f32, 10.0'f32]
  doAssert triangulatePolygon(square).len == 12
  doAssert triangulatePolygon([0.0'f32, 0.0'f32, 1.0'f32, 1.0'f32]).len == 0
  doAssert buildStrokeQuads([0.0'f32, 0.0'f32, 10.0'f32, 0.0'f32], false, 4.0'f32).len == 12
  doAssert buildStrokeQuads(square, true, 2.0'f32).len == 48
  let roundStrokes = buildStrokeQuads(square, true, 2.0'f32, capKind = 1'i32,
    joinKind = 1'i32)
  doAssert roundStrokes.len > 48
  let dashed = buildStrokeQuads([0.0'f32, 0.0'f32, 40.0'f32, 0.0'f32], false, 4.0'f32,
    dashArray = [10.0'f32, 5.0'f32])
  doAssert dashed.len > 0 and dashed.len < 4 * 12
  doAssert buildStrokeQuads(square, true, 0.0'f32).len == 0 and
           buildStrokeQuads([0.0'f32, 0.0'f32], false, 2.0'f32).len == 0
  doAssert near(srgbToLinear01(128.0'f32), 0.2158'f32) and
           srgbToLinear01(0.0'f32) == 0.0'f32 and
           near(linearToSrgb255(1.0'f32), 255.0'f32)
  var px = @[0'u8, 0'u8, 0'u8, 255'u8]
  blendPxMode(px, 1'i32, 0'i32, 0'i32, 255.0'f32, 255.0'f32, 255.0'f32, 0.5'f32, 0'i32)
  doAssert px[0] in 185'u8 .. 190'u8 and px[3] == 255'u8
  var pxOpaque = @[0'u8, 0'u8, 0'u8, 255'u8]
  blendPxMode(pxOpaque, 1'i32, 0'i32, 0'i32, 200.0'f32, 30.0'f32, 99.0'f32, 1.0'f32, 0'i32)
  doAssert pxOpaque[0] == 200'u8 and pxOpaque[1] == 30'u8 and pxOpaque[2] == 99'u8
  var normalG = @[128'u8, 128'u8, 128'u8, 255'u8]
  var addG = normalG
  blendPxMode(normalG, 1'i32, 0'i32, 0'i32, 255.0'f32, 255.0'f32, 255.0'f32, 0.5'f32, 0'i32)
  blendPxMode(addG, 1'i32, 0'i32, 0'i32, 255.0'f32, 255.0'f32, 255.0'f32, 0.5'f32, 1'i32)
  doAssert addG[0] > normalG[0] and addG[0] > 200'u8
  var mulPx = @[255'u8, 255'u8, 255'u8, 255'u8]
  blendPxMode(mulPx, 1'i32, 0'i32, 0'i32, 255.0'f32, 0.0'f32, 0.0'f32, 1.0'f32, 2'i32)
  doAssert mulPx[0] == 255'u8 and mulPx[1] == 0'u8 and mulPx[2] == 0'u8
  doAssert smoothstep01(0.0'f32, 1.0'f32, 0.0'f32) == 0.0'f32 and
           smoothstep01(0.0'f32, 1.0'f32, 1.0'f32) == 1.0'f32 and
           near(smoothstep01(0.0'f32, 1.0'f32, 0.5'f32), 0.5'f32)
  let clip = SoftClip(rect: Rect(x: 2.0'f32, y: 3.0'f32, w: 20.0'f32, h: 20.0'f32))
  doAssert clipBounds(clip, 8'i32, 8'i32) == (x0: 2'i32, y0: 3'i32, x1: 8'i32, y1: 8'i32)
  let roundedClip = SoftClip(rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32),
    radii: CornerRadii(topLeft: 5.0'f32, topRight: 5.0'f32, bottomRight: 5.0'f32, bottomLeft: 5.0'f32),
    hasRadii: true)
  doAssert clipMaskAt(SoftClip(), 0.0'f32, 0.0'f32) == 1.0'f32
  doAssert near(clipMaskAt(roundedClip, 5.0'f32, 5.0'f32), 1.0'f32) and
           clipMaskAt(roundedClip, 0.2'f32, 0.2'f32) < 0.05'f32
  var blurPx = @[0'u8, 0'u8, 0'u8, 255'u8, 255'u8, 255'u8, 255'u8, 255'u8]
  blurRegionInPlace(blurPx, 2'i32, 1'i32, 0'i32, 0'i32, 2'i32, 1'i32, 1'i32)
  doAssert blurPx[0] in 154'u8 .. 158'u8 and blurPx[4] in 211'u8 .. 215'u8 and
           blurPx[0] < blurPx[4] and blurPx[3] == 255'u8
  blurRegionInPlace(blurPx, 2'i32, 1'i32, 0'i32, 0'i32, 2'i32, 1'i32, 0'i32)
  doAssert blurPx[0] in 154'u8 .. 158'u8
  let clear = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  let red = Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let nullSurf = renderToRgba(3'i32, 2'i32, clear, [])
  doAssert nullSurf.width == 3'i32 and nullSurf.height == 2'i32 and
           nullSurf.rgba.len == 24 and nullSurf.rgba[0] == 10'u8 and nullSurf.rgba[2] == 30'u8
  let rectCmds = @[DrawCmd(kind: cmdRect, rect: Rect(x: 1.0'f32, y: 1.0'f32, w: 2.0'f32, h: 1.0'f32),
    fillColor: red, borderColor: Color(), borderWidth: 0.0'f32, radius: 0.0'f32)]
  let surf = renderToRgba(4'i32, 4'i32, clear, rectCmds)
  let offIn = (1 * 4 + 1) * 4
  let offOut = 0
  doAssert surf.rgba[offIn] == 255'u8 and surf.rgba[offIn + 3] == 255'u8 and
           surf.rgba[offOut] == 10'u8 and surf.rgba[offOut + 1] == 20'u8
proc testFontIconAndVulkan() =
  doAssert preferredUiFamilies().len >= 3 and preferredUiFamilies()[0].len > 0
  doAssert systemFontPaths("Noto Sans", 400'i32).len > 0 and
           systemFontPaths("Noto Sans", 400'i32, mono = true).len > 0 and
           systemFontPaths("NoSuchFontFamilyXYZ", 400'i32).len == 0
  when defined(linux) or defined(bsd):
    doAssert systemFontPaths("Inter", 700'i32)[0].endsWith("Inter-Bold.otf") and
             systemFontPaths("INTER", 500'i32)[0].endsWith("Inter-Medium.otf")
  doAssert registerSystemFonts(nil, @["Noto Sans"]) == 0 and
           registerEmbeddedInterWeights(nil) == 0
  let eng = initFontEngine(EmbeddedRegular, "", nil, nil)
  doAssert registerEmbeddedInterWeights(eng) == 3
  setPrimaryFamily(eng, "inter")
  doAssert eng.makeTextMeasurer()("Ação", 16.0'f32, 500'i32) > 0.0'f32
  let oldEnv = getEnv("SHAPESHIFTER_FONT")
  defer:
    if oldEnv.len > 0: putEnv("SHAPESHIFTER_FONT", oldEnv)
    else: delEnv("SHAPESHIFTER_FONT")
  putEnv("SHAPESHIFTER_FONT", "src/vendor/fonts/Inter-Regular.ttf")
  let envEng = initFontEngine(EmbeddedRegular, "", nil, nil)
  doAssert registerSystemFonts(envEng, @["CustomFamily"]) == 1
  doAssert primaryFamilyName(envEng) == "customfamily"
  doAssert linuxIconThemeName(ikSettings) == "preferences-system" and
           linuxIconThemeName(ikSearch) == "system-search" and
           linuxIconThemeName(ikNone) == ""
  doAssert sfSymbolName(ikSettings) == "gearshape" and
           sfSymbolName(ikChevronRight) == "chevron.right" and sfSymbolName(ikNone) == ""
  for kind in IconKind:
    if kind == ikNone:
      doAssert linuxIconThemeName(kind) == "" and sfSymbolName(kind) == ""
      doAssert fallbackIconSpec(kind).paths.len == 0 and
               fallbackIconSpec(kind).kind == ikNone
    else:
      doAssert linuxIconThemeName(kind).len > 0 and sfSymbolName(kind).len > 0
      let fb = fallbackIconSpec(kind)
      doAssert fb.source == iksVector and fb.useCurrentColor and fb.paths.len > 0 and
               fb.viewBoxW == 24.0'f32
  doAssert fallbackIconSpec(ikArrowLeft).mirrorRtl and not fallbackIconSpec(ikHome).mirrorRtl
  when defined(windows):
    doAssert windowsIconCodepoint(ikSearch) > 0'i32 and windowsIconCodepoint(ikNone) == 0'i32
  else:
    doAssert windowsIconCodepoint(ikSearch) == 0'i32
  let (foundNone, noneSpec) = resolveSystemIcon(ikNone)
  doAssert not foundNone and noneSpec.kind == ikNone and noneSpec.paths.len == 0
  let sfSpec = IconSpec(kind: ikSettings, source: iksImage,
    codepoint: 0'i32, fontRole: 0'i32, paths: @[], viewBoxW: 24.0'f32,
    viewBoxH: 24.0'f32, imageId: "sf:gearshape:aGVsbG8=",
    useCurrentColor: false, mirrorRtl: false)
  let (sfOk, sfAsset) = systemIconAsset(sfSpec)
  doAssert sfOk and sfAsset.mimeType == "image/png" and sfAsset.dataBase64 == "aGVsbG8="
  var badSf = sfSpec
  badSf.imageId = "sf:gearshape"
  doAssert not systemIconAsset(badSf).ok
  var vectorSpec = sfSpec
  vectorSpec.source = iksVector
  doAssert not systemIconAsset(vectorSpec).ok
  var fileSpec = sfSpec
  fileSpec.imageId = "sysicon:tests/fixtures/tiny.png"
  let (fileOk, fileAsset) = systemIconAsset(fileSpec)
  doAssert fileOk and fileAsset.mimeType == "image/png" and fileAsset.dataBase64.len > 0
  fileSpec.imageId = "sysicon:/nonexistent/icon.png"
  doAssert not systemIconAsset(fileSpec).ok
  doAssert not registerSystemIconFont(nil)
  doAssert makeVkVersion(1'u32, 2'u32, 3'u32) ==
           ((1'u32 shl 22) or (2'u32 shl 12) or 3'u32)
  doAssert VkSuccess == 0'i32 and VkStructureTypeSwapchainCreateKhr == 1000001000'u32
  doAssert vulkan_shapes.srgbByteToLinear(0'u8) == 0.0'f32 and near(vulkan_shapes.srgbByteToLinear(255'u8), 1.0'f32) and
           near(vulkan_shapes.srgbByteToLinear(128'u8), 0.2158'f32)
  let vkLin = vkColorF4(Color(r: 255'u8, g: 0'u8, b: 128'u8, a: 255'u8), true)
  doAssert vkLin[0] == 1.0'f32 and vkLin[1] == 0.0'f32 and near(vkLin[2], 0.2158'f32) and
           vkLin[3] == 1.0'f32
  let clampedRad = clampRadii(Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 20.0'f32),
    6.0'f32, CornerRadii(), false)
  doAssert near(clampedRad.topLeft, 5.0'f32) and near(clampedRad.bottomRight, 5.0'f32)
  let clampedCorner = clampRadii(Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 20.0'f32),
    0.0'f32, CornerRadii(topLeft: 99.0'f32, topRight: -2.0'f32, bottomRight: 3.0'f32,
    bottomLeft: 8.0'f32), true)
  doAssert near(clampedCorner.topLeft, 5.0'f32) and clampedCorner.topRight == 0.0'f32 and
           near(clampedCorner.bottomRight, 3.0'f32) and near(clampedCorner.bottomLeft, 5.0'f32)
  doAssert not isRounded(CornerRadii()) and
           isRounded(CornerRadii(topLeft: 0.02'f32))
  let sharpLoop = roundedLoop(Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32),
    CornerRadii(), segs = 0)
  doAssert sharpLoop.len == 4 and sharpLoop[0] == (0.0'f32, 0.0'f32) and
           sharpLoop[2] == (10.0'f32, 10.0'f32)
  let expandedLoop = roundedLoop(Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32),
    CornerRadii(topLeft: 2.0'f32, topRight: 2.0'f32, bottomRight: 2.0'f32,
    bottomLeft: 2.0'f32), expand = 1.0'f32, segs = 2)
  doAssert expandedLoop.len == 12 and
           roundedLoop(Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 10.0'f32),
             CornerRadii()).len == 0
  var fan: seq[VkTri] = @[]
  let v = proc (x, y: float32): VkVertex =
    VkVertex(x: x, y: y, u: 0.0'f32, v: 0.0'f32, col: [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32])
  emitFan(fan, v(0.0'f32, 0.0'f32), @[v(1.0'f32, 0.0'f32), v(1.0'f32, 1.0'f32),
    v(0.0'f32, 1.0'f32)])
  doAssert fan.len == 3
  emitFan(fan, v(0.0'f32, 0.0'f32), @[v(1.0'f32, 0.0'f32), v(1.0'f32, 1.0'f32),
    v(0.0'f32, 1.0'f32), v(-1.0'f32, 0.0'f32)])
  doAssert fan.len == 5
  var ring: seq[VkTri] = @[]
  emitRing(ring, @[v(0.0'f32, 0.0'f32), v(2.0'f32, 0.0'f32), v(2.0'f32, 2.0'f32),
    v(0.0'f32, 2.0'f32)], @[v(0.5'f32, 0.5'f32), v(1.5'f32, 0.5'f32),
    v(1.5'f32, 1.5'f32), v(0.5'f32, 1.5'f32)])
  doAssert ring.len == 8
  emitRing(ring, @[v(0.0'f32, 0.0'f32)], @[v(0.0'f32, 0.0'f32), v(1.0'f32, 1.0'f32)])
  doAssert ring.len == 8
  let tri: VkTri = [v(0.0'f32, 0.0'f32), v(10.0'f32, 0.0'f32), v(0.0'f32, 10.0'f32)]
  let bigPoly: array[4, VkPt] = [(-100.0'f32, -100.0'f32), (100.0'f32, -100.0'f32),
    (100.0'f32, 100.0'f32), (-100.0'f32, 100.0'f32)]
  let farPoly: array[4, VkPt] = [(100.0'f32, 100.0'f32), (200.0'f32, 100.0'f32),
    (200.0'f32, 200.0'f32), (100.0'f32, 200.0'f32)]
  doAssert clipTriangle(tri, bigPoly).len == 1
  doAssert clipTriangle(tri, farPoly).len == 0
  doAssert clipTriangle(tri, @[(0.0'f32, 0.0'f32)]).len == 1
  let scaled = Mat4(m: [2.0'f32, 0, 0, 0, 0, 1.0'f32, 0, 0, 0, 0, 1.0'f32, 0,
    0, 0, 0, 1.0'f32])
  let nrm = xformNormal(scaled, Vec3(x: 1.0'f32, y: 1.0'f32, z: 0.0'f32))
  doAssert near(nrm.x, 1.0'f32 / sqrt(5.0'f32)) and near(nrm.y, 2.0'f32 / sqrt(5.0'f32))
  let mat = Material3D(baseColor: Color(r: 200'u8, g: 100'u8, b: 50'u8, a: 255'u8),
    specularColor: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8),
    ambientStrength: 0.2'f32, diffuseStrength: 0.8'f32, specularStrength: 0.4'f32,
    shininess: 16.0'f32)
  let shaded = shade3D(mat, Vec3(x: 0.0'f32, y: 0.0'f32, z: 0.0'f32),
    Vec3(x: 0.0'f32, y: 1.0'f32, z: 0.0'f32), Vec3(x: 0.0'f32, y: 1.0'f32, z: 0.0'f32),
    [1.0'f32, 1.0'f32, 1.0'f32, 1.0'f32], [0.1'f32, 0.1'f32, 0.1'f32, 1.0'f32],
    Vec3(x: 0.0'f32, y: 0.0'f32, z: 1.0'f32), false, 1.0'f32)
  doAssert shaded[0] > 0.0'f32 and shaded[0] <= 1.0'f32 and shaded[3] ==
           float32(255'u8) / 255.0'f32 and shaded[0] > shaded[1]
  var vr3 = initVulkan3DRenderer()
  doAssert vr3.ready
  renderScene3D(vr3, nil, Scene3DFrame(), Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32))
  renderScene3D(nil, nil, Scene3DFrame(), Rect(x: 0.0'f32, y: 0.0'f32, w: 10.0'f32, h: 10.0'f32))
type
  Gl3DLog = ref object
    scissors: seq[array[4, int32]]
    viewports: seq[array[4, int32]]
    clearCol: array[4, float32]
    u1fs: seq[float32]
var gGl3DLog {.threadvar.}: Gl3DLog
proc gfb(t: GlEnum; f: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, f)
proc gCap(c: GlEnum) {.cdecl, gcsafe, raises: [].} = discard c
proc gScissor(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.scissors.add([int32(x), int32(y), int32(w), int32(h)])
proc gViewport(x, y: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.viewports.add([int32(x), int32(y), int32(w), int32(h)])
proc gClearColor(r, gg, b, a: GlFloat) {.cdecl, gcsafe, raises: [].} =
  gGl3DLog.clearCol = [r, gg, b, a]
proc gClear(m: GlBitfield) {.cdecl, gcsafe, raises: [].} = discard m
proc gUid(a: GlUint) {.cdecl, gcsafe, raises: [].} = discard a
proc gU1f(l: GlInt; v: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard l
  gGl3DLog.u1fs.add(v)
proc gU3f(l: GlInt; x, y, z: GlFloat) {.cdecl, gcsafe, raises: [].} = discard (l, x, y, z)
proc gU4f(l: GlInt; x, y, z, w: GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (l, x, y, z, w)
proc gU1i(l: GlInt; v: GlInt) {.cdecl, gcsafe, raises: [].} = discard (l, v)
proc gUmat(l: GlInt; n: GlSizei; tr: GlBool; p: ptr GlFloat) {.cdecl, gcsafe, raises: [].} =
  discard (l, n, tr, p)
proc gGenFb(n: GlSizei; p: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  discard n
  if p != nil: p[] = 7'u32
proc gGenRb(n: GlSizei; p: ptr GlUint) {.cdecl, gcsafe, raises: [].} =
  discard n
  if p != nil: p[] = 8'u32
proc gRbStorage(t: GlEnum; s: GlSizei; f: GlInt; w, h: GlSizei) {.cdecl, gcsafe, raises: [].} =
  discard (t, s, f, w, h)
proc gFbRb(t, a, rbt: GlEnum; rb: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, a, rbt, rb)
proc gCheckFb(t: GlEnum): GlEnum {.cdecl, gcsafe, raises: [].} =
  discard t
  0'u32
proc gBindRb(t: GlEnum; rb: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, rb)
proc gPoly(t, m: GlEnum) {.cdecl, gcsafe, raises: [].} = discard (t, m)
proc gActive(t: GlEnum) {.cdecl, gcsafe, raises: [].} = discard t
proc gBindTex(t: GlEnum; tex: GlUint) {.cdecl, gcsafe, raises: [].} = discard (t, tex)
proc testRenderGl3dWithMockGl() =
  gGl3DLog = Gl3DLog()
  let fake = GlProcs(bindFramebuffer: gfb, enable: gCap, disable: gCap,
    scissor: gScissor, viewport: gViewport, clearColor: gClearColor, clear: gClear,
    useProgram: gUid, uniform1f: gU1f, uniform3f: gU3f, uniform4f: gU4f,
    uniform1i: gU1i, uniformMatrix4fv: gUmat, bindVertexArray: gUid,
    polygonMode: gPoly, activeTexture: gActive, bindTexture: gBindTex,
    genFramebuffers: gGenFb, deleteFramebuffers: gGenFb, genRenderbuffers: gGenRb,
    deleteRenderbuffers: gGenRb, bindRenderbuffer: gBindRb,
    renderbufferStorageMultisample: gRbStorage, framebufferRenderbuffer: gFbRb,
    checkFramebufferStatus: gCheckFb)
  let r = Gl3DRenderer(gl: fake)
  let frame = Scene3DFrame(clearColor: Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8),
    light: Light3D(dx: 0.0'f32, dy: -1.0'f32, dz: 0.0'f32,
      color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), intensity: 1.0'f32),
    ambientColor: Color(r: 10'u8, g: 10'u8, b: 10'u8, a: 255'u8))
  renderScene3D(nil, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32))
  doAssert gGl3DLog.scissors.len == 0
  renderScene3D(r, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32))
  doAssert gGl3DLog.scissors.len == 1 and
           gGl3DLog.scissors[0] == [20'i32, 100'i32, 100'i32, 60'i32]
  doAssert gGl3DLog.viewports.len == 2 and
           gGl3DLog.viewports[0] == [20'i32, 100'i32, 100'i32, 60'i32] and
           gGl3DLog.viewports[1] == [0'i32, 0'i32, 400'i32, 200'i32]
  doAssert gGl3DLog.clearCol[0] == 1.0'f32 and gGl3DLog.clearCol[3] == 1.0'f32
  doAssert gGl3DLog.u1fs.len > 0 and gGl3DLog.u1fs[0] == 0.0'f32
  gGl3DLog = Gl3DLog()
  let grayFrame = Scene3DFrame(clearColor: Color(r: 128'u8, g: 128'u8, b: 128'u8, a: 255'u8))
  renderScene3D(r, grayFrame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 10.0'f32, y: 20.0'f32, w: 50.0'f32, h: 30.0'f32), linearOn = true)
  doAssert near(gGl3DLog.clearCol[0], 0.2158'f32) and
           gGl3DLog.u1fs.len > 0 and gGl3DLog.u1fs[0] == 1.0'f32
  gGl3DLog = Gl3DLog()
  renderScene3D(r, frame, 200'i32, 100'i32, 400'i32, 200'i32,
    Rect(x: 0.0'f32, y: 0.0'f32, w: 1.0'f32, h: 1.0'f32))
  doAssert gGl3DLog.scissors.len == 0 and gGl3DLog.viewports.len == 0
  render_gl_3d.destroy(nil)
  let emptyGl = Gl3DRenderer()
  render_gl_3d.destroy(emptyGl)
proc runDirectCoverageBackendsTests*() =
  testSdlAndPopups()
  testWaylandAndSvg()
  testVisualMathAndSoftware()
  testFontIconAndVulkan()
  testRenderGl3dWithMockGl()
  echo "test_direct_coverage_backends.nim passed (direct backend coverage)."

when isMainModule:
  runDirectCoverageBackendsTests()
