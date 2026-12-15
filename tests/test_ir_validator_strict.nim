## Strict IR validator tests (AUDIT IMP-05): schema<->validator parity over the
## committed fixtures plus negative cases for unknown keys, cross-references,
## non-finite numbers, empty node lists and v1-label consistency.

import std/[algorithm, json, strutils, tables]
import extractor/[ir_validator, ir_validator_strict, ir_validator_widgets]

const ScreenFixtures = [
  "main", "showcase_phase9", "cloud_pipeline_p10", "media_vault_p11",
  "quant_desk_p12", "studio_3d_table_p13", "hybrid_widgets_p14"
]

proc testFixturesValidateClean() =
  for name in ScreenFixtures:
    let path = "tests/fixtures/" & name & ".ssir.json"
    let errs = validateIrFile(path)
    doAssert errs.len == 0, path & " must validate clean: " & errs.join("; ")
  # The synthetic WASM coverage fixture intentionally repeats the reference
  # sizes; pin that it reports exactly those two legacy errors and nothing new.
  let covErrs = validateIrFile("tests/fixtures/wasm_coverage.ssir.json")
  doAssert covErrs.len == 2, "wasm_coverage must keep exactly 2 known errors: " & covErrs.join("; ")
  doAssert "refW1 and refW2 must differ" in covErrs[0]
  doAssert "refH1 and refH2 must differ" in covErrs[1]

proc baseIr(): JsonNode =
  parseJson(readFile("tests/fixtures/main.ssir.json"))

proc expectErr(ir: JsonNode; needle: string; label: string) =
  let msg = validateIrJson(ir).join("\n")
  doAssert needle in msg, label & ": expected `" & needle & "` in:\n" & msg

proc testUnknownKeysRejected() =
  var ir = baseIr()
  ir["styelHover"] = %"typo"
  expectErr(ir, "unknown key", "root unknown key")
  ir = baseIr()
  ir["nodes"][0]["bogusField"] = %1
  expectErr(ir, "unknown key", "node unknown key")
  ir = baseIr()
  ir["nodes"][0]["styleNormal"]["letterSpacingo"] = %1.0
  expectErr(ir, "unknown key", "style unknown key")
  ir = baseIr()
  ir["nodes"][0]["anchor"]["axo"] = %1.0
  expectErr(ir, "unknown key", "anchor unknown key")

proc testCrossReferences() =
  var ir = baseIr()
  ir["nodes"][0]["parentId"] = %"noSuchNode"
  expectErr(ir, "does not reference any node id", "dangling parentId")
  ir = baseIr()
  ir["nodes"][0]["imageId"] = %"noSuchImage"
  expectErr(ir, "does not reference any images[].id", "dangling imageId")
  ir = baseIr()
  ir["nodes"][0]["animation"] = parseJson(
    """{"name":"noSuchKeyframes","durationSec":1.0,"delaySec":0.0,"iterationCount":1,
        "direction":"normal","fillMode":"none","timing":{"x1":0.0,"y1":0.0,"x2":1.0,"y2":1.0},
        "paused":false}""")
  expectErr(ir, "does not reference any animations[].name", "dangling animation name")

proc testNonFiniteAndEmptyNodes() =
  var ir = baseIr()
  ir["nodes"][0]["anchor"]["ax"] = parseJson("1e400")
  expectErr(ir, "non-finite number", "non-finite anchor coefficient")
  ir = baseIr()
  ir["nodes"] = parseJson("[]")
  expectErr(ir, "at least one node", "empty node list")

proc testVersionConsistency() =
  var ir = baseIr()
  ir["schemaVersion"] = %"1.0.0"
  expectErr(ir, "v2-only field in a file labelled schemaVersion 1.0.0", "v1 with v2 node field")
  ir = baseIr()
  ir["schemaVersion"] = %"1.0.0"
  ir["nodes"][0]["kind"] = %"table"
  expectErr(ir, "is not a v1 node kind", "v1 with v2 kind")
  ir = baseIr()
  ir["schemaVersion"] = %"1.0.0"
  ir["nodes"][0]["styleNormal"]["shadow"] = parseJson(
    """{"offsetX":0,"offsetY":2,"blurRadius":8,"spreadRadius":0,
        "color":{"r":0,"g":0,"b":0,"a":89},"inset":false}""")
  expectErr(ir, "v2-only field in a file labelled schemaVersion 1.0.0", "v1 with v2 style field")

