## Tail coverage for tests/test_widgets_parity_d.nim (image fit, theme extensions).

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, layout_ext_types, nodes]
import core/[draw_builder, interaction, widgets_forms]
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


proc runWidgetsParityDTail*() =
  testImageFitWiring()
  testThemeExt()
