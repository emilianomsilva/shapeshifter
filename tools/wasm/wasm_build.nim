## Pure-Nim WASM32/WASI reactor builder (ADR-010, Phase B spike-proven).
## Compiles a Nim module to a wasm32-wasi reactor .wasm via clang + wasi-libc:
##   nim c --cc:clang --os:linux --cpu:wasm32 --threads:off --mm:orc ...
## Environment overrides (machine-specific, never in nim.cfg):
##   SS_WASM_SYSROOT     WASI sysroot (has include/stdio.h).
##                       Default search: /opt/wasi-sdk/share/wasi-sysroot,
##                       /usr/share/wasi-sysroot, /usr/lib/wasm32-wasi.
##   SS_WASM_CLANG       clang executable (default "clang").
##   SS_WASM_LD_DIR      dir prepended to PATH (must provide wasm-ld-19 shim
##                       to wasm-ld on Debian/Ubuntu, where clang seeks the
##                       versioned linker name from its own prefix).
##   SS_WASM_RESOURCE_DIR  clang -resource-dir override (Debian builtin libs).
## Usage: wasm_build module=<entry.nim> out=<out.wasm> exports=<a,b,...>
##        [nimcache=<dir>] [outdir=<dir>]

import std/[os, osproc, strutils, tables]

proc envOr(name: string; fallback = ""): string =
  result = getEnv(name, fallback)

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

proc findSysroot(): string =
  var candidates: seq[string] = @[]
  let fromEnv = envOr("SS_WASM_SYSROOT")
  if fromEnv.len > 0: candidates.add(fromEnv)
  candidates.add("/opt/wasi-sdk/share/wasi-sysroot")
  candidates.add("/usr/share/wasi-sysroot")
  candidates.add("/usr/lib/wasm32-wasi")
  for cand in candidates:
    if cand.len > 0 and fileExists(cand / "include" / "stdio.h"):
      return cand
  result = ""

proc clangVersionStamp(clang: string): string =
  try:
    result = execProcess(clang, args = ["--version"], options = {poUsePath}).strip()
  except CatchableError:
    result = ""

proc assembleDebianSysroot(clangVer: string): string =
  ## Debian/Ubuntu wasi-libc splits the sysroot (/usr/lib/wasm32-wasi for
  ## libs, /usr/include/wasm32-wasi for headers). Assemble a conventional
  ## sysroot tree of symlinks under build/wasm-sysroot (keyed on clang --version).
  let libDir = "/usr/lib/wasm32-wasi"
  let incDir = "/usr/include/wasm32-wasi"
  if not fileExists(libDir / "libc.a") or not fileExists(incDir / "stdio.h"):
    return ""
  result = "build/wasm-sysroot"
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

proc ensureLdShim(clang: string) =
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
  let shimDir = "build/wasm-ld-shim"
  createDir(shimDir)
  let shimPath = shimDir / shimName
  if not fileExists(shimPath):
    createSymlink(absolutePath(wasmLd), shimPath)
  putEnv("PATH", absolutePath(shimDir) & ":" & getEnv("PATH"))

proc findResourceDir(clang: string): string =
  ## Returns a -resource-dir override when clang's default resource tree
  ## lacks the wasm32 builtins archive (Debian splits it into
  ## libclang-rt-<n>-dev-wasm32 under lib/wasi/). Assembles a merged tree of
  ## symlinks under build/clang-resource (idempotent). "" = not needed.
  let (printed, code) = execCmdEx(clang & " -print-resource-dir")
  if code != 0:
    return ""
  let res = printed.strip(chars = {'\n', '\r', ' '})
  if res.len == 0:
    return ""
  if fileExists(res / "lib" / "wasm32-unknown-wasi" / "libclang_rt.builtins.a"):
    return ""
  let builtins = res / "lib" / "wasi" / "libclang_rt.builtins-wasm32.a"
  if not fileExists(builtins):
    return ""
  result = "build/clang-resource"
  if fileExists(result / "lib" / "wasm32-unknown-wasi" / "libclang_rt.builtins.a") and
     fileExists(result / "include" / "stddef.h"):
    return result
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

