## Headless CPU software renderer & stb_image golden-pixel tests (Phase 7).
## Requires zero display server or GPU.

import std/[json, tables]
import contracts/[draw_cmd, events, geometry, layout_ext_types, nodes, style]
import core/[anchor_solver, draw_builder, ir_loader]
import backends/[font_stb, image_stb, render_software, render_software_cache, visual_math]
import ./mocks/mock_backends

const
  EmbeddedFont = staticRead("../src/vendor/fonts/Inter-Regular.ttf")
  # Valid 2x2 red/green/blue/yellow RGBA PNG
  TinyPngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR42mP8z8Dwn4EIwDiqBgAACRcD/58wL2wAAAAASUVORK5CYII="

proc pxAt(surf: SoftwareSurface; x, y: int32): Color =
  let off = (int(y) * int(surf.width) + int(x)) * 4
  result = Color(r: surf.rgba[off], g: surf.rgba[off + 1],
                 b: surf.rgba[off + 2], a: surf.rgba[off + 3])

proc testImageDecoderAndMath() =
  let img = decodeBase64Image(TinyPngB64)
  doAssert img.width == 2'i32 and img.height == 2'i32
  doAssert img.rgba.len == 16
  doAssert img.rgba[0] > 200'u8 and img.rgba[3] == 255'u8
  # Phase 18.3: GIF (first frame only) — standard 1x1 transparent GIF.
  let gif = decodeBase64Image("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")
  doAssert gif.width == 1'i32 and gif.height == 1'i32 and gif.rgba.len == 4
  doAssert gif.rgba[3] == 0'u8
  # JPEG: 2x2 red/green/blue/yellow at quality 95 (lossy: assert dominant channels).
  let jpg = decodeBase64Image("/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAIBAQEBAQIBAQECAgICAgQDAgICAgUEBAMEBgUGBgYFBgYGBwkIBgcJBwYGCAsICQoKCgoKBggLDAsKDAkKCgr/2wBDAQICAgICAgUDAwUKBwYHCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgr/wAARCAAgACADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD4vooor+Uz/fw/Siiiiv5bP+Fc/Buiiiv+0w/1YP7FKKKK/wCAM/qg/9k=")
  doAssert jpg.width == 32'i32 and jpg.height == 32'i32 and jpg.rgba.len == 4096
  let tlOff = (8 * 32 + 8) * 4
  doAssert jpg.rgba[tlOff] > 180'u8 and jpg.rgba[tlOff + 1] < 90'u8 # top-left quadrant ≈ red
  let brOff = (24 * 32 + 24) * 4
  doAssert jpg.rgba[brOff] > 180'u8 and jpg.rgba[brOff + 1] > 180'u8 # bottom-right ≈ yellow
  # Corrupt buffer raises catchable IOError, never crashes.
  var corruptRaised = false
  try:
    discard decodeImageBytes("not an image")
  except IOError:
    corruptRaised = true
  doAssert corruptRaised

  # Triangulate a concave L-shape polygon -> must yield >= 4 triangles (24 floats)
  let concaveL = [0.0'f32, 0.0'f32, 100.0'f32, 0.0'f32, 100.0'f32, 30.0'f32,
                  30.0'f32, 30.0'f32, 30.0'f32, 100.0'f32, 0.0'f32, 100.0'f32]
  let tris = triangulatePolygon(concaveL)
  doAssert tris.len == 24
  let strokes = buildStrokeQuads([0.0'f32, 0.0'f32, 40.0'f32, 0.0'f32], false, 4.0'f32)
  doAssert strokes.len == 12

proc triReference(pts: openArray[float32]): seq[float32] =
  ## Naive reference ear clipping (pre-optimization implementation) to pin
  ## exact triangle order/coordinates after the linked-ring optimization.
  let nVerts = pts.len div 2
  if nVerts < 3: return @[]
  var verts: seq[int] = @[]
  var area = 0.0'f32
  for i in 0 ..< nVerts:
    verts.add(i)
    let j = (i + 1) mod nVerts
    area += pts[i * 2] * pts[j * 2 + 1] - pts[j * 2] * pts[i * 2 + 1]
  if nVerts > 3 and abs(pts[0] - pts[(nVerts - 1) * 2]) < 0.01'f32 and
     abs(pts[1] - pts[(nVerts - 1) * 2 + 1]) < 0.01'f32:
    verts.setLen(nVerts - 1)
  if verts.len < 3: return @[]
  let windingSign = if area >= 0.0'f32: 1.0'f32 else: -1.0'f32
  result = newSeqOfCap[float32]((verts.len - 2) * 6)
  var guard = 0
  while verts.len > 3 and guard < verts.len * verts.len:
    inc guard
    var clipped = false
    for idx in 0 ..< verts.len:
      let iPrev = verts[(idx + verts.len - 1) mod verts.len]
      let iCurr = verts[idx]
      let iNext = verts[(idx + 1) mod verts.len]
      let ax = pts[iPrev * 2]; let ay = pts[iPrev * 2 + 1]
      let bx = pts[iCurr * 2]; let by = pts[iCurr * 2 + 1]
      let cx = pts[iNext * 2]; let cy = pts[iNext * 2 + 1]
      if ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) * windingSign <= 0.0'f32: continue
      var hasInside = false
      for k in verts:
        if k == iPrev or k == iCurr or k == iNext: continue
        let px = pts[k * 2]; let py = pts[k * 2 + 1]
        let c1 = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
        let c2 = (cx - bx) * (py - by) - (cy - by) * (px - bx)
        let c3 = (ax - cx) * (py - cy) - (ay - cy) * (px - cx)
        if (c1 >= 0.0'f32 and c2 >= 0.0'f32 and c3 >= 0.0'f32) or
           (c1 <= 0.0'f32 and c2 <= 0.0'f32 and c3 <= 0.0'f32):
          hasInside = true; break
      if not hasInside:
        result.add([ax, ay, bx, by, cx, cy])
        verts.delete(idx)
        clipped = true
        break
    if not clipped: break
  if verts.len == 3:
    let a = verts[0]; let b = verts[1]; let c = verts[2]
    result.add([pts[a * 2], pts[a * 2 + 1], pts[b * 2], pts[b * 2 + 1], pts[c * 2], pts[c * 2 + 1]])

proc testTriangulationGoldenOrder() =
  let cases = [
    @[0.0'f32, 0.0'f32, 100.0'f32, 0.0'f32, 100.0'f32, 30.0'f32,
      30.0'f32, 30.0'f32, 30.0'f32, 100.0'f32, 0.0'f32, 100.0'f32],
    @[0.0'f32, 0.0'f32, 100.0'f32, 0.0'f32, 100.0'f32, 100.0'f32,
      0.0'f32, 100.0'f32, 0.0'f32, 0.0'f32],
    @[0.0'f32, 0.0'f32, 0.0'f32, 100.0'f32, 30.0'f32, 100.0'f32,
      30.0'f32, 30.0'f32, 100.0'f32, 30.0'f32, 100.0'f32, 0.0'f32],
    @[0.0'f32, 0.0'f32, 50.0'f32, 0.0'f32, 100.0'f32, 0.0'f32,
      100.0'f32, 40.0'f32, 60.0'f32, 40.0'f32, 60.0'f32, 90.0'f32,
      20.0'f32, 90.0'f32, 20.0'f32, 40.0'f32, 0.0'f32, 40.0'f32]
  ]
  for pts in cases:
    let first = triangulatePolygon(pts)
    let cached = triangulatePolygon(pts)
    doAssert first == cached and first == triReference(pts),
      "triangulatePolygon must preserve exact triangle order/coordinates"
  var into: seq[float32] = @[]
  buildStrokeQuadsInto(into, [0.0'f32, 0.0'f32, 40.0'f32, 0.0'f32],
                       false, 4.0'f32, 1'i32, 1'i32, [6.0'f32, 3.0'f32])
  let cachedStroke = buildStrokeQuads([0.0'f32, 0.0'f32, 40.0'f32, 0.0'f32],
                                      false, 4.0'f32, 1'i32, 1'i32, [6.0'f32, 3.0'f32])
  doAssert into == cachedStroke, "buildStrokeQuadsInto/cache must match exactly"

proc testDecodedAssetCacheReuse() =
  let img1 = decodedAssetCached("asset-id", TinyPngB64)
  let img2 = decodedAssetCached("asset-id", TinyPngB64)
  doAssert img1 != nil and img2 != nil
  doAssert cast[pointer](img1) == cast[pointer](img2),
    "same id+payload must reuse the cached decoded image"
  let gifB64 = "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
  let img3 = decodedAssetCached("asset-id", gifB64)
  doAssert img3 != nil and img3.width == 1'i32 and img3.height == 1'i32
  doAssert cast[pointer](img3) != cast[pointer](img1),
    "changed payload for the same id must re-decode"
  let a = decodedAssetCached("other-id", TinyPngB64)
  doAssert a != nil and cast[pointer](a) != cast[pointer](img3)

proc testGoldenPixelsCpuRenderer() =
  let suite = parseJson(readFile("spec/conformance/test_phase7_visuals_v2.json"))
  var screen = parseScreenIrJson(suite["screen"])
  for i in 0 .. screen.images.high:
    if screen.images[i].id == "badgePng":
      screen.images[i].dataBase64 = TinyPngB64
  resolveAnchors(screen, 500.0'f32, 320.0'f32)

  var listRows = initTable[string, seq[string]]()
  listRows["customList"] = @["Alpha Ação", "Beta €100", "Gamma Über", "Delta"]
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].id == "customList":
      screen.nodes[i].list.itemCount = 4'i32

  let font = initFontEngine(EmbeddedFont)
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), listRows, makeMockTextMeasurer(), cmds)
  let surf = renderToRgba(500'i32, 320'i32, screen.backgroundColor, cmds, font, screen.images)
  doAssert surf.rgba.len == 500 * 320 * 4

  # 1. Left border (4px green) and bottom border (2px blue) on heroCard (40,40,300x120)
  let leftBorderPx = surf.pxAt(41'i32, 100'i32)
  doAssert leftBorderPx.g > 150'u8 and leftBorderPx.r < 40'u8
  let botBorderPx = surf.pxAt(180'i32, 159'i32)
  doAssert botBorderPx.b > 200'u8 and botBorderPx.g < 150'u8
  # 2. Top edge has border=0 so linear gradient starts bright near top
  let gradLeft = surf.pxAt(55'i32, 60'i32)
  let gradRight = surf.pxAt(320'i32, 60'i32)
  doAssert gradLeft.b > gradRight.b and gradRight.r > gradLeft.r
  # 3. Drop shadow below heroCard darkened relative to background
  let bgPx = surf.pxAt(10'i32, 10'i32)
  let shadowPx = surf.pxAt(180'i32, 170'i32)
  doAssert shadowPx.r <= bgPx.r and shadowPx.b <= bgPx.b
  # 4. PNG image + SVG triangle overlay inside logoBox (360,40,64x64) -> center hits SVG teal fill
  let svgCenter = surf.pxAt(392'i32, 80'i32)
  doAssert svgCenter.g > 180'u8 and svgCenter.b > 180'u8
  # 5. Custom violet scrollbar thumb at x=330, y=220 inside customList
  let sbThumb = surf.pxAt(330'i32, 220'i32)
  doAssert sbThumb.r > bgPx.r and sbThumb.b > bgPx.b

proc testBoxFitSoftwarePixels() =
  let img = ImageAsset(id: "fitTiny", mimeType: "image/png", dataBase64: TinyPngB64)
  let clear = Color(r: 10'u8, g: 20'u8, b: 30'u8, a: 255'u8)
  for fit in [bfContain, bfCover]:
    var scr = ScreenIR(schemaVersion: "2.0.0", screenId: "fitSoft",
      refW1: 100.0'f32, refH1: 50.0'f32, backgroundColor: clear,
      images: @[img], nodes: @[
        InteractiveNode(id: "fitIm", kind: nkPanel, imageId: "fitTiny", fit: fit,
          rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 50.0'f32),
          styleNormal: VisualStyle(opacity: 1.0'f32),
          visible: true, baseVisible: true)])
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](),
                       makeMockTextMeasurer(), cmds)
    let surf = renderToRgba(100'i32, 50'i32, clear, cmds, nil, scr.images)
    if fit == bfContain:
      # 2x2 source in 100x50 box: contain draws centered 50x50, so x=5 is bg.
      let side = surf.pxAt(5'i32, 25'i32)
      doAssert side == clear, "contain should letterbox outside center square"
      let mid = surf.pxAt(50'i32, 25'i32)
      doAssert mid.a == 255'u8 and (mid.r != clear.r or mid.g != clear.g or mid.b != clear.b)
    else:
      # cover fills the entire 100x50 destination via UV crop.
      let edge = surf.pxAt(2'i32, 25'i32)
      doAssert edge.a == 255'u8 and (edge.r != clear.r or edge.g != clear.g or edge.b != clear.b)

proc runSoftwareRenderTests*() =
  testImageDecoderAndMath()
  testTriangulationGoldenOrder()
  testDecodedAssetCacheReuse()
  testGoldenPixelsCpuRenderer()
  testBoxFitSoftwarePixels()
  echo "test_software_render.nim passed (stb_image PNG/JPEG/GIF, SDF 4-corner/edge, shadow, gradient, SVG, BoxFit, CPU pixels)."

when isMainModule:
  runSoftwareRenderTests()
