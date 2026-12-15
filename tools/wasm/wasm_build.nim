## Pure-Nim WASM32/WASI reactor builder (ADR-010, Phase B spike-proven).
## Compiles a Nim module to a wasm32-wasi reactor .wasm via clang + wasi-libc:
##   nim c --cc:clang --os:linux --cpu:wasm32 --threads:off --mm:orc ...
## Environment overrides (machine-specific, never in nim.cfg):
##   SS_WASM_SYSROOT     WASI sysroot (has include/stdio.h and libc.a).
##                       Default search: $WASI_SDK_PATH/share/wasi-sysroot,
##                       /opt/wasi-sdk/share/wasi-sysroot,
##                       /usr/share/wasi-sysroot, then Debian/Ubuntu split
##                       dirs (override with SS_WASM_WASI_LIB_DIR /
##                       SS_WASM_WASI_INC_DIR if non-standard).
##   SS_WASM_CLANG       clang executable (default "clang").
##   SS_WASM_LD_DIR      dir prepended to PATH (must provide wasm-ld-19 shim
##                       to wasm-ld on Debian/Ubuntu, where clang seeks the
##                       versioned linker name from its own prefix).
##   SS_WASM_RESOURCE_DIR  clang -resource-dir override (Debian builtin libs).
##   SS_WASM_BUILD_TIMEOUT_MS  nim compile timeout in ms (default 300000).
## Non-comment flags are read from tools/wasm/nim_wasm.cfg (single source of
## the load-bearing wasm flags); sysroot/clang/passC/passL are added here.
## All relative input/output paths resolve against the repository root.
## Usage: wasm_build module=<entry.nim> out=<out.wasm> exports=<a,b,...>
##        [nimcache=<dir>] [outdir=<dir>]

import std/[monotimes, os, osproc, streams, strutils, tables, times]

const
  ProbeTimeoutMs = 15000
  DefaultBuildTimeoutMs = 300000

proc envOr(name: string; fallback = ""): string =
  result = getEnv(name, fallback)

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

proc findSysroot(repoRoot: string): string =
  var candidates: seq[string] = @[]
  let fromEnv = envOr("SS_WASM_SYSROOT")
  if fromEnv.len > 0: candidates.add(resolvePath(repoRoot, fromEnv))
  let sdk = envOr("WASI_SDK_PATH")
  if sdk.len > 0: candidates.add(resolvePath(repoRoot, sdk) / "share" / "wasi-sysroot")
  candidates.add("/opt/wasi-sdk/share/wasi-sysroot")
  candidates.add("/usr/share/wasi-sysroot")
  for cand in candidates:
    if cand.len > 0 and fileExists(cand / "include" / "stdio.h") and
       (fileExists(cand / "lib" / "wasm32-wasi" / "libc.a") or
        fileExists(cand / "lib" / "libc.a")):
      return cand
  result = ""

proc assembleDebianSysroot(repoRoot, clangVer: string): string =
  ## Debian/Ubuntu wasi-libc splits the sysroot (/usr/lib/wasm32-wasi for
  ## libs, /usr/include/wasm32-wasi for headers). Assemble a conventional
  ## sysroot tree of symlinks under build/wasm-sysroot (keyed on clang --version).
  let libDir = resolvePath(repoRoot, envOr("SS_WASM_WASI_LIB_DIR", "/usr/lib/wasm32-wasi"))
  let incDir = resolvePath(repoRoot, envOr("SS_WASM_WASI_INC_DIR", "/usr/include/wasm32-wasi"))
  if not fileExists(libDir / "libc.a") or not fileExists(incDir / "stdio.h"):
    return ""
  result = repoRoot / "build" / "wasm-sysroot"
  let stampPath = result / ".clang-version"
  if fileExists(result / "include" / "stdio.h") and
     fileExists(result / "lib" / "libc.a") and
     fileExists(stampPath) and readFile(stampPath) == clangVer:
    return result
  if dirExists(result):
    removeDir(result)
  createDir(result / "lib" / "wasm32-wasi")
  createSymlink(absolutePath(incDir), result / "include")
  for kind, path in walkDir(libDir):
    if kind == pcFile:
      let name = extractFilename(path)
      createSymlink(absolutePath(path), result / "lib" / name)
      createSymlink(absolutePath(path), result / "lib" / "wasm32-wasi" / name)
  writeFile(stampPath, clangVer)

proc clangMajor(clang: string): string =
  let output = clangVersionStamp(clang)
  if output.len == 0:
    return ""
  for tok in output.split(' '):
    let clean = tok.strip(chars = {'\n', '\r'})
    if clean.len > 0 and clean[0] in Digits and '.' in clean:
      return clean.split('.')[0]
  result = ""

proc prependPath(dir: string) =
  if dir.len == 0: return
  putEnv("PATH", dir & $PathSep & getEnv("PATH"))

