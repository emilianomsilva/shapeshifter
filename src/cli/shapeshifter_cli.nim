## Unified shapeshifter CLI (extract, validate, build, check, --help).
## Layer 4 (CLI): imports contracts, core/ir_loader, and tools/extractor.

import std/[json, os, osproc, strformat, strutils]
import contracts/target_types
import core/ir_loader
import extractor/[extractor_main, ir_validator]

const
  ShapeshifterVersion* = "0.5.1"
  EmbeddedWidgetsCatalog = staticRead("../../spec/widgets_catalog.json")
  FutureTargetGuide =
    "shapeshifter is Nim-only (ADR-007, superseding ADR-003). " &
    "See adr/ADR-007-nim-only-target.md; docs/10_MULTI_LANGUAGE_TARGET_SPEC.md is retained as a frozen contract reference only."

proc resolveRepoHome*(): string =
  ## Resolves repository root for `check`/`build` when run outside the repo cwd.
  let fromEnv = getEnv("SHAPESHIFTER_HOME")
  if fromEnv.len > 0 and fileExists(fromEnv / "tools" / "audit" / "audit.nim"):
    return fromEnv
  let cwd = getCurrentDir()
  if fileExists(cwd / "tools" / "audit" / "audit.nim"):
    return cwd
  var dir = parentDir(getAppFilename())
  for _ in 0 ..< 4:
    if dir.len == 0: break
    if fileExists(dir / "tools" / "audit" / "audit.nim"):
      return dir
    dir = parentDir(dir)
  result = ""

proc printHelp*() =
  echo """shapeshifter - Build-time baked HTML/CSS native desktop UI compiler (-nim MVP)

Usage:
  shapeshifter extract <input.html> [-o <out.ssir.json>] [--browser <path>] [--w1=1000 --h1=700 --w2=1200 --h2=800] [--port=0]
  shapeshifter validate <file.ssir.json>
  shapeshifter build [-nim | --target=<lang>] [--release] [--tiny]
  shapeshifter check [-nim | --target=<lang>]
  shapeshifter widgets [--json]        Machine-readable widget catalog
  shapeshifter --version | -v
  shapeshifter --help | -h

Security note: only extract HTML you trust (extraction executes page JS).
Exit codes: 0 = ok, 1 = error, 2 = unsupported target (ADR-007).

Targets (-<lang> or --target=<lang>):
  -nim   Flagship pure-Nim 2.x target (default, implemented)
  -rust, -odin, -go, -zig, -c, -py   Not supported: shapeshifter is Nim-only (ADR-007)

Examples:
  shapeshifter extract ui/main.html -o build/main.ssir.json
  shapeshifter validate build/main.ssir.json
  shapeshifter check -nim
  shapeshifter build -nim --release"""

proc parseTargetLang*(raw: string): tuple[ok: bool, lang: TargetLang] =
  var norm = raw.toLowerAscii().strip()
  if norm.startsWith("-"):
    norm = norm.strip(leading = true, trailing = false, chars = {'-'})
  case norm
  of "nim": (true, tlNim)
  of "rust": (true, tlRust)
  of "py", "python": (true, tlPy)
  of "go": (true, tlGo)
  of "odin": (true, tlOdin)
  of "zig": (true, tlZig)
  of "c": (true, tlC)
  else: (false, tlNim)

proc targetDisplayName(lang: TargetLang): string =
  case lang
  of tlNim: "-nim (Nim 2.x)"
  of tlRust: "-rust (Rust)"
  of tlPy: "-py (Python)"
  of tlGo: "-go (Go)"
  of tlOdin: "-odin (Odin)"
  of tlZig: "-zig (Zig)"
  of tlC: "-c (C11)"

proc runNimStep(args: openArray[string]): int =
  let nimExe = findExe("nim")
  let exePath = if nimExe.len > 0: nimExe else: "nim"
  var p = startProcess(exePath, args = args, options = {poUsePath, poParentStreams})
  try:
    result = p.waitForExit()
  finally:
    p.close()

