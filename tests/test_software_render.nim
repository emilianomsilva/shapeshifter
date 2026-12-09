## Headless CPU software renderer & stb_image golden-pixel tests (Phase 7).
## Requires zero display server or GPU.

import std/[json, tables]
import contracts/[draw_cmd, events, geometry]
import core/[anchor_solver, draw_builder, ir_loader]
import backends/[font_stb, image_stb, render_software, visual_math]
import ./mocks/mock_backends

const
  EmbeddedFont = staticRead("../assets/fonts/Inter-Regular.ttf")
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

  # Triangulate a concave L-shape polygon -> must yield >= 4 triangles (24 floats)
  let concaveL = [0.0'f32, 0.0'f32, 100.0'f32, 0.0'f32, 100.0'f32, 30.0'f32,
                  30.0'f32, 30.0'f32, 30.0'f32, 100.0'f32, 0.0'f32, 100.0'f32]
  let tris = triangulatePolygon(concaveL)
  doAssert tris.len == 24
  let strokes = buildStrokeQuads([0.0'f32, 0.0'f32, 40.0'f32, 0.0'f32], false, 4.0'f32)
  doAssert strokes.len == 12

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

proc runSoftwareRenderTests*() =
  testImageDecoderAndMath()
  testGoldenPixelsCpuRenderer()
  echo "test_software_render.nim passed (stb_image PNG, SDF 4-corner/edge, shadow, gradient, SVG, CPU pixels)."

when isMainModule:
  runSoftwareRenderTests()
