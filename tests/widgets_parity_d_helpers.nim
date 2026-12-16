## Tail coverage for tests/test_widgets_parity_d.nim (image fit, theme extensions).

import std/[base64, math, tables]
import contracts/[draw_cmd, events, geometry, layout_ext_types, nodes, style]
import core/[draw_builder, draw_viewport, interaction, widgets_forms]
import widgets/widgets
import ./mocks/mock_backends

proc testImageFitWiring() =
  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()
  let pic = ImageAsset(id: "pic", mimeType: "image/png", dataBase64: "",
                       width: 400'i32, height: 200'i32)
  let modes = [bfFill, bfContain, bfCover, bfFitWidth, bfFitHeight, bfNoneFit, bfScaleDown]
  for mode in modes:
    let tree = column(id = "fitRoot", crossAlign = caaStart, children = @[
      imageWidget(id = "imgFit", imgId = "pic", w = 100.0'f32, h = 100.0'f32,
                  fit = mode, theme = th)])
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState()
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
    let idx = findNodeIndex(nodes, "imgFit")
    doAssert idx >= 0 and nodes[idx].fit == mode
    var n = nodes[idx]
    let dst = n.rect
    doAssert abs(dst.w - 100.0'f32) < 0.01'f32 and abs(dst.h - 100.0'f32) < 0.01'f32
    n.parentId = ""; n.parentClipId = ""
    var scr = ScreenIR(schemaVersion: "2.0.0", screenId: "fitDraw",
                       refW1: 400.0'f32, refH1: 300.0'f32, images: @[pic], nodes: @[n])
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), meas, cmds)
    var seen = false
    for c in cmds:
      case c.kind
      of cmdImage:
        seen = true
        case mode
        of bfFill:
          doAssert c.imageRect == dst and not c.hasSrcRect
        of bfContain, bfScaleDown:
          doAssert abs(c.imageRect.x - dst.x) < 0.01'f32 and
            abs(c.imageRect.y - (dst.y + 25.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 100.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 50.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfCover:
          doAssert c.imageRect == dst and c.hasSrcRect
          doAssert abs(c.srcRect.x - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.y) < 0.001'f32 and abs(c.srcRect.w - 0.5'f32) < 0.001'f32 and
            abs(c.srcRect.h - 1.0'f32) < 0.001'f32
        of bfFitWidth:
          doAssert abs(c.imageRect.y - (dst.y + 25.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 100.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 50.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfFitHeight:
          doAssert abs(c.imageRect.x - (dst.x - 50.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 200.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 100.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfNoneFit:
          doAssert c.imageRect == dst and c.hasSrcRect
          doAssert abs(c.srcRect.x - 0.375'f32) < 0.001'f32 and
            abs(c.srcRect.y - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.w - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.h - 0.5'f32) < 0.001'f32
      of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
         cmdPath, cmdLayerPush, cmdLayerPop:
        discard
    doAssert seen
  # wkFittedBox with a direct image child applies the parent box + BoxFit to the child node.
  let fbTree = column(id = "fbRoot", crossAlign = caaStart, children = @[
    sizedBox(w = 120.0'f32, h = 80.0'f32, id = "fbSized",
      child = fittedBox(fit = bfCover, id = "fbWrap",
        child = imageWidget(id = "fbImg", imgId = "pic", w = 300.0'f32, h = 50.0'f32,
                            theme = th)))])
  var fbRetained = initRetainedStore()
  var fbNodes: seq[InteractiveNode] = @[]
  var fbInput = UiInputState()
  var fbEvs: seq[UiEvent] = @[]
  reconcileAndLayout(fbTree, 400.0'f32, 300.0'f32, fbRetained, fbNodes, fbInput, fbEvs, meas)
  let fi = findNodeIndex(fbNodes, "fbImg")
  doAssert fi >= 0 and fbNodes[fi].fit == bfCover
  doAssert abs(fbNodes[fi].rect.w - 120.0'f32) < 0.01'f32 and
    abs(fbNodes[fi].rect.h - 80.0'f32) < 0.01'f32

proc testThemeExt() =
  let seed = Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8)
  let cs1 = colorSchemeFromSeed(seed, false)
  let cs2 = colorSchemeFromSeed(seed, false)
  doAssert cs1.primary == cs2.primary and cs1.surface == cs2.surface
  doAssert cs1.secondary == cs2.secondary and cs1.tertiary == cs2.tertiary
  doAssert cs1.error == cs2.error and cs1.outline == cs2.outline
  let dark = colorSchemeFromSeed(seed, true)
  doAssert dark.surface != cs1.surface and dark.background == dark.surface
  doAssert cs1.background == cs1.surface and cs1.onBackground == cs1.onSurface
  let th2 = applyColorScheme(cs1, defaultDarkTheme())
  doAssert th2.accent == cs1.primary and th2.bgApp == cs1.background
  doAssert th2.bgSurface == cs1.surface and th2.bgElevated == cs1.primaryContainer
  doAssert th2.textMain == cs1.onSurface and th2.border == cs1.outline
  doAssert th2.danger == cs1.error and th2.selectionColor.a == 90'u8
  let tt = defaultTextTheme(defaultDarkTheme())
  doAssert tt.len == 8
  doAssert abs(tt["bodyMedium"].fontSize - 14.0'f32) < 0.001'f32
  doAssert abs(tt["displayLarge"].fontSize - 57.0'f32) < 0.001'f32
  doAssert tt["displayLarge"].fontWeight == 700'i32
  doAssert abs(tt["labelSmall"].fontSize - 11.0'f32) < 0.001'f32
  let fb = Color(r: 1'u8, g: 2'u8, b: 3'u8, a: 255'u8)
  var vals = initTable[string, Color]()
  doAssert extColor(vals, "missing", fb) == fb
  let vals2 = withExtColor(vals, "brand", seed)
  doAssert extColor(vals2, "brand", fb) == seed
  doAssert extColor(vals, "brand", fb) == fb # original table untouched
  let vals3 = withExtColor(vals2, "other", fb)
  doAssert vals3.len == 2 and extColor(vals3, "brand", fb) == seed


proc pngPayloadB64(w, h: int32; rawLen: int): string =
  var raw = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
  for v in [w, h]:
    for sh in [24, 16, 8, 0]:
      raw.add(cast[char](uint8((uint32(v) shr sh) and 0xff'u32)))
  if rawLen > raw.len:
    raw.setLen(rawLen)
  encode(raw)

proc pngHeaderB64(w, h: int32): string = pngPayloadB64(w, h, 24)

proc imageSrcRectFor(asset: ImageAsset; fit: BoxFit): tuple[hasSrc: bool, src: Rect] =
  var scr = ScreenIR(schemaVersion: "2.0.0", screenId: "imgDimCache",
    refW1: 100.0'f32, refH1: 100.0'f32, images: @[asset], nodes: @[
      InteractiveNode(id: "im", kind: nkPanel, imageId: asset.id, fit: fit,
        rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
        styleNormal: VisualStyle(opacity: 1.0'f32), visible: true, baseVisible: true)])
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](),
                     makeMockTextMeasurer(), cmds)
  for c in cmds:
    case c.kind
    of cmdImage: return (c.hasSrcRect, c.srcRect)
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdPath,
       cmdLayerPush, cmdLayerPop:
      discard

proc testImageDimSniffCache() =
  let wide = pngHeaderB64(4'i32, 2'i32)
  let tall = pngHeaderB64(2'i32, 4'i32)
  doAssert wide.len == tall.len
  doAssert sniffImageSize(wide) == (4'i32, 2'i32)
  doAssert sniffImageSize(tall) == (2'i32, 4'i32)
  let asset = ImageAsset(id: "img", mimeType: "image/png", dataBase64: wide)
  # 4:2 source in 1:1 bfCover -> horizontal srcRect crop.
  let r1 = imageSrcRectFor(asset, bfCover)
  doAssert r1.hasSrc and abs(r1.src.x - 0.25'f32) < 0.001'f32 and
    abs(r1.src.y) < 0.001'f32 and abs(r1.src.w - 0.5'f32) < 0.001'f32
  doAssert imageSrcRectFor(asset, bfCover) == r1
  # Same id and payload length with new data -> cache misses and re-sniffs.
  var changed = asset
  changed.dataBase64 = tall
  let r2 = imageSrcRectFor(changed, bfCover)
  doAssert r2.hasSrc and abs(r2.src.x) < 0.001'f32 and
    abs(r2.src.y - 0.25'f32) < 0.001'f32 and abs(r2.src.h - 0.5'f32) < 0.001'f32
  # COW in-place payload mutation (same length) invalidates the cached key.
  var mutable = ImageAsset(id: "imgMut", mimeType: "image/png", dataBase64: wide)
  doAssert imageSrcRectFor(mutable, bfCover) == r1
  for i in 0 ..< mutable.dataBase64.len:
    if mutable.dataBase64[i] != tall[i]:
      mutable.dataBase64[i] = tall[i]
  doAssert mutable.dataBase64 == tall
  doAssert imageSrcRectFor(mutable, bfCover) == r2
  # FIFO eviction past the 64-entry bound recomputes correctly.
  for k in 0 ..< 70:
    let w = int32(1 + (k mod 5))
    let h = int32(1 + ((k div 5) mod 3))
    let a = ImageAsset(id: "cyc" & $k, mimeType: "image/png", dataBase64: pngHeaderB64(w, h))
    let got = imageSrcRectFor(a, bfCover)
    let exp = fitImageRect(Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
                           w, h, bfCover)
    doAssert got.hasSrc == exp.hasSrcRect and got.src == exp.srcRect
  # Persistent distinct payload buffers exercise the 64-entry count bound and
  # byte accounting: the last 64 of 70 32-byte payloads remain cached.
  var cyc = newSeq[ImageAsset](70)
  for k in 0 ..< 70:
    let w = int32(1 + (k mod 5))
    let h = int32(1 + ((k div 5) mod 3))
    cyc[k] = ImageAsset(id: "cyc2" & $k, mimeType: "image/png",
                        dataBase64: pngHeaderB64(w, h))
  for k in 0 ..< 70:
    doAssert cachedImageDimsById(cyc, cyc[k].id) ==
      (int32(1 + (k mod 5)), int32(1 + ((k div 5) mod 3)))
  let cycStats = imageDimsCacheStats()
  doAssert cycStats.entries == 64 and cycStats.bytes == 64 * 32

proc testImageDimCacheBudget() =
  let mediumRawLen = 187_500 # encodes to 250_000 base64 chars
  let smallRawLen = 75_000   # encodes to 100_000 base64 chars
  let overRawLen = 225_000   # encodes to 300_000 base64 chars (> entry cap)
  # Oversized payloads bypass the cache and still return exact dimensions.
  let overPayload = pngPayloadB64(7'i32, 3'i32, overRawLen)
  doAssert overPayload.len == 300_000 and
    overPayload.len > ImageDimsCacheMaxEntryBytes
  let before = imageDimsCacheStats()
  let overAsset = ImageAsset(id: "over", mimeType: "image/png",
                             dataBase64: overPayload)
  doAssert cachedImageDimsById([overAsset], "over") == (7'i32, 3'i32)
  let overGot = imageSrcRectFor(overAsset, bfCover)
  let overExp = fitImageRect(Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
                             7'i32, 3'i32, bfCover)
  doAssert overGot.hasSrc == overExp.hasSrcRect and overGot.src == overExp.srcRect
  doAssert imageDimsCacheStats() == before
  let emptyAsset = ImageAsset(id: "empty", mimeType: "image/png", dataBase64: "")
  doAssert cachedImageDimsById([emptyAsset], "empty") == (0'i32, 0'i32)
  doAssert imageDimsCacheStats() == before
  # Five 250 KB payloads exceed the 1 MiB thread budget; FIFO keeps the last 4.
  var medium = newSeq[ImageAsset]()
  for i in 0 ..< 5:
    medium.add(ImageAsset(id: "medium" & $i, mimeType: "image/png",
      dataBase64: pngPayloadB64(int32(i + 1), int32(i + 2), mediumRawLen)))
    doAssert medium[^1].dataBase64.len == 250_000
  for i in 0 ..< 5:
    doAssert cachedImageDimsById(medium, medium[i].id) ==
      (int32(i + 1), int32(i + 2))
  var st = imageDimsCacheStats()
  doAssert st.entries == 4 and st.bytes == 1_000_000
  doAssert st.entries <= ImageDimsCacheCap and st.bytes <= ImageDimsCacheMaxBytes
  # In-place payload mutation (same pointer/len, new content) misses validation,
  # re-sniffs, and replaces the entry without double-counting its bytes.
  let replacement = pngPayloadB64(9'i32, 8'i32, mediumRawLen)
  doAssert replacement.len == medium[4].dataBase64.len
  for i in 0 ..< replacement.len:
    if medium[4].dataBase64[i] != replacement[i]:
      medium[4].dataBase64[i] = replacement[i]
  doAssert medium[4].dataBase64 == replacement
  let statsBeforeReplace = imageDimsCacheStats()
  doAssert cachedImageDimsById(medium, medium[4].id) == (9'i32, 8'i32)
  doAssert imageDimsCacheStats() == statsBeforeReplace
  doAssert imageDimsCacheStats().bytes == 1_000_000
  # A new 250 KB payload evicts the oldest cached medium entry.
  var extra = @[ImageAsset(id: "mediumExtra", mimeType: "image/png",
    dataBase64: pngPayloadB64(6'i32, 7'i32, mediumRawLen))]
  doAssert cachedImageDimsById(extra, extra[0].id) == (6'i32, 7'i32)
  st = imageDimsCacheStats()
  doAssert st.entries == 4 and st.bytes == 1_000_000
  # Mixed sizes: 100 KB evicts the oldest 250 KB entry; next 100 KB fits; the
  # third crosses the cap by 1,424 bytes and evicts the next 250 KB entry.
  var small = @[
    ImageAsset(id: "small0", mimeType: "image/png",
               dataBase64: pngPayloadB64(1'i32, 9'i32, smallRawLen)),
    ImageAsset(id: "small1", mimeType: "image/png",
               dataBase64: pngPayloadB64(2'i32, 9'i32, smallRawLen)),
    ImageAsset(id: "small2", mimeType: "image/png",
               dataBase64: pngPayloadB64(3'i32, 9'i32, smallRawLen))]
  doAssert small[0].dataBase64.len == 100_000
  doAssert cachedImageDimsById(small, small[0].id) == (1'i32, 9'i32)
  st = imageDimsCacheStats()
  doAssert st.entries == 4 and st.bytes == 850_000
  doAssert cachedImageDimsById(small, small[1].id) == (2'i32, 9'i32)
  st = imageDimsCacheStats()
  doAssert st.entries == 5 and st.bytes == 950_000
  doAssert cachedImageDimsById(small, small[2].id) == (3'i32, 9'i32)
  st = imageDimsCacheStats()
  doAssert st.entries == 5 and st.bytes == 800_000

proc runWidgetsParityDTail*() =
  testImageFitWiring()
  testThemeExt()
  testImageDimSniffCache()
  testImageDimCacheBudget()
