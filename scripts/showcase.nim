#!/usr/bin/env -S nim r --verbosity:0
## Convenience launcher for the Shapeshifter AUDIT Showcase app.
## Usage:
##   ./scripts/showcase.nim            # build if needed and launch
##   ./scripts/showcase.nim --rebuild  # force release rebuild and launch

import std/[os, osproc, times]

proc needsBuild(binPath: string; sources: openArray[string]; forceRebuild: bool): bool =
  if forceRebuild or not fileExists(binPath):
    return true
  let binTime = getLastModificationTime(binPath)
  for src in sources:
    if fileExists(src) and getLastModificationTime(src) > binTime:
      return true
  false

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

  let binPath = root / "build" / "bin" / "audit_showcase"
  let sources = [
    root / "src" / "app" / "audit_showcase_main.nim",
    root / "src" / "app" / "showcase_3d_ext.nim"
  ]

  if needsBuild(binPath, sources, forceRebuild):
    createDir(parentDir(binPath))
    let nimExe = findExe("nim")
    if nimExe.len == 0:
      stderr.writeLine("Error: 'nim' compiler not found in PATH.")
      quit(1)
    let tinyFlags = if tinyMode: " -d:shapeshifterMinimalFonts -d:shapeshifterNoVulkan" else: ""
    let rc = execCmd(quoteShell(nimExe) &
      " c -d:release -d:shapeshifterGui --opt:size --passC:-ffunction-sections --passC:-fdata-sections --passL:-Wl,--gc-sections --passL:-s" &
      tinyFlags & " -o:" & quoteShell(binPath) &
      " " & quoteShell(root / "src" / "app" / "audit_showcase_main.nim"))
    if rc != 0:
      quit(rc)

  if buildOnly:
    quit(0)

  let rc = execCmd(quoteShell(binPath))
  quit(rc)

when isMainModule:
  main()
