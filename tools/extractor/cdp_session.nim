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

proc reportWarning(warnings: var seq[string]; message: string) =
  warnings.add(message)
  stderr.writeLine("EXTRACT WARNING: " & message)

proc mergeMotionData*(nodes: JsonNode; motionData: JsonNode) =
  ## Merges motion/overlay data into nodes by stable node id. Fails loudly on
  ## any count/id mismatch instead of silently dropping the whole screen's motion.
  if motionData == nil or motionData.kind == JNull:
    raise newException(ValueError, "ExtractMotionJs returned no motion/overlay data.")
  if motionData.kind != JObject:
    raise newException(ValueError, "ExtractMotionJs returned a non-object motion payload.")
  if motionData.hasKey("error"):
    raise newException(ValueError, motionData["error"].getStr())
  if not motionData.hasKey("byIdx") or motionData["byIdx"].kind != JArray:
    raise newException(ValueError, "ExtractMotionJs returned no byIdx motion array.")
  if nodes.kind != JArray:
    raise newException(ValueError, "Extracted nodes payload is not an array.")
  let byIdx = motionData["byIdx"]
  if byIdx.len != nodes.len:
    raise newException(
      ValueError,
      fmt"Motion/overlay data count mismatch: {byIdx.len} motion entries vs {nodes.len} extracted nodes; refusing to drop motion data."
    )
  let ids = motionData.getOrDefault("ids")
  if ids == nil or ids.kind != JArray or ids.len != byIdx.len:
    raise newException(ValueError, "ExtractMotionJs returned missing or misaligned node ids.")
  var byId = initTable[string, JsonNode]()
  for i in 0 ..< ids.len:
    if ids[i].kind != JString or ids[i].getStr().len == 0:
      raise newException(ValueError, fmt"Invalid node id in motion/overlay payload at index {i}.")
    let nodeId = ids[i].getStr()
    if byId.hasKey(nodeId):
      raise newException(ValueError, fmt"Duplicate node id '{nodeId}' in motion/overlay payload.")
    if byIdx[i].kind != JObject:
      raise newException(ValueError, fmt"Motion/overlay entry for node '{nodeId}' is not an object.")
    byId[nodeId] = byIdx[i]
  for i in 0 ..< nodes.len:
    let nodeId = nodes[i]["id"].getStr()
    if not byId.hasKey(nodeId):
      raise newException(ValueError, fmt"Motion/overlay data missing entry for node '{nodeId}'.")
    let m = byId[nodeId]
    for k in ["transitions", "animation", "overlay", "overlayInitialOpen"]:
      if m.hasKey(k):
        nodes[i][k] = m[k]

proc sendCdp(cdp: CdpClient; methodName: string; params: JsonNode): JsonNode =
  let reqId = cdp.nextId
  inc cdp.nextId
  let payload = %*{
    "id": reqId,
    "method": methodName,
    "params": params
  }
  cdp.ws.sendText($payload)
  let timeoutSec = float(max(1, cdp.ws.timeoutMs)) / 1000.0
  let deadline = epochTime() + timeoutSec
  while true:
    var raw = ""
    try:
      raw = cdp.ws.recvTextUntil(deadline)
    except WsTimeoutError:
      break
    let msg = parseJson(raw)
    if msg.kind == JObject and msg.hasKey("id") and msg["id"].kind == JInt and
       msg["id"].getInt() == reqId:
      if msg.hasKey("error"):
        let errObj = msg["error"]
        let errMsg = if errObj.hasKey("message"): errObj["message"].getStr() else: $errObj
        raise newException(IOError, fmt"CDP error in {methodName}: {errMsg}")
      return msg.getOrDefault("result")
  raise newException(IOError, fmt"Timed out waiting for CDP response to {methodName} (id={reqId}).")

proc evalJs(cdp: CdpClient; expression: string; awaitPromise = false): JsonNode =
  let res = cdp.sendCdp("Runtime.evaluate", %*{
    "expression": expression,
    "returnByValue": true,
    "awaitPromise": awaitPromise
  })
  if res.hasKey("exceptionDetails"):
    raise newException(IOError, "JS exception in page during extraction: " & $res["exceptionDetails"])
  let inner = res.getOrDefault("result")
  if inner == nil:
    return newJNull()
  result = inner.getOrDefault("value")

proc setViewport(cdp: CdpClient; width, height: int) =
  discard cdp.sendCdp("Emulation.setDeviceMetricsOverride", %*{
    "width": width,
    "height": height,
    "deviceScaleFactor": 1,
    "mobile": false
  })
  discard cdp.evalJs(WaitTwoFramesJs, awaitPromise = true)

proc forceAndSampleStyle(cdp: CdpClient; nodeId, idx: int;
                         classes: seq[string]): JsonNode =
  var forcedArr = newJArray()
  for c in classes:
    forcedArr.add(%c)
  discard cdp.sendCdp("CSS.forcePseudoState", %*{
    "nodeId": nodeId,
    "forcedPseudoClasses": forcedArr
  })
  let val = cdp.evalJs(sampleStyleForIdxJs(idx))
  if val == nil or val.kind != JString:
    return newJNull()
  result = parseJson(val.getStr())

