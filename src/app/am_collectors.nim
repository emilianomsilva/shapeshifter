## Native Linux application collectors for App Manager (APT, Snap, Flatpak, AppImage, manual).
## Adapted from tests/fixtures/app-manager-main.zip under shapeshifter strict Nim 2.x rules.

import std/[algorithm, os, osproc, sets, streams, strutils, tables]

type
  ManagedApp* = object
    kind*: string    ## "apt", "snap", "flatpak", "appimage", or "manual"
    name*: string
    detail*: string  ## version, tag, or package detail
    source*: string  ## origin: path, Flatpak ID, apt, etc.
    path*: string    ## executable / AppImage file / action target
    desktop*: string ## integrated .desktop file (AppImages only)

  CollectorKind = enum
    ckApt, ckSnap, ckFlatpak, ckAppimage, ckManual

  WorkerArg = object
    channel: ptr Channel[seq[ManagedApp]]
    kind: CollectorKind

const
  AppKinds* = ["apt", "snap", "flatpak", "appimage", "manual"]

proc resolvePathSafe(path: string): string =
  try:
    result = expandFilename(path)
  except CatchableError:
    result = path

proc runCmd*(command: string; args: openArray[string]): string =
  result = ""
  if findExe(command).len == 0:
    return
  try:
    let p = startProcess(command, args = args, options = {poUsePath, poStdErrToStdOut})
    try:
      result = p.outputStream.readAll().strip()
      discard p.waitForExit()
    finally:
      p.close()
  except CatchableError:
    result = ""

proc byNameCmp(a, b: ManagedApp): int =
  cmp(a.name.toLowerAscii(), b.name.toLowerAscii())

proc getAptApps*(): seq[ManagedApp] =
  result = @[]
  let manualRaw = runCmd("apt-mark", ["showmanual"])
  if manualRaw.len == 0:
    return
  var packages: seq[string] = @[]
  for pkg in manualRaw.splitLines():
    if pkg.len == 0 or pkg.startsWith("lib") or pkg.endsWith("-dev"):
      continue
    packages.add(pkg)
  var versions = initTable[string, string]()
  if packages.len > 0:
    let output = runCmd("dpkg-query", @["-W", "-f=${Package}\t${Version}\n"] & packages)
    for line in output.splitLines():
      let parts = line.split('\t')
      if parts.len == 2:
        versions[parts[0]] = parts[1]
  packages.sort()
  for pkg in packages:
    result.add(ManagedApp(
      kind: "apt", name: pkg,
      detail: versions.getOrDefault(pkg), source: "apt"
    ))

proc getSnapApps*(): seq[ManagedApp] =
  result = @[]
  let output = runCmd("snap", ["list"])
  if output.len == 0:
    return
  const IgnoreSnaps = ["bare", "core", "core18", "core20", "core22", "core24", "snapd"]
  let lines = output.splitLines()
  for i in 1 ..< lines.len:
    let parts = lines[i].splitWhitespace()
    if parts.len == 0:
      continue
    if parts[0] in IgnoreSnaps or parts[0].startsWith("gnome-"):
      continue
    result.add(ManagedApp(
      kind: "snap", name: parts[0],
      detail: (if parts.len > 1: parts[1] else: ""), source: "snap"
    ))
  result.sort(byNameCmp)

proc getFlatpakApps*(): seq[ManagedApp] =
  result = @[]
  let output = runCmd("flatpak", ["list", "--app", "--columns=name,application,version"])
  if output.len == 0:
    return
  for line in output.splitLines():
    let parts = line.split('\t')
    if parts.len >= 2:
      result.add(ManagedApp(
        kind: "flatpak", name: parts[0],
        detail: (if parts.len > 2: parts[2] else: ""),
        source: parts[1], path: parts[1]
      ))
    elif parts.len >= 1 and parts[0].len > 0:
      result.add(ManagedApp(
        kind: "flatpak", name: parts[0],
        source: parts[0], path: parts[0]
      ))
  result.sort(byNameCmp)

func firstExecToken*(execLine: string): string =
  var tokens: seq[string] = @[]
  var current = ""
  var quote = '\0'
  for c in execLine:
    if quote != '\0':
      if c == quote: quote = '\0'
      else: current.add(c)
    elif c == '"' or c == '\'':
      quote = c
    elif c == ' ' or c == '\t':
      if current.len > 0:
        tokens.add(current)
        current = ""
    else:
      current.add(c)
  if current.len > 0:
    tokens.add(current)
  result = if tokens.len > 0: tokens[0] else: ""

proc parseDesktopFile*(path: string): tuple[name, execPath: string] =
  var nameStr = ""
  var execLine = ""
  try:
    for line in lines(path):
      let s = line.strip()
      if s.startsWith("Name=") and nameStr.len == 0:
        nameStr = s[5 .. ^1]
      elif s.startsWith("Exec=") and execLine.len == 0:
        execLine = s[5 .. ^1]
  except CatchableError:
    discard
  let execPath = if execLine.len > 0: firstExecToken(execLine) else: ""
  result = (name: nameStr, execPath: execPath)

