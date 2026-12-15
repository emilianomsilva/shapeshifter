## Pure-Nim static file server for the WASM browser demo (ADR-010 Phase D).
## stdlib only (std/net blocking sockets), HTTP/1.1, one request per
## connection, path-traversal guarded under the root directory.
## Usage: serve [port] [rootDir]     (defaults: 8080, build/wasm-demo)

import std/[monotimes, nativesockets, net, os, strutils, times]

proc percentDecode(s: string): string =
  result = ""
  var i = 0
  while i < s.len:
    if s[i] == '%' and i + 2 < s.len:
      let hexPart = s[i + 1 .. i + 2]
      var value = 0
      var ok = true
      for ch in hexPart:
        value *= 16
        if ch in {'0' .. '9'}: value += ord(ch) - ord('0')
        elif ch in {'a' .. 'f'}: value += ord(ch) - ord('a') + 10
        elif ch in {'A' .. 'F'}: value += ord(ch) - ord('A') + 10
        else: ok = false
      if ok:
        result.add(char(value))
        i += 3
        continue
    result.add(s[i])
    inc i

proc mimeFor(path: string): string =
  let name = extractFilename(path)
  let parts = name.rsplit('.', 1)
  let ext = if parts.len > 1: parts[1].toLowerAscii() else: "" 
  case ext
  of "html", "htm": "text/html; charset=utf-8"
  of "js": "text/javascript; charset=utf-8"
  of "wasm": "application/wasm"
  of "json": "application/json; charset=utf-8"
  of "png": "image/png"
  of "jpg", "jpeg": "image/jpeg"
  of "gif": "image/gif"
  of "css": "text/css; charset=utf-8"
  of "ttf": "font/ttf"
  of "txt": "text/plain; charset=utf-8"
  else: "application/octet-stream"

proc sendAll(client: Socket; data: string; deadline: MonoTime) =
  # Non-blocking writes bounded by the connection deadline: a slow or stalled
  # reader can no longer pin a blocking send() forever.
  setBlocking(client.getFd(), false)
  var sent = 0
  while sent < data.len:
    let remMs = int(inMilliseconds(deadline - getMonoTime()))
    if remMs <= 0:
      break
    var writeFds = @[client.getFd()]
    if selectWrite(writeFds, remMs) <= 0:
      break
    let n = send(client, cast[pointer](unsafeAddr data[sent]), data.len - sent)
    if n <= 0:
      break
    sent += n

proc respond(client: Socket; code: int32; body: string; deadline: MonoTime;
             mime = "text/plain; charset=utf-8") =
  let reason = case code
    of 200'i32: "OK"
    of 404'i32: "Not Found"
    of 405'i32: "Method Not Allowed"
    else: "Error"
  sendAll(client, "HTTP/1.1 " & $code & " " & reason & "\r\n" &
    "Content-Type: " & mime & "\r\n" &
    "Content-Length: " & $body.len & "\r\n" &
    "Connection: close\r\n\r\n" & body, deadline)

when defined(posix):
  proc cReadlink(path: cstring; buf: cstring; bufsiz: cint): cint {.importc: "readlink", header: "<unistd.h>".}

proc readLinkTarget(path: string): string =
  ## Raw symlink target (std/os exposes no public readLink in Nim 2.4).
  when defined(posix):
    var buf = newString(4096)
    let n = cReadlink(path.cstring, cast[cstring](unsafeAddr buf[0]), cint(buf.len))
    if n < 0:
      return ""
    buf.setLen(int(n))
    result = buf
  else:
    result = path

proc handleClient(client: Socket; rootAbs: string) =
  let deadline = getMonoTime() + initDuration(seconds = 5)
  let requestLine = client.recvLine(timeout = 5000)
  if requestLine.len == 0:
    return
  let line = requestLine.strip(trailing = true, chars = {'\r', '\n'})
  # Drain headers (bounded by count and total connection deadline).
  var headerCount = 0
  while headerCount < 64:
    let remMs = int(inMilliseconds(deadline - getMonoTime()))
    if remMs <= 0:
      return
    let headerLine = client.recvLine(timeout = remMs)
    inc headerCount
    if headerLine.len == 0 or headerLine.strip(trailing = true, chars = {'\r', '\n'}).len == 0:
      break
  let parts = line.split(' ')
  if parts.len < 2:
    respond(client, 404'i32, "bad request\n", deadline)
    return
  if parts[0] != "GET":
    respond(client, 405'i32, "method not allowed\n", deadline)
    return
  var urlPath = parts[1].split('?')[0]
  urlPath = percentDecode(urlPath)
  if urlPath == "/":
    urlPath = "/index.html"
  let rel = urlPath.strip(leading = true, trailing = false, chars = {'/'})
  let candidate = normalizedPath(rootAbs / rel)
  if candidate != rootAbs and not candidate.startsWith(rootAbs & $DirSep):
    respond(client, 404'i32, "not found\n", deadline)
    return
  if dirExists(candidate) or not fileExists(candidate):
    respond(client, 404'i32, "not found\n", deadline)
    return
  var resolved = candidate
  var hops = 0
  while symlinkExists(resolved) and hops < 40:
    when not defined(posix):
      respond(client, 404'i32, "not found\n", deadline)
      return
    let target = readLinkTarget(resolved)
    if target.len == 0:
      respond(client, 404'i32, "not found\n", deadline)
      return
    resolved = normalizedPath(if isAbsolute(target): target else: parentDir(resolved) / target)
    inc hops
  let rootReal = normalizedPath(rootAbs)
  if resolved != rootReal and not resolved.startsWith(rootReal & $DirSep):
    respond(client, 404'i32, "not found\n", deadline)
    return
  respond(client, 200'i32, readFile(resolved), deadline, mimeFor(resolved))

proc main() =
  var port = 8080
  var root = "build/wasm-demo"
  let params = commandLineParams()
  if params.len > 0:
    try:
      port = parseInt(params[0])
    except CatchableError:
      stderr.writeLine("serve: invalid port: " & params[0])
      quit(1)
  if params.len > 1:
    root = params[1]
  let rootAbs = absolutePath(root)
  if not dirExists(rootAbs):
    stderr.writeLine("serve: root directory does not exist: " & rootAbs)
    quit(1)
  let server = newSocket()
  server.setSockOpt(OptReuseAddr, true)
  server.bindAddr(Port(port), "127.0.0.1")
  server.listen()
  let (_, boundPort) = server.getLocalAddr()
  echo "shapeshifter wasm demo serving ", rootAbs, " at http://127.0.0.1:", int(boundPort), "/"
  stdout.flushFile()
  while true:
    var client: Socket
    server.accept(client)
    try:
      handleClient(client, rootAbs)
    except CatchableError:
      discard
    finally:
      client.close()

when isMainModule:
  main()
