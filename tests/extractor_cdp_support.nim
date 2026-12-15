## Shared helpers for tests/test_extractor_cdp.nim (keeps the live suite
## under the 450-line test cap) plus live-only browser detection coverage.

import std/[algorithm, json, os, strutils]
import extractor/[browser_detect, cdp_session, extractor_main, ir_validator]

proc nearEq*(a, b: float64; tol = 0.01): bool =
  abs(a - b) <= tol

proc findNode*(nodes: JsonNode; id: string): JsonNode =
  for n in nodes:
    if n["id"].getStr() == id:
      return n
  doAssert false, "Missing expected node id: " & id

proc hasNode*(nodes: JsonNode; id: string): bool =
  for n in nodes:
    if n["id"].getStr() == id:
      return true
  result = false

proc extractFixtureWithWarnings*(htmlPath: string;
                                 warnings: var seq[string]): JsonNode =
  let cfg = BrowserConfig(
    browserBin: detectBrowser(), port: 0,
    w1: 1000, h1: 700, w2: 1200, h2: 800, timeoutMs: 8000
  )
  result = extractScreenIr(cfg, htmlPath, warnings)
  let errs = validateIrJson(result)
  doAssert errs.len == 0, "Extracted IR failed validation:\n  - " & errs.join("\n  - ")

proc tempProfileNames*(): seq[string] =
  ## Sorted temp-profile directory names (set-diff leak check: a leak is a
  ## NEW profile name after the run, not merely a count change).
  for kind, path in walkDir(getTempDir()):
    if kind == pcDir and extractFilename(path).startsWith("shapeshifter_cdp_"):
      result.add(extractFilename(path))
  result.sort()

proc testParentClipShrinkAndUtf8Fixture*() =
  let ir = extractHtmlToIr(defaultExtractOptions("tests/fixtures/clip_shrink_utf8.html", ""))
  doAssert validateIrJson(ir).len == 0
  let parent = findNode(ir["nodes"], "clipParent")
  let child = findNode(ir["nodes"], "btnChild")
  doAssert nearEq(parent["styleNormal"]["borderWidth"].getFloat(), 2.0)
  doAssert child["parentClipId"].getStr() == "clipParent"
  doAssert child["overflowPolicy"].getStr() == "shrinkToFit"
  doAssert nearEq(child["minFontSize"].getFloat(), 11.0)
  doAssert child["cursor"].getStr() == "pointer"
  doAssert child["text"].getStr() == "Ação €100"

proc testBrowserDetectionLive*() =
  ## Positive browser detection lives in the live suite only (AUDIT TA-01):
  ## default discovery, explicit path, env override, and missing-binary error.
  let found = detectBrowser()
  doAssert fileExists(found), "detectBrowser() returned missing path: " & found
  doAssert detectBrowser(found) == found
  let prevEnv = getEnv("SHAPESHIFTER_BROWSER")
  putEnv("SHAPESHIFTER_BROWSER", found)
  defer:
    if prevEnv.len > 0: putEnv("SHAPESHIFTER_BROWSER", prevEnv)
    else: delEnv("SHAPESHIFTER_BROWSER")
  doAssert detectBrowser() == found
  var missingErr = false
  try:
    discard detectBrowser("/nonexistent/live/chrome_binary_xyz")
  except IOError:
    missingErr = true
  doAssert missingErr