proc ensureLdShim(repoRoot, clang: string) =
  ## clang seeks wasm-ld-<major> next to itself; when only an unversioned
  ## wasm-ld is on PATH (or extracted), provide the versioned shim name.
  let wasmLd = findExe("wasm-ld")
  if wasmLd.len == 0:
    return
  let major = clangMajor(clang)
  if major.len == 0:
    return
  let shimName = "wasm-ld-" & major
  if findExe(shimName).len > 0:
    return
  let shimDir = repoRoot / "build" / "wasm-ld-shim"
  createDir(shimDir)
  let shimPath = shimDir / shimName
  if not fileExists(shimPath):
    createSymlink(absolutePath(wasmLd), shimPath)
  prependPath(shimDir)

proc findResourceDir(repoRoot, clang: string): string =
  ## Returns a -resource-dir override when clang's default resource tree
  ## lacks the wasm32 builtins archive (Debian splits it into
  ## libclang-rt-<n>-dev-wasm32 under lib/wasi/). Assembles a merged tree of
  ## symlinks under build/clang-resource (idempotent). "" = not needed.
  let probe = runCapture(clang, ["-print-resource-dir"], ProbeTimeoutMs)
  if probe.code != 0:
    return ""
  let res = probe.output.strip()
  if res.len == 0:
    return ""
  if fileExists(res / "lib" / "wasm32-unknown-wasi" / "libclang_rt.builtins.a"):
    return ""
  let builtins = res / "lib" / "wasi" / "libclang_rt.builtins-wasm32.a"
  if not fileExists(builtins):
    return ""
  result = repoRoot / "build" / "clang-resource"
  if fileExists(result / "lib" / "wasm32-unknown-wasi" / "libclang_rt.builtins.a") and
     fileExists(result / "include" / "stddef.h"):
    return result
  if dirExists(result):
    removeDir(result)
  createDir(result / "lib" / "wasm32-unknown-wasi")
  createSymlink(absolutePath(res / "include"), result / "include")
  if dirExists(res / "share"):
    createSymlink(absolutePath(res / "share"), result / "share")
  for kind, subPath in walkDir(res / "lib"):
    if kind != pcDir:
      continue
    let subName = extractFilename(subPath)
    createDir(result / "lib" / subName)
    for k2, fPath in walkDir(subPath):
      if k2 == pcFile:
        let target = result / "lib" / subName / extractFilename(fPath)
        if not fileExists(target):
          createSymlink(absolutePath(fPath), target)
  let aliasTarget = result / "lib" / "wasm32-unknown-wasi" / "libclang_rt.builtins.a"
  if not fileExists(aliasTarget):
    createSymlink(absolutePath(builtins), aliasTarget)

proc parseArgs(): Table[string, string] =
  result = initTable[string, string]()
  for arg in commandLineParams():
    let eq = arg.find('=')
    if eq > 0:
      result[arg[0 ..< eq]] = arg[eq + 1 .. ^1]

proc discoverExportcNames(moduleFile: string): seq[string] =
  ## Collect `proc name*... {.exportc.}` declarations from the entry module so
  ## the handwritten exports= list cannot silently omit new ABI symbols.
  if not fileExists(moduleFile):
    return @[]
  var text = ""
  try:
    text = readFile(moduleFile)
  except CatchableError:
    return @[]
  var pending = ""
  for line in text.splitLines():
    let s = line.strip()
    if s.startsWith("proc "):
      pending = s
    elif pending.len > 0:
      pending.add(" " & s)
    else:
      continue
    if "{.exportc.}" in pending:
      let rest = pending[5 .. ^1]
      var name = ""
      for ch in rest:
        if ch in {'(', '*', ':', ' ', '\t', '['}: break
        name.add(ch)
      if name.len > 0 and name notin result:
        result.add(name)
      pending = ""
    elif "=" in s:
      pending = ""

proc parseTimeoutMs(): int =
  let raw = envOr("SS_WASM_BUILD_TIMEOUT_MS")
  if raw.len == 0:
    return DefaultBuildTimeoutMs
  try:
    result = parseInt(raw)
  except CatchableError:
    result = DefaultBuildTimeoutMs
  if result < 1000:
    result = 1000

