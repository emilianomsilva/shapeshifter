## Headless unit tests for Pure-Nim SHA-1 and RFC 6455 WebSocket client.
## Covers RFC 6455 accept vector, loopback guard, 0B/125B/126B/1KB/70KB payloads,
## fragmented continuation frames, Ping->Pong auto-reply, and Close handling.

import std/[net, os, strutils, times]
import extractor/[sha1_pure, ws_client]

type
  LoopbackServerArgs = object
    serverSock: Socket
    port: Port

proc sendServerFrame(client: Socket; opcode: uint8; payload: string; fin = true) =
  let zeroMask = [0'u8, 0'u8, 0'u8, 0'u8]
  client.send(encodeWsFrameWithMask(opcode, payload, masked = false, zeroMask, fin))

proc readHttpUpgradeKey(client: Socket): string =
  var req = ""
  var ch = ""
  while not req.endsWith("\r\n\r\n"):
    let n = client.recv(ch, 1, 5000)
    doAssert n == 1
    req.add(ch[0])
  for line in splitLines(req):
    let idx = line.find(':')
    if idx > 0 and line[0 ..< idx].strip().toLowerAscii() == "sec-websocket-key":
      return line[idx + 1 .. ^1].strip()
  doAssert false, "Missing Sec-WebSocket-Key in client upgrade"

