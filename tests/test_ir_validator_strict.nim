## Strict IR validator tests (AUDIT IMP-05): schema<->validator parity over the
## committed fixtures plus negative cases for unknown keys, cross-references,
## non-finite numbers, empty node lists and v1-label consistency.

import std/[json, strutils]
import extractor/ir_validator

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

proc runIrValidatorStrictTests*() =
  testFixturesValidateClean()
  testUnknownKeysRejected()
  testCrossReferences()
  testNonFiniteAndEmptyNodes()
  testVersionConsistency()
  testStructuralRanges()
  echo "test_ir_validator_strict.nim passed (schema parity, unknown keys, cross-refs, v1 consistency)."

when isMainModule:
  runIrValidatorStrictTests()
