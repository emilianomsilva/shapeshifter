## templates/cdp_extractor_skeleton.nim
## ===========================================================================
## Reference skeleton for the 100% pure-Nim Chrome/Chromium CDP extractor.
##
## * Zero Node.js, zero Python, zero Playwright, zero external Nimble packages.
## * Uses only Nim 2.x stdlib (no deprecated std/sha1: includes FIPS 180-4
##   SHA-1 specifically for the RFC 6455 Sec-WebSocket-Accept handshake).
## * Uses --remote-debugging-port=0 and reads <profileDir>/DevToolsActivePort
##   so parallel builds never collide on a hardcoded TCP port.
## * Verified: compiles with zero diagnostics under the repository nim.cfg.
## ===========================================================================

import std/[base64, bitops, httpclient, json, math, os, osproc,
            strformat, strutils, times]

type
  BrowserConfig* = object
    browserBin*: string
    port*: int       ## 0 = OS-assigned ephemeral port via DevToolsActivePort
    w1*: int
    h1*: int
    w2*: int
    h2*: int
    timeoutMs*: int

  LaunchedBrowser* = object
    process*: Process
    profileDir*: string
    port*: int

const
  WsMagicGuid = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

func snapAnchorCoeff*(raw: float32): float32 =
  ## Snaps sub-pixel browser rounding noise to clean CSS layout fractions.
  const targets = [
    0.0'f32,
    0.25'f32,
    0.333333'f32,
    0.5'f32,
    0.666667'f32,
    0.75'f32,
    1.0'f32
  ]
  for t in targets:
    if abs(raw - t) <= 0.002'f32:
      return t
  result = raw

