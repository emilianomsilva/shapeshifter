## Tail helpers for tests/test_ir_and_anchor.nim (loader v2 round-trip,
## residual anchors, motion merge validation, malformed IR hardening).

import std/[json, strutils]
import contracts/[geometry, layout_ext_types, nodes, style]
import core/ir_loader
import extractor/[anchor_infer, cdp_session, ir_validator]

proc nearEq*(a, b: float32; tol = 0.01'f32): bool =
  abs(a - b) <= tol

proc testMalformedIrDoesNotCrash() =
  let ir = parseJson(readFile("tests/fixtures/main.ssir.json"))
  ir["nodes"][0]["svgPaths"] = parseJson("[123]")
  ir["nodes"][^1]["zOrder"] = %2147483648'i64
  ir["nodes"][0]["scene3d"] = parseJson("{\"camera\":\"oops\",\"meshes\":[{\"id\":\"m\",\"geometry\":\"box\",\"material\":\"bad\"}]}")
  ir["nodes"][0]["flexItem"] = parseJson("{\"rowSpan\":5000000000,\"colSpan\":5000000000,\"order\":5000000000}")
  let screen = parseScreenIrJson(ir)
  doAssert screen.nodes[^1].zOrder == high(int32)
  doAssert screen.nodes[0].flexItem.rowSpan == 1024'i32
  doAssert screen.nodes[0].flexItem.colSpan == 1024'i32
  doAssert screen.nodes[0].flexItem.order == high(int32)

proc testLoaderRoundTripV2Fields() =
  let conf = parseJson(readFile("spec/conformance/test_virtual_list_and_draw_v1.json"))
  var ir = conf["drawFrameScenario"]["screenIR"]
  ir["schemaVersion"] = %"2.0.0"
  let node = ir["nodes"][0]
  node["cursor"] = %"grabbing"
  node["readOnly"] = %true
  node["a11yHint"] = %"ação hint"
  node["a11yValue"] = %"€100 日本語"
  node["styleNormal"]["letterSpacing"] = %1.5
  node["styleNormal"]["monospace"] = %true
  node["styleNormal"]["shadows"] = parseJson("""[
    {"offsetX":0,"offsetY":2,"blurRadius":8,"spreadRadius":0,"color":{"r":0,"g":0,"b":0,"a":89},"inset":false},
    {"offsetX":1,"offsetY":0,"blurRadius":2,"spreadRadius":0,"color":{"r":0,"g":0,"b":0,"a":40},"inset":true}]""")
  node["styleNormal"]["outlineColor"] = parseJson("""{"r":59,"g":130,"b":246,"a":255}""")
  node["styleNormal"]["outlineWidth"] = %2.0
  node["styleNormal"]["outlineOffset"] = %3.0
  node["styleNormal"]["transform"] = parseJson("""{"translateX":4,"translateY":5,
    "scaleX":1.5,"scaleY":0.5,"rotationRad":0.25,"originX":12,"originY":8}""")
  node["svgPaths"] = parseJson("""[{"opKind":"quad","points":[0,0,0.5,0,1,1],
    "closed":false,"fillColor":{"r":0,"g":0,"b":0,"a":0},
    "strokeColor":{"r":255,"g":255,"b":255,"a":255},"strokeWidth":2,
    "strokeCap":"round","strokeJoin":"bevel"}]""")
  node["textArea"] = parseJson("""{"showLineNumbers":true,"wordWrap":true,
    "gutterWidth":36,"lineNumberBgColor":{"r":1,"g":2,"b":3,"a":255},
    "lineNumberColor":{"r":4,"g":5,"b":6,"a":255},"currentLineHighlight":true}""")
  node["icon"] = parseJson("""{"kind":"ikSearch","source":"iksVector","codepoint":0,
    "fontRole":0,"viewBoxW":24,"viewBoxH":24,"imageId":"","useCurrentColor":true,
    "mirrorRtl":false,"paths":[{"opKind":"cubic","points":[0,0,0.2,0,0.8,1,1,1],
    "closed":false,"fillColor":{"r":0,"g":0,"b":0,"a":0},
    "strokeColor":{"r":255,"g":255,"b":255,"a":255},"strokeWidth":2,
    "strokeCap":"round","strokeJoin":"round"}]}""")
  node["widgetHint"] = parseJson("""{"widgetKind":"row","action":"openAction",
    "variant":"primary","gap":8,"wrap":true,"scrollY":true,"flexGrow":1,
    "crossAlign":"center","mainAlign":"spaceBetween"}""")
  node["fit"] = %"cover"
  ir["images"] = parseJson("""[{"id":"imgFit","mimeType":"image/png",
    "dataBase64":"AA==","width":320,"height":180}]""")
  let valErrs = validateIrJson(ir)
  doAssert valErrs.len == 0, valErrs.join("; ")
  let screen = parseScreenIrJson(ir)
  let id = node["id"].getStr()
  var parsed = InteractiveNode()
  var found = false
  for n in screen.nodes:
    if n.id == id:
      parsed = n; found = true
  doAssert found
  doAssert parsed.cursor == ckGrabbing
  doAssert parsed.readOnly
  doAssert parsed.a11yHint == "ação hint"
  doAssert parsed.a11yValue == "€100 日本語"
  doAssert abs(parsed.styleNormal.letterSpacing - 1.5'f32) < 0.001'f32
  doAssert parsed.styleNormal.monospace
  doAssert parsed.styleNormal.shadows.len == 2
  doAssert parsed.styleNormal.shadows[1].inset
  doAssert abs(parsed.styleNormal.outlineWidth - 2.0'f32) < 0.001'f32
  doAssert abs(parsed.styleNormal.outlineOffset - 3.0'f32) < 0.001'f32
  doAssert parsed.styleNormal.outlineColor.b == 246'u8
  doAssert abs(parsed.styleNormal.transform.rotationRad - 0.25'f32) < 0.001'f32
  doAssert abs(parsed.styleNormal.transform.originX - 12.0'f32) < 0.001'f32
  doAssert parsed.svgPaths.len == 1
  doAssert parsed.svgPaths[0].opKind == voQuad
  doAssert parsed.svgPaths[0].strokeCap == 1'i32
  doAssert parsed.svgPaths[0].strokeJoin == 2'i32
  doAssert parsed.textArea.currentLineHighlight
  doAssert parsed.icon.kind == ikSearch and parsed.icon.source == iksVector
  doAssert parsed.icon.paths.len == 1 and parsed.icon.paths[0].opKind == voCubic
  doAssert parsed.icon.viewBoxW == 24.0'f32 and parsed.icon.useCurrentColor
  doAssert parsed.widgetHint.hasHint and parsed.widgetHint.action == "openAction"
  doAssert parsed.widgetHint.widgetKind == "row" and parsed.widgetHint.gap == 8.0'f32
  doAssert parsed.fit == bfCover
  doAssert screen.images.len == 1 and screen.images[0].width == 320'i32 and
    screen.images[0].height == 180'i32

proc testAnchorResidualCheck() =
  let r1 = Rect(x: 10.0'f32, y: 20.0'f32, w: 100.0'f32, h: 40.0'f32)
  let r2 = Rect(x: 10.0'f32, y: 20.0'f32, w: 300.0'f32, h: 40.0'f32)
  let anc = inferAnchor(r1, r2, 1000.0'f32, 700.0'f32, 1200.0'f32, 800.0'f32)
  let r3Linear = Rect(x: 10.0'f32, y: 20.0'f32, w: 200.0'f32, h: 40.0'f32)
  doAssert nearEq(maxAnchorResidual(anc, r1, r3Linear, 1000.0'f32, 700.0'f32, 1100.0'f32, 750.0'f32), 0.0'f32)
  let r3NonLinear = Rect(x: 10.0'f32, y: 20.0'f32, w: 215.0'f32, h: 40.0'f32)
  doAssert maxAnchorResidual(anc, r1, r3NonLinear, 1000.0'f32, 700.0'f32, 1100.0'f32, 750.0'f32) > 10.0'f32
  let r3ShiftedY = Rect(x: 10.0'f32, y: 60.0'f32, w: 200.0'f32, h: 40.0'f32)
  doAssert maxAnchorResidual(anc, r1, r3ShiftedY, 1000.0'f32, 700.0'f32,
                             1100.0'f32, 750.0'f32) > 10.0'f32
  doAssert nearEq(maxAnchorResidual(anc, r1, r3ShiftedY, 1000.0'f32, 700.0'f32,
                                    1100.0'f32, 750.0'f32, checkY = false, checkH = false), 0.0'f32)

proc testMotionMergeValidation() =
  let nodes = parseJson("""[{"id":"a"},{"id":"b"}]""")
  let motion = parseJson("""{"animations":[],"ids":["b","a"],"byIdx":[
    {"transitions":[{"property":"opacity","durationSec":0.1,"delaySec":0,"timing":{"x1":0,"y1":0,"x2":1,"y2":1}}]},
    {"overlay":{"kind":"drawer"},"overlayInitialOpen":false}]}""")
  mergeMotionData(nodes, motion)
  doAssert nodes[0]["overlay"]["kind"].getStr() == "drawer"
  doAssert nodes[0]["overlayInitialOpen"].kind == JBool
  doAssert not nodes[0]["overlayInitialOpen"].getBool()
  doAssert nodes[1]["transitions"].len == 1
  doAssert not nodes[0].hasKey("transitions")

  var countRaised = false
  try:
    mergeMotionData(nodes, parseJson("""{"ids":["a"],"byIdx":[{}]}"""))
  except ValueError as e:
    countRaised = "count mismatch" in e.msg
  doAssert countRaised, "motion count mismatch must raise ValueError"

  var idRaised = false
  try:
    mergeMotionData(nodes, parseJson("""{"ids":["a","x"],"byIdx":[{},{}]}"""))
  except ValueError as e:
    idRaised = "missing entry" in e.msg
  doAssert idRaised, "motion id mismatch must raise ValueError"

  var scriptErrRaised = false
  try:
    mergeMotionData(nodes, parseJson("""{"error":"Duplicate node id: 'a'"}"""))
  except ValueError as e:
    scriptErrRaised = "Duplicate node id" in e.msg
  doAssert scriptErrRaised, "motion script error must raise ValueError"

proc runIrAndAnchorTail*() =
  testAnchorResidualCheck()
  testMotionMergeValidation()
  testMalformedIrDoesNotCrash()
  testLoaderRoundTripV2Fields()
