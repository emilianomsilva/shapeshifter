## Live extractor tail fixtures for tests/test_extractor_cdp.nim.

import std/[json, strutils, tables]
import contracts/[draw_cmd, events, geometry, nodes, scene_types]
import core/[anchor_solver, draw_builder, interaction, ir_loader, scene3d]
import backends/render_software
import widgets/widgets
import extractor/[extractor_main, ir_validator]
import ./extractor_cdp_support
import ./mocks/mock_backends

proc testScenes2D3DAndLightThemeParity() =
  let outPath = "build/scenes_2d_3d.ssir.json"
  var opts = defaultExtractOptions("tests/fixtures/scenes_2d_3d.html", outPath)
  runExtract(opts)
  let errs = validateIrFile(outPath)
  doAssert errs.len == 0, "scenes_2d_3d IR validation failed:\n" & errs.join("\n")

  let ir = parseJson(readFile(outPath))
  doAssert ir.hasKey("themeTokens") and ir.hasKey("lightThemeTokens")
  doAssert not ir["lightThemeTokens"].hasKey("accentActive"), "Omitted CSS var leaked into lightThemeTokens!"
  let darkTh = parseThemeFromJson(readFile(outPath), useLightKey = false)
  let lightTh = parseThemeFromJson(readFile(outPath), useLightKey = true)
  doAssert darkTh.bgApp.r < 30'u8 and lightTh.bgApp.r > 235'u8
  doAssert lightTh.accentActive.g > lightTh.accentActive.r # DefaultLightTheme preserved instead of dark fallback!

  var screen = parseScreenIr(readFile(outPath))
  resolveAnchors(screen, 1000.0'f32, 700.0'f32)
  let s2Idx = findNodeIndex(screen.nodes, "stage2d")
  let s3Idx = findNodeIndex(screen.nodes, "stage3d")
  doAssert s2Idx >= 0 and screen.nodes[s2Idx].hasScene2d
  doAssert s3Idx >= 0 and screen.nodes[s3Idx].hasScene3d
  doAssert screen.nodes[s2Idx].scene2d.root.children.len == 4
  doAssert screen.nodes[s3Idx].scene3d.meshes.len == 5
  doAssert screen.nodes[s3Idx].scene3d.meshes[1].geometry == g3Torus
  doAssert screen.nodes[s3Idx].scene3d.meshes[1].children[0].geometry == g3Icosphere

  # Switch to extracted Light theme + open <select> popup -> verify light popup surface & crisp 2D+3D pixels
  applyThemeToScreen(screen, lightTh)
  let selIdx = findNodeIndex(screen.nodes, "selSceneMode")
  doAssert selIdx >= 0
  screen.nodes[selIdx].form.open = true

  let meas = makeMockTextMeasurer()
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), meas, cmds, 1000.0'f32, 700.0'f32)
  var surf = renderToRgba(1000'i32, 700'i32, screen.backgroundColor, cmds)
  renderScene3DViewportsSoft(screen.nodes, surf.rgba, 1000'i32, 700'i32)

  # Sample open <select> dropdown popup below selSceneMode -> light bg (> 220), NOT dark (#0f172a)
  let sr = screen.nodes[selIdx].rect
  let py = clamp(int(sr.y + sr.h + 12.0'f32), 0, 699)
  let px = clamp(int(sr.x + sr.w * 0.8'f32), 0, 999)
  let off = (py * 1000 + px) * 4
  doAssert surf.rgba[off] > 180'u8 and surf.rgba[off + 1] > 180'u8, "Light <select> popup remained dark!"

  # Sample stage3d viewport center -> should contain rendered 3D geometry pixels distinct from stage3d clearColor
  let vp3 = screen.nodes[s3Idx].rect
  let c3 = screen.nodes[s3Idx].scene3d.clearColor
  var diff3d = 0
  for y in countup(int(vp3.y + 20.0'f32), int(vp3.y + vp3.h - 20.0'f32), 6):
    for x in countup(int(vp3.x + 20.0'f32), int(vp3.x + vp3.w - 20.0'f32), 6):
      let o = (y * 1000 + x) * 4
      if abs(int(surf.rgba[o]) - int(c3.r)) + abs(int(surf.rgba[o + 1]) - int(c3.g)) +
         abs(int(surf.rgba[o + 2]) - int(c3.b)) > 20:
        inc diff3d
  doAssert diff3d > 200, "Expected Chrome CLI stage3d meshes in CPU framebuffer, got " & $diff3d

## Phase 18.4: ss-sprite src inlining (local file baked; remote URL dropped).
proc testSpriteImageInlining() =
  var warnings: seq[string] = @[]
  let ir = extractFixtureWithWarnings("tests/fixtures/sprite_image_inlining.html", warnings)
  var screen = parseScreenIrJson(ir)
  let sIdx = findNodeIndex(screen.nodes, "stage")
  doAssert sIdx >= 0 and screen.nodes[sIdx].hasScene2d
  let kids = screen.nodes[sIdx].scene2d.root.children
  doAssert kids.len == 2
  doAssert kids[0].id == "localImg" and kids[0].imageId.startsWith("img_sprite_"), kids[0].imageId
  doAssert kids[1].id == "remoteImg" and kids[1].imageId.len == 0
  var foundAsset = false
  for img in screen.images:
    if img.id == kids[0].imageId and img.dataBase64.len > 0 and img.mimeType == "image/png":
      foundAsset = true
  doAssert foundAsset
  doAssert hasWarning(warnings, "Sprite image 'remoteImg'") and hasWarning(warnings, "remote")

proc testLiveWidgetHintHydration() =
  let p10 = parseScreenIr(readFile("build/cloud_pipeline_p10.ssir.json"))
  var hasFlexHint = false
  for n in p10.nodes:
    if n.widgetHint.hasHint and n.widgetHint.widgetKind in ["row", "column", "wrap"]:
      hasFlexHint = true
  doAssert hasFlexHint, "Expected live Chrome CDP extraction to emit flex widgetHint"
  var actions = initTable[string, proc () {.closure.}]()
  let tree = hydrateWidgetTree(p10, actions, defaultDarkTheme())
  var ret = initRetainedStore(); var nodes: seq[InteractiveNode] = @[]
  var inp = UiInputState(); var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 1120.0'f32, 740.0'f32, ret, nodes, inp, evs, makeMockTextMeasurer())
  doAssert nodes.len >= p10.nodes.len

proc runExtractorCdpTail*() =
  testScenes2D3DAndLightThemeParity()
  testSpriteImageInlining()
  testLiveWidgetHintHydration()