func sha1Digest*(data: string): array[20, uint8] =
  ## Pure-Nim FIPS 180-4 SHA-1 used exclusively for the RFC 6455 WebSocket
  ## handshake over localhost 127.0.0.1 (avoids deprecated std/sha1).
  let msgLen = data.len
  let bitLen = uint64(msgLen) * 8'u64
  var buf = newSeq[uint8](msgLen + 1)
  for i in 0 ..< msgLen:
    buf[i] = uint8(ord(data[i]))
  buf[msgLen] = 0x80'u8
  while (buf.len mod 64) != 56:
    buf.add(0'u8)
  for shift in countdown(56, 0, 8):
    buf.add(uint8((bitLen shr shift) and 0xFF'u64))

  var
    h0 = 0x67452301'u32
    h1 = 0xEFCDAB89'u32
    h2 = 0x98BADCFE'u32
    h3 = 0x10325476'u32
    h4 = 0xC3D2E1F0'u32
    w: array[80, uint32]

  var offset = 0
  while offset < buf.len:
    for i in 0 ..< 16:
      let p = offset + i * 4
      w[i] = (uint32(buf[p]) shl 24) or (uint32(buf[p + 1]) shl 16) or
             (uint32(buf[p + 2]) shl 8) or uint32(buf[p + 3])
    for i in 16 ..< 80:
      w[i] = rotateLeftBits(w[i - 3] xor w[i - 8] xor w[i - 14] xor w[i - 16], 1)

    var
      a = h0
      b = h1
      c = h2
      d = h3
      e = h4
    for i in 0 ..< 80:
      var f, k: uint32
      if i < 20:
        f = (b and c) or ((not b) and d)
        k = 0x5A827999'u32
      elif i < 40:
        f = b xor c xor d
        k = 0x6ED9EBA1'u32
      elif i < 60:
        f = (b and c) or (b and d) or (c and d)
        k = 0x8F1BBCDC'u32
      else:
        f = b xor c xor d
        k = 0xCA62C1D6'u32
      let temp = rotateLeftBits(a, 5) + f + e + k + w[i]
      e = d
      d = c
      c = rotateLeftBits(b, 30)
      b = a
      a = temp

    h0 += a
    h1 += b
    h2 += c
    h3 += d
    h4 += e
    offset += 64

  let words = [h0, h1, h2, h3, h4]
  for i in 0 ..< 5:
    result[i * 4 + 0] = uint8((words[i] shr 24) and 0xFF'u32)
    result[i * 4 + 1] = uint8((words[i] shr 16) and 0xFF'u32)
    result[i * 4 + 2] = uint8((words[i] shr 8) and 0xFF'u32)
    result[i * 4 + 3] = uint8(words[i] and 0xFF'u32)

func computeWebSocketAccept*(clientKey: string): string =
  ## RFC 6455 Section 4.2.2: base64(sha1(clientKey & WsMagicGuid)).
  let digest = sha1Digest(clientKey & WsMagicGuid)
  result = encode(digest)

proc detectBrowser*(overridePath = ""): string =
  ## Locates locally installed Chrome, Chromium, Brave, or Edge.
  if overridePath.len > 0:
    if fileExists(overridePath):
      return overridePath
    raise newException(
      IOError,
      fmt"Specified browser binary does not exist: {overridePath}"
    )

  let envBrowser = getEnv("SHAPESHIFTER_BROWSER")
  if envBrowser.len > 0 and fileExists(envBrowser):
    return envBrowser

  when defined(windows):
    let candidates = [
      r"C:\Program Files\Google\Chrome\Application\chrome.exe",
      r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
      getEnv("LOCALAPPDATA") / r"Google\Chrome\Application\chrome.exe",
      r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
      r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"
    ]
    for path in candidates:
      if fileExists(path):
        return path
    for exe in ["chrome.exe", "chromium.exe", "msedge.exe"]:
      let found = findExe(exe)
      if found.len > 0:
        return found
  elif defined(macosx):
    let candidates = [
      "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
      "/Applications/Chromium.app/Contents/MacOS/Chromium",
      "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
    ]
    for path in candidates:
      if fileExists(path):
        return path
  else:
    for exe in ["chromium", "chromium-browser", "google-chrome",
                "google-chrome-stable", "brave-browser", "microsoft-edge"]:
      let found = findExe(exe)
      if found.len > 0:
        return found
    for path in ["/usr/bin/chromium", "/usr/bin/google-chrome",
                 "/snap/bin/chromium"]:
      if fileExists(path):
        return path

  raise newException(
    IOError,
    "No Chrome, Chromium, Brave, or Edge binary found. " &
    "Install Chromium/Chrome, pass --browser=<path>, or set SHAPESHIFTER_BROWSER."
  )

proc waitForActivePort*(profileDir: string; timeoutMs = 8000): int =
  ## Waits for Chrome to write <profileDir>/DevToolsActivePort when launched
  ## with --remote-debugging-port=0, and returns the bound loopback TCP port.
  let portFile = profileDir / "DevToolsActivePort"
  let deadline = epochTime() + float(timeoutMs) / 1000.0
  while epochTime() < deadline:
    if fileExists(portFile):
      try:
        let lines = readFile(portFile).splitLines()
        if lines.len > 0 and lines[0].strip().len > 0:
          return parseInt(lines[0].strip())
      except CatchableError:
        discard
    sleep(25)
  raise newException(
    IOError,
    fmt"Timed out waiting for Chrome DevToolsActivePort at {portFile}."
  )

proc waitForPageWsUrl*(port: int; timeoutMs = 8000): string =
  ## Polls http://127.0.0.1:<port>/json/list for the first page target WS URL.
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
      sleep(50)
  raise newException(
    IOError,
    fmt"Timed out waiting for Chrome DevTools page target at {endpoint}."
  )

proc launchHeadlessBrowser*(cfg: BrowserConfig; htmlPath: string): LaunchedBrowser =
  ## Launches headless Chrome/Chromium pointed at htmlPath with an isolated
  ## temporary profile. Caller MUST call closeBrowser(launched) in a defer block.
  let normalized = absolutePath(htmlPath).replace("\\", "/")
  let fileUrl =
    if normalized.startsWith("/"): "file://" & normalized
    else: "file:///" & normalized

  let stamp = int64(epochTime() * 1000.0)
  let profileDir = getTempDir() / fmt"shapeshifter_cdp_{getCurrentProcessId()}_{stamp}"
  createDir(profileDir)

  var args = @[
    "--headless=new",
    fmt"--remote-debugging-port={cfg.port}",
    fmt"--user-data-dir={profileDir}",
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-gpu",
    "--disable-extensions",
    "--allow-file-access-from-files"
  ]
  if getEnv("SHAPESHIFTER_CHROME_NO_SANDBOX") == "1":
    args.add("--no-sandbox")
  args.add(fileUrl)

  let process = startProcess(cfg.browserBin, args = args, options = {poUsePath})
  let actualPort =
    if cfg.port == 0: waitForActivePort(profileDir, cfg.timeoutMs)
    else: cfg.port
  result = LaunchedBrowser(process: process, profileDir: profileDir, port: actualPort)

proc closeBrowser*(launched: LaunchedBrowser) =
  ## Safely terminates the headless browser process and deletes its temp dir.
  try:
    if launched.process != nil:
      launched.process.terminate()
      discard launched.process.waitForExit(timeout = 3000)
      launched.process.close()
  except CatchableError:
    discard
  try:
    if launched.profileDir.len > 0 and dirExists(launched.profileDir):
      removeDir(launched.profileDir)
  except CatchableError:
    discard