proc getAppImages*(): seq[ManagedApp] =
  result = @[]
  let home = getHomeDir()
  let searchDirs = [
    home / "Applications",
    home / "AppImages",
    home / "Downloads",
    home / ".local" / "bin",
    "/opt"
  ]
  var found = initTable[string, ManagedApp]()
  for base in searchDirs:
    if not dirExists(base):
      continue
    try:
      for item in walkDirRec(base, yieldFilter = {pcFile, pcLinkToFile}):
        if item.toLowerAscii().endsWith(".appimage"):
          let key = resolvePathSafe(item)
          found[key] = ManagedApp(
            kind: "appimage", name: splitFile(item).name,
            source: parentDir(key), path: key
          )
    except OSError:
      continue

  let appsDir = home / ".local" / "share" / "applications"
  var desktops: seq[string] = @[]
  try:
    for desktop in walkFiles(appsDir / "appimagekit_*.desktop"):
      desktops.add(desktop)
  except OSError:
    discard
  desktops.sort()
  for desktop in desktops:
    let (nameStr, execPath) = parseDesktopFile(desktop)
    if execPath.len == 0:
      continue
    let key = resolvePathSafe(execPath)
    if found.hasKey(key):
      found[key].path = key
      found[key].desktop = desktop
      if nameStr.len > 0:
        found[key].name = nameStr
    else:
      found[key] = ManagedApp(
        kind: "appimage",
        name: (if nameStr.len > 0: nameStr else: extractFilename(execPath)),
        source: parentDir(key), path: execPath, desktop: desktop
      )

  for app in found.values:
    result.add(app)
  result.sort(byNameCmp)

proc dpkgOwnedPaths(paths: seq[string]): HashSet[string] =
  result = initHashSet[string]()
  var start = 0
  while start < paths.len:
    let chunk = paths[start ..< min(start + 100, paths.len)]
    start += 100
    try:
      let p = startProcess("timeout", args = @["30", "dpkg", "-S"] & chunk,
                           options = {poUsePath, poStdErrToStdOut})
      try:
        let outp = p.outputStream.readAll()
        discard p.waitForExit()
        for line in outp.splitLines():
          let idx = line.find(": ")
          if idx >= 0:
            result.incl(line[idx + 2 .. ^1])
      finally:
        p.close()
    except CatchableError:
      continue

proc isExecutableFile(path: string): bool =
  try:
    getFilePermissions(path) * {fpUserExec, fpGroupExec, fpOthersExec} != {}
  except OSError:
    false

proc getManualBinaries*(): seq[ManagedApp] =
  result = @[]
  let home = getHomeDir()
  let binDirs = [
    "/usr/local/bin",
    home / "bin",
    home / ".local" / "bin",
    home / ".cargo" / "bin",
    home / "go" / "bin"
  ]
  var candidates: seq[tuple[app: ManagedApp, paths: HashSet[string]]] = @[]
  for directory in binDirs:
    if not dirExists(directory):
      continue
    try:
      for kind, entry in walkDir(directory):
        if kind in {pcFile, pcLinkToFile} and isExecutableFile(entry) and
           not entry.toLowerAscii().endsWith(".appimage"):
          let tag = if ".cargo" in directory: "cargo" else: "local/curl"
          candidates.add((
            ManagedApp(kind: "manual", name: extractFilename(entry),
                       detail: tag, source: directory, path: entry),
            toHashSet([resolvePathSafe(entry), entry])
          ))
    except OSError:
      continue

  if dirExists("/opt"):
    try:
      for kind, entry in walkDir("/opt"):
        if kind in {pcDir, pcLinkToDir}:
          candidates.add((
            ManagedApp(kind: "manual", name: extractFilename(entry) & "/",
                       detail: "manual/curl", source: "/opt", path: entry),
            toHashSet([entry])
          ))
    except OSError:
      discard

  var allPaths: seq[string] = @[]
  var seen = initHashSet[string]()
  for candidate in candidates:
    for path in candidate.paths:
      if path notin seen:
        seen.incl(path)
        allPaths.add(path)
  allPaths.sort()
  let owned = dpkgOwnedPaths(allPaths)
  for candidate in candidates:
    var isOwned = false
    for path in candidate.paths:
      if path in owned:
        isOwned = true
        break
    if not isOwned:
      result.add(candidate.app)
  result.sort(byNameCmp)

proc collectOne(kind: CollectorKind): seq[ManagedApp] =
  case kind
  of ckApt: getAptApps()
  of ckSnap: getSnapApps()
  of ckFlatpak: getFlatpakApps()
  of ckAppimage: getAppImages()
  of ckManual: getManualBinaries()

proc collectorWorker(arg: WorkerArg) {.thread.} =
  var collected: seq[ManagedApp] = @[]
  try:
    collected = collectOne(arg.kind)
  except CatchableError:
    collected = @[]
  arg.channel[].send(collected)

proc collectApps*(): seq[ManagedApp] =
  ## Collects installed applications across all package sources in parallel.
  result = @[]
  var channel: Channel[seq[ManagedApp]]
  channel.open()
  var threads: array[CollectorKind, Thread[WorkerArg]]
  for kind in CollectorKind:
    createThread(threads[kind], collectorWorker,
                 WorkerArg(channel: addr channel, kind: kind))
  for _ in CollectorKind:
    result.add(channel.recv())
  for kind in CollectorKind:
    joinThread(threads[kind])
  channel.close()
  result.sort(byNameCmp)
