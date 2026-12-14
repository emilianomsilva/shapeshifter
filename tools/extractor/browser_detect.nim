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

proc waitForActivePort*(process: Process; profileDir: string;
                        timeoutMs = 8000): int =
  ## Polls <profileDir>/DevToolsActivePort written by Chrome when port=0.
  let portFile = profileDir / "DevToolsActivePort"
  let deadline = epochTime() + float(timeoutMs) / 1000.0
  while epochTime() < deadline:
    if fileExists(portFile):
      try:
        let lines = splitLines(readFile(portFile))
        if lines.len > 0 and lines[0].strip().len > 0:
          return parseInt(lines[0].strip())
      except CatchableError:
        discard
    if not process.running():
      raise newException(
        IOError,
        "Headless browser exited unexpectedly before opening DevToolsActivePort. " &
        "If running as root in Linux/Docker, set SHAPESHIFTER_CHROME_NO_SANDBOX=1."
      )
    sleep(25)
  raise newException(
    IOError,
    fmt"Timed out waiting for Chrome DevToolsActivePort at {portFile}."
  )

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

proc closeBrowser*(launched: LaunchedBrowser) =
  ## Terminates the browser subprocess (and POSIX process group if separate)
  ## and deletes its temporary profile dir.
  untrackLaunched(launched.profileDir)
  try:
    if launched.process != nil:
      when not defined(windows):
        let pid = Pid(launched.process.processID)
        if pid > 0 and getpgid(pid) == pid:
          discard posix.kill(-pid, SIGTERM)
      if launched.process.waitForExit(timeout = 1200) == -1 and launched.process.running():
        launched.process.terminate()
        if launched.process.waitForExit(timeout = 1500) == -1 and launched.process.running():
          when not defined(windows):
            let pid = Pid(launched.process.processID)
            if pid > 0 and getpgid(pid) == pid:
              discard posix.kill(-pid, SIGKILL)
          launched.process.kill()
          discard launched.process.waitForExit(timeout = 1000)
      launched.process.close()
  except CatchableError:
    discard
  if launched.profileDir.len > 0:
    for attempt in 0 ..< 40:
      if not dirExists(launched.profileDir):
        break
      try:
        removeDir(launched.profileDir)
      except CatchableError:
        if attempt < 39:
          sleep(50)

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

proc launchHeadlessBrowser*(cfg: BrowserConfig; htmlPath: string): LaunchedBrowser =
  ## Launches headless Chrome/Chromium pointed at htmlPath using an isolated
  ## temporary profile. Caller MUST call closeBrowser(launched) inside defer:.
  if not fileExists(htmlPath):
    raise newException(IOError, fmt"Input HTML file does not exist: {htmlPath}")

  ensureSignalCleanup()
  let fileUrl = encodeFileUrl(htmlPath)
  let profileDir = makeExclusiveProfileDir()

  var args = @[
    "--headless=new",
    fmt"--remote-debugging-port={cfg.port}",
    fmt"--user-data-dir={profileDir}",
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-gpu",
    "--disable-extensions",
    "--disable-background-networking",
    "--disk-cache-size=1",
    "--allow-file-access-from-files"
  ]
  if getEnv("SHAPESHIFTER_CHROME_NO_SANDBOX") == "1":
    args.add("--no-sandbox")
  args.add(fileUrl)

  var process: Process
  try:
    process = startProcess(cfg.browserBin, args = args, options = {poUsePath})
  except CatchableError as e:
    try: removeDir(profileDir)
    except CatchableError: discard
    raise e
  var launched = LaunchedBrowser(process: process, profileDir: profileDir, port: cfg.port)
  trackLaunched(launched)
  try:
    if cfg.port == 0:
      launched.port = waitForActivePort(process, profileDir, cfg.timeoutMs)
  except CatchableError as e:
    closeBrowser(launched)
    raise e
  result = launched