proc cmdExtract(args: seq[string]): int =
  var opts = defaultExtractOptions("", "build/main.ssir.json")
  var i = 0
  try:
    while i < args.len:
      let arg = args[i]
      if arg == "-h" or arg == "--help":
        printHelp()
        return 0
      elif arg == "-o" or arg == "--out":
        if i + 1 >= args.len:
          stderr.writeLine("ERROR: " & arg & " requires an output file path.")
          return 1
        inc i
        opts.outputIr = args[i]
      elif arg.startsWith("-o:") or arg.startsWith("-o="):
        opts.outputIr = arg[3 .. ^1]
      elif arg.startsWith("--out=") or arg.startsWith("--out:"):
        opts.outputIr = arg[6 .. ^1]
      elif arg.startsWith("--theme-out=") or arg.startsWith("--theme-out:"):
        opts.themeOut = arg[12 .. ^1]
      elif arg == "--browser":
        if i + 1 >= args.len:
          stderr.writeLine("ERROR: --browser requires a browser executable path.")
          return 1
        inc i
        opts.browserPath = args[i]
      elif arg.startsWith("--browser="):
        opts.browserPath = arg[10 .. ^1]
      elif arg.startsWith("--w1="):
        opts.w1 = parseInt(arg[5 .. ^1])
      elif arg.startsWith("--h1="):
        opts.h1 = parseInt(arg[5 .. ^1])
      elif arg.startsWith("--w2="):
        opts.w2 = parseInt(arg[5 .. ^1])
      elif arg.startsWith("--h2="):
        opts.h2 = parseInt(arg[5 .. ^1])
      elif arg.startsWith("--port="):
        opts.port = parseInt(arg[7 .. ^1])
      elif arg.startsWith("--timeout="):
        opts.timeoutMs = parseInt(arg[10 .. ^1])
      elif arg.startsWith("-"):
        stderr.writeLine(fmt"ERROR: Unknown extract option: {arg}")
        return 1
      elif opts.inputHtml.len == 0:
        opts.inputHtml = arg
      else:
        stderr.writeLine(fmt"ERROR: Unexpected positional argument: {arg}")
        return 1
      inc i

    if opts.inputHtml.len == 0:
      stderr.writeLine("Usage: shapeshifter extract <input.html> [-o <out.ssir.json>]")
      return 1
    runExtract(opts)
    echo fmt"Extracted and validated {opts.outputIr} ({opts.w1}x{opts.h1} & {opts.w2}x{opts.h2})."
    result = 0
  except CatchableError as e:
    stderr.writeLine("EXTRACT ERROR: " & e.msg)
    result = 1

proc cmdValidate(args: seq[string]): int =
  if args.len == 0:
    stderr.writeLine("Usage: shapeshifter validate <file.ssir.json>")
    return 1
  let irPath = args[0]
  if not fileExists(irPath):
    stderr.writeLine(fmt"VALIDATE ERROR: File not found: {irPath}")
    return 1
  try:
    let raw = readFile(irPath)
    let jsonNode = parseJson(raw)
    let schemaErrs = validateIrJson(jsonNode)
    if schemaErrs.len > 0:
      stderr.writeLine("VALIDATE ERROR:\n  - " & schemaErrs.join("\n  - "))
      return 1
    let screen = parseScreenIrJson(jsonNode)
    echo fmt"Validated {irPath}: screenId='{screen.screenId}', nodes={screen.nodes.len}, R1={int(screen.refW1)}x{int(screen.refH1)}, R2={int(screen.refW2)}x{int(screen.refH2)}."
    result = 0
  except CatchableError as e:
    stderr.writeLine("VALIDATE ERROR: " & e.msg)
    result = 1

proc parseTargetAndFlags(args: seq[string]; allowRelease: bool): tuple[
    ok: bool, exitCode: int, target: TargetLang, releaseMode: bool, tinyMode: bool] =
  var target = tlNim
  var releaseMode = false
  var tinyMode = false
  for arg in args:
    if arg == "-h" or arg == "--help":
      printHelp()
      return (false, 0, target, releaseMode, tinyMode)
    elif allowRelease and (arg == "--release" or arg == "-release"):
      releaseMode = true
    elif allowRelease and arg == "--tiny":
      releaseMode = true
      tinyMode = true
    elif arg.startsWith("--target="):
      let parsed = parseTargetLang(arg[9 .. ^1])
      if not parsed.ok:
        stderr.writeLine("ERROR: Unsupported target in " & arg)
        return (false, 1, target, releaseMode, tinyMode)
      target = parsed.lang
    elif arg.startsWith("-"):
      let parsed = parseTargetLang(arg)
      if not parsed.ok:
        stderr.writeLine("ERROR: Unknown flag: " & arg)
        return (false, 1, target, releaseMode, tinyMode)
      target = parsed.lang
    else:
      stderr.writeLine("ERROR: Unexpected argument: " & arg)
      return (false, 1, target, releaseMode, tinyMode)
  result = (true, 0, target, releaseMode, tinyMode)

proc unimplementedTargetExit(lang: TargetLang): int =
  let name = targetDisplayName(lang)
  stderr.writeLine(fmt"Target {name} is not supported: shapeshifter is Nim-only (ADR-007).")
  stderr.writeLine(FutureTargetGuide)
  result = 2

