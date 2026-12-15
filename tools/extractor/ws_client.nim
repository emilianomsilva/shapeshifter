## Minimal, strict RFC 6455 client-only WebSocket over std/net (loopback only).
## Zero external packages; uses sha1_pure for Sec-WebSocket-Accept validation.

import std/[base64, net, strformat, strutils, sysrand, times, unicode]
import ./sha1_pure

const
  MaxHeaderBytes = 16 * 1024
  MaxPayloadBytes = 64 * 1024 * 1024

type
  WsTimeoutError* = object of IOError

  WsFrame* = object
    fin*: bool
    rsv*: uint8
    masked*: bool
    opcode*: uint8
    payload*: string

  WsClient* = ref object
    sock*: Socket
    timeoutMs*: int
    connected*: bool

func parseWsUrl*(wsUrl: string): tuple[host: string, port: Port, path: string] =
  ## Parses ws://127.0.0.1:<port><path> and enforces loopback-only targets.
  if not wsUrl.startsWith("ws://"):
    raise newException(ValueError, fmt"Only plain ws:// loopback URLs are supported, got: {wsUrl}")
  let rest = wsUrl[5 .. ^1]
  let slashIdx = rest.find('/')
  let hostPort = if slashIdx >= 0: rest[0 ..< slashIdx] else: rest
  let path = if slashIdx >= 0: rest[slashIdx .. ^1] else: "/"
  let colonIdx = hostPort.rfind(':')
  if colonIdx <= 0:
    raise newException(ValueError, fmt"Missing TCP port in WebSocket URL: {wsUrl}")
  let host = hostPort[0 ..< colonIdx]
  if host != "127.0.0.1" and host != "localhost":
    raise newException(ValueError, fmt"Refusing non-loopback WebSocket host: {host}")
  let portNum = parseInt(hostPort[colonIdx + 1 .. ^1])
  if portNum <= 0 or portNum > 65535:
    raise newException(ValueError, fmt"Invalid TCP port in WebSocket URL: {portNum}")
  result = (host: host, port: Port(portNum), path: path)

