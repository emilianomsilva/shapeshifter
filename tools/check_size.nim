## Portable binary-size budget guard (AUDIT CI-05 / docs/03 0.8-2.0 MB budget).
## Layer 3 tooling (tools/): stdlib only, no shell/Python dependencies.
## Usage: check_size <binary-path> <max-bytes>
##        check_size --self-test
## Exits 1 when the binary is missing or exceeds the byte budget, 2 on bad args.

import std/[os, strutils]

const Usage = "usage: check_size <binary-path> <max-bytes> | check_size --self-test"

proc withinBudget(size, limit: BiggestInt): bool =
  size <= limit

proc parseLimit(raw: string): BiggestInt =
  var parsed: BiggestInt = 0
  try:
    parsed = parseBiggestInt(raw.strip())
  except ValueError:
    raise newException(ValueError, "invalid byte budget: " & raw)
  if parsed <= 0:
    raise newException(ValueError, "byte budget must be positive: " & raw)
  result = parsed

proc kib(bytes: BiggestInt): string =
  $(bytes div 1024) & " KiB"

proc selfTest() =
  doAssert withinBudget(0, 1)
  doAssert withinBudget(2_000_000, 2_000_000)
  doAssert not withinBudget(2_000_001, 2_000_000)
  doAssert not withinBudget(1, 0)
  doAssert parseLimit(" 2000000 ") == 2_000_000
  var rejected = false
  try:
    discard parseLimit("0")
  except ValueError:
    rejected = true
  doAssert rejected
  rejected = false
  try:
    discard parseLimit("abc")
  except ValueError:
    rejected = true
  doAssert rejected
  echo "check_size --self-test passed."

proc main() =
  var params = commandLineParams()
  if params.len > 0 and params[0] == "--":
    params.delete(0)
  if params.len == 1 and params[0] == "--self-test":
    selfTest()
    return
  if params.len != 2:
    stderr.writeLine(Usage)
    quit(2)
  let path = params[0]
  if not fileExists(path):
    stderr.writeLine("check_size: binary not found: " & path)
    quit(1)
  var limit: BiggestInt = 0
  try:
    limit = parseLimit(params[1])
  except ValueError as e:
    stderr.writeLine("check_size: " & e.msg)
    quit(2)
  let size = getFileSize(path)
  if not withinBudget(size, limit):
    stderr.writeLine("check_size: FAIL " & path & " is " & $size & " bytes (" &
      kib(size) & "), exceeds budget " & $limit & " bytes (" & kib(limit) &
      ") by " & $(size - limit) & " bytes")
    quit(1)
  echo "check_size: OK " & path & " is " & $size & " bytes (" & kib(size) &
    "), within budget " & $limit & " bytes (" & kib(limit) & ")"

when isMainModule:
  main()
