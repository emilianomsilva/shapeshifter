## Cross-platform browser discovery and isolated headless browser lifecycle.
## Layer: tools/extractor (pure Nim stdlib only; no Node.js or Python).

import std/[exitprocs, os, osproc, strformat, strutils, sysrand, times]
when not defined(windows):
  import std/posix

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
  if envBrowser.len > 0:
    if fileExists(envBrowser):
      return envBrowser
    raise newException(
      IOError,
      fmt"SHAPESHIFTER_BROWSER does not exist: {envBrowser}"
    )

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
    let home = getHomeDir()
    let candidates = [
      "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
      home / "Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
      "/Applications/Chromium.app/Contents/MacOS/Chromium",
      home / "Applications/Chromium.app/Contents/MacOS/Chromium",
      "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
      home / "Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
      "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
      home / "Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
    ]
    for path in candidates:
      if fileExists(path):
        return path
    for exe in ["google-chrome", "chromium", "brave-browser", "microsoft-edge"]:
      let found = findExe(exe)
      if found.len > 0:
        return found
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
    "Install Google Chrome or Chromium, pass --browser=<path>, or set SHAPESHIFTER_BROWSER."
  )

proc validateBrowserPort*(port: int) =
  ## Port 0 means OS-assigned ephemeral via DevToolsActivePort; 1..65535 fixed.
  if port < 0 or port > 65535:
    raise newException(
      ValueError,
      fmt"Invalid Chrome remote-debugging port: {port} (expected 0..65535; 0 = ephemeral)."
    )

proc parseDevToolsActivePort*(raw: string): int =
  ## Parses the port from Chrome's DevToolsActivePort file with range checks.
  let lines = splitLines(raw)
  if lines.len == 0 or lines[0].strip().len == 0:
    raise newException(ValueError, "DevToolsActivePort file is empty.")
  let line = lines[0].strip()
  var parsed = 0
  try:
    parsed = parseInt(line)
  except ValueError:
    raise newException(ValueError, fmt"Invalid port value in DevToolsActivePort: '{line}'.")
  if parsed < 1 or parsed > 65535:
    raise newException(ValueError, fmt"Port out of range in DevToolsActivePort: {parsed}.")
  result = parsed

proc waitForActivePort*(process: Process; profileDir: string;
                        timeoutMs = 8000): int =
  ## Polls <profileDir>/DevToolsActivePort written by Chrome when port=0.
  if timeoutMs <= 0:
    raise newException(ValueError, fmt"waitForActivePort timeoutMs must be positive, got {timeoutMs}.")
  let portFile = profileDir / "DevToolsActivePort"
  let deadline = epochTime() + float(timeoutMs) / 1000.0
  var lastParseErr = ""
  while epochTime() < deadline:
    if fileExists(portFile):
      try:
        return parseDevToolsActivePort(readFile(portFile))
      except CatchableError as e:
        lastParseErr = e.msg
    if not process.running():
      raise newException(
        IOError,
        "Headless browser exited unexpectedly before opening DevToolsActivePort. " &
        "If running as root in Linux/Docker, set SHAPESHIFTER_CHROME_NO_SANDBOX=1."
      )
    sleep(25)
  var msg = fmt"Timed out waiting for Chrome DevToolsActivePort at {portFile}."
  if lastParseErr.len > 0:
    msg.add(" Last parse error: " & lastParseErr)
  raise newException(IOError, msg)

var
  gActiveBrowsers: seq[LaunchedBrowser] = @[]
  gCleanupRegistered = false

proc trackLaunched(b: LaunchedBrowser) =
  gActiveBrowsers.add(b)

proc untrackLaunched(profileDir: string) =
  var i = gActiveBrowsers.high
  while i >= 0:
    if gActiveBrowsers[i].profileDir == profileDir:
      gActiveBrowsers.del(i)
    dec i

proc encodeFileUrl*(htmlPath: string): string =
  ## Converts a local filesystem path to a properly percent-encoded file:// URL.
  let normalized = absolutePath(htmlPath).replace("\\", "/")
  var enc = newStringOfCap(normalized.len + 16)
  for i, ch in normalized:
    if ch in {'A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~', '/'}:
      enc.add(ch)
    elif ch == ':' and i == 1 and normalized.len >= 3 and normalized[0] in {'A'..'Z', 'a'..'z'}:
      enc.add(ch)
    else:
      enc.add('%')
      enc.add(toHex(ord(ch), 2))
  if enc.startsWith("/"):
    result = "file://" & enc
  else:
    result = "file:///" & enc

proc makeExclusiveProfileDir(): string =
  let tmp = getTempDir()
  for _ in 0 ..< 16:
    let rnd = urandom(8)
    var hexStr = newStringOfCap(16)
    for b in rnd:
      hexStr.add(toHex(int(b), 2).toLowerAscii())
    let cand = tmp / ("shapeshifter_cdp_" & $getCurrentProcessId() & "_" & hexStr)
    if not dirExists(cand):
      createDir(cand)
      return cand
  raise newException(IOError, "Failed to allocate exclusive temporary Chrome profile directory.")

