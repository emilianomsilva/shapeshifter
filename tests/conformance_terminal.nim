## Conformance runner for spec/conformance/test_terminal_v1.json (ADR-011):
## deterministic VT parser vectors (chunked byte feeds -> grid/cursor/title).

import std/[json, strutils]
import contracts/terminal_types
import core/terminal

const SuiteTerminalJson = staticRead("../spec/conformance/test_terminal_v1.json")

proc linePlainText(line: seq[TerminalCell]): string =
  var last = -1
  for x in 0 ..< line.len:
    if line[x].text.len > 0:
      last = x
  if last < 0:
    return ""
  for x in 0 .. last:
    if not line[x].cont:
      result.add(if line[x].text.len > 0: line[x].text else: " ")

proc runTerminalV1Suite*() =
  let rootDoc = parseJson(SuiteTerminalJson)
  for ci in 0 ..< rootDoc["cases"].len:
    let c = rootDoc["cases"][ci]
    let cname = c["name"].getStr()
    let host = newTerminalHost(int32(c["cols"].getInt()), int32(c["rows"].getInt()))
    for fi in 0 ..< c["feeds"].len:
      host.feedTerminalBytes(c["feeds"][fi].getStr())
    for y in 0'i32 ..< host.rows:
      let expected =
        if c.hasKey("expectedRows") and y.int < c["expectedRows"].len:
          c["expectedRows"][y.int].getStr()
        else:
          ""
      doAssert host.rowText(y) == expected.strip(leading = false, trailing = true),
        cname & " row " & $y & " mismatch: got '" & host.rowText(y) & "'"
    if c.hasKey("expectedCursor"):
      let ec = c["expectedCursor"]
      doAssert host.cursorX == int32(ec["x"].getInt()) and
               host.cursorY == int32(ec["y"].getInt()),
        cname & " cursor mismatch: got (" & $host.cursorX & "," & $host.cursorY & ")"
    if c.hasKey("expectedTitle"):
      doAssert host.title == c["expectedTitle"].getStr(),
        cname & " title mismatch: got '" & host.title & "'"
    if c.hasKey("expectedScrollback"):
      doAssert host.scrollback.len == c["expectedScrollback"].len,
        cname & " scrollback len mismatch: got " & $host.scrollback.len
      for yi in 0 ..< host.scrollback.len:
        doAssert linePlainText(host.scrollback[yi]) ==
                 c["expectedScrollback"][yi].getStr().strip(leading = false, trailing = true),
          cname & " scrollback line " & $yi & " mismatch"
  echo "  terminal_v1 passed"
