## Loopback regression test for the WASM demo static server (tools/wasm/serve.nim).
## Standalone (not in test_all): compiles serve.nim, spawns it on a temp root,
## and probes extensionless files (historical IndexDefect crash), index,
## symlink escape, traversal, and missing files over raw loopback sockets.
## All waits are bounded (compile timeout, socket recv timeout, startup
## timeout) and temp files/process are cleaned up on failure.
## Run via `nimble test_serve`.

import std/[monotimes, net, os, osproc, streams, strutils, times]
import ./repo_root_helper

const
  CompileTimeoutMs = 120000
  SocketTimeoutMs = 2500
  ServerStartTimeoutMs = 5000

proc rawRequest(port: int; path: string): string =
  var client = newSocket()
  try:
    client.connect("127.0.0.1", Port(port))
    client.send("GET " & path & " HTTP/1.1\r\nHost: loopback\r\nConnection: close\r\n\r\n")
    var buf = newString(4096)
    let deadline = getMonoTime() + initDuration(milliseconds = SocketTimeoutMs)
    while true:
      let remaining = int(inMilliseconds(deadline - getMonoTime()))
      if remaining <= 0:
        break
      try:
        let n = client.recv(buf, buf.len, timeout = remaining)
        if n <= 0:
          break
        result.add(buf[0 ..< n])
        if result.len > 1_048_576:
          break
      except CatchableError:
        break
  finally:
    client.close()

proc rawGet(port: int; path: string): tuple[code: int; body: string] =
  let raw = rawRequest(port, path)
  let lines = raw.splitLines()
  doAssert lines.len > 0, "empty response for " & path
  let parts = lines[0].split(' ')
  doAssert parts.len >= 2, "malformed status line: " & lines[0]
  let code = parseInt(parts[1])
  let splitAt = raw.find("\r\n\r\n")
  let body = if splitAt >= 0: raw[splitAt + 4 .. ^1] else: ""
  result = (code, body)

proc compileServer(serverBin: string): tuple[output: string; code: int; timedOut: bool] =
  let started = getMonoTime()
  var p: Process
  try:
    p = startProcess("nim", args = @["c", "-o:" & serverBin, "tools/wasm/serve.nim"],
                     options = {poUsePath, poStdErrToStdOut})
  except CatchableError as e:
    return ("failed to start nim: " & e.msg, -1, false)
  try:
    let code = p.waitForExit(CompileTimeoutMs)
    result.output = p.outputStream.readAll()
    result.code = code
    result.timedOut = inMilliseconds(getMonoTime() - started) >= int64(CompileTimeoutMs) and
                       code != 0
  except CatchableError as e:
    result = ("nim compile error: " & e.msg, -1, false)
  finally:
    try:
      p.close()
    except CatchableError:
      discard

proc freeLoopbackPort(): int =
  let sock = newSocket()
  try:
    sock.setSockOpt(OptReuseAddr, true)
    sock.bindAddr(Port(0), "127.0.0.1")
    let (_, port) = sock.getLocalAddr()
    result = int(port)
  finally:
    sock.close()

proc waitForServer(port: int; serverProc: Process): bool =
  let deadline = getMonoTime() + initDuration(milliseconds = ServerStartTimeoutMs)
  while getMonoTime() < deadline:
    var probe = newSocket()
    try:
      probe.connect("127.0.0.1", Port(port))
      return true
    except CatchableError:
      discard
    finally:
      probe.close()
    if serverProc.peekExitCode() != -1:
      return false
    sleep(50)
  result = false

proc makeTempBase(): string =
  let base = getTempDir() / ("ss_serve_test_" & $getCurrentProcessId())
  result = base
  var n = 0
  while dirExists(result):
    inc n
    result = base & "_" & $n

proc main() =
  ensureRepoRoot()
  let tmpBase = makeTempBase()
  let root = tmpBase / "root"
  createDir(root / "sub")
  writeFile(root / "index.html", "idx-body")
  writeFile(root / "LICENSE", "hello-extensionless")
  writeFile(tmpBase / "outside.txt", "outside-secret")
  var symlinkReady = false
  try:
    createSymlink(tmpBase / "outside.txt", root / "link.txt")
    symlinkReady = true
  except CatchableError:
    symlinkReady = false
  defer:
    try:
      if dirExists(tmpBase):
        removeDir(tmpBase)
    except CatchableError as e:
      stderr.writeLine("WARNING: failed to remove " & tmpBase & ": " & e.msg)
  let serverBin = tmpBase / ("ss_serve" & ExeExt)
  let compiled = compileServer(serverBin)
  doAssert not compiled.timedOut, "serve.nim compile timed out after " & $CompileTimeoutMs & " ms"
  doAssert compiled.code == 0, "serve.nim failed to compile:\n" & compiled.output
  let port = freeLoopbackPort()
  doAssert port > 0, "failed to reserve a loopback port"
  let serverProc = startProcess(serverBin, args = @[$port, root],
                                options = {poParentStreams})
  defer:
    try:
      serverProc.terminate()
    except CatchableError:
      discard
    try:
      discard serverProc.waitForExit(5000)
    except CatchableError:
      discard
    try:
      serverProc.close()
    except CatchableError:
      discard
  doAssert waitForServer(port, serverProc), "serve.nim did not start listening"

  let extLess = rawGet(port, "/LICENSE")
  doAssert extLess.code == 200 and extLess.body == "hello-extensionless",
    "extensionless file must serve 200 (regression: mimeFor IndexDefect)"
  let index = rawGet(port, "/")
  doAssert index.code == 200 and index.body == "idx-body"
  if symlinkReady:
    let link = rawGet(port, "/link.txt")
    doAssert link.code == 404, "symlink escape must be blocked"
  else:
    echo "test_serve: symlink escape check skipped (symlinks unavailable on this host)"
  let traversal = rawGet(port, "/../outside.txt")
  doAssert traversal.code == 404, "dotdot traversal must be blocked"
  let missing = rawGet(port, "/missing.bin")
  doAssert missing.code == 404
  let alive = rawGet(port, "/LICENSE")
  doAssert alive.code == 200, "server must survive malformed requests"

  # CI-08 write safeguard: a non-reading client requesting a large body must
  # not pin the single-threaded accept loop past the write deadline.
  writeFile(root / "big.bin", repeat('x', 16_000_000))
  let slow = newSocket()
  try:
    slow.connect("127.0.0.1", Port(port))
    slow.send("GET /big.bin HTTP/1.1\r\nHost: loopback\r\nConnection: close\r\n\r\n")
    sleep(6200)
    let recovered = rawRequest(port, "/index.html")
    doAssert recovered.startsWith("HTTP/1.1 200"),
      "server stayed blocked on a stalled writer past write deadline"
  finally:
    slow.close()
  echo "test_serve.nim passed (loopback serve regression: extensionless/symlink/traversal/write-deadline)."

when isMainModule:
  main()
