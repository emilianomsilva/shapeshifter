## Shared helpers for tests/test_extractor_cdp.nim (keeps the live suite
## under the 450-line test cap) plus live-only browser detection coverage.

import std/[algorithm, json, os, strutils]
import extractor/browser_detect

proc nearEq*(a, b: float64; tol = 0.01): bool =
  abs(a - b) <= tol

proc findNode*(nodes: JsonNode; id: string): JsonNode =
  for n in nodes:
    if n["id"].getStr() == id:
      return n
  doAssert false, "Missing expected node id: " & id

proc tempProfileNames*(): seq[string] =
  ## Sorted temp-profile directory names (set-diff leak check: a leak is a
  ## NEW profile name after the run, not merely a count change).
  for kind, path in walkDir(getTempDir()):
    if kind == pcDir and extractFilename(path).startsWith("shapeshifter_cdp_"):
      result.add(extractFilename(path))
  result.sort()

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
