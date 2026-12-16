## Clean-room Nimble install smoke test (AUDIT STEP-08 / CI-02).
## Creates a unique temp directory, installs the package with an isolated
## NIMBLE_DIR, verifies vendored files byte-match the repo, compiles + runs the
## downstream umbrella consumer, and always removes the temp directory.
## Layer 3 tooling (tools/): stdlib only; zero shell/Python dependencies.

import std/[os, osproc, strutils, strtabs]

proc findRepoRoot(): string =
  var dir = getCurrentDir()
  while dir.len > 0:
    if fileExists(dir / "shapeshifter.nimble"): return dir
    let parent = parentDir(dir)
    if parent == dir: break
    dir = parent
  raise newException(IOError, "shapeshifter.nimble not found from current directory")

proc makeUniqueTempDir(): string =
  let base = getTempDir() / ("shapeshifter-install-smoke-" & $getCurrentProcessId())
  result = base
  var n = 0
  while dirExists(result):
    inc n
    result = base & "-" & $n
  createDir(result)

proc copyEnvWith(key, val: string): StringTableRef =
  result = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    result[k] = v
  result[key] = val

proc runChecked(exe: string; args: seq[string]; workDir: string;
                env: StringTableRef; step: string) =
  let p = startProcess(exe, workingDir = workDir, args = args, env = env,
                       options = {poUsePath, poParentStreams})
  let code = waitForExit(p)
  close(p)
  if code != 0:
    raise newException(OSError, step & " failed with exit code " & $code)

proc main() =
  let repoRoot = findRepoRoot()
  let tmp = makeUniqueTempDir()
  defer:
    try:
      removeDir(tmp)
    except CatchableError as e:
      stderr.writeLine("WARNING: failed to remove " & tmp & ": " & e.msg)

  let nimbleDir = tmp / "nimble-home"
  createDir(nimbleDir)
  # Seed an empty official package list: Nimble's needsRefresh ignores
  # --offline and would otherwise prompt/download packages.json into the temp dir.
  writeFile(nimbleDir / "packages_official.json", "[]")
  let env = copyEnvWith("NIMBLE_DIR", nimbleDir)
  runChecked("nimble", @["--offline", "install", "-y"], repoRoot, env, "nimble install")

  var pkgDir = ""
  let pkgsDir = nimbleDir / "pkgs2"
  if dirExists(pkgsDir):
    for kind, path in walkDir(pkgsDir):
      if kind == pcDir and extractFilename(path).startsWith("shapeshifter-"):
        pkgDir = path
  if pkgDir.len == 0:
    raise newException(IOError, "installed shapeshifter package not found under " & pkgsDir)

  # Vendored single-header C files must ship inside the installed package and
  # be byte-identical to the repo copies (portable replacement for sha256sum -c).
  for name in ["stb_truetype.h", "stb_image.h", "stb_image.LICENSE",
               "stb_truetype.LICENSE", "MANIFEST"]:
    let repoFile = repoRoot / "src" / "vendor" / name
    let pkgFile = pkgDir / "vendor" / name
    if not fileExists(pkgFile):
      raise newException(IOError, "installed package missing vendor/" & name)
    if readFile(pkgFile) != readFile(repoFile):
      raise newException(IOError, "installed vendor/" & name & " differs from repo copy")

  let consumerOut = tmp / ("consumer" & ExeExt)
  runChecked("nim", @["c", "-o:" & consumerOut, "--path:" & pkgDir,
                      "tests/package_consumer.nim"],
             repoRoot, env, "consumer compile")
  runChecked(consumerOut, @[repoRoot / "src" / "vendor" / "fonts" / "Inter-Regular.ttf"],
             repoRoot, env, "consumer run")
  echo "install smoke passed (isolated NIMBLE_DIR, vendor parity, downstream consumer)."

when isMainModule:
  main()
