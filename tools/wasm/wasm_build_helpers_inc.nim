proc envOr(name: string; fallback = ""): string =
  result = getEnv(name, fallback)

proc linkOrCopy(target, linkPath: string) =
  ## Prefer symlinks (cheap sysroot/resource staging); fall back to copying
  ## when the host denies symlink creation (Windows without privileges).
  try:
    createSymlink(target, linkPath)
  except CatchableError:
    if dirExists(target):
      copyDir(target, linkPath)
    else:
      copyFile(target, linkPath)

proc resolvePath(root, path: string): string =
  if path.len == 0: return ""
  if isAbsolute(path): normalizedPath(path)
  else: normalizedPath(root / path)

proc findRepoRoot(): string =
  ## Repo root = nearest ancestor holding nim.cfg (the strict compiler policy).
  var dir = getCurrentDir()
  for _ in 0 .. 8:
    if fileExists(dir / "nim.cfg"): return dir
    let parent = parentDir(dir)
    if parent == dir: break
    dir = parent
  result = ""

proc strictFlagsFromCfg(cfgPath: string): seq[string] =
  ## Load-bearing compiler policy, passed explicitly so the WASM build never
  ## depends on ambient nim.cfg discovery (AUDIT IMP-03). `--mm:orc` is already
  ## passed by the caller and therefore skipped here.
  const Taken = ["--mm:orc"]
  for line in splitLines(readFile(cfgPath)):
    let s = line.strip()
    if s.len == 0 or s.startsWith("#"): continue
    if s.startsWith("--warningAsError:") or s.startsWith("--hintAsError:") or
       s.startsWith("--warning:") or s.startsWith("--hint:") or
       s in ["--panics:on", "--styleCheck:error", "--warnings:on", "--hints:on",
             "--experimental:strictFuncs"]:
      if s notin Taken: result.add(s)

proc wasmFlagsFromCfg(cfgPath: string): seq[string] =
  ## Consume the human-readable mirror so its flags cannot drift from the
  ## builder command line. `--cc:` is injected from SS_WASM_CLANG separately.
  for line in splitLines(readFile(cfgPath)):
    let s = line.strip()
    if s.len == 0 or s.startsWith("#") or s.startsWith("--cc:"): continue
    result.add(s)

proc runCapture(command: string; args: openArray[string];
                timeoutMs: int): tuple[output: string; code: int; timedOut: bool] =
  let started = getMonoTime()
  var p: Process
  try:
    p = startProcess(command, args = args, options = {poUsePath, poStdErrToStdOut})
  except CatchableError:
    return ("", -1, false)
  try:
    let code = p.waitForExit(timeoutMs)
    result.timedOut = inMilliseconds(getMonoTime() - started) >= int64(timeoutMs) and
                      code != 0
    result.output = p.outputStream.readAll()
    result.code = code
  except CatchableError:
    result = ("", -1, false)
  finally:
    try:
      p.close()
    except CatchableError:
      discard

proc clangVersionStamp(clang: string): string =
  let res = runCapture(clang, ["--version"], ProbeTimeoutMs)
  if res.code != 0: return ""
  result = res.output.strip()