proc cmdCheck(args: seq[string]): int =
  let parsed = parseTargetAndFlags(args, allowRelease = false)
  if not parsed.ok:
    return parsed.exitCode
  case parsed.target
  of tlNim:
    let home = resolveRepoHome()
    if home.len == 0:
      stderr.writeLine("ERROR: Cannot locate shapeshifter repo root (set SHAPESHIFTER_HOME).")
      return 1
    let rcAudit = runNimStep(["c", "-r", home / "tools" / "audit" / "audit.nim"])
    if rcAudit != 0: return rcAudit
    let rcUnit = runNimStep(["c", "-r", home / "tests" / "test_all.nim"])
    if rcUnit != 0: return rcUnit
    let rcConf = runNimStep(["c", "-r", home / "tests" / "test_conformance.nim"])
    return rcConf
  of tlRust: return unimplementedTargetExit(tlRust)
  of tlPy: return unimplementedTargetExit(tlPy)
  of tlGo: return unimplementedTargetExit(tlGo)
  of tlOdin: return unimplementedTargetExit(tlOdin)
  of tlZig: return unimplementedTargetExit(tlZig)
  of tlC: return unimplementedTargetExit(tlC)

proc cmdBuild(args: seq[string]): int =
  let parsed = parseTargetAndFlags(args, allowRelease = true)
  if not parsed.ok:
    return parsed.exitCode
  case parsed.target
  of tlNim:
    if not fileExists("build/main.ssir.json") and fileExists("ui/main.html"):
      let extractRc = cmdExtract(@["ui/main.html", "-o", "build/main.ssir.json"])
      if extractRc != 0:
        return extractRc
    if not dirExists("build/bin"):
      createDir("build/bin")
    var nimArgs = @["c"]
    if parsed.releaseMode:
      nimArgs.add(["-d:release", "-d:shapeshifterGui"])
    if parsed.tinyMode:
      nimArgs.add(["-d:shapeshifterTiny", "--opt:size",
                   "--passC:-ffunction-sections", "--passC:-fdata-sections",
                   "--passL:-Wl,--gc-sections", "--passL:-s"])
    const outBin = when defined(windows): "build/bin/shapeshifter_app.exe"
                   else: "build/bin/shapeshifter_app"
    nimArgs.add(["-o:" & outBin, "src/app/main.nim"])
    let rc = runNimStep(nimArgs)
    if rc == 0 and fileExists(outBin):
      let bytes = getFileSize(outBin)
      let mbStr = formatFloat(float(bytes) / (1024.0 * 1024.0), ffDecimal, 2)
      echo fmt"Built {outBin} ({bytes} bytes / {mbStr} MB)."
    return rc
  of tlRust: return unimplementedTargetExit(tlRust)
  of tlPy: return unimplementedTargetExit(tlPy)
  of tlGo: return unimplementedTargetExit(tlGo)
  of tlOdin: return unimplementedTargetExit(tlOdin)
  of tlZig: return unimplementedTargetExit(tlZig)
  of tlC: return unimplementedTargetExit(tlC)

proc cmdWidgets(args: seq[string]): int =
  var asJson = false
  for arg in args:
    if arg == "--json": asJson = true
    elif arg in ["-h", "--help"]:
      echo "Usage: shapeshifter widgets [--json]"
      return 0
    else:
      stderr.writeLine("ERROR: Unknown flag for widgets: " & arg)
      return 1
  if asJson:
    echo EmbeddedWidgetsCatalog
    return 0
  let doc = parseJson(EmbeddedWidgetsCatalog)
  echo "shapeshifter widgets (barrels: widgets/widgets_core | widgets/widgets):"
  for grp in doc["groups"]:
    echo "\n[" & grp["name"].getStr() & "] (" & grp["module"].getStr() & ")"
    for it in grp["items"]:
      echo "  " & it["kind"].getStr() & " -> " & it["constructor"].getStr() & " | html: " & it["html"].getStr()
  0

proc runCli*(params: seq[string]): int =
  if params.len == 0 or params[0] in ["-h", "--help", "help"]:
    printHelp()
    return 0
  if params[0] in ["-v", "--version", "version"]:
    echo "shapeshifter " & ShapeshifterVersion
    return 0
  let sub = params[0]
  let rest = if params.len > 1: params[1 .. ^1] else: @[]
  case sub
  of "extract": cmdExtract(rest)
  of "validate": cmdValidate(rest)
  of "check": cmdCheck(rest)
  of "build": cmdBuild(rest)
  of "widgets": cmdWidgets(rest)
  else:
    stderr.writeLine(fmt"ERROR: Unknown subcommand '{sub}'. Run 'shapeshifter --help' for usage.")
    1

when isMainModule:
  quit(runCli(commandLineParams()))
