## Animated GIF decoder: LZW, interlacing, transparency and disposal
## compositing. Each frame is exposed as raw RGBA plus a PNG `ImageAsset`
## (reusing core/art2d's encoder), so no contract changes are needed.
## Layer 2 (core): imports contracts/* and sibling core modules ONLY.

import std/strutils
import contracts/nodes
import ./art2d

type
  GifFrame* = object
    asset*: ImageAsset     ## PNG-encoded composited frame
    rgba*: seq[uint8]      ## composited RGBA pixels (w*h*4)
    width*, height*: int32
    delayMs*: int32
    disposal*: int32

  GifReader = object
    data: string
    pos: int

proc u8(g: var GifReader): int =
  if g.pos >= g.data.len: raise newException(ValueError, "truncated GIF")
  result = int(g.data[g.pos].uint8)
  inc g.pos

proc u16(g: var GifReader): int =
  let lo = g.u8()
  let hi = g.u8()
  lo or (hi shl 8)

proc readSubBlocks(g: var GifReader): string =
  while true:
    let n = g.u8()
    if n == 0: break
    if g.pos + n > g.data.len: raise newException(ValueError, "truncated GIF sub-block")
    result.add(g.data[g.pos ..< g.pos + n])
    g.pos += n

proc readColorTable(g: var GifReader; n: int): seq[uint32] =
  ## GIF color tables are RGB triplets; stored as 0xBBGGRR.
  for _ in 0 ..< n:
    let r = uint32(g.u8())
    let gr = uint32(g.u8())
    let b = uint32(g.u8())
    result.add(r or (gr shl 8) or (b shl 16))

proc lzwDecode(minCodeSize: int; data: string; expected: int): seq[uint8] =
  ## GIF-flavoured LZW (clear/end codes, dynamic code width up to 12 bits).
  let clearCode = 1 shl minCodeSize
  let endCode = clearCode + 1
  var codeSize = minCodeSize + 1
  var nextCode = endCode + 1
  var prefix = newSeq[int32](4096)
  var suffix = newSeq[uint8](4096)
  var firstCh = newSeq[uint8](4096)
  for i in 0 ..< clearCode:
    prefix[i] = -1
    suffix[i] = uint8(i)
    firstCh[i] = uint8(i)
  var bitPos = 0
  var prev = -1
  var stack: seq[uint8] = @[]
  while result.len < expected:
    var code = 0
    for b in 0 ..< codeSize:
      let byteIdx = bitPos shr 3
      if byteIdx >= data.len: return
      code = code or (((int(data[byteIdx].uint8) shr (bitPos and 7)) and 1) shl b)
      inc bitPos
    if code == endCode: break
    if code == clearCode:
      codeSize = minCodeSize + 1
      nextCode = endCode + 1
      prev = -1
      continue
    if code > nextCode or (code >= nextCode and prev < 0):
      raise newException(ValueError, "invalid GIF LZW code")
    stack.setLen(0)
    var cur = code
    if prev < 0:
      stack.add(suffix[cur])
    else:
      if cur >= nextCode:
        stack.add(firstCh[prev]) ## KwKwK case
        cur = prev
      var guard = 0
      while cur >= 0 and guard < 4096:
        stack.add(suffix[cur])
        cur = prefix[cur]
        inc guard
    for i in countdown(stack.high, 0):
      if result.len < expected: result.add(stack[i])
    if prev >= 0 and nextCode < 4096:
      prefix[nextCode] = int32(prev)
      suffix[nextCode] = stack[^1]
      firstCh[nextCode] = firstCh[prev]
      inc nextCode
      if nextCode == (1 shl codeSize) and codeSize < 12: inc codeSize
    prev = code

proc copyCanvas(dest: var seq[uint8]; src: seq[uint8]) =
  ## Explicit deep copy: seq assignment in Nim shares the buffer.
  dest = newSeq[uint8](src.len)
  if src.len > 0: copyMem(addr dest[0], unsafeAddr src[0], src.len)