proc extractPseudoStates(cdp: CdpClient; nodes: JsonNode) =
  let doc = cdp.sendCdp("DOM.getDocument", %*{"depth": -1})
  let rootNodeId = doc["root"]["nodeId"].getInt()

  for i in 0 ..< nodes.len:
    let node = nodes[i]
    let kind = node["kind"].getStr()
    if kind notin ["button", "textInput", "textArea", "checkbox", "radio", "select", "slider"]:
      continue

    let qRes = cdp.sendCdp("DOM.querySelector", %*{
      "nodeId": rootNodeId,
      "selector": fmt"[data-ss-idx=""{i}""]"
    })
    let targetNodeId = qRes.getOrDefault("nodeId").getInt(0)
    if targetNodeId <= 0:
      raise newException(IOError, fmt"Failed to resolve DOM nodeId for data-ss-idx={i}.")

    try:
      let hoverSt = cdp.forceAndSampleStyle(targetNodeId, i, @["hover"])
      if hoverSt.kind == JObject:
        node["styleHover"] = hoverSt
      if kind != "textInput":
        let activeSt = cdp.forceAndSampleStyle(targetNodeId, i, @["hover", "active"])
        if activeSt.kind == JObject:
          node["styleActive"] = activeSt
      let focusSt = cdp.forceAndSampleStyle(targetNodeId, i, @["focus", "focus-visible"])
      if focusSt.kind == JObject:
        node["styleFocus"] = focusSt
    finally:
      discard cdp.sendCdp("CSS.forcePseudoState", %*{
        "nodeId": targetNodeId,
        "forcedPseudoClasses": newJArray()
      })

proc parseRect(r: JsonNode): Rect =
  result = Rect(
    x: float32(r["x"].getFloat()),
    y: float32(r["y"].getFloat()),
    w: float32(r["w"].getFloat()),
    h: float32(r["h"].getFloat())
  )

proc spriteDropWarning(warnings: var seq[string]; node: JsonNode; src, reason: string) =
  let idNode = if node.kind == JObject: node.getOrDefault("id") else: nil
  let nid = if idNode != nil and idNode.kind == JString: idNode.getStr() else: ""
  let who = if nid.len > 0: "'" & nid & "'" else: "sprite"
  let shown = if src.len > 64: src[0 ..< 64] & "..." else: src
  reportWarning(warnings, fmt"Sprite image {who} src '{shown}' {reason}")

proc inlineSpriteImageSrcs(node: JsonNode; htmlDir: string; images: var seq[JsonNode];
                           warnings: var seq[string]): JsonNode =
  ## Phase 18.4: inline `<ss-sprite kind="image" src="...">`; local/data URIs only, drops warn.
  result = node
  case node.kind
  of JObject:
    if node.hasKey("imageSrc"):
      let src = node["imageSrc"].getStr()
      node.delete("imageSrc")
      let existingId = node.getOrDefault("imageId")
      if existingId == nil or existingId.kind != JString or existingId.getStr().len == 0:
        var mime = ""
        var b64 = ""
        var drop = if src.len == 0: "dropped (empty src)" else: ""
        if src.len > 0:
          if src.startsWith("data:"):
            let comma = src.find(',')
            if comma <= 0 or ";base64" notin src[5 ..< comma]:
              drop = "dropped (unsupported data URI; expected base64)"
            else:
              let rawB64 = src[comma + 1 ..< src.len]
              if rawB64.len == 0:
                drop = "dropped (empty base64 payload)"
              elif rawB64.len > 22_000_000: # ~16 MiB decoded cap
                drop = "dropped (data URI exceeds 16 MiB decoded cap)"
              else:
                mime = src[5 ..< comma].split(';')[0]
                b64 = rawB64
          elif src.startsWith("http://") or src.startsWith("https://"):
            drop = "dropped (remote URL not fetched by offline extractor)"
          else:
            # Audit hardening: resolve symlinks, contain under HTML dir, regular file, size cap, magic sniff.
            let absDir = normalizedPath(absolutePath(htmlDir))
            var absPath = normalizedPath(absolutePath(if src.isAbsolute(): src else: htmlDir / src))
            if symlinkExists(absPath):
              absPath = normalizedPath(expandSymlink(absPath))
            if not absPath.startsWith(absDir & $DirSep):
              drop = "dropped (path escapes the HTML directory)"
            elif not fileExists(absPath):
              drop = "dropped (local file not found)"
            else:
              let info = getFileInfo(absPath)
              if info.kind != pcFile:
                drop = "dropped (not a regular file)"
              elif info.size > 16_000_000'i64:
                drop = "dropped (local file exceeds 16 MB cap)"
              else:
                let bytes = readFile(absPath)
                if bytes.startsWith("\x89PNG\r\n\x1a\n"):
                  mime = "image/png"; b64 = encode(bytes)
                elif bytes.startsWith("\xFF\xD8\xFF"):
                  mime = "image/jpeg"; b64 = encode(bytes)
                elif bytes.startsWith("GIF8"):
                  mime = "image/gif"; b64 = encode(bytes)
                else:
                  drop = "dropped (unsupported image bytes; expected PNG/JPEG/GIF)"
        if b64.len > 0:
          if mime.len == 0: mime = "image/png"
          let imgId = "img_sprite_" & $images.len
          images.add(%*{"id": imgId, "mimeType": mime, "dataBase64": b64})
          node["imageId"] = %imgId
        elif drop.len > 0:
          spriteDropWarning(warnings, node, src, drop)
    var ks: seq[string] = @[]
    for k in node.keys:
      ks.add(k)
    for k in ks:
      node[k] = inlineSpriteImageSrcs(node[k], htmlDir, images, warnings)
  of JArray:
    for idx in 0 ..< node.len:
      node.elems[idx] = inlineSpriteImageSrcs(node.elems[idx], htmlDir, images, warnings)
  of JNull, JBool, JInt, JFloat, JString:
    discard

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