proc testStructuralRanges() =
  var ir = baseIr()
  ir["nodes"][0]["styleNormal"]["shadow"] = parseJson(
    """{"offsetX":0,"offsetY":2,"blurRadius":-8,"spreadRadius":0,
        "color":{"r":0,"g":0,"b":0,"a":89},"inset":false}""")
  expectErr(ir, "styleNormal.shadow.blurRadius", "negative blur radius")
  ir = baseIr()
  ir["nodes"][0]["styleNormal"]["edgeWidths"] = parseJson("""{"top":-1,"right":0,"bottom":0,"left":0}""")
  expectErr(ir, "styleNormal.edgeWidths.top", "negative edge width")
  ir = baseIr()
  ir["nodes"][0]["styleNormal"]["edgeColors"] = parseJson("""{"top":{"r":0,"g":0,"b":0,"a":0}}""")
  expectErr(ir, "edgeColors.right", "missing edge color side")
  ir = baseIr()
  ir["nodes"][0]["styleNormal"]["radii"] = parseJson(
    """{"topLeft":-1,"topRight":0,"bottomRight":0,"bottomLeft":0}""")
  expectErr(ir, "styleNormal.radii.topLeft", "negative corner radius")
  ir = baseIr()
  ir["nodes"][0]["form"] = parseJson("""{"sliderMin":10,"sliderMax":1,"sliderStep":1}""")
  expectErr(ir, "is greater than sliderMax", "slider range inverted")
  ir = baseIr()
  ir["nodes"][0]["table"] = parseJson(
    """{"columns":[{"title":"A","width":0,"align":"left","sortable":false}],
        "headerHeight":30,"rowHeight":24,"cellPaddingX":8,
        "headerBgColor":{"r":1,"g":2,"b":3,"a":255},
        "headerTextColor":{"r":1,"g":2,"b":3,"a":255},
        "rowEvenBgColor":{"r":1,"g":2,"b":3,"a":255},
        "rowOddBgColor":{"r":1,"g":2,"b":3,"a":255},
        "rowHoverColor":{"r":1,"g":2,"b":3,"a":255},
        "rowSelectedColor":{"r":1,"g":2,"b":3,"a":255},
        "gridLineColor":{"r":1,"g":2,"b":3,"a":255},
        "scrollbarThumbColor":{"r":1,"g":2,"b":3,"a":255}}""")
  expectErr(ir, "columns[0].width", "zero column width")
  ir = baseIr()
  ir["images"] = parseJson("""[{"id":"dup","mimeType":"image/png","dataBase64":"AA=="},
                              {"id":"dup","mimeType":"image/png","dataBase64":"AA=="}]""")
  expectErr(ir, "duplicate image id", "duplicate image id")
  ir = baseIr()
  ir["animations"] = parseJson("""[{"name":"k","stops":[{"offset":2.0}]},
                                  {"name":"k","stops":[{"offset":0.5}]}]""")
  expectErr(ir, "duplicate keyframe name", "duplicate keyframe name")
  expectErr(ir, "stops[0].offset", "keyframe offset out of range")

proc jsonKeys(n: JsonNode): seq[string] =
  for k in n.keys: result.add(k)
  result.sort()

proc sameKeys(label: string; actual: openArray[string]; schemaObj: JsonNode) =
  var a: seq[string] = @[]
  for x in actual: a.add(x)
  a.sort()
  let b = jsonKeys(schemaObj)
  doAssert a == b, label & " keys drift:\n  validator=" & $a & "\n  schema=" & $b

proc inStringArray(arr: JsonNode; value: string): bool =
  for item in arr:
    if item.kind == JString and item.getStr() == value: return true
  false