proc main() =
  let args = parseArgs()
  let modulePath = args.getOrDefault("module")
  let outPath = args.getOrDefault("out")
  let exportsCsv = args.getOrDefault("exports")
  if modulePath.len == 0 or outPath.len == 0 or exportsCsv.len == 0:
    stderr.writeLine("wasm_build: usage: wasm_build module=<entry.nim> out=<out.wasm> exports=<a,b,...>")
    quit(1)
  var sysroot = findSysroot()
  if sysroot.len == 0:
    sysroot = assembleDebianSysroot(clangVersionStamp(clang))
  if sysroot.len == 0:
    stderr.writeLine("wasm_build: no WASI sysroot found (set SS_WASM_SYSROOT); see ADR-010")
    quit(1)
  let clang = envOr("SS_WASM_CLANG", "clang")
  let ldDir = envOr("SS_WASM_LD_DIR")
  if ldDir.len > 0:
    putEnv("PATH", ldDir & ":" & getEnv("PATH"))
  else:
    ensureLdShim(clang)
  var resourceDir = envOr("SS_WASM_RESOURCE_DIR")
  if resourceDir.len == 0:
    resourceDir = findResourceDir(clang)
  let resourceFlag = if resourceDir.len > 0: " -resource-dir=" & resourceDir else: ""
  var exportFlags = ""
  for name in exportsCsv.split(','):
    let trimmed = name.strip()
    if trimmed.len > 0:
      exportFlags.add(" -Wl,--export=" & trimmed)
  let nimcache = args.getOrDefault("nimcache", "build/wasm-nimcache")
  let outDir = args.getOrDefault("outdir", "build/wasm")
  createDir(outDir)
  createDir(nimcache)
  let passC = "--target=wasm32-wasi --sysroot=" & sysroot & resourceFlag &
    " -D_WASI_EMULATED_MMAN -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_GETPID"
  let passL = "--target=wasm32-wasi --sysroot=" & sysroot & resourceFlag &
    " -mexec-model=reactor -Wl,--no-entry -Wl,-z,stack-size=8388608" & exportFlags &
    " -lwasi-emulated-mman -lwasi-emulated-signal -lsetjmp"
  # -d:nimAllocPagesViaMalloc: ORC page allocator via libc malloc. The posix
  # mmap path assumes page-aligned arenas; wasi-libc emulated-mman returns
  # malloc-aligned pointers, which corrupts the heap (proven: alloc trap).
  # Argv-array spawn (no shell): paths containing spaces/quotes stay safe.
  let repoRoot = findRepoRoot()
  if repoRoot.len == 0:
    stderr.writeLine("wasm_build: nim.cfg not found (run from the repository root; " &
      "the strict compiler policy is mandatory)")
    quit(1)
  var nimArgs: seq[string] = @["c", "--cc:" & clang,
    "--os:linux", "--cpu:wasm32", "--threads:off", "--mm:orc",
    "-d:nimAllocPagesViaMalloc", "--nimcache:" & nimcache,
    "--outdir:" & outDir, "--passC:" & passC, "--passL:" & passL,
    "-o:" & outPath]
  nimArgs.add(strictFlagsFromCfg(repoRoot / "nim.cfg"))
  nimArgs.add("--path:" & (repoRoot / "src"))
  nimArgs.add("--path:" & (repoRoot / "tools"))
  nimArgs.add("--path:" & (repoRoot / "tests"))
  nimArgs.add(modulePath)
  echo "wasm_build: nim ", nimArgs.join(" ")
  let procHandle = startProcess("nim", args = nimArgs, options = {poParentStreams, poUsePath})
  let code = procHandle.waitForExit()
  if code != 0:
    stderr.writeLine("wasm_build: FAILED (exit " & $code & ")")
    quit(code)
  echo "wasm_build: wrote ", outPath

when isMainModule:
  main()
