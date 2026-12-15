## WASM export-list and hash-pin drift guards (AUDIT STEP-24 follow-up).
## Keeps the `shapeshifter.nimble wasm_build exports=...` list synchronized with
## every `{.exportc.}` proc in tools/wasm/shapeshifter_wasm.nim, verifies the
## wasm_test coverage harness uses `-` (reading tools/wasm/hash_pins.txt), and
## checks the pin file carries both required hash keys.

import std/[os, sets, strutils]
import ./drift_checks

const WasmRuntimeExports = ["malloc", "free"]

proc parseExportcNames(path: string): seq[string] =
  if not fileExists(path): return @[]
  var pending = ""
  var inBlock = false
  for rawLine in splitLines(readFile(path)):
    let line = stripCommentAndStrings(rawLine, inBlock, false).strip()
    if line.len == 0: continue
    if line.startsWith("proc "):
      pending = line
    elif pending.len > 0:
      pending.add(" " & line)
    else:
      continue
    if "{.exportc.}" in pending:
      let after = pending[5 .. ^1]
      var name = ""
      for ch in after:
        if ch in {'(', '*', ':', ' ', '\t', '['}: break
        name.add(ch)
      if name.len > 0 and name notin result: result.add(name)
      pending = ""
    elif "=" in line:
      pending = ""

proc taskBody(nimble, taskName: string): string =
  let marker = "task " & taskName & ","
  let start = nimble.find(marker)
  if start < 0: return ""
  let nextTask = nimble.find("\ntask ", start + marker.len)
  if nextTask < 0: nimble[start .. ^1] else: nimble[start ..< nextTask]

proc auditWasmGuards*(rootDir: string; errors: var seq[string]) =
  let wasmPath = rootDir / "tools" / "wasm" / "shapeshifter_wasm.nim"
  let nimblePath = rootDir / "shapeshifter.nimble"
  if not fileExists(wasmPath): return
  if not fileExists(nimblePath):
    errors.add("shapeshifter.nimble: missing (needed for WASM export/hash guards)")
    return
  let nimbleText = readFile(nimblePath)
  let exportc = parseExportcNames(wasmPath)
  if exportc.len > 0:
    let buildBody = taskBody(nimbleText, "wasm_build")
    if buildBody.len == 0:
      errors.add("shapeshifter.nimble: missing wasm_build task")
    else:
      let expHit = buildBody.find("exports=")
      if expHit < 0:
        errors.add("shapeshifter.nimble: wasm_build exports= list missing")
      else:
        var i = expHit + "exports=".len
        var raw = ""
        while i < buildBody.len and buildBody[i] notin {' ', '\t', '\r', '\n', '"'}:
          raw.add(buildBody[i])
          inc i
        var listed = initHashSet[string]()
        for part in raw.split(','):
          let name = part.strip()
          if name.len > 0: listed.incl(name)
        for name in exportc:
          if name notin listed:
            errors.add("shapeshifter.nimble: wasm_build exports missing {.exportc.} proc `" &
              name & "` from tools/wasm/shapeshifter_wasm.nim")
        for name in listed:
          if name notin exportc and name notin WasmRuntimeExports:
            errors.add("shapeshifter.nimble: wasm_build exports stale `" & name &
              "` (no {.exportc.} proc in tools/wasm/shapeshifter_wasm.nim)")
  let testBody = taskBody(nimbleText, "wasm_test")
  if testBody.len > 0:
    var sawCoverage = false
    for rawLine in testBody.splitLines():
      if "test_wasm.js" notin rawLine or "wasm_coverage.ssir.json" notin rawLine: continue
      sawCoverage = true
      let toks = rawLine.replace("\"", " ").splitWhitespace()
      var hashArgOk = false
      for i in 0 ..< toks.len - 1:
        if toks[i].endsWith("wasm_coverage.ssir.json") and toks[i + 1] == "-":
          hashArgOk = true
      if not hashArgOk:
        errors.add("shapeshifter.nimble: wasm_test coverage run must pass hash arg `-` " &
          "(uses tools/wasm/hash_pins.txt)")
    if not sawCoverage:
      errors.add("shapeshifter.nimble: wasm_test missing wasm_coverage.ssir.json harness invocation")
  let pinsPath = rootDir / "tools" / "wasm" / "hash_pins.txt"
  if not fileExists(pinsPath):
    errors.add("tools/wasm/hash_pins.txt: missing hash pin file (run `nim c -r tools/wasm/hash_pins.nim -- --write`)")
  else:
    let pins = readFile(pinsPath)
    for key in ["SS_HASH=", "SS_HASH_COV="]:
      if key notin pins:
        errors.add("tools/wasm/hash_pins.txt: anti-drift: missing `" & key & "` pin")