proc serverWorker(args: LoopbackServerArgs) {.thread.} =
  var client: Socket = nil
  new(client)
  args.serverSock.accept(client)
  defer:
    try:
      client.close()
    except CatchableError:
      discard
    try:
      args.serverSock.close()
    except CatchableError:
      discard

  let clientKey = readHttpUpgradeKey(client)
  let acceptVal = computeWebSocketAccept(clientKey)
  let resp =
    "HTTP/1.1 101 Switching Protocols\r\n" &
    "Upgrade: websocket\r\n" &
    "Connection: Upgrade\r\n" &
    "Sec-WebSocket-Accept: " & acceptVal & "\r\n\r\n"
  client.send(resp)

  # 1. Echo small, 125B, 126B, 1KB, and 70KB (>64KB) masked frames
  for expectedLen in [0, 125, 126, 1024, 70000]:
    let f = readRawFrame(client, 5000)
    doAssert f.fin
    doAssert f.opcode == 0x1'u8
    doAssert f.payload.len == expectedLen
    sendServerFrame(client, 0x1'u8, f.payload, fin = true)

  # 2. Send a server Ping interleaved before a fragmented message (3 parts)
  sendServerFrame(client, 0x9'u8, "ping-ação", fin = true)
  let pong = readRawFrame(client, 5000)
  doAssert pong.fin
  doAssert pong.opcode == 0xA'u8
  doAssert pong.payload == "ping-ação"

  sendServerFrame(client, 0x1'u8, "part1-", fin = false)
  sendServerFrame(client, 0x0'u8, "ação-", fin = false)
  sendServerFrame(client, 0x0'u8, "part3", fin = true)

  # 3. Send Close frame and read client Close echo
  sendServerFrame(client, 0x8'u8, "", fin = true)
  discard readRawFrame(client, 5000)

proc hexDigest(data: string): string =
  let d = sha1Digest(data)
  result = newStringOfCap(40)
  for b in d:
    result.add(toHex(int(b), 2).toLowerAscii())

proc testSha1AndUrlGuards() =
  # FIPS 180-4 SHA-1 standard test vectors
  doAssert hexDigest("") == "da39a3ee5e6b4b0d3255bfef95601890afd80709"
  doAssert hexDigest("abc") == "a9993e364706816aba3e25717850c26c9cd0d89d"
  doAssert hexDigest("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") ==
    "84983e441c3bd26ebaae4aa1f95129e5e54670f1"
  doAssert hexDigest(repeat('a', 1_000_000)) == "34aa973cd4c4daa4f61eeb2bdbad27316534016f"

  doAssert computeWebSocketAccept("dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
  var rejected = false
  try:
    discard parseWsUrl("ws://example.com:9222/devtools/page/1")
  except ValueError:
    rejected = true
  doAssert rejected, "Non-loopback WebSocket URL must be rejected"

  var schemeRejected = false
  try:
    discard parseWsUrl("wss://127.0.0.1:9222/devtools/page/1")
  except ValueError:
    schemeRejected = true
  doAssert schemeRejected, "Non-ws:// URL must be rejected"

proc testLoopbackRoundTrip() =
  let srv = newSocket()
  srv.setSockOpt(OptReuseAddr, true)
  srv.bindAddr(Port(0), "127.0.0.1")
  srv.listen()
  let (_, boundPort) = srv.getLocalAddr()

  var thr: Thread[LoopbackServerArgs]
  createThread(thr, serverWorker, LoopbackServerArgs(serverSock: srv, port: boundPort))

  let url = "ws://127.0.0.1:" & $int(boundPort) & "/devtools/page/test"
  let ws = wsConnect(url, timeoutMs = 5000)
  defer:
    ws.close()

  for payload in ["", repeat("a", 125), repeat("b", 126),
                  repeat("ç", 512), repeat("x", 70000)]:
    ws.sendText(payload)
    let echoed = ws.recvText()
    doAssert echoed == payload, "Mismatch on payload len " & $payload.len

  let fragMsg = ws.recvText()
  doAssert fragMsg == "part1-ação-part3"

  var closedRaised = false
  try:
    discard ws.recvText()
  except IOError:
    closedRaised = true
  doAssert closedRaised, "Expected IOError on WebSocket Close frame"

  joinThread(thr)

proc testFrameValidationGuards() =
  # 1. RSV != 0 rejected by readRawFrame
  let srv1 = newSocket()
  srv1.setSockOpt(OptReuseAddr, true)
  srv1.bindAddr(Port(0), "127.0.0.1")
  srv1.listen()
  let (_, p1) = srv1.getLocalAddr()
  var cli1 = newSocket()
  cli1.connect("127.0.0.1", p1)
  var acc1: Socket = nil
  new(acc1)
  srv1.accept(acc1)
  defer:
    cli1.close(); acc1.close(); srv1.close()

  # RSV1 bit set (0xC1)
  acc1.send("\xC1\x02hi")
  var rsvErr = false
  try:
    discard readRawFrame(cli1, 2000)
  except IOError:
    rsvErr = true
  doAssert rsvErr, "RSV != 0 frame must be rejected"

  # 2. Oversized control frame (>125 bytes) rejected
  acc1.send("\x89\x7E\x00\x7E" & repeat('p', 126))
  var ctrlErr = false
  try:
    discard readRawFrame(cli1, 2000)
  except IOError:
    ctrlErr = true
  doAssert ctrlErr, "Oversized control frame must be rejected"

  # 3. Masked server frame rejected by WsClient.recvText
  let wsFake = WsClient(sock: cli1, timeoutMs: 2000, connected: true)
  acc1.send(encodeWsFrameWithMask(0x1'u8, "masked", masked = true, [1'u8, 2'u8, 3'u8, 4'u8]))
  var maskErr = false
  try:
    discard wsFake.recvText()
  except IOError:
    maskErr = true
  doAssert maskErr, "Masked server frame must be rejected"

  # 4. Invalid UTF-8 in text frame rejected by WsClient.recvText
  acc1.send(encodeWsFrameWithMask(0x1'u8, "\xFF\xFE\xFD", masked = false, [0'u8, 0'u8, 0'u8, 0'u8]))
  var utf8Err = false
  try:
    discard wsFake.recvText()
  except IOError:
    utf8Err = true
  doAssert utf8Err, "Invalid UTF-8 text frame must be rejected"

type
  StalledServerArgs = object
    serverSock: Socket

proc stalledServerWorker(args: StalledServerArgs) {.thread.} =
  var client: Socket = nil
  new(client)
  args.serverSock.accept(client)
  defer:
    try:
      client.close()
    except CatchableError:
      discard
    try:
      args.serverSock.close()
    except CatchableError:
      discard
  let clientKey = readHttpUpgradeKey(client)
  let acceptVal = computeWebSocketAccept(clientKey)
  client.send(
    "HTTP/1.1 101 Switching Protocols\r\n" &
    "Upgrade: websocket\r\n" &
    "Connection: Upgrade\r\n" &
    "Sec-WebSocket-Accept: " & acceptVal & "\r\n\r\n"
  )
  sendServerFrame(client, 0x1'u8, "part1-", fin = false)
  sleep(350)

proc testRecvTextUntilDeadline() =
  let srv = newSocket()
  srv.setSockOpt(OptReuseAddr, true)
  srv.bindAddr(Port(0), "127.0.0.1")
  srv.listen()
  let (_, boundPort) = srv.getLocalAddr()
  var thr: Thread[StalledServerArgs]
  createThread(thr, stalledServerWorker, StalledServerArgs(serverSock: srv))
  let url = "ws://127.0.0.1:" & $int(boundPort) & "/devtools/page/test"
  let ws = wsConnect(url, timeoutMs = 2000)
  defer:
    ws.close()
  let t0 = epochTime()
  var timedOut = false
  try:
    discard ws.recvTextUntil(epochTime() + 0.15)
  except WsTimeoutError:
    timedOut = true
  let elapsed = epochTime() - t0
  doAssert timedOut, "Expected WsTimeoutError before fragmented message completes"
  doAssert elapsed >= 0.08 and elapsed < 1.0, "Deadline not honored: " & $elapsed
  joinThread(thr)

proc runWsClientTests*() =
  testSha1AndUrlGuards()
  testLoopbackRoundTrip()
  testFrameValidationGuards()
  testRecvTextUntilDeadline()
  echo "test_ws_client.nim passed (RFC 6455 0B..70KB, fragmentation, Ping/Pong, Close, deadline)."

when isMainModule:
  runWsClientTests()
