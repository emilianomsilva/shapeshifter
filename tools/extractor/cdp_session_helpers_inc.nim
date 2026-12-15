proc reportWarning(warnings: var seq[string]; message: string) =
  warnings.add(message); stderr.writeLine("EXTRACT WARNING: " & message)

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
  let reqId = cdp.nextId; inc cdp.nextId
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

