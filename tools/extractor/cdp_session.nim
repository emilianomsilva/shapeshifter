## Pure-Nim Chrome DevTools Protocol (CDP) session & 2-resolution IR extraction.
## Zero Node.js, zero Python, zero Playwright. Uses ws_client + anchor_infer.

import std/[base64, httpclient, json, os, strformat, strutils, tables, times]
import contracts/geometry
import ./[anchor_infer, browser_detect, cdp_scripts, ws_client]

type
  CdpClient = ref object
    ws: WsClient
    nextId: int

proc waitForPageWsUrl*(port: int; timeoutMs = 8000): string =
  ## Polls http://127.0.0.1:<port>/json/list for the first page target WS URL.
  if port <= 0 or port > 65535:
    raise newException(ValueError, fmt"Invalid Chrome DevTools port: {port} (expected 1..65535).")
  if timeoutMs <= 0:
    raise newException(ValueError, fmt"waitForPageWsUrl timeoutMs must be positive, got {timeoutMs}.")
  let client = newHttpClient(timeout = 1000)
  defer:
    client.close()
  let deadline = epochTime() + float(timeoutMs) / 1000.0
  let endpoint = fmt"http://127.0.0.1:{port}/json/list"
  while epochTime() < deadline:
    try:
      let body = client.getContent(endpoint)
      let tabs = parseJson(body)
      if tabs.kind == JArray:
        for tab in tabs:
          if tab.hasKey("type") and tab["type"].getStr() == "page" and
             tab.hasKey("webSocketDebuggerUrl"):
            return tab["webSocketDebuggerUrl"].getStr()
    except CatchableError:
      discard
    sleep(50)
  raise newException(
    IOError,
    fmt"Timed out waiting for Chrome DevTools page target at {endpoint} " &
    "(check --browser and that Chrome supports --headless=new or --headless)."
  )

