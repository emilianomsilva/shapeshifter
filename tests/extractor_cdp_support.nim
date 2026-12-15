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

proc extractWithWarnings(htmlPath: string; w1, h1, w2, h2: int;
                         warnings: var seq[string]): JsonNode =
  let cfg = BrowserConfig(
    browserBin: detectBrowser(), port: 0,
    w1: w1, h1: h1, w2: w2, h2: h2, timeoutMs: 8000
  )
  result = extractScreenIr(cfg, htmlPath, warnings)
  let errs = validateIrJson(result)
  doAssert errs.len == 0, "Extracted IR failed validation:\n  - " & errs.join("\n  - ")

proc extractFixtureWithWarnings*(htmlPath: string;
                                 warnings: var seq[string]): JsonNode =
  extractWithWarnings(htmlPath, 1000, 700, 1200, 800, warnings)

proc hasWarning*(warnings: seq[string]; needle: string): bool =
  for w in warnings:
    if needle in w:
      return true
  result = false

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

const ResidualHtml = r"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>Extractor Residual Warnings Fixture</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body { width: 100%; height: 100%; overflow: hidden; background-color: rgb(15, 23, 42); color: rgb(241, 245, 249); font-family: Inter, sans-serif; }
    #multiShadow { position: fixed; left: 20px; top: 20px; width: 180px; height: 40px; background-color: rgb(30, 41, 59); color: rgb(248, 250, 252); border: 1px solid rgb(51, 65, 85); border-radius: 6px; box-shadow: 0 2px 6px rgba(0,0,0,0.5), inset 0 0 0 2px rgba(59,130,246,0.8); font-family: monospace; font-size: 14px; letter-spacing: 1.5px; outline: 2px solid rgb(59,130,246); outline-offset: 3px; }
    #multiShadow:hover { background-color: rgb(51, 65, 85); }
    #multiShadow:active { background-color: rgb(15, 23, 42); }
    #multiShadow:focus { outline-offset: 1px; }
    #multiShadow::before { content: "badge"; }
    #roInput { position: fixed; left: 20px; top: 80px; width: 180px; height: 32px; background-color: rgb(15, 23, 42); color: rgb(241, 245, 249); border: 1px solid rgb(71, 85, 105); }
    #roInput:hover { border-color: rgb(59, 130, 246); }
    #roInput:focus { border-color: rgb(16, 185, 129); }
    #bgUrl { position: fixed; left: 20px; top: 130px; width: 80px; height: 24px; background-image: url("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEklEQVR42mP8z8DwnwEImBgAAQcDAf9Y5a1kAAAAAElFTkSuQmCC"); }
    #radialPct { position: fixed; left: 120px; top: 130px; width: 80px; height: 24px; background-image: radial-gradient(circle at 25% 75%, rgb(20, 184, 166) 0%, rgb(15, 118, 110) 100%); }
    #radialPx { position: fixed; left: 220px; top: 130px; width: 80px; height: 24px; background-image: radial-gradient(circle at 10px 20px, rgb(20, 184, 166) 0%, rgb(15, 118, 110) 100%); }
    #layeredBg { position: fixed; left: 320px; top: 130px; width: 80px; height: 24px; background-image: linear-gradient(90deg, rgb(1, 2, 3) 0%, rgb(4, 5, 6) 100%), linear-gradient(90deg, rgb(7, 8, 9) 0%, rgb(10, 11, 12) 100%); }
    #rotated { position: fixed; left: 20px; top: 180px; width: 80px; height: 30px; background-color: rgb(30, 41, 59); transform: rotate(15deg); }
    #svgHost { position: fixed; left: 120px; top: 180px; width: 64px; height: 64px; background-color: rgb(23, 29, 39); }
    #shadowHost { position: fixed; left: 220px; top: 180px; width: 64px; height: 32px; background-color: rgb(30, 41, 59); }
    #nonlinWidth { position: fixed; left: 20px; top: 300px; width: 100px; height: 30px; background-color: rgb(30, 41, 59); }
    #nonlinHeight { position: fixed; left: 160px; top: 300px; width: 100px; height: 30px; background-color: rgb(30, 41, 59); }
    #spriteStage { position: fixed; left: 320px; top: 300px; width: 80px; height: 80px; background-color: rgb(30, 41, 59); }
    @media (min-width: 1050px) { #nonlinWidth { left: 200px; } }
    @media (min-height: 745px) { #nonlinHeight { top: 200px; } }
  </style>
</head>
<body data-screen="extractor_residuals">
  <button id="multiShadow" data-id="multiShadow" type="button">Mono Shadow</button>
  <input id="roInput" data-input="roInput" type="text" readonly role="textbox"
         aria-label="Ação label" aria-description="Hint aqui" aria-valuetext="€100 日本語" value="texto" />
  <div id="bgUrl" data-panel="bgUrl"></div>
  <div id="radialPct" data-panel="radialPct"></div>
  <div id="radialPx" data-panel="radialPx"></div>
  <div id="layeredBg" data-panel="layeredBg"></div>
  <div id="rotated" data-panel="rotated"></div>
  <div id="svgHost" data-panel="svgHost"><svg viewBox="0 0 64 64" width="64" height="64"><path d="M4 60 L32 4 L60 60 Z" fill="rgb(15,23,42)" stroke="rgb(255,255,255)" stroke-width="2" stroke-linecap="round" stroke-linejoin="bevel" stroke-dasharray="4 2" fill-rule="evenodd"/></svg></div>
  <div id="shadowHost" data-panel="shadowHost"></div>
  <iframe id="ignoredFrame"></iframe>
  <canvas id="ignoredCanvas" width="20" height="20"></canvas>
  <img id="bigImg" data-panel="bigImg" style="position:fixed;left:20px;top:230px;width:40px;height:4px" src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='2049' height='4'%3E%3Crect width='2049' height='4' fill='%230f172a'/%3E%3C/svg%3E" alt="oversized" />
  <div id="nonlinWidth" data-panel="nonlinWidth"></div>
  <div id="nonlinHeight" data-panel="nonlinHeight"></div>
  <div id="spriteStage" data-viewport="spriteStage">
    <ss-sprite id="missingImg" kind="image" x="0" y="0" width="1" height="1" src="missing.png"></ss-sprite>
    <ss-sprite id="oversizedImg" kind="image" x="1" y="0" width="1" height="1" src="shapeshifter_oversized_sprite.png"></ss-sprite>
  </div>
  <script>document.getElementById('shadowHost').attachShadow({ mode: 'open' }).innerHTML = '<span>shadow</span>';</script>
</body>
</html>
"""

proc testExtractorResidualsLive*() =
  let htmlPath = getTempDir() / ("shapeshifter_extract_residuals_" & $getCurrentProcessId() & ".html")
  let bigSprite = parentDir(htmlPath) / "shapeshifter_oversized_sprite.png"
  writeFile(htmlPath, ResidualHtml)
  writeFile(bigSprite, repeat('x', 16_000_001))
  defer:
    if fileExists(htmlPath): removeFile(htmlPath)
    if fileExists(bigSprite): removeFile(bigSprite)

  var warnings: seq[string] = @[]
  let ir = extractFixtureWithWarnings(htmlPath, warnings)
  let ms = findNode(ir["nodes"], "multiShadow")
  doAssert ms["styleNormal"]["shadows"].len == 2
  doAssert nearEq(ms["styleNormal"]["shadow"]["offsetY"].getFloat(), 2.0)
  doAssert ms["styleNormal"]["shadows"][1]["inset"].getBool()
  doAssert nearEq(ms["styleNormal"]["letterSpacing"].getFloat(), 1.5)
  doAssert ms["styleNormal"]["monospace"].getBool()
  doAssert nearEq(ms["styleNormal"]["outlineWidth"].getFloat(), 2.0)
  doAssert nearEq(ms["styleNormal"]["outlineOffset"].getFloat(), 3.0)
  doAssert ms["styleNormal"]["outlineColor"]["b"].getInt() == 246
  doAssert ms.hasKey("styleHover") and ms.hasKey("styleActive") and ms.hasKey("styleFocus")
  doAssert ms["styleNormal"]["bgColor"] != ms["styleHover"]["bgColor"]
  doAssert nearEq(ms["styleFocus"]["outlineOffset"].getFloat(), 1.0)

  let ro = findNode(ir["nodes"], "roInput")
  doAssert ro["readOnly"].getBool()
  doAssert ro["a11yRole"].getStr() == "textbox"
  doAssert ro["a11yLabel"].getStr() == "Ação label"
  doAssert ro["a11yHint"].getStr() == "Hint aqui"
  doAssert ro["a11yValue"].getStr() == "€100 日本語"
  doAssert ro["styleNormal"]["borderColor"] != ro["styleHover"]["borderColor"]
  doAssert ro["styleNormal"]["borderColor"] != ro["styleFocus"]["borderColor"]

  let rp = findNode(ir["nodes"], "radialPct")
  doAssert rp["styleNormal"]["gradient"]["kind"].getStr() == "radial"
  doAssert nearEq(rp["styleNormal"]["gradient"]["cx"].getFloat(), 0.25)
  doAssert nearEq(rp["styleNormal"]["gradient"]["cy"].getFloat(), 0.75)
  let rx = findNode(ir["nodes"], "radialPx")
  doAssert nearEq(rx["styleNormal"]["gradient"]["cx"].getFloat(), 0.5)
  doAssert nearEq(rx["styleNormal"]["gradient"]["cy"].getFloat(), 0.5)
  let lb = findNode(ir["nodes"], "layeredBg")
  doAssert lb["styleNormal"]["gradient"]["stops"].len == 2
  doAssert lb["styleNormal"]["gradient"]["stops"][0]["color"]["r"].getInt() == 1
  let svg = findNode(ir["nodes"], "svgHost")
  doAssert svg["svgPaths"].len >= 1
  doAssert svg["svgPaths"][0]["strokeCap"].getStr() == "round"
  doAssert svg["svgPaths"][0]["strokeJoin"].getStr() == "bevel"
  let big = findNode(ir["nodes"], "bigImg")
  doAssert big.hasKey("imageId") and ir["images"].len >= 1

  doAssert hasWarning(warnings, "Unsupported background-image") and hasWarning(warnings, "bgUrl")
  doAssert hasWarning(warnings, "Radial gradient center") and hasWarning(warnings, "radialPx")
  doAssert hasWarning(warnings, "Multiple gradient/background layers") and hasWarning(warnings, "layeredBg")
  doAssert hasWarning(warnings, "Rotation/skew transform") and hasWarning(warnings, "rotated")
  doAssert hasWarning(warnings, "::before") and hasWarning(warnings, "multiShadow")
  doAssert hasWarning(warnings, "Shadow DOM root ignored") and hasWarning(warnings, "shadowHost")
  doAssert hasWarning(warnings, "Iframe ignored") and hasWarning(warnings, "ignoredFrame")
  doAssert hasWarning(warnings, "Canvas bitmap ignored") and hasWarning(warnings, "ignoredCanvas")
  doAssert hasWarning(warnings, "Oversized <img>") and hasWarning(warnings, "bigImg")
  doAssert hasWarning(warnings, "SVG fill-rule") and hasWarning(warnings, "stroke-dasharray")
  doAssert hasWarning(warnings, "Sprite image 'missingImg'") and hasWarning(warnings, "not found")
  doAssert hasWarning(warnings, "Sprite image 'oversizedImg'") and hasWarning(warnings, "16 MB cap")
  doAssert hasWarning(warnings, "non-linear anchor residual") and hasWarning(warnings, "nonlinWidth")
  doAssert hasWarning(warnings, "non-linear anchor residual") and hasWarning(warnings, "nonlinHeight")

  var narrowWarnings: seq[string] = @[]
  discard extractWithWarnings(htmlPath, 1000, 700, 1001, 800, narrowWarnings)
  doAssert hasWarning(narrowWarnings, "non-linear anchor residual")
  doAssert hasWarning(narrowWarnings, "nonlinHeight")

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
