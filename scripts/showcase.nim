#!/usr/bin/env -S nim r --verbosity:0
## Convenience launcher for the Shapeshifter AUDIT Showcase app.
## Usage (any of these works):
##   ./scripts/showcase.nim            # execute directly (Nim shebang)
##   bash scripts/showcase.nim         # polyglot guard re-execs `nim r`
##   nim r scripts/showcase.nim        # explicit Nim runner
##   ./scripts/showcase.nim --rebuild  # force release rebuild and launch
##   ./scripts/showcase.nim --tiny     # size-optimized tiny build (-d:shapeshifterTiny)
##   ./scripts/showcase.nim --build-only

#[
  exec nim r --verbosity:0 "$0" "$@"
]#
## Bash/sh polyglot guard: the block above re-execs the Nim interpreter when a
## shell parses this file (bash treats `#[` as a comment, runs the exec line,
## and never reaches `]#`; Nim sees the whole block as a comment). Without it,
## `bash scripts/showcase.nim` spawned ImageMagick's `import` on the stdlib
## import line and grabbed the pointer.

import std/[monotimes, os, osproc, strutils, times]

const
  BuildTimeoutMs = 300000
  RunTimeoutMs = 3_600_000

proc consider(latest: var Time; path: string) =
  if not fileExists(path): return
  try:
    let t = getLastModificationTime(path)
    if t > latest: latest = t
  except CatchableError:
    discard

proc latestSourceTime(root: string): Time =
  var latest = Time()
  consider(latest, root / "nim.cfg")
  consider(latest, root / "scripts" / "showcase.nim")
  for relDir in ["src", "locales", "build", "tests/fixtures"]:
    let dir = root / relDir
    if not dirExists(dir): continue
    for path in walkDirRec(dir, yieldFilter = {pcFile}):
      if relDir == "build" or relDir == "tests/fixtures":
        if not path.endsWith(".ssir.json"): continue
      consider(latest, path)
  result = latest

proc needsBuild(binPath, root: string; forceRebuild: bool): bool =
  if forceRebuild or not fileExists(binPath):
    return true
  let binTime = getLastModificationTime(binPath)
  let latest = latestSourceTime(root)
  result = latest > binTime

proc runWithTimeout(exe: string; args: seq[string]; timeoutMs: int): int =
  let started = getMonoTime()
  var p: Process
  try:
    p = startProcess(exe, args = args, options = {poUsePath, poParentStreams})
  except CatchableError as e:
    stderr.writeLine("Error: failed to start " & exe & ": " & e.msg)
    return 127
  var code = -1
  var timedOut = false
  try:
    code = p.waitForExit(timeoutMs)
  except CatchableError as e:
    stderr.writeLine("Error: wait failed for " & exe & ": " & e.msg)
    code = 127
  finally:
    if timeoutMs > 0 and
       inMilliseconds(getMonoTime() - started) >= int64(timeoutMs) and code != 0:
      timedOut = true
      try:
        p.terminate()
      except CatchableError:
        discard
  try:
    p.close()
  except CatchableError:
    discard
  if timedOut:
    stderr.writeLine("Error: " & exe & " timed out after " & $timeoutMs & " ms")
    return 124
  result = code

proc main() =
  let repoRoot = parentDir(parentDir(currentSourcePath()))
  let root = if dirExists(repoRoot / "src" / "app"): repoRoot else: getCurrentDir()
  setCurrentDir(root)

  var forceRebuild = false
  var buildOnly = false
  var tinyMode = false
  for arg in commandLineParams():
    if arg == "--rebuild": forceRebuild = true
    elif arg == "--build-only": buildOnly = true
    elif arg == "--tiny": tinyMode = true; forceRebuild = true

  let binName = if tinyMode: "audit_showcase_tiny" else: "audit_showcase"
  let binPath = root / "build" / "bin" / (binName & ExeExt)

  if needsBuild(binPath, root, forceRebuild):
    createDir(parentDir(binPath))
    let nimExe = findExe("nim")
    if nimExe.len == 0:
      stderr.writeLine("Error: 'nim' compiler not found in PATH.")
      quit(1)
    var args = @["c", "-d:release", "-d:shapeshifterGui", "--opt:speed"]
    if hostOS == "macosx":
      args.add(["--passL:-Wl,-dead_strip", "--passL:-s"])
    else:
      # GCC LTO false positives on Nim's generated seq growth code.
      args.add(["--passC:-Wno-stringop-overflow"])
      # GNU ld (Linux/BSD, and MinGW GCC on Windows) supports section GC.
      args.add(["--passC:-ffunction-sections", "--passC:-fdata-sections",
                "--passL:-Wl,--gc-sections", "--passL:-s"])
    if tinyMode:
      args.add("-d:shapeshifterTiny")
    args.add("-o:" & binPath)
    args.add(root / "src" / "app" / "audit_showcase_main.nim")
    let rc = runWithTimeout(nimExe, args, BuildTimeoutMs)
    if rc != 0:
      quit(rc)

  if buildOnly:
    quit(0)

  let rc = runWithTimeout(binPath, @[], RunTimeoutMs)
  quit(rc)

when isMainModule:
  main()