include ./cdp_session_helpers_inc
proc extractScreenIrImpl(cfg: BrowserConfig; htmlPath: string;
                         warnings: var seq[string]): JsonNode =
  ## Launches headless browser, extracts R1 + pseudo-states + R2, infers anchors,
  ## and returns the complete ScreenIR JSON object matching spec/ir_schema_v1.json.
  let launched = launchHeadlessBrowser(cfg, htmlPath)
  defer:
    closeBrowser(launched)

  let wsUrl = waitForPageWsUrl(launched.port, cfg.timeoutMs)
  let ws = wsConnect(wsUrl, cfg.timeoutMs)
  defer:
    ws.close()

  let cdp = CdpClient(ws: ws, nextId: 1)
  defer:
    try:
      discard cdp.sendCdp("Browser.close", %*{})
    except CatchableError:
      discard
  discard cdp.sendCdp("Page.enable", %*{})
  discard cdp.sendCdp("DOM.enable", %*{})
  discard cdp.sendCdp("CSS.enable", %*{})
  discard cdp.sendCdp("Runtime.enable", %*{})

  discard cdp.evalJs(WaitReadyJs, awaitPromise = true)
  cdp.setViewport(cfg.w1, cfg.h1)
  let motionVal = cdp.evalJs(ExtractMotionJs)
  if motionVal == nil or motionVal.kind != JString:
    raise newException(IOError, "Failed to evaluate motion/overlay extraction script in browser.")
  let motionData = parseJson(motionVal.getStr())

  discard cdp.evalJs(FreezeTransitionsJs)
  discard cdp.evalJs(WaitTwoFramesJs, awaitPromise = true)

  # 1. Reference Viewport R1 (with animations frozen for deterministic layout + pseudo states)
  let r1Val = cdp.evalJs(DiscoverR1Js)
  if r1Val == nil or r1Val.kind != JString:
    raise newException(IOError, "Failed to evaluate DOM discovery script in browser.")
  let r1Data = parseJson(r1Val.getStr())
  if r1Data.hasKey("error"):
    raise newException(ValueError, r1Data["error"].getStr())

  let nodes = r1Data["nodes"]
  let warnNode = r1Data.getOrDefault("warnings")
  if warnNode != nil and warnNode.kind == JArray:
    for w in warnNode:
      if w.kind == JString and w.getStr().len > 0:
        reportWarning(warnings, w.getStr())
  if nodes.len == 0:
    reportWarning(warnings, "no extractable nodes found in " & htmlPath & " (empty ScreenIR)")
  mergeMotionData(nodes, motionData)
  cdp.extractPseudoStates(nodes)

  # 2. Reference Viewport R2
  cdp.setViewport(cfg.w2, cfg.h2)
  let r2Val = cdp.evalJs(SampleR2RectsJs)
  if r2Val == nil or r2Val.kind != JString:
    raise newException(IOError, "Failed to sample R2 bounding rectangles in browser.")
  let r2Rects = parseJson(r2Val.getStr())
  if r2Rects.kind != JArray or r2Rects.len != nodes.len:
    raise newException(IOError, "R2 node count mismatch during anchor inference.")

  # 3. Infer linear anchors and normalize IR output matching spec/ir_schema_v1.json
  let rw1 = float32(cfg.w1)
  let rh1 = float32(cfg.h1)
  let rw2 = float32(cfg.w2)
  let rh2 = float32(cfg.h2)

  var anchors: seq[AnchorSpec] = @[]
  var r1Rects: seq[Rect] = @[]
  for i in 0 ..< nodes.len:
    let node = nodes[i]
    let rect1 = parseRect(node["baseRect"])
    let rect2 = parseRect(r2Rects[i])
    let minW = float32(node["minW"].getFloat())
    let minH = float32(node["minH"].getFloat())
    let anc = inferAnchor(rect1, rect2, rw1, rh1, rw2, rh2, minW, minH)
    anchors.add(anc)
    r1Rects.add(rect1)
    node.delete("minW")
    node.delete("minH")
    node["anchor"] = %*{
      "ax": float64(anc.ax),
      "ay": float64(anc.ay),
      "aw": float64(anc.aw),
      "ah": float64(anc.ah),
      "minW": float64(anc.minW),
      "minH": float64(anc.minH)
    }

  # 3b. 3rd-sample linearity residual check (midpoint viewport, per valid axis)
  let w3Raw = (cfg.w1 + cfg.w2) div 2
  let h3Raw = (cfg.h1 + cfg.h2) div 2
  let checkW = w3Raw != cfg.w1 and w3Raw != cfg.w2
  let checkH = h3Raw != cfg.h1 and h3Raw != cfg.h2
  let w3 = if checkW: w3Raw else: cfg.w1
  let h3 = if checkH: h3Raw else: cfg.h1
  if nodes.len > 0 and (checkW or checkH):
    cdp.setViewport(w3, h3)
    let r3Val = cdp.evalJs(SampleR2RectsJs)
    if r3Val == nil or r3Val.kind != JString:
      reportWarning(warnings, "Third-sample anchor linearity check skipped: missing R3 payload.")
    else:
      let r3Rects = parseJson(r3Val.getStr())
      if r3Rects.kind != JArray or r3Rects.len != nodes.len:
        reportWarning(warnings, "Third-sample anchor linearity check skipped: R3 node count mismatch.")
      else:
        for i in 0 ..< nodes.len:
          let errPx = maxAnchorResidual(anchors[i], r1Rects[i], parseRect(r3Rects[i]),
                                        rw1, rh1, float32(w3), float32(h3),
                                        checkX = checkW, checkW = checkW,
                                        checkY = checkH, checkH = checkH)
          if errPx > 2.0'f32:
            let errStr = formatFloat(float64(errPx), ffDecimal, 1)
            let nodeId = nodes[i]["id"].getStr()
            reportWarning(warnings, fmt"non-linear anchor residual {errStr}px for node '{nodeId}' at {w3}x{h3}")

  # Phase 18.4: inline ss-sprite image sources into baked image assets.
  var spriteImages: seq[JsonNode] = @[]
  let htmlDir = parentDir(htmlPath)
  for node in nodes:
    if node.hasKey("scene2d"):
      node["scene2d"] = inlineSpriteImageSrcs(node["scene2d"], htmlDir, spriteImages, warnings)
  if spriteImages.len > 0:
    let existingImgs = r1Data.getOrDefault("images")
    if existingImgs != nil and existingImgs.kind == JArray:
      for img in spriteImages:
        existingImgs.add(img)
    else:
      r1Data["images"] = %spriteImages

  let (_, stem, _) = splitFile(htmlPath)
  let screenId =
    if r1Data["screenId"].getStr().len > 0: r1Data["screenId"].getStr()
    else: stem

  let imagesNode = r1Data.getOrDefault("images")
  let themeTokNode = r1Data.getOrDefault("themeTokens")
  let lightThemeTokNode = r1Data.getOrDefault("lightThemeTokens")
  let animsNode =
    if motionData.kind == JObject: motionData.getOrDefault("animations")
    else: newJNull()

  result = %*{
    "schemaVersion": "2.0.0",
    "screenId": screenId,
    "title": r1Data["title"],
    "titleI18nKey": r1Data["titleI18nKey"],
    "direction": r1Data["direction"],
    "backgroundColor": r1Data["backgroundColor"],
    "fontFamily": r1Data["fontFamily"],
    "refW1": cfg.w1,
    "refH1": cfg.h1,
    "refW2": cfg.w2,
    "refH2": cfg.h2,
    "minWindowW": r1Data["minWindowW"],
    "minWindowH": r1Data["minWindowH"],
    "nodes": nodes
  }
  if imagesNode != nil and imagesNode.kind == JArray and imagesNode.len > 0:
    result["images"] = imagesNode
  if animsNode != nil and animsNode.kind == JArray and animsNode.len > 0:
    result["animations"] = animsNode
  if themeTokNode != nil and themeTokNode.kind == JObject:
    result["themeTokens"] = themeTokNode
  if lightThemeTokNode != nil and lightThemeTokNode.kind == JObject:
    result["lightThemeTokens"] = lightThemeTokNode

proc extractScreenIr*(cfg: BrowserConfig; htmlPath: string;
                      warnings: var seq[string]): JsonNode =
  ## Same as extractScreenIr but also collects emitted extraction warnings.
  result = extractScreenIrImpl(cfg, htmlPath, warnings)

proc extractScreenIr*(cfg: BrowserConfig; htmlPath: string): JsonNode =
  var warnings: seq[string] = @[]
  result = extractScreenIrImpl(cfg, htmlPath, warnings)
