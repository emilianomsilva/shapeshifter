## Shared helpers and IR-loader test coverage for tests/test_direct_coverage.nim.

import std/[json, math]
import contracts/[animation_types, draw_cmd, geometry, layout_types, nodes, reactive_types, scene_types, style]
import core/[ir_loader_scene, ir_loader_v2, ir_loader_widgets]

const
  Black* = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  White* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)

proc near*(a, b: float32): bool {.inline.} =
  abs(a - b) < 0.02'f32

template expectValueError*(body: untyped) =
  block:
    var raised = false
    try:
      body
    except ValueError:
      raised = true
    doAssert raised

proc pathInfo*(c: DrawCmd): tuple[points: seq[float32], stroke: Color, strokeWidth: float32] =
  case c.kind
  of cmdPath: (c.points, c.strokeColor, c.strokeWidth)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    (@[], Color(), 0.0'f32)

proc textInfo*(c: DrawCmd): tuple[text: string, fontRole: int32, fontSize: float32] =
  case c.kind
  of cmdText: (c.text, c.fontRole, c.fontSize)
  of cmdRect, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
     cmdLayerPush, cmdLayerPop:
    ("", 0'i32, 0.0'f32)

proc imageInfo*(c: DrawCmd): tuple[srcRect: Rect, tint: Color] =
  case c.kind
  of cmdImage: (c.srcRect, c.tint)
  of cmdRect, cmdText, cmdPath, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
     cmdLayerPush, cmdLayerPop:
    (Rect(), Color())

proc testIrLoaderScene() =
  let s2 = parseScene2DSpec(parseJson("""{"width":320,"height":240,
    "clearColor":{"r":1,"g":2,"b":3,"a":4},"cameraX":5,"cameraY":-3,"cameraZoom":2,
    "cameraRotRad":0.5,"root":{"id":"root","kind":"circle","visible":false,"x":4,"y":5,
    "scaleX":2,"color":{"r":255,"g":0,"b":0,"a":255},"blend":"additive","zIndex":7,
    "points":[1,2.5,3],"imageId":"img",
    "children":[{"id":"child","kind":"linestrip","strokeWidth":2}]}}"""))
  doAssert near(s2.width, 320.0'f32) and near(s2.height, 240.0'f32) and
           near(s2.cameraX, 5.0'f32) and near(s2.cameraZoom, 2.0'f32)
  doAssert s2.root.kind == s2Circle and not s2.root.visible
  doAssert near(s2.root.scaleX, 2.0'f32) and near(s2.root.scaleY, 1.0'f32)
  doAssert s2.root.color.r == 255'u8 and s2.root.blend == bmAdditive and
           s2.root.zIndex == 7 and s2.root.points.len == 3
  doAssert s2.root.children.len == 1 and s2.root.children[0].kind == s2LineStrip and
           near(s2.root.children[0].strokeWidth, 2.0'f32)
  let fallback2 = parseScene2DSpec(parseJson("""{"root":{"kind":"nope","blend":"weird"}}"""))
  doAssert fallback2.root.kind == s2Container and fallback2.root.blend == bmNormal and
           near(fallback2.cameraZoom, 1.0'f32)
  let nil2 = parseScene2DSpec(nil)
  doAssert nil2.root.id == "" and near(nil2.cameraZoom, 1.0'f32)
  let s3 = parseScene3DSpec(parseJson("""{"clearColor":{"r":8,"g":13,"b":24,"a":255},
    "camera":{"px":1,"fovDeg":60},"dirLight":{"intensity":2,
    "color":{"r":255,"g":255,"b":255,"a":255}},
    "ambientColor":{"r":1,"g":2,"b":3,"a":4},
    "meshes":[{"id":"m","geometry":"torus","px":2,"sx":3,"castShadow":true,
      "material":{"baseColor":{"r":16,"g":185,"b":129,"a":255},"metallic":0.8,
        "wireframe":true,"ambientStrength":0.1},
      "customVerts":[{"px":1,"py":2,"pz":3,"u":0.5,"v":0.25}],
      "customIndices":[0,5,99]},
      {"id":"bad","geometry":"weird","customIndices":[]}]}"""))
  doAssert near(s3.camera.px, 1.0'f32) and near(s3.camera.py, 1.8'f32) and
           near(s3.camera.fovDeg, 60.0'f32) and near(s3.dirLight.intensity, 2.0'f32)
  let m = s3.meshes[0]
  doAssert m.geometry == g3Torus and m.castShadow and m.material.wireframe and
           near(m.material.metallic, 0.8'f32) and near(m.material.ambientStrength, 0.1'f32)
  doAssert m.customVerts.len == 1 and near(m.customVerts[0].ny, 1.0'f32) and
           m.customIndices == @[0'u32]
  doAssert s3.meshes[1].geometry == g3Box
  let nil3 = parseScene3DSpec(nil)
  doAssert nil3.camera.py == 0.0'f32 and nil3.camera.fovDeg == 0.0'f32 and
           nil3.meshes.len == 0

proc testIrLoaderV2() =
  doAssert numF32(nil) == 0.0'f32 and numF32(parseJson("3")) == 3.0'f32 and
           numF32(parseJson("2.5")) == 2.5'f32
  expectValueError: discard numF32(parseJson("\"x\""))
  let col = parseColor(parseJson("""{"r":10,"g":20,"b":30,"a":40}"""))
  doAssert col.r == 10'u8 and col.a == 40'u8
  expectValueError: discard parseColor(parseJson("""{"r":256,"g":0,"b":0,"a":0}"""))
  doAssert near(parseTransform2D(parseJson("""{"translateX":5,"translateY":-2,"scaleX":2,"scaleY":3}""")).translateX, 5.0'f32) and
    near(parseTransform2D(parseJson("""{"translateX":5,"translateY":-2,"scaleX":2,"scaleY":3}""")).scaleY, 3.0'f32) and
    parseTransform2D(parseJson("""{"translateX":5,"translateY":-2,"scaleX":2,"scaleY":3}""")).rotationRad == 0.0'f32
  let cb = parseCubicBezier(parseJson("""{"x1":0.2,"y1":0.1,"x2":0.8,"y2":0.9}"""))
  doAssert near(cb.x2, 0.8'f32)
  expectValueError: discard parseCubicBezier(parseJson("""{"x1":1.5,"y1":0,"x2":0.5,"y2":1}"""))
  doAssert i32Clamped(parseJson("""{"n":999999999999}"""), "n") == high(int32)
  doAssert i32Clamped(parseJson("""{}"""), "n", 7'i32) == 7'i32
  let trans = parseTransitions(parseJson("""[{"property":"opacity","durationSec":-1,
    "delaySec":0.2,"timing":{"x1":0,"y1":0,"x2":1,"y2":1}},5]"""))
  doAssert trans.len == 1 and trans[0].property == tpOpacity and trans[0].durationSec == 0.0'f32 and
           near(trans[0].delaySec, 0.2'f32)
  expectValueError: discard parseTransitions(parseJson("""[{"property":"bogus","durationSec":1,
    "delaySec":0,"timing":{"x1":0,"y1":0,"x2":1,"y2":1}}]"""))
  let defs = parseKeyframeDefs(parseJson("""[{"name":"fade","stops":[
    {"offset":-2,"opacity":5,"bgColor":{"r":1,"g":2,"b":3,"a":4}},
    {"offset":3,"transform":{"translateX":1,"translateY":0,"scaleX":1,"scaleY":1}}]}]"""))
  doAssert defs.len == 1 and defs[0].stops.len == 2 and defs[0].stops[0].offset == 0.0'f32 and
           defs[0].stops[0].opacity == 1.0'f32 and defs[0].stops[0].hasBgColor and
           not defs[0].stops[0].hasBorderColor and defs[0].stops[1].offset == 1.0'f32 and
           defs[0].stops[1].hasTransform and near(defs[0].stops[1].transform.translateX, 1.0'f32)
  let anim = parseAnimationSpec(parseJson("""{"name":"spin","durationSec":2,"delaySec":0.5,
    "iterationCount":-1,"direction":"alternate","fillMode":"both",
    "timing":{"x1":0,"y1":0,"x2":1,"y2":1},"paused":true}"""))
  doAssert anim.name == "spin" and anim.iterationCount == -1.0'f32 and
           anim.direction == adAlternate and anim.fillMode == afBoth and anim.paused
  let ov = parseOverlaySpec(parseJson("""{"kind":"popover","triggerId":"btn",
    "closeOnClickOutside":true,"closeOnEsc":true,"trapFocus":false,
    "backdropColor":{"r":0,"g":0,"b":0,"a":128},
    "openTransform":{"translateX":0,"translateY":0,"scaleX":1,"scaleY":1},
    "closedTransform":{"translateX":0,"translateY":4,"scaleX":1,"scaleY":1}}"""))
  doAssert ov.kind == okPopover and ov.triggerId == "btn" and ov.closeOnEsc and
           near(ov.closedTransform.translateY, 4.0'f32)
  doAssert parseOverlayKind("modal") == okModal
  expectValueError: discard parseOverlayKind("nope")
  let ta = parseTextAreaSpec(parseJson("""{"showLineNumbers":true,"wordWrap":false,
    "gutterWidth":-5,"lineNumberBgColor":{"r":1,"g":2,"b":3,"a":4},
    "lineNumberColor":{"r":5,"g":6,"b":7,"a":8},"currentLineHighlight":true}"""))
  doAssert ta.showLineNumbers and not ta.wordWrap and ta.gutterWidth == 0.0'f32 and
           ta.currentLineHighlight
  let taDef = parseTextAreaSpec(parseJson("""{"lineNumberBgColor":{"r":1,"g":2,"b":3,"a":4},
    "lineNumberColor":{"r":5,"g":6,"b":7,"a":8}}"""))
  doAssert taDef.wordWrap and not taDef.showLineNumbers
  let spans = parseRichSpans(parseJson("""[{"text":"Ação","bold":true,"href":"/x",
    "color":{"r":1,"g":2,"b":3,"a":4}},7,{"text":"€100","code":true}]"""))
  doAssert spans.len == 2 and spans[0].bold and spans[0].href == "/x" and spans[0].hasColor and
           not spans[0].hasBgColor and spans[1].code and spans[1].text == "€100"
  let lay = parseContainerLayout(parseJson("""{"mode":"grid","flexDirection":"column-reverse",
    "flexWrap":"wrap","justifyContent":"space-between","alignItems":"center","rowGap":-3,
    "columnGap":6,"autoHeight":true,"gridCols":[{"kind":"fr","value":2},{"kind":"px","value":50}],
    "gridRows":[{"kind":"auto","value":0}]}"""))
  doAssert lay.mode == lmGrid and lay.flexDirection == fdColumnReverse and lay.flexWrap == fwWrap
  doAssert lay.justifyContent == jcSpaceBetween and lay.alignItems == aiCenter and
           lay.rowGap == 0.0'f32 and near(lay.columnGap, 6.0'f32) and lay.autoHeight
  doAssert lay.gridCols.len == 2 and lay.gridCols[0].kind == gtkFr and
           lay.gridRows[0].kind == gtkAuto
  expectValueError: discard parseContainerLayout(parseJson("""{"mode":"bogus",
    "flexDirection":"row","flexWrap":"nowrap","justifyContent":"flex-start",
    "alignItems":"stretch","rowGap":0,"columnGap":0}"""))
  doAssert parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).grow == 0.0'f32 and near(parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).shrink, 0.5'f32) and near(parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).basis, 10.0'f32) and
           parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).minW == 0.0'f32 and near(parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).maxH, 30.0'f32) and parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).order == 4 and
           parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).colSpan == 1 and parseFlexItemSpec(parseJson("""{"grow":-2,"shrink":0.5,"basis":10,"minW":-1,"maxH":30,"order":4,"colSpan":0,"rowSpan":2000}""")).rowSpan == 1024
  let bps = parseBreakpoints(parseJson("""[{"minWidth":800,"visible":false,
    "flexDirection":"column","rowGap":-1,"columnGap":8,"basis":-4,"grow":2,
    "gridCols":[{"kind":"percent","value":50}]}]"""))
  doAssert parseBreakpoints(nil).len == 0 and bps.len == 1 and near(bps[0].minWidth, 800.0'f32)
  doAssert bps[0].hasVisible and not bps[0].visible and bps[0].hasFlexDir and
           bps[0].flexDirection == fdColumn and bps[0].rowGap == 0.0'f32 and
           near(bps[0].columnGap, 8.0'f32) and bps[0].hasBasis and near(bps[0].basis, -4.0'f32)
  doAssert bps[0].hasGrow and bps[0].hasGridCols and bps[0].gridCols[0].kind == gtkPercent
  doAssert parseBindTarget("") == btText and parseBindTarget("value") == btValue and
           parseBindTarget("visible") == btVisible and parseBindTarget("disabled") == btDisabled
  expectValueError: discard parseBindTarget("bogus")
  doAssert parseDockZone("") == dzNone and parseDockZone("floating") == dzFloating and
           parseDockZone("center") == dzCenter
  expectValueError: discard parseDockZone("west")
  let deltas = parseStyleDeltas(parseJson("""[{"className":"active",
    "bgColor":{"r":1,"g":2,"b":3,"a":4},"borderWidth":-5,"radius":6,"opacity":2,
    "visible":false,"textColor":{"r":9,"g":8,"b":7,"a":6}}]"""))
  doAssert deltas.len == 1 and deltas[0].className == "active" and deltas[0].hasBgColor and
           deltas[0].borderWidth == 0.0'f32 and near(deltas[0].radius, 6.0'f32) and
           deltas[0].opacity == 1.0'f32 and deltas[0].hasVisible and not deltas[0].visible and
           deltas[0].hasTextColor and not deltas[0].hasBorderColor
  expectValueError: discard parseStyleDeltas(parseJson("""[{"className":""}]"""))
  let hint = parseWidgetHint(parseJson("""{"widgetKind":"column","action":"tap",
    "variant":"primary","gap":-4,"wrap":true,"scrollY":true,"flexGrow":2,
    "crossAlign":"center","mainAlign":"start",
    "docBlocks":[{"kind":"heading","headingLevel":2,"ordered":true,"taskChecked":true,
    "taskId":"t","spans":[{"text":"Ação"}]}]}"""))
  doAssert hint.hasHint and hint.widgetKind == "column" and hint.action == "tap" and
           hint.variant == "primary" and hint.gap == 0.0'f32 and hint.wrap and hint.scrollY and
           near(hint.flexGrow, 2.0'f32) and hint.crossAlign == "center" and hint.mainAlign == "start"
  doAssert hint.docBlocks.len == 1 and hint.docBlocks[0].kind == "heading" and
           hint.docBlocks[0].headingLevel == 2 and hint.docBlocks[0].ordered and
           hint.docBlocks[0].taskChecked and hint.docBlocks[0].taskId == "t" and
           hint.docBlocks[0].spans[0].text == "Ação"
  doAssert not parseWidgetHint(nil).hasHint

proc testIrLoaderWidgets() =
  let (spec, st) = parseTableSpec(parseJson("""{"columns":[
    {"title":"Name","width":0,"align":"right","sortable":false},
    {"title":"Ação","width":120,"align":"left"}],
    "initialRows":[["coração","€100"],["über","日本語"]],
    "headerHeight":0,"rowHeight":10,"cellPaddingX":-2,
    "headerBgColor":{"r":1,"g":2,"b":3,"a":4},"headerTextColor":{"r":1,"g":2,"b":3,"a":4},
    "rowEvenBgColor":{"r":1,"g":2,"b":3,"a":4},"rowOddBgColor":{"r":1,"g":2,"b":3,"a":4},
    "rowHoverColor":{"r":1,"g":2,"b":3,"a":4},"rowSelectedColor":{"r":1,"g":2,"b":3,"a":4},
    "gridLineColor":{"r":1,"g":2,"b":3,"a":4},"scrollbarThumbColor":{"r":1,"g":2,"b":3,"a":4},
    "scrollbarWidth":0,"scrollbarRadius":-1}"""))
  doAssert spec.columns.len == 2 and spec.columns[0].width == 1.0'f32 and
           spec.columns[0].align == taRight and not spec.columns[0].sortable and
           spec.columns[1].align == taLeft and spec.columns[1].sortable
  doAssert spec.initialRows.len == 2 and spec.initialRows[1][1] == "日本語"
  doAssert spec.headerHeight == 16.0'f32 and spec.rowHeight == 14.0'f32 and
           spec.cellPaddingX == 0.0'f32 and spec.scrollbarWidth == 1.0'f32 and
           spec.scrollbarRadius == 0.0'f32 and spec.scrollbarTrackColor.a == 0'u8
  doAssert st.rows == spec.initialRows and st.selectedRow == -1'i32 and st.sortCol == -1'i32
  expectValueError: discard parseTableSpec(parseJson("""{"columns":[
    {"title":"x","width":10,"align":"middle"}],"headerHeight":10,"rowHeight":10,
    "cellPaddingX":0,"headerBgColor":{"r":0,"g":0,"b":0,"a":0},
    "headerTextColor":{"r":0,"g":0,"b":0,"a":0},"rowEvenBgColor":{"r":0,"g":0,"b":0,"a":0},
    "rowOddBgColor":{"r":0,"g":0,"b":0,"a":0},"rowHoverColor":{"r":0,"g":0,"b":0,"a":0},
    "rowSelectedColor":{"r":0,"g":0,"b":0,"a":0},"gridLineColor":{"r":0,"g":0,"b":0,"a":0},
    "scrollbarThumbColor":{"r":0,"g":0,"b":0,"a":0}}"""))
  expectValueError: discard parseTableSpec(nil)
  let fc = parseFormControlSpec(parseJson("""{"checked":true,"radioGroup":"g","sliderMin":10,
    "sliderMax":-5,"sliderStep":-1,"sliderValue":999,"options":["Ação","€100"],
    "accentColor":{"r":9,"g":8,"b":7,"a":6}}"""))
  doAssert fc.checked and fc.radioGroup == "g" and near(fc.sliderMax, 10.0001'f32) and
           fc.sliderStep == 0.0'f32 and near(fc.sliderValue, 10.0001'f32) and
           fc.options.len == 2 and fc.selectedIndex == 0 and fc.accentColor.r == 9'u8
  let fc2 = parseFormControlSpec(parseJson("""{}"""))
  doAssert not fc2.checked and fc2.selectedIndex == -1'i32 and fc2.sliderMin == 0.0'f32 and
           near(fc2.sliderMax, 100.0'f32) and near(fc2.sliderStep, 1.0'f32)
  expectValueError: discard parseFormControlSpec(nil)

proc runDirectCoveragePartB*() =
  testIrLoaderScene()
  testIrLoaderV2()
  testIrLoaderWidgets()