proc main() =
  let repoRoot = findRepoRoot()
  if repoRoot.len == 0:
    stderr.writeLine("wasm_build: nim.cfg not found (run from the repository root; " &
      "the strict compiler policy is mandatory)")
    quit(1)
  let args = parseArgs()
  let moduleArg = args.getOrDefault("module")
  let outArg = args.getOrDefault("out")
  let exportsCsv = args.getOrDefault("exports")
  if moduleArg.len == 0 or outArg.len == 0:
    stderr.writeLine("wasm_build: usage: wasm_build module=<entry.nim> out=<out.wasm> exports=<a,b,...>")
    quit(1)
  let modulePath = resolvePath(repoRoot, moduleArg)
  let outPath = resolvePath(repoRoot, outArg)
  let outDir = resolvePath(repoRoot, args.getOrDefault("outdir", "build/wasm"))
  let nimcache = resolvePath(repoRoot, args.getOrDefault("nimcache", "build/wasm-nimcache"))
  let cfgPath = repoRoot / "tools" / "wasm" / "nim_wasm.cfg"
  if not fileExists(cfgPath):
    stderr.writeLine("wasm_build: missing ", cfgPath)
    quit(1)
  let clang = envOr("SS_WASM_CLANG", "clang")
  var sysroot = findSysroot(repoRoot)
  if sysroot.len == 0:
    sysroot = assembleDebianSysroot(repoRoot, clangVersionStamp(clang))
  if sysroot.len == 0:
    stderr.writeLine("wasm_build: no WASI sysroot found (set SS_WASM_SYSROOT); see ADR-010")
    quit(1)
  let ldDir = envOr("SS_WASM_LD_DIR")
  if ldDir.len > 0:
    prependPath(resolvePath(repoRoot, ldDir))
  else:
    ensureLdShim(repoRoot, clang)
  var resourceDir = envOr("SS_WASM_RESOURCE_DIR")
  if resourceDir.len > 0:
    resourceDir = resolvePath(repoRoot, resourceDir)
  else:
    resourceDir = findResourceDir(repoRoot, clang)
  let resourceFlag = if resourceDir.len > 0: " -resource-dir=" & resourceDir else: ""
  var exportNames: seq[string] = @[]
  for name in exportsCsv.split(','):
    let trimmed = name.strip()
    if trimmed.len > 0 and trimmed notin exportNames:
      exportNames.add(trimmed)
  var added: seq[string] = @[]
  for name in discoverExportcNames(modulePath):
    if name notin exportNames:
      exportNames.add(name)
      added.add(name)
  if exportNames.len == 0:
    stderr.writeLine("wasm_build: no exports found (pass exports=<a,b,...>)")
    quit(1)
  if added.len > 0:
    echo "wasm_build: discovered {.exportc.} exports: ", added.join(",")
  var exportFlags = ""
  for name in exportNames:
    exportFlags.add(" -Wl,--export=" & name)
  let passC = "--target=wasm32-wasi --sysroot=" & sysroot & resourceFlag &
    " -D_WASI_EMULATED_MMAN -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_GETPID"
  let passL = "--target=wasm32-wasi --sysroot=" & sysroot & resourceFlag &
    " -mexec-model=reactor -Wl,--no-entry -Wl,-z,stack-size=8388608" & exportFlags &
    " -lwasi-emulated-mman -lwasi-emulated-signal -lsetjmp"
  createDir(outDir)
  createDir(parentDir(outPath))
  createDir(nimcache)
  var nimArgs: seq[string] = @["c", "--cc:clang"]
  if clang != "clang":
    nimArgs.add("--clang.exe:" & clang)
  nimArgs.add(wasmFlagsFromCfg(cfgPath))
  nimArgs.add("--nimcache:" & nimcache)
  nimArgs.add("--outdir:" & outDir)
  nimArgs.add("--passC:" & passC)
  nimArgs.add("--passL:" & passL)
  nimArgs.add("-o:" & outPath)
  nimArgs.add(strictFlagsFromCfg(repoRoot / "nim.cfg"))
  nimArgs.add("--path:" & (repoRoot / "src"))
  nimArgs.add("--path:" & (repoRoot / "tools"))
  nimArgs.add("--path:" & (repoRoot / "tests"))
  nimArgs.add(modulePath)
  echo "wasm_build: nim ", nimArgs.join(" ")
  let timeoutMs = parseTimeoutMs()
  let started = getMonoTime()
  var procHandle: Process
  try:
    procHandle = startProcess("nim", workingDir = repoRoot, args = nimArgs,
                              options = {poParentStreams, poUsePath})
  except CatchableError as e:
    stderr.writeLine("wasm_build: failed to start nim: " & e.msg)
    quit(1)
  var code = -1
  var timedOut = false
  try:
    code = procHandle.waitForExit(timeoutMs)
    timedOut = inMilliseconds(getMonoTime() - started) >= int64(timeoutMs) and code != 0
  finally:
    try:
      procHandle.close()
    except CatchableError:
      discard
  if timedOut:
    stderr.writeLine("wasm_build: nim build timed out after " & $timeoutMs & " ms")
    quit(124)
  if code != 0:
    stderr.writeLine("wasm_build: FAILED (exit " & $code & ")")
    quit(code)
  echo "wasm_build: wrote ", outPath

when isMainModule:
  main()
