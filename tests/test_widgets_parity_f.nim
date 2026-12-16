## Wave I (Icons) headless tests: fallback vector specs, wkIcon/iconButton (wkButton iconOnly)
## reconciler+draw paths (vector/glyph/image), RTL mirroring, system-first
## resolvers, and the ADR-014 button icon slot via buttonWithIcon.

import std/[math, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import core/[draw_builder, icon_fallback, interaction]
import widgets/widgets
import backends/icon_system
import app/icon_setup
import ./mocks/mock_backends

const
  RedInk = Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  PaperBg = Color(r: 240'u8, g: 244'u8, b: 248'u8, a: 255'u8)

type
  ClickCounter = ref object
    count: int

proc near(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.01'f32

proc nodeIndexById(nodes: openArray[InteractiveNode]; id: string): int =
  result = -1
  for i, n in nodes:
    if n.id == id:
      result = i
      break

proc emitManualNode(node: InteractiveNode; meas: TextMeasurer;
                    direction = ldLtr): seq[DrawCmd] =
  var scr = ScreenIR(screenId: "t", refW1: 400.0'f32, refH1: 300.0'f32,
                     minWindowW: 400.0'f32, minWindowH: 300.0'f32,
                     direction: direction,
                     backgroundColor: PaperBg, nodes: @[node])
  var input = UiInputState()
  result = @[]
  buildFrameDrawCmds(scr, input, initTable[string, seq[string]](), meas, result)

proc makeIconNode(spec: IconSpec; textColor: Color): InteractiveNode =
  InteractiveNode(
    id: "i", kind: nkIcon, visible: true, baseVisible: true,
    rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 48.0'f32, h: 24.0'f32),
    baseRect: Rect(x: 10.0'f32, y: 10.0'f32, w: 48.0'f32, h: 24.0'f32),
    styleNormal: VisualStyle(textColor: textColor, fontSize: 14.0'f32,
                             lineHeight: 18.0'f32, fontWeight: 500'i32,
                             opacity: 1.0'f32),
    icon: spec)

proc pathPoints(cmds: openArray[DrawCmd]): seq[float32] =
  result = @[]
  for c in cmds:
    case c.kind
    of cmdPath: result.add(c.points)
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
       cmdImage, cmdLayerPush, cmdLayerPop: discard

proc firstPathPointX(cmds: openArray[DrawCmd]): float32 =
  result = -1.0'f32
  for c in cmds:
    case c.kind
    of cmdPath:
      if c.points.len >= 2:
        return c.points[0]
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
       cmdImage, cmdLayerPush, cmdLayerPop: discard

proc anyTextCmd(cmds: openArray[DrawCmd]; want: string): bool =
  result = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == want:
        return true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop: discard

proc hasRedStrokeOrFill(cmds: openArray[DrawCmd]): bool =
  result = false
  for c in cmds:
    case c.kind
    of cmdPath:
      if c.strokeColor.r == 255'u8 and c.strokeColor.a == 255'u8:
        return true
      if c.pathFillColor.r == 255'u8 and c.pathFillColor.a == 255'u8:
        return true
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
       cmdImage, cmdLayerPush, cmdLayerPop: discard

proc testFallbackSpecs() =
  ## (a) Every non-none kind has in-range normalized fallback paths.
  for kind in IconKind:
    let spec = fallbackIconSpec(kind)
    doAssert spec.kind == kind and spec.source == iksVector
    doAssert near(spec.viewBoxW, 24.0'f32) and near(spec.viewBoxH, 24.0'f32)
    if kind == ikNone:
      doAssert spec.paths.len == 0
    else:
      doAssert spec.paths.len > 0, "kind " & $kind & " has no fallback paths"
      for op in spec.paths:
        doAssert op.points.len >= 4 and op.points.len mod 2 == 0
        var pi = 0
        while pi < op.points.len:
          doAssert op.points[pi] >= -0.01'f32 and op.points[pi] <= 1.01'f32,
            "kind " & $kind & " x out of range: " & $op.points[pi]
          doAssert op.points[pi + 1] >= -0.01'f32 and op.points[pi + 1] <= 1.01'f32,
            "kind " & $kind & " y out of range: " & $op.points[pi + 1]
          pi += 2
  doAssert fallbackIconSpec(ikArrowLeft).mirrorRtl
  doAssert fallbackIconSpec(ikChevronRight).mirrorRtl
  doAssert not fallbackIconSpec(ikDownload).mirrorRtl
  doAssert not fallbackIconSpec(ikSearch).mirrorRtl
  ## resolvedIconSpec recolors currentColor vector paths only.
  let wIcon = fallbackIcon("icR", ikSearch)
  let resolved = resolvedIconSpec(wIcon, RedInk)
  var sawRed = false
  for op in resolved.paths:
    if op.strokeColor == RedInk:
      sawRed = true
  doAssert sawRed
  let glyphSpec = IconSpec(kind: ikSettings, source: iksGlyph,
    codepoint: 0xE713'i32, fontRole: 1'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "",
    useCurrentColor: true, mirrorRtl: false)
  doAssert resolvedIconSpec(icon("icG", glyphSpec), RedInk).codepoint == 0xE713'i32

proc testIconReconcile() =
  ## (b) row[fallbackIcon 32px] lays out a 32x32 nkIcon node.
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  let tree = row(id = "icRow", children = @[
    fallbackIcon("ic1", ikSearch, size = 32.0'f32)])
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  let idx = nodeIndexById(nodes, "ic1")
  doAssert idx >= 0 and nodes[idx].kind == nkIcon
  doAssert near(nodes[idx].rect.w, 32.0'f32) and near(nodes[idx].rect.h, 32.0'f32),
    "icon rect " & $nodes[idx].rect.w & "x" & $nodes[idx].rect.h
  doAssert nodes[idx].icon.kind == ikSearch

proc testVectorDraw() =
  ## (c) 48x24 node: uniform square scale, centered, currentColor red.
  let meas = makeMockTextMeasurer()
  let node = makeIconNode(fallbackIconSpec(ikSearch), RedInk)
  let cmds = emitManualNode(node, meas)
  let pts = pathPoints(cmds)
  doAssert pts.len >= 4
  var minX = pts[0]; var maxX = pts[0]
  var pi = 0
  while pi + 1 < pts.len:
    minX = min(minX, pts[pi]); maxX = max(maxX, pts[pi])
    pi += 2
  doAssert maxX - minX <= 24.01'f32, "x span " & $(maxX - minX)
  doAssert minX >= 21.9'f32, "not centered, minX=" & $minX
  doAssert hasRedStrokeOrFill(cmds), "currentColor red not applied"

proc testGlyphAndImageDraw() =
  ## (d)/(e) glyph spec emits cmdText; image spec emits cmdImage + tint.
  let meas = makeMockTextMeasurer()
  let glyphSpec = IconSpec(kind: ikSettings, source: iksGlyph,
    codepoint: 0xE713'i32, fontRole: 1'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "",
    useCurrentColor: true, mirrorRtl: false)
  let glyphCmds = emitManualNode(makeIconNode(glyphSpec, RedInk), meas)
  doAssert anyTextCmd(glyphCmds, toUTF8(Rune(0xE713'i32)))
  doAssert pathPoints(glyphCmds).len == 0
  let imageSpec = IconSpec(kind: ikSearch, source: iksImage,
    codepoint: 0'i32, fontRole: 0'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "sysicon:/x/y.png",
    useCurrentColor: false, mirrorRtl: false)
  let imageCmds = emitManualNode(makeIconNode(imageSpec, RedInk), meas)
  var sawImage = false
  for c in imageCmds:
    case c.kind
    of cmdImage:
      doAssert c.imageId == "sysicon:/x/y.png"
      ## AUDIT §3.1: useCurrentColor=false keeps full-color icons untinted.
      doAssert c.tint == Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
      sawImage = true
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
       cmdPath, cmdLayerPush, cmdLayerPop: discard
  doAssert sawImage

proc testRtlMirror() =
  ## (f) mirrorRtl spec flips first path point in RTL (rect-mirrored sum).
  let meas = makeMockTextMeasurer()
  let node = makeIconNode(fallbackIconSpec(ikArrowLeft), RedInk)
  let ltrX = firstPathPointX(emitManualNode(node, meas, ldLtr))
  let rtlX = firstPathPointX(emitManualNode(node, meas, ldRtl))
  doAssert ltrX >= 0.0'f32 and rtlX >= 0.0'f32
  doAssert not near(ltrX, rtlX), "RTL did not flip: " & $ltrX
  doAssert near(ltrX + rtlX, 2.0'f32 * 10.0'f32 + 48.0'f32),
    "mirror sum " & $(ltrX + rtlX) & " != 68"

proc testIconButton() =
  ## (g) iconButton: 48px nkButton, svgPaths, a11y label, click fires onPress.
  let meas = makeMockTextMeasurer()
  let counter = ClickCounter(count: 0)
  let ib = iconButton("ib1", fallbackIconSpec(ikSettings), "Settings",
                      onPress = proc () {.closure.} = inc counter.count)
  let tree = row(id = "ibRow", children = @[ib])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
  let idx = nodeIndexById(nodes, "ib1")
  doAssert idx >= 0 and nodes[idx].kind == nkButton
  doAssert near(nodes[idx].rect.w, 48.0'f32) and near(nodes[idx].rect.h, 48.0'f32),
    "iconButton rect " & $nodes[idx].rect.w & "x" & $nodes[idx].rect.h
  doAssert nodes[idx].svgPaths.len > 0
  doAssert nodes[idx].a11yLabel == "Settings"
  let r = nodes[idx].rect
  input.mouseX = r.x + r.w * 0.5'f32
  input.mouseY = r.y + r.h * 0.5'f32
  input.mouseDown = true; input.mouseJustPressed = true
  updateInteraction(nodes, input, evs)
  input.mouseDown = false; input.mouseJustPressed = false
  input.mouseJustReleased = true
  updateInteraction(nodes, input, evs)
  input.mouseJustReleased = false
  var router = initWidgetEventRouter()
  collectWidgetClosures(tree, router)
  discard dispatchEvents(router, evs)
  doAssert counter.count == 1, "onPress fired " & $counter.count & " times"

proc testSystemResolvers() =
  ## (h) System-first resolution never crashes; fallback path is exact.
  discard windowsIconCodepoint(ikSettings)
  discard linuxIconThemeName(ikSearch)
  discard findLinuxIconFile("system-search")
  # BE-02: SF Symbol names cover every icon kind; sf: asset decoding is exact.
  doAssert sfSymbolName(ikNone) == ""
  doAssert sfSymbolName(ikSettings) == "gearshape"
  doAssert sfSymbolName(ikChevronRight) == "chevron.right"
  for kind in IconKind:
    if kind == ikNone:
      doAssert sfSymbolName(kind) == ""
    else:
      doAssert sfSymbolName(kind).len > 0, "missing SF Symbol for " & $kind
  let sfSpec = IconSpec(kind: ikSettings, source: iksImage,
    codepoint: 0'i32, fontRole: 0'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "sf:gearshape:aGVsbG8=",
    useCurrentColor: false, mirrorRtl: false)
  let (sfOk, asset) = systemIconAsset(sfSpec)
  doAssert sfOk and asset.mimeType == "image/png" and asset.dataBase64 == "aGVsbG8="
  let badSf = IconSpec(kind: ikSettings, source: iksImage,
    codepoint: 0'i32, fontRole: 0'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "sf:gearshape",
    useCurrentColor: false, mirrorRtl: false)
  doAssert not systemIconAsset(badSf).ok
  let (found, spec) = resolveSystemIcon(ikSettings)
  if found:
    doAssert spec.source in {iksGlyph, iksImage}
    if spec.source == iksImage:
      discard systemIconAsset(spec)
      var scr = ScreenIR(screenId: "t", refW1: 400.0'f32, refH1: 300.0'f32,
                         minWindowW: 400.0'f32, minWindowH: 300.0'f32)
      doAssert ensureIconAsset(scr, spec)
      doAssert scr.images.len == 1
      doAssert ensureIconAsset(scr, spec) and scr.images.len == 1
  let fb = resolveIcon(ikSettings, preferSystem = false)
  doAssert fb.kind == ikSettings and fb.source == iksVector and fb.paths.len > 0
  let anySpec = resolveIcon(ikMenu)
  doAssert anySpec.kind in {ikMenu, ikNone}
  if anySpec.kind == ikMenu:
    doAssert anySpec.source in {iksVector, iksGlyph, iksImage}

proc testButtonWithIcon() =
  ## (i) buttonWithIcon fills the ADR-014 slot; glyph specs stay vector-only.
  let meas = makeMockTextMeasurer()
  let w = buttonWithIcon("bi1", fallbackIconSpec(ikCheck), text = "Ação")
  doAssert w.kind == wkButton and w.iconPaths.len > 0
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(w, 400.0'f32, 200.0'f32, retained, nodes, input, evs, meas)
  let idx = nodeIndexById(nodes, "bi1")
  doAssert idx >= 0 and nodes[idx].kind == nkButton
  doAssert nodes[idx].svgPaths.len > 0
  let glyphSpec = IconSpec(kind: ikSettings, source: iksGlyph,
    codepoint: 0xE713'i32, fontRole: 1'i32, paths: @[],
    viewBoxW: 24.0'f32, viewBoxH: 24.0'f32, imageId: "",
    useCurrentColor: true, mirrorRtl: false)
  doAssert buttonWithIcon("bi2", glyphSpec, text = "Glyph").iconPaths.len == 0

proc runWidgetsParityFTests*() =
  testFallbackSpecs()
  testIconReconcile()
  testVectorDraw()
  testGlyphAndImageDraw()
  testRtlMirror()
  testIconButton()
  testSystemResolvers()
  testButtonWithIcon()
  echo "test_widgets_parity_f.nim passed (icon fallback specs, nkIcon draw glyph/vector/image, RTL mirror, iconButton click, system resolvers, button icon slot)."

when isMainModule:
  runWidgetsParityFTests()
