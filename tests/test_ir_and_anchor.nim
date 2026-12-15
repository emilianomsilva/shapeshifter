## Headless unit tests for anchor_infer.nim, browser_detect.nim, and ir_validator.nim.
## Verifies all 7 inference cases in spec/conformance/test_anchor_solver_v1.json
## and all 13 validation rules in docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md Section 6.

import std/[json, net, os, strutils, times]
import contracts/[geometry, layout_ext_types, nodes, style]
import core/ir_loader
import extractor/[anchor_infer, browser_detect, cdp_session, ir_validator]

proc nearEq(a, b: float32; tol = 0.01'f32): bool =
  abs(a - b) <= tol

proc testAnchorInferenceConformance() =
  let suite = parseJson(readFile("spec/conformance/test_anchor_solver_v1.json"))
  let rw1 = float32(suite["refW1"].getFloat())
  let rh1 = float32(suite["refH1"].getFloat())
  let rw2 = float32(suite["refW2"].getFloat())
  let rh2 = float32(suite["refH2"].getFloat())

  for c in suite["inferenceCases"]:
    let r1 = Rect(
      x: float32(c["r1"]["x"].getFloat()), y: float32(c["r1"]["y"].getFloat()),
      w: float32(c["r1"]["w"].getFloat()), h: float32(c["r1"]["h"].getFloat())
    )
    let r2 = Rect(
      x: float32(c["r2"]["x"].getFloat()), y: float32(c["r2"]["y"].getFloat()),
      w: float32(c["r2"]["w"].getFloat()), h: float32(c["r2"]["h"].getFloat())
    )
    let got = inferAnchor(
      r1, r2, rw1, rh1, rw2, rh2,
      float32(c["minW"].getFloat()), float32(c["minH"].getFloat())
    )
    let exp = c["expectedAnchor"]
    let name = c["name"].getStr()
    doAssert nearEq(got.ax, float32(exp["ax"].getFloat())), "ax mismatch in " & name
    doAssert nearEq(got.ay, float32(exp["ay"].getFloat())), "ay mismatch in " & name
    doAssert nearEq(got.aw, float32(exp["aw"].getFloat())), "aw mismatch in " & name
    doAssert nearEq(got.ah, float32(exp["ah"].getFloat())), "ah mismatch in " & name
    doAssert nearEq(got.minW, float32(exp["minW"].getFloat())), "minW mismatch in " & name
    doAssert nearEq(got.minH, float32(exp["minH"].getFloat())), "minH mismatch in " & name

  var zeroDeltaRaised = false
  try:
    discard inferAnchor(Rect(), Rect(), 1000.0'f32, 700.0'f32, 1000.0'f32, 800.0'f32)
  except ValueError:
    zeroDeltaRaised = true
  doAssert zeroDeltaRaised

  var zeroHeightRaised = false
  try:
    discard inferAnchor(Rect(), Rect(), 1000.0'f32, 700.0'f32, 1200.0'f32, 700.0'f32)
  except ValueError as e:
    zeroHeightRaised = "widths and heights must differ" in e.msg
  doAssert zeroHeightRaised, "Equal reference heights must raise ValueError"

proc testBrowserDetectGuards() =
  var missingRaised = false
  try:
    discard detectBrowser("/nonexistent/path/to/chrome_binary_xyz")
  except IOError:
    missingRaised = true
  doAssert missingRaised

  # Positive browser detection is live-only (tests/test_extractor_cdp.nim) so
  # the headless gate never requires Chrome on PATH (AUDIT TA-01).
  let prevEnv = getEnv("SHAPESHIFTER_BROWSER")
  putEnv("SHAPESHIFTER_BROWSER", "/nonexistent/env/chrome_xyz")
  var envErr = false
  try:
    discard detectBrowser()
  except IOError:
    envErr = true
  if prevEnv.len > 0: putEnv("SHAPESHIFTER_BROWSER", prevEnv)
  else: delEnv("SHAPESHIFTER_BROWSER")
  doAssert envErr, "Invalid SHAPESHIFTER_BROWSER must raise IOError"

  let url = encodeFileUrl("/tmp/my screen #1?v=2/index.html")
  doAssert "%20" in url and "%23" in url and "%3F" in url
  doAssert url.startsWith("file:///tmp/")

proc testExtractorRobustnessGuards() =
  doAssert parseDevToolsActivePort("9222\n/devtools/browser/abc") == 9222
  for bad in ["", "0\n", "65536\n", "abc\n"]:
    var raised = false
    try:
      discard parseDevToolsActivePort(bad)
    except ValueError:
      raised = true
    doAssert raised, "parseDevToolsActivePort should reject: " & repr(bad)
  validateBrowserPort(0)
  validateBrowserPort(65535)
  for badPort in [-1, 65536, 99999]:
    var raised = false
    try:
      validateBrowserPort(badPort)
    except ValueError:
      raised = true
    doAssert raised, "validateBrowserPort should reject " & $badPort

  var portErr = false
  try:
    discard launchHeadlessBrowser(
      BrowserConfig(browserBin: "/nonexistent/chrome_xyz", port: -1,
                    w1: 1000, h1: 700, w2: 1200, h2: 800, timeoutMs: 8000),
      "tests/fixtures/clip_shrink_utf8.html")
  except ValueError:
    portErr = true
  doAssert portErr, "Invalid browser port must be rejected before launch"
  var timeoutErr = false
  try:
    discard launchHeadlessBrowser(
      BrowserConfig(browserBin: "/nonexistent/chrome_xyz", port: 0,
                    w1: 1000, h1: 700, w2: 1200, h2: 800, timeoutMs: 0),
      "tests/fixtures/clip_shrink_utf8.html")
  except ValueError:
    timeoutErr = true
  doAssert timeoutErr, "Non-positive browser timeout must be rejected"

  let prof = getTempDir() / ("shapeshifter_profile_test_" & $getCurrentProcessId() &
                             "_" & $int64(epochTime() * 1000000.0))
  createDir(prof)
  writeFile(prof / "lock", "x")
  doAssert cleanupProfileDir(prof, maxAttempts = 5, delayMs = 5)
  doAssert not dirExists(prof)
  doAssert cleanupProfileDir("")

  var wsPortErr = false
  try:
    discard waitForPageWsUrl(0, 50)
  except ValueError:
    wsPortErr = true
  doAssert wsPortErr
  let probe = newSocket()
  probe.setSockOpt(OptReuseAddr, true)
  probe.bindAddr(Port(0), "127.0.0.1")
  probe.listen()
  let (_, boundPort) = probe.getLocalAddr()
  probe.close()
  let t0 = epochTime()
  var wsTimedOut = false
  try:
    discard waitForPageWsUrl(int(boundPort), timeoutMs = 120)
  except IOError:
    wsTimedOut = true
  doAssert wsTimedOut
  let elapsed = epochTime() - t0
  doAssert elapsed >= 0.08 and elapsed < 1.5, "waitForPageWsUrl timing off: " & $elapsed

proc testIrValidatorRules() =
  let conf = parseJson(readFile("spec/conformance/test_virtual_list_and_draw_v1.json"))
  let validIr = conf["drawFrameScenario"]["screenIR"]
  let okErrs = validateIrJson(validIr)
  doAssert okErrs.len == 0, "Expected valid ScreenIR to pass: " & okErrs.join("; ")

  # 1. Version 2.0.0 valid (Phase 7), unknown version rejected
  var bad = copy(validIr)
  bad["schemaVersion"] = %"2.0.0"
  doAssert validateIrJson(bad).len == 0
  bad["schemaVersion"] = %"99.0.0"
  doAssert "schemaVersion" in validateIrJson(bad).join("\n")

  # 2. Bad screenId
  bad = copy(validIr)
  bad["screenId"] = %"123invalid"
  doAssert "screenId" in validateIrJson(bad).join("\n")

  # 3. Equal reference dimensions & minWindow < 1
  bad = copy(validIr)
  bad["refW2"] = bad["refW1"]
  bad["minWindowW"] = %0.5
  let dimMsg = validateIrJson(bad).join("\n")
  doAssert "refW1 and refW2 must differ" in dimMsg
  doAssert "minWindowW" in dimMsg

  # 4. Duplicate id + non-monotonic zOrder + forward parentClipId
  bad = copy(validIr)
  bad["nodes"][1]["id"] = %"btnExport"
  bad["nodes"][1]["zOrder"] = %0
  bad["nodes"][0]["parentClipId"] = %"itemList"
  let nodeMsg = validateIrJson(bad).join("\n")
  doAssert "duplicate node id" in nodeMsg
  doAssert "non-decreasing" in nodeMsg
  doAssert "does not reference an earlier node" in nodeMsg

  # 5. Zero-width button + missing viewport + color > 255 + negative padding
  bad = copy(validIr)
  bad["nodes"][0]["baseRect"]["w"] = %0.0
  bad["nodes"][0]["styleNormal"]["bgColor"]["r"] = %256
  bad["nodes"][0]["styleNormal"]["padding"]["left"] = %(-1.0)
  bad["nodes"][2].delete("viewport")
  let valMsg = validateIrJson(bad).join("\n")
  doAssert "baseRect.w" in valMsg
  doAssert "outside 0..255" in valMsg
  doAssert "padding.left" in valMsg
  doAssert "viewport object is required" in valMsg

  # 5b. Scene payload checks (Phase 20.4/20.3 fields are type/range validated).
  bad = copy(validIr)
  bad["nodes"][0]["scene3d"] = parseJson("""{"meshes":[{"id":"m","geometry":"box","castShadow":"yes","material":{"metallic":2.0,"roughness":"high"}}]}""")
  bad["nodes"][0]["scene2d"] = parseJson("""{"root":{"id":"r","kind":"rect","blend":"screen","alpha":2.0}}""")
  let sceneMsg = validateIrJson(bad).join("\n")
  doAssert "metallic" in sceneMsg, sceneMsg
  doAssert "roughness" in sceneMsg, sceneMsg
  doAssert "castShadow" in sceneMsg, sceneMsg
  doAssert "blend" in sceneMsg, sceneMsg
  doAssert "alpha" in sceneMsg, sceneMsg

  # 6. Invalid JSON file path & malformed JSON file
  let tmpBad = getTempDir() / ("ss_bad_ir_" & $int64(epochTime() * 1000.0) & ".json")
  defer:
    if fileExists(tmpBad): removeFile(tmpBad)
  writeFile(tmpBad, "{not valid json")
  doAssert "Invalid JSON" in validateIrFile(tmpBad).join("\n")
  doAssert "does not exist" in validateIrFile(tmpBad & ".missing").join("\n")

## Phase 20 audit hardening: malformed IR items must not crash the loader.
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

proc runIrAndAnchorTests*() =
  testAnchorInferenceConformance()
  testAnchorResidualCheck()
  testMotionMergeValidation()
  testMalformedIrDoesNotCrash()
  testLoaderRoundTripV2Fields()
  testBrowserDetectGuards()
  testExtractorRobustnessGuards()
  testIrValidatorRules()
  echo "test_ir_and_anchor.nim passed (anchor_infer, browser_detect, cdp motion merge, ir_validator, loader v2 fields)."

when isMainModule:
  runIrAndAnchorTests()