proc testSchemaParity() =
  let irSchema = parseJson(readFile("spec/ir_schema_v2.json"))
  let defs = irSchema["$defs"]
  sameKeys("NodeKeys", NodeKeys, defs["InteractiveNode"]["properties"])
  sameKeys("StyleKeys", StyleKeys, defs["VisualStyle"]["properties"])
  sameKeys("VectorOpKeys", VectorOpKeys, defs["VectorPathOp"]["properties"])
  sameKeys("TransformKeys", TransformKeys, defs["Transform2D"]["properties"])
  sameKeys("TextAreaKeys", TextAreaKeys, defs["TextAreaSpec"]["properties"])
  sameKeys("WidgetHintKeys", WidgetHintKeys, defs["WidgetHint"]["properties"])
  sameKeys("DocBlockHintKeys", DocBlockHintKeys, defs["DocBlockHint"]["properties"])
  sameKeys("IconKeys", IconKeys, defs["IconSpec"]["properties"])
  sameKeys("ImageKeys", ImageKeys, defs["ImageAsset"]["properties"])
  for kindName in ["panel", "button", "textInput", "viewport", "textArea", "richText",
                   "table", "checkbox", "radio", "select", "slider", "switch",
                   "progress", "icon", "document"]:
    doAssert inStringArray(defs["InteractiveNode"]["properties"]["kind"]["enum"], kindName)
  for role in ["window", "group", "button", "textbox", "list", "listitem", "dialog",
               "link", "heading", "slider", "switch", "progressbar", "tab", "image"]:
    doAssert inStringArray(defs["InteractiveNode"]["properties"]["a11yRole"]["enum"], role)
  doAssert "readOnly" in defs["InteractiveNode"]["properties"]
  doAssert "a11yHint" in defs["InteractiveNode"]["properties"]
  doAssert "a11yValue" in defs["InteractiveNode"]["properties"]
  doAssert "icon" in defs["InteractiveNode"]["properties"]
  doAssert "letterSpacing" in defs["VisualStyle"]["properties"]
  doAssert "monospace" in defs["VisualStyle"]["properties"]
  doAssert "shadows" in defs["VisualStyle"]["properties"]
  doAssert "rotationRad" in defs["Transform2D"]["properties"]
  doAssert "currentLineHighlight" in defs["TextAreaSpec"]["properties"]
  doAssert "scene2d" in defs["InteractiveNode"]["properties"]
  doAssert "scene3d" in defs["InteractiveNode"]["properties"]
  doAssert defs["Scene2DSpec"]["additionalProperties"] == %false
  doAssert defs["Scene3DSpec"]["additionalProperties"] == %false
  doAssert defs["ThemeTokens"]["additionalProperties"] == %false

  let dcSchema = parseJson(readFile("spec/draw_cmd_schema_v2.json"))["$defs"]["DrawCmd"]["oneOf"]
  var byKind = initTable[string, JsonNode]()
  for branch in dcSchema:
    let k = branch["properties"]["kind"]
    if k.hasKey("const"): byKind[k["const"].getStr()] = branch["properties"]
  for k in ["rect", "text", "clipPush", "clipPop", "shadow", "gradient", "image",
            "path", "layerPush", "layerPop"]:
    doAssert k in byKind, "DrawCmd schema missing branch " & k
  for f in ["hasRadii", "hasEdgeBorders"]: doAssert f in byKind["rect"]
  for f in ["letterSpacing", "fontRole"]: doAssert f in byKind["text"]
  for f in ["clipRadii", "hasClipRadii"]: doAssert f in byKind["clipPush"]
  for f in ["srcRect", "hasSrcRect"]: doAssert f in byKind["image"]
  for f in ["strokeCap", "strokeJoin", "dashArray", "fillRule"]:
    doAssert f in byKind["path"]