proc decodeGifFrames*(data: string; idPrefix = "gif"): seq[GifFrame] =
  ## Decodes every frame of an animated GIF. Raises ValueError on malformed data.
  if data.len < 13: raise newException(ValueError, "not a GIF")
  if data[0 .. 5] != "GIF87a" and data[0 .. 5] != "GIF89a":
    raise newException(ValueError, "not a GIF")
  var g = GifReader(data: data, pos: 6)
  let sw = max(1, g.u16())
  let sh = max(1, g.u16())
  let packed = g.u8()
  discard g.u8() ## background color index
  discard g.u8() ## pixel aspect ratio
  let gct = if (packed and 0x80) != 0: g.readColorTable(1 shl ((packed and 7) + 1)) else: @[]
  var canvas = newSeq[uint8](sw * sh * 4)
  var prevCanvas: seq[uint8] = @[]
  var gceDelay = 0
  var gceDisposal = 0
  var gceTransparent = -1
  var frameIdx = 0
  while g.pos < data.len:
    let btype = g.u8()
    if btype == 0x21: ## extension
      let label = g.u8()
      if label == 0xF9: ## graphic control
        let size = g.u8()
        if size >= 4:
          let p = g.u8()
          gceDisposal = (p shr 2) and 7
          let hasTransparent = (p and 1) != 0
          gceDelay = g.u16() * 10
          let tIdx = g.u8()
          gceTransparent = if hasTransparent: tIdx else: -1
          if size > 4:
            for _ in 4 ..< size: discard g.u8()
        discard g.readSubBlocks()
      else:
        discard g.readSubBlocks()
    elif btype == 0x2C: ## image descriptor
      let left = g.u16()
      let top = g.u16()
      let fw = g.u16()
      let fh = g.u16()
      let ip = g.u8()
      let hasLct = (ip and 0x80) != 0
      let interlaced = (ip and 0x40) != 0
      let ct = if hasLct: g.readColorTable(1 shl ((ip and 7) + 1)) else: gct
      let minCode = g.u8()
      let lzw = g.readSubBlocks()
      let pixels = lzwDecode(minCode, lzw, fw * fh)
      if gceDisposal == 3: copyCanvas(prevCanvas, canvas)
      var rowOrder = newSeq[int](fh)
      if interlaced:
        var r = 0
        for (start, step) in [(0, 8), (4, 8), (2, 4), (1, 2)]:
          var y = start
          while y < fh:
            rowOrder[r] = y
            inc r
            y += step
      else:
        for y in 0 ..< fh: rowOrder[y] = y
      for py in 0 ..< fh:
        let cy = top + rowOrder[py]
        for px in 0 ..< fw:
          let si = py * fw + px
          if si >= pixels.len: break
          let ci = int(pixels[si])
          if ci == gceTransparent: continue
          let cx = left + px
          if cx < 0 or cx >= sw or cy < 0 or cy >= sh: continue
          let col = if ci < ct.len: ct[ci] else: 0'u32
          let off = (cy * sw + cx) * 4
          canvas[off] = uint8(col and 0xFF)
          canvas[off + 1] = uint8((col shr 8) and 0xFF)
          canvas[off + 2] = uint8((col shr 16) and 0xFF)
          canvas[off + 3] = 255'u8
      result.add(GifFrame(
        asset: ImageAsset(id: idPrefix & $frameIdx, mimeType: "image/png",
                          dataBase64: encodeRgbaToPngBase64(canvas, int32(sw), int32(sh)),
                          width: int32(sw), height: int32(sh)),
        rgba: canvas,
        width: int32(sw), height: int32(sh),
        delayMs: int32(gceDelay), disposal: int32(gceDisposal)))
      inc frameIdx
      if gceDisposal == 2: ## restore to background (transparent)
        for y in top ..< min(sh, top + fh):
          for x in left ..< min(sw, left + fw):
            let off = (y * sw + x) * 4
            canvas[off] = 0; canvas[off + 1] = 0; canvas[off + 2] = 0; canvas[off + 3] = 0
      elif gceDisposal == 3 and prevCanvas.len == canvas.len:
        copyCanvas(canvas, prevCanvas)
      gceDelay = 0; gceDisposal = 0; gceTransparent = -1
    elif btype == 0x3B: ## trailer
      break
    else:
      raise newException(ValueError, "bad GIF block 0x" & toHex(btype, 2))