proc cleanupProfileDir*(profileDir: string; maxAttempts = 80; delayMs = 50): bool =
  ## Removes a temporary browser profile directory with retries for transient locks.
  ## Reports a clear warning if removal still fails; returns true on success.
  if profileDir.len == 0:
    return true
  if not dirExists(profileDir):
    return true
  var lastErr = ""
  for attempt in 0 ..< maxAttempts:
    try:
      removeDir(profileDir)
      if not dirExists(profileDir):
        return true
    except CatchableError as e:
      lastErr = e.msg
    if attempt < maxAttempts - 1:
      sleep(delayMs)
  if dirExists(profileDir):
    var msg = fmt"failed to remove temporary Chrome profile directory {profileDir}"
    if lastErr.len > 0:
      msg.add(": " & lastErr)
    stderr.writeLine("EXTRACT WARNING: " & msg)
    return false
  result = true

proc stopBrowserProcess(process: Process) =
  ## Terminates the browser process and its isolated POSIX process group.
  if process == nil:
    return
  when defined(windows):
    try:
      process.terminate()
    except CatchableError:
      discard
    if process.waitForExit(timeout = 1500) == -1 and process.running():
      try:
        process.kill()
      except CatchableError:
        discard
      discard process.waitForExit(timeout = 1000)
  else:
    let pid = Pid(process.processID)
    var groupSignaled = false
    if pid > 0 and posix.kill(-pid, SIGTERM) == 0:
      groupSignaled = true
    if not groupSignaled:
      try:
        process.terminate()
      except CatchableError:
        discard
    if process.waitForExit(timeout = 1500) == -1 and process.running():
      if groupSignaled:
        discard posix.kill(-pid, SIGKILL)
      try:
        process.kill()
      except CatchableError:
        discard
      discard process.waitForExit(timeout = 1000)
    if pid > 0:
      for _ in 0 ..< 40:
        if posix.kill(-pid, 0) != 0:
          break
        discard posix.kill(-pid, SIGKILL)
        sleep(25)

proc closeBrowser*(launched: LaunchedBrowser) =
  ## Terminates the browser subprocess (and isolated POSIX process group)
  ## and deletes its temporary profile dir, warning if cleanup fails.
  untrackLaunched(launched.profileDir)
  if launched.process != nil:
    try:
      stopBrowserProcess(launched.process)
    except CatchableError:
      discard
    finally:
      try:
        launched.process.close()
      except CatchableError:
        discard
  discard cleanupProfileDir(launched.profileDir)

proc cleanupAllBrowsers() {.noconv.} =
  let snapshot = gActiveBrowsers
  for b in snapshot:
    closeBrowser(b)

proc cleanupExit() =
  cleanupAllBrowsers()

proc ensureSignalCleanup() =
  if not gCleanupRegistered:
    gCleanupRegistered = true
    setControlCHook(cleanupAllBrowsers)
    addExitProc(cleanupExit)

proc buildChromeArgs(cfg: BrowserConfig; fileUrl, profileDir, headlessFlag: string): seq[string] =
  result = @[
    headlessFlag,
    fmt"--remote-debugging-port={cfg.port}",
    fmt"--user-data-dir={profileDir}",
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-gpu",
    "--disable-extensions",
    "--disable-background-networking",
    "--disable-logging",
    "--log-level=3",
    "--disk-cache-size=1",
    "--allow-file-access-from-files"
  ]
  if getEnv("SHAPESHIFTER_CHROME_NO_SANDBOX") == "1":
    result.add("--no-sandbox")
  result.add(fileUrl)

proc startChromeProcess(browserBin: string; args: seq[string]): Process =
  ## Starts Chrome with inherited stdout/stderr (no undrained pipes) in its own
  ## POSIX process group so closeBrowser can terminate renderer children.
  ## poDaemon sets POSIX_SPAWN_SETPGROUP atomically (post-spawn setpgid races exec).
  when defined(windows):
    result = startProcess(browserBin, args = args, options = {poUsePath, poParentStreams})
  else:
    result = startProcess(browserBin, args = args,
                          options = {poUsePath, poParentStreams, poDaemon})

proc launchHeadlessBrowser*(cfg: BrowserConfig; htmlPath: string): LaunchedBrowser =
  ## Launches headless Chrome/Chromium pointed at htmlPath using an isolated
  ## temporary profile, retrying once with legacy --headless if needed.
  ## Caller MUST call closeBrowser(launched) inside defer:.
  validateBrowserPort(cfg.port)
  if cfg.timeoutMs <= 0:
    raise newException(ValueError, fmt"Browser timeoutMs must be positive, got {cfg.timeoutMs}.")
  if not fileExists(htmlPath):
    raise newException(IOError, fmt"Input HTML file does not exist: {htmlPath}")

  ensureSignalCleanup()
  let fileUrl = encodeFileUrl(htmlPath)
  var lastErr = ""
  for headlessFlag in ["--headless=new", "--headless"]:
    let profileDir = makeExclusiveProfileDir()
    let args = buildChromeArgs(cfg, fileUrl, profileDir, headlessFlag)
    var process: Process
    try:
      process = startChromeProcess(cfg.browserBin, args)
    except CatchableError:
      discard cleanupProfileDir(profileDir)
      raise
    var launched = LaunchedBrowser(process: process, profileDir: profileDir, port: cfg.port)
    trackLaunched(launched)
    try:
      if cfg.port == 0:
        launched.port = waitForActivePort(process, profileDir, cfg.timeoutMs)
      return launched
    except CatchableError as e:
      lastErr = e.msg
      closeBrowser(launched)
  raise newException(
    IOError,
    fmt"Headless browser failed to start with --headless=new and --headless fallback: {lastErr}"
  )