proc testNewFieldsAndEnums() =
  var ir = baseIr()
  let node = ir["nodes"][0]
  node["cursor"] = %"resizeEW"
  node["a11yRole"] = %"slider"
  node["a11yHint"] = %"ação hint"
  node["a11yValue"] = %"€100 日本語"
  node["readOnly"] = %true
  node["styleNormal"]["letterSpacing"] = %1.5
  node["styleNormal"]["monospace"] = %true
  node["styleNormal"]["shadows"] = parseJson("""[
    {"offsetX":0,"offsetY":2,"blurRadius":8,"spreadRadius":0,
     "color":{"r":0,"g":0,"b":0,"a":89},"inset":false},
    {"offsetX":0,"offsetY":0,"blurRadius":0,"spreadRadius":2,
     "color":{"r":59,"g":130,"b":246,"a":255},"inset":false}]""")
  node["styleNormal"]["outlineColor"] = parseJson("""{"r":59,"g":130,"b":246,"a":255}""")
  node["styleNormal"]["outlineWidth"] = %2.0
  node["styleNormal"]["outlineOffset"] = %2.0
  node["styleNormal"]["transform"] = parseJson(
    """{"translateX":1,"translateY":2,"scaleX":1,"scaleY":1,
        "rotationRad":0.5,"originX":10,"originY":20}""")
  node["svgPaths"] = parseJson("""[
    {"opKind":"cubic","points":[0,0,0.25,0,0.75,1,1,1],"closed":false,
     "fillColor":{"r":0,"g":0,"b":0,"a":0},"strokeColor":{"r":255,"g":255,"b":255,"a":255},
     "strokeWidth":2,"strokeCap":"round","strokeJoin":"bevel"}]""")
  node["textArea"] = parseJson(
    """{"showLineNumbers":true,"wordWrap":true,"gutterWidth":36,
        "lineNumberBgColor":{"r":1,"g":2,"b":3,"a":255},
        "lineNumberColor":{"r":4,"g":5,"b":6,"a":255},
        "currentLineHighlight":true}""")
  node["icon"] = parseJson("""{"kind":"ikSearch","source":"iksVector","codepoint":0,
    "fontRole":0,"viewBoxW":24,"viewBoxH":24,"imageId":"","useCurrentColor":true,
    "mirrorRtl":false,"paths":[{"opKind":"quad","points":[0,0,0.5,0,1,1],"closed":false,
    "fillColor":{"r":0,"g":0,"b":0,"a":0},"strokeColor":{"r":255,"g":255,"b":255,"a":255},
    "strokeWidth":2,"strokeCap":"round","strokeJoin":"round"}]}""")
  node["fit"] = %"cover"
  ir["images"] = parseJson("""[{"id":"imgA","mimeType":"image/png","dataBase64":"AA==",
                              "width":320,"height":180}]""")
  let errs = validateIrJson(ir)
  doAssert errs.len == 0, "new v2 fields must validate clean: " & errs.join("; ")

  # Enum / widgetHint / icon / scene / theme negative cases.
  ir = baseIr()
  ir["nodes"][0]["fit"] = %"stretch"
  expectErr(ir, "fit", "invalid fit")
  ir = baseIr()
  ir["images"] = parseJson("""[{"id":"imgA","mimeType":"image/png","dataBase64":"AA==",
                              "width":0}]""")
  expectErr(ir, "width", "zero image width")
  ir = baseIr()
  ir["nodes"][0]["cursor"] = %"bogus-cursor"
  expectErr(ir, "cursor", "invalid cursor")
  ir = baseIr()
  ir["nodes"][0]["a11yRole"] = %"bogusrole"
  expectErr(ir, "a11yRole", "invalid a11yRole")
  ir = baseIr()
  ir["nodes"][0]["widgetHint"] = parseJson("""{"widgetKind":"bogus","variant":"purple",
    "crossAlign":"middle","mainAlign":"left","action":"bad action!"}""")
  let whMsg = validateIrJson(ir).join("\n")
  doAssert "widgetKind" in whMsg and "variant" in whMsg and "crossAlign" in whMsg and
    "mainAlign" in whMsg and "action" in whMsg, whMsg
  ir = baseIr()
  ir["nodes"][0]["widgetHint"] = parseJson("""{"docBlocks":[{"kind":"bogus",
    "spans":[{"text":"x","bogusSpan":1}]}]}""")
  let docMsg = validateIrJson(ir).join("\n")
  doAssert "docBlocks[0].kind" in docMsg and "unknown key" in docMsg, docMsg
  ir = baseIr()
  ir["nodes"][0]["icon"] = parseJson("""{"kind":"ikNotReal","source":"iksVector","bogus":1}""")
  let iconMsg = validateIrJson(ir).join("\n")
  doAssert "icon.kind" in iconMsg and "unknown key" in iconMsg, iconMsg
  ir = baseIr()
  ir["nodes"][0]["scene2d"] = parseJson("""{"root":{"id":"r","kind":"rect","bogus":1}}""")
  expectErr(ir, "unknown key", "scene2d unknown key")
  ir = baseIr()
  ir["nodes"][0]["scene3d"] = parseJson("""{"meshes":[{"id":"m","geometry":"box","bogus":1}]}""")
  expectErr(ir, "unknown key", "scene3d unknown key")
  ir = baseIr()
  ir["themeTokens"] = parseJson("""{"bogusToken":{"r":0,"g":0,"b":0,"a":255}}""")
  expectErr(ir, "unknown theme token key", "theme unknown key")
  ir = baseIr()
  ir["themeTokens"] = parseJson("""{"bgApp":{"r":0,"g":0,"b":0,"a":255},"fontSizeBase":99}""")
  expectErr(ir, "fontSizeBase", "theme numeric range")
  ir = baseIr()
  ir["schemaVersion"] = %"1.0.0"
  ir["nodes"][0]["readOnly"] = %true
  expectErr(ir, "v2-only field", "v1 with readOnly")
  ir = baseIr()
  ir["schemaVersion"] = %"1.0.0"
  ir["nodes"][0]["fit"] = %"contain"
  expectErr(ir, "v2-only field", "v1 with fit")

proc runIrValidatorStrictTests*() =
  testFixturesValidateClean()
  testUnknownKeysRejected()
  testCrossReferences()
  testNonFiniteAndEmptyNodes()
  testVersionConsistency()
  testStructuralRanges()
  testSchemaParity()
  testNewFieldsAndEnums()
  echo "test_ir_validator_strict.nim passed (schema parity, unknown keys, cross-refs, v1 consistency, v2 fields)."

when isMainModule:
  runIrValidatorStrictTests()