func encodeWsFrameWithMask*(opcode: uint8; payload: string; masked: bool;
                            maskKey: array[4, uint8]; fin = true): string =
  ## Encodes a single RFC 6455 frame supporting 7-bit, 16-bit, and 64-bit lengths.
  let plen = uint64(payload.len)
  var header = newStringOfCap(14)
  let b0 = (if fin: 0x80'u8 else: 0x00'u8) or (opcode and 0x0F'u8)
  header.add(char(b0))
  let maskBit = if masked: 0x80'u8 else: 0x00'u8

  if plen <= 125'u64:
    header.add(char(maskBit or uint8(plen)))
  elif plen <= 65535'u64:
    header.add(char(maskBit or 126'u8))
    header.add(char((plen shr 8) and 0xFF'u64))
    header.add(char(plen and 0xFF'u64))
  else:
    header.add(char(maskBit or 127'u8))
    for shift in countdown(56, 0, 8):
      header.add(char((plen shr shift) and 0xFF'u64))

  if masked:
    for b in maskKey:
      header.add(char(b))

  result = newStringOfCap(header.len + payload.len)
  result.add(header)
  if masked:
    for i in 0 ..< payload.len:
      let raw = uint8(ord(payload[i])) xor maskKey[i and 3]
      result.add(char(raw))
  else:
    result.add(payload)

proc encodeClientFrame*(opcode: uint8; payload: string; fin = true): string =
  ## Encodes a client->server masked RFC 6455 frame using OS CSPRNG mask bytes.
  let rnd = urandom(4)
  let maskKey = [uint8(rnd[0]), uint8(rnd[1]), uint8(rnd[2]), uint8(rnd[3])]
  result = encodeWsFrameWithMask(opcode, payload, masked = true, maskKey, fin)

proc sendAll*(sock: Socket; data: string) =
  ## Sends the entire buffer over sock, looping on partial writes.
  if data.len == 0:
    return
  var sent = 0
  while sent < data.len:
    let n = sock.send(unsafeAddr data[sent], data.len - sent)
    if n <= 0:
      raise newException(IOError, "WebSocket send failed (connection closed).")
    inc sent, n

proc remainingMs(deadline: float): int =
  let rem = int((deadline - epochTime()) * 1000.0)
  if rem <= 0:
    raise newException(WsTimeoutError, "WebSocket operation timed out.")
  result = rem

proc readHttpHeaders(sock: Socket; timeoutMs: int): string =
  ## Reads byte-by-byte until CRLFCRLF using an absolute deadline.
  let deadline = epochTime() + float(max(1, timeoutMs)) / 1000.0
  var buf = newStringOfCap(512)
  var ch = ""
  while buf.len < MaxHeaderBytes:
    var got = 0
    try:
      got = sock.recv(ch, 1, remainingMs(deadline))
    except TimeoutError:
      raise newException(WsTimeoutError, "WebSocket operation timed out.")
    if got <= 0:
      raise newException(IOError, "Unexpected EOF during WebSocket HTTP upgrade handshake.")
    buf.add(ch[0])
    if buf.endsWith("\r\n\r\n"):
      return buf
  raise newException(IOError, "WebSocket HTTP upgrade response exceeded 16 KB.")

proc readExactBytesDeadline(sock: Socket; nBytes: int; deadline: float): string =
  if nBytes == 0:
    return ""
  var buf = newStringOfCap(nBytes)
  var chunk = ""
  while buf.len < nBytes:
    var got = 0
    try:
      got = sock.recv(chunk, nBytes - buf.len, remainingMs(deadline))
    except TimeoutError:
      raise newException(WsTimeoutError, "WebSocket operation timed out.")
    if got <= 0:
      raise newException(IOError, "Unexpected EOF reading WebSocket frame payload.")
    buf.add(chunk)
  result = buf

proc readRawFrameDeadline(sock: Socket; deadline: float): WsFrame =
  ## Decodes one RFC 6455 frame before an absolute deadline with validation.
  let hdr = readExactBytesDeadline(sock, 2, deadline)
  let b0 = uint8(ord(hdr[0]))
  let b1 = uint8(ord(hdr[1]))
  let fin = (b0 and 0x80'u8) != 0'u8
  let rsv = b0 and 0x70'u8
  if rsv != 0'u8:
    raise newException(IOError, fmt"WebSocket frame has non-zero RSV bits: 0x{rsv:02x}")
  let opcode = b0 and 0x0F'u8
  let masked = (b1 and 0x80'u8) != 0'u8
  let lenCode = uint64(b1 and 0x7F'u8)

  var payloadLen: uint64 = 0'u64
  if lenCode <= 125'u64:
    payloadLen = lenCode
  elif lenCode == 126'u64:
    let ext = readExactBytesDeadline(sock, 2, deadline)
    payloadLen = (uint64(ord(ext[0])) shl 8) or uint64(ord(ext[1]))
  else:
    let ext = readExactBytesDeadline(sock, 8, deadline)
    for i in 0 ..< 8:
      payloadLen = (payloadLen shl 8) or uint64(ord(ext[i]))

  if (opcode and 0x08'u8) != 0'u8 and (not fin or payloadLen > 125'u64):
    raise newException(IOError, "Invalid or oversized WebSocket control frame.")
  if payloadLen > uint64(MaxPayloadBytes):
    raise newException(IOError, fmt"WebSocket frame too large: {payloadLen} bytes.")

  var maskKey: array[4, uint8] = [0'u8, 0'u8, 0'u8, 0'u8]
  if masked:
    let mBytes = readExactBytesDeadline(sock, 4, deadline)
    for i in 0 ..< 4:
      maskKey[i] = uint8(ord(mBytes[i]))

  var payload = readExactBytesDeadline(sock, int(payloadLen), deadline)
  if masked:
    for i in 0 ..< payload.len:
      payload[i] = char(uint8(ord(payload[i])) xor maskKey[i and 3])

  result = WsFrame(fin: fin, rsv: rsv, masked: masked, opcode: opcode, payload: payload)

proc readRawFrame*(sock: Socket; timeoutMs: int): WsFrame =
  ## Decodes one RFC 6455 frame with a relative timeout and structural validation.
  let deadline = epochTime() + float(max(1, timeoutMs)) / 1000.0
  result = readRawFrameDeadline(sock, deadline)

proc close*(ws: WsClient) =
  if ws != nil and ws.connected:
    ws.connected = false
    try:
      ws.sock.close()
    except CatchableError:
      discard

proc wsConnect*(wsUrl: string; timeoutMs = 5000): WsClient =
  ## Opens a loopback WebSocket connection and completes the RFC 6455 handshake.
  let parsed = parseWsUrl(wsUrl)
  let sock = newSocket()
  var ok = false
  defer:
    if not ok:
      try:
        sock.close()
      except CatchableError:
        discard

  sock.connect(parsed.host, parsed.port, timeout = timeoutMs)
  let keyBytes = urandom(16)
  let clientKey = encode(keyBytes)
  let req =
    "GET " & parsed.path & " HTTP/1.1\r\n" &
    "Host: " & parsed.host & ":" & $int(parsed.port) & "\r\n" &
    "Upgrade: websocket\r\n" &
    "Connection: Upgrade\r\n" &
    "Sec-WebSocket-Key: " & clientKey & "\r\n" &
    "Sec-WebSocket-Version: 13\r\n\r\n"
  sendAll(sock, req)

  let rawHeaders = readHttpHeaders(sock, timeoutMs)
  let headerLines = splitLines(rawHeaders)
  if headerLines.len == 0 or " 101 " notin headerLines[0]:
    let statusLine = if headerLines.len > 0: headerLines[0] else: "<empty>"
    raise newException(IOError, fmt"WebSocket upgrade rejected: {statusLine}")

  let expectedAccept = computeWebSocketAccept(clientKey)
  var acceptMatch = false
  for line in headerLines:
    let colon = line.find(':')
    if colon > 0:
      let name = line[0 ..< colon].strip().toLowerAscii()
      if name == "sec-websocket-accept":
        if line[colon + 1 .. ^1].strip() == expectedAccept:
          acceptMatch = true
          break

  if not acceptMatch:
    raise newException(IOError, "Invalid or missing Sec-WebSocket-Accept header from server.")

  ok = true
  result = WsClient(sock: sock, timeoutMs: timeoutMs, connected: true)

proc sendText*(ws: WsClient; text: string) =
  if ws == nil or not ws.connected:
    raise newException(IOError, "Cannot send on closed WebSocket client.")
  sendAll(ws.sock, encodeClientFrame(0x1'u8, text, fin = true))

proc recvTextUntil*(ws: WsClient; deadline: float): string =
  ## Reads a complete UTF-8 text message before an absolute deadline (epochTime),
  ## assembling fragmented frames and automatically replying to server Pings.
  if ws == nil or not ws.connected:
    raise newException(IOError, "Cannot read from closed WebSocket client.")
  var assembled = ""
  var inFragment = false
  var isTextMsg = true
  var frameCount = 0
  while true:
    inc frameCount
    if frameCount > 100_000:
      raise newException(IOError, "WebSocket frame budget exceeded (broken/looping peer).")
    let frame = readRawFrameDeadline(ws.sock, deadline)
    if frame.masked:
      raise newException(IOError, "Server sent masked WebSocket frame (RFC 6455 violation).")
    case frame.opcode
    of 0x9'u8:
      sendAll(ws.sock, encodeClientFrame(0xA'u8, frame.payload, fin = true))
    of 0xA'u8:
      discard
    of 0x8'u8:
      try:
        sendAll(ws.sock, encodeClientFrame(0x8'u8, "", fin = true))
      except CatchableError:
        discard
      ws.close()
      raise newException(IOError, "WebSocket closed by browser.")
    of 0x1'u8, 0x2'u8:
      if inFragment:
        raise newException(IOError, "Unexpected non-continuation data frame during fragmented message.")
      isTextMsg = frame.opcode == 0x1'u8
      assembled = frame.payload
      if assembled.len > 64 * 1024 * 1024:
        raise newException(IOError, "WebSocket message exceeds 64 MiB assembly cap.")
      if frame.fin:
        if isTextMsg and validateUtf8(assembled) != -1:
          raise newException(IOError, "Invalid UTF-8 in WebSocket text frame.")
        return assembled
      inFragment = true
    of 0x0'u8:
      if not inFragment:
        raise newException(IOError, "Unexpected continuation frame without initial frame.")
      assembled.add(frame.payload)
      if assembled.len > 64 * 1024 * 1024:
        raise newException(IOError, "WebSocket message exceeds 64 MiB assembly cap.")
      if frame.fin:
        if isTextMsg and validateUtf8(assembled) != -1:
          raise newException(IOError, "Invalid UTF-8 in WebSocket text frame.")
        return assembled
    else:
      raise newException(IOError, fmt"Unsupported WebSocket opcode: 0x{frame.opcode:02x}")

proc recvText*(ws: WsClient): string =
  ## Reads a complete UTF-8 text message using the client's configured timeout.
  if ws == nil:
    raise newException(IOError, "Cannot read from closed WebSocket client.")
  let deadline = epochTime() + float(max(1, ws.timeoutMs)) / 1000.0
  result = ws.recvTextUntil(deadline)
