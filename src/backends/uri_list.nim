## Shared RFC 2483 text/uri-list parsing & percent-decoding for OS drops,
## Xdnd, and Wayland wl_data_device offers.
## Layer 3 (backends): imports std/strutils only.

import std/strutils

proc hexNibble(c: char): int =
  if c >= '0' and c <= '9': ord(c) - ord('0')
  elif c >= 'a' and c <= 'f': ord(c) - ord('a') + 10
  elif c >= 'A' and c <= 'F': ord(c) - ord('A') + 10
  else: -1

proc decodeUriPercent*(s: string): string =
  ## Percent-decodes UTF-8 URI escapes; malformed escapes stay verbatim.
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '%' and i + 2 < s.len:
      let hi = hexNibble(s[i + 1])
      let lo = hexNibble(s[i + 2])
      if hi >= 0 and lo >= 0:
        result.add(char((hi shl 4) or lo))
        i += 3
        continue
    result.add(s[i])
    inc i

proc uriLineToPath*(line: string; decodeBarePaths = false; trimLine = false;
                    allowBarePaths = false): string =
  ## Converts one uri-list line into a local path. `file://` and
  ## `file://localhost/` prefixes are stripped; comments/empty lines yield "".
  var ln = if trimLine: line.strip() else: line
  if ln.len == 0 or ln[0] == '#': return ""
  if ln.startsWith("file://"):
    var body = ln[7 .. ^1]
    if body.startsWith("localhost/"): body = body[9 .. ^1]
    when defined(windows):
      if body.len >= 3 and body[0] == '/' and body[2] == ':': body = body[1 .. ^1]
    return decodeUriPercent(body)
  if allowBarePaths:
    return decodeUriPercent(ln)
  if ln[0] == '/':
    return if decodeBarePaths: decodeUriPercent(ln) else: ln
  ""

proc parseUriLines*(payload: string; decodeBarePaths = false; trimLine = false;
                    allowBarePaths = false): seq[string] =
  ## Splits RFC 2483 payloads on LF/CRLF and returns non-empty local paths.
  result = @[]
  var lineStart = 0
  for i in 0 .. payload.len:
    if i == payload.len or payload[i] == '\n':
      var lineEnd = i
      if lineEnd > lineStart and payload[lineEnd - 1] == '\r':
        dec lineEnd
      if lineEnd > lineStart:
        let path = uriLineToPath(payload[lineStart ..< lineEnd],
                                 decodeBarePaths, trimLine, allowBarePaths)
        if path.len > 0: result.add(path)
      lineStart = i + 1
