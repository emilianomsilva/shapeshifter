## Loopback regression test for the WASM demo static server (tools/wasm/serve.nim).
## Standalone (not in test_all): compiles serve.nim, spawns it on a temp root,
## and probes extensionless files (historical IndexDefect crash), index,
## symlink escape, traversal, and missing files over raw loopback sockets.
## Run via `nimble test_serve`.

import std/[net, os, osproc, strutils]

const TestPort = 18231

proc rawGet(path: string): tuple[code: int; body: string] =
  var client = newSocket()
  client.connect("127.0.0.1", Port(TestPort))
  client.send("GET " & path & " HTTP/1.1\r\nHost: loopback\r\nConnection: close\r\n\r\n")
  var raw = ""
  var buf = newString(4096)
  while true:
    let n = client.recv(buf, buf.len)
    if n <= 0:
      break
    raw.add(buf[0 ..< n])
  client.close()
  let statusLine = raw.splitLines()[0]
  let code = parseInt(statusLine.split(' ')[1])
  let splitAt = raw.find("\r\n\r\n")
  let body = if splitAt >= 0: raw[splitAt + 4 .. ^1] else: ""
  result = (code, body)

proc waitForServer(): bool =
  for _ in 0 ..< 50:
    try:
      var probe = newSocket()
      probe.connect("127.0.0.1", Port(TestPort))
      probe.close()
      return true
    except CatchableError:
      sleep(100)
  result = false

proc main() =
  let tmpBase = getTempDir() / ("ss_serve_test_" & $getCurrentProcessId())
  let root = tmpBase / "root"
  createDir(root / "sub")
  writeFile(root / "index.html", "idx-body")
  writeFile(root / "LICENSE", "hello-extensionless")
  writeFile(tmpBase / "outside.txt", "outside-secret")
  createSymlink(tmpBase / "outside.txt", root / "link.txt")
  defer:
    if dirExists(tmpBase):
      removeDir(tmpBase)
  let serverBin = tmpBase / "ss_serve"
  let (compileOut, compileCode) = execCmdEx("nim c -o:" & serverBin & " tools/wasm/serve.nim")
  doAssert compileCode == 0, "serve.nim failed to compile:\n" & compileOut
  let serverProc = startProcess(serverBin, args = @[$TestPort, root])
  defer:
    serverProc.terminate()
    serverProc.close()
  doAssert waitForServer(), "serve.nim did not start listening"

  let extLess = rawGet("/LICENSE")
  doAssert extLess.code == 200 and extLess.body == "hello-extensionless",
    "extensionless file must serve 200 (regression: mimeFor IndexDefect)"
  let index = rawGet("/")
  doAssert index.code == 200 and index.body == "idx-body"
  let link = rawGet("/link.txt")
  doAssert link.code == 404, "symlink escape must be blocked"
  let traversal = rawGet("/../outside.txt")
  doAssert traversal.code == 404, "dotdot traversal must be blocked"
  let missing = rawGet("/missing.bin")
  doAssert missing.code == 404
  let alive = rawGet("/LICENSE")
  doAssert alive.code == 200, "server must survive malformed requests"
  echo "test_serve.nim passed (loopback serve regression: extensionless/symlink/traversal)."

when isMainModule:
  main()
