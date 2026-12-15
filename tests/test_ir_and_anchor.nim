## Headless unit tests for anchor_infer.nim, browser_detect.nim, and ir_validator.nim.
## Verifies all 7 inference cases in spec/conformance/test_anchor_solver_v1.json
## and all 13 validation rules in docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md Section 6.

import std/[json, net, os, strutils, times]
import contracts/geometry
import extractor/[anchor_infer, browser_detect, cdp_session, ir_validator]
import ./ir_and_anchor_helpers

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

proc runIrAndAnchorTests*() =
  testAnchorInferenceConformance()
  runIrAndAnchorTail()
  testBrowserDetectGuards()
  testExtractorRobustnessGuards()
  testIrValidatorRules()
  echo "test_ir_and_anchor.nim passed (anchor_infer, browser_detect, cdp motion merge, ir_validator, loader v2 fields)."

when isMainModule:
  runIrAndAnchorTests()
