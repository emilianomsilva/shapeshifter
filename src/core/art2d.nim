## Pure 2D Pixel Art PNG Generator, Cubic Bezier Vector Paths & Cel-Shaded Anime Sprites.
## Layer 2 (core): imports contracts/* and std/[base64, math] ONLY; zero OS/GPU/FFI imports.

import std/[base64, math]
import contracts/[geometry, nodes, scene_types]

proc putBe32(buf: var string; v: uint32) {.inline.} =
  buf.add(char((v shr 24) and 0xFF'u32))
  buf.add(char((v shr 16) and 0xFF'u32))
  buf.add(char((v shr 8) and 0xFF'u32))
  buf.add(char(v and 0xFF'u32))

proc crc32Bytes(data: openArray[char]): uint32 =
  var crc = 0xFFFFFFFF'u32
  for ch in data:
    crc = crc xor uint32(uint8(ch))
    for _ in 0 .. 7:
      crc = if (crc and 1'u32) != 0'u32: (crc shr 1) xor 0xEDB88320'u32 else: crc shr 1
  not crc

proc appendPngChunk(png: var string; tag: string; payload: string) =
  png.putBe32(uint32(payload.len))
  let crcStart = png.len
  png.add(tag); png.add(payload)
  png.putBe32(crc32Bytes(png.toOpenArray(crcStart, png.len - 1)))

proc encodeRgbaToPngBase64*(rgba: openArray[uint8]; w, h: int32): string =
  ## Pure-Nim uncompressed zlib-stored RGBA8 PNG encoder -> Base64 string (usable on GPU & CPU).
  if w <= 0'i32 or h <= 0'i32 or rgba.len < int(w) * int(h) * 4: return ""
  var png = "\x89PNG\r\n\x1A\n"
  var ihdr = ""
  ihdr.putBe32(uint32(w)); ihdr.putBe32(uint32(h))
  ihdr.add("\x08\x06\x00\x00\x00") # 8-bit RGBA, non-interlaced
  png.appendPngChunk("IHDR", ihdr)

  let rowBytes = int(w) * 4 + 1
  var raw = newStringOfCap(rowBytes * int(h))
  var a1 = 1'u32; var a2 = 0'u32
  for y in 0 ..< int(h):
    raw.add('\x00') # PNG filter type 0 (None)
    a1 = (a1 + 0'u32) mod 65521'u32; a2 = (a2 + a1) mod 65521'u32
    let rowOff = y * int(w) * 4
    for x in 0 ..< int(w) * 4:
      let b = rgba[rowOff + x]
      raw.add(char(b))
      a1 = (a1 + uint32(b)) mod 65521'u32; a2 = (a2 + a1) mod 65521'u32

  var zdat = "\x78\x01" # zlib CMF/FLG (deflate stored, no compression)
  var pos = 0
  while pos < raw.len:
    let blkLen = min(65535, raw.len - pos)
    let isLast = (pos + blkLen >= raw.len)
    zdat.add(if isLast: '\x01' else: '\x00')
    zdat.add(char(blkLen and 0xFF)); zdat.add(char((blkLen shr 8) and 0xFF))
    let nlen = 0xFFFF xor blkLen
    zdat.add(char(nlen and 0xFF)); zdat.add(char((nlen shr 8) and 0xFF))
    zdat.add(raw[pos ..< pos + blkLen])
    pos += blkLen
  zdat.putBe32((a2 shl 16) or a1)
  png.appendPngChunk("IDAT", zdat)
  png.appendPngChunk("IEND", "")
  encode(png)

proc buildPixelArtAsset*(id: string; rows: openArray[string]; palette: openArray[(char, Color)];
                         pixelScale = 4'i32): ImageAsset =
  ## Renders an ASCII pixel grid upscaled crisply by integer pixelScale into an RGBA PNG ImageAsset.
  if rows.len == 0: return ImageAsset(id: id, mimeType: "image/png")
  let gw = int32(rows[0].len); let gh = int32(rows.len)
  let sc = max(1'i32, pixelScale)
  let ow = gw * sc; let oh = gh * sc
  var rgba = newSeq[uint8](int(ow * oh) * 4)
  for gy in 0 ..< int(gh):
    let r = rows[gy]
    for gx in 0 ..< min(int(gw), r.len):
      let ch = r[gx]
      var col = Color(a: 0'u8)
      for p in palette:
        if p[0] == ch: col = p[1]; break
      if col.a == 0'u8: continue
      for dy in 0 ..< int(sc):
        for dx in 0 ..< int(sc):
          let off = ((gy * int(sc) + dy) * int(ow) + (gx * int(sc) + dx)) * 4
          rgba[off + 0] = col.r; rgba[off + 1] = col.g; rgba[off + 2] = col.b; rgba[off + 3] = col.a
  ImageAsset(id: id, mimeType: "image/png", dataBase64: encodeRgbaToPngBase64(rgba, ow, oh))

proc generateBuiltInPixelAndAnimeAssets*(scale = 4'i32): seq[ImageAsset] =
  ## Builds pixel-art hero animation frames (frame 0 & 1) + cel-shaded anime crest PNG assets.
  let pal = [
    ('.', Color(a: 0'u8)),
    ('K', Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)),
    ('W', Color(r: 248'u8, g: 250'u8, b: 252'u8, a: 255'u8)),
    ('S', Color(r: 254'u8, g: 215'u8, b: 170'u8, a: 255'u8)),
    ('E', Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8)),
    ('C', Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8)),
    ('G', Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8)),
    ('R', Color(r: 239'u8, g: 68'u8, b: 68'u8, a: 255'u8))
  ]
  const KnightF0 = [
    "....KKKKKK......",
    "...KCCCCCCK.....",
    "..KCWWWWCCCK....",
    "..KCSSSSSSCK....",
    "..KCSKSSKSCK....",
    "..KCSSRRSSCK.KK.",
    "...KCCCCCCK..KWW",
    "..KKEEEEEEKK.KEK",
    ".KEEEEEEEEEEKGG.",
    ".KESSSSSSSSEK.K.",
    ".K.KEEEEEEEK....",
    "...KEEK.KEEK....",
    "...KGGK.KGGK....",
    "..KKKK..KKKK....",
    "................",
    "................"
  ]
  const KnightF1 = [
    "....KKKKKK...GG.",
    "...KCCCCCCK.GWWG",
    "..KCWWWWCCCK.KK.",
    "..KCSSSSSSCK.KWW",
    "..KCSKSSKSCK.KEK",
    "..KCSSRRSSCK.KGG",
    "...KCCCCCCK..KK.",
    "..KKEEEEEEKK....",
    ".KEEEEEEEEEEK...",
    ".KESSSSSSSSEK...",
    "...KEEEEEEEK....",
    "...KEEK.KEEK....",
    "...KGGK.KGGK....",
    "..KKKK..KKKK....",
    "................",
    "................"
  ]
  result.add(buildPixelArtAsset("pixel_knight_0", KnightF0, pal, scale))
  result.add(buildPixelArtAsset("pixel_knight_1", KnightF1, pal, scale))

proc sampleCubicBezier2D*(x0, y0, cx1, cy1, cx2, cy2, x3, y3: float32; steps = 16'i32): seq[float32] =
  let n = max(4'i32, steps)
  result = newSeqOfCap[float32](int(n + 1) * 2)
  for i in 0 .. n:
    let t = float32(i) / float32(n)
    let u = 1.0'f32 - t
    let b0 = u * u * u; let b1 = 3.0'f32 * u * u * t
    let b2 = 3.0'f32 * u * t * t; let b3 = t * t * t
    result.add(b0 * x0 + b1 * cx1 + b2 * cx2 + b3 * x3)
    result.add(b0 * y0 + b1 * cy1 + b2 * cy2 + b3 * y3)

proc buildVectorCompassSprites*(ox = 0.0'f32; oy = 0.0'f32): Sprite2DNode =
  ## Builds a multi-layered vector radial HUD star & swept Bezier ribbon sprite container.
  var starPts: seq[float32] = @[]
  for i in 0 ..< 16:
    let a = float32(i) * (PI.float32 / 8.0'f32)
    let rad = if (i mod 2) == 0: 44.0'f32 else: 19.0'f32
    starPts.add(cos(a) * rad); starPts.add(sin(a) * rad)
  let wingCurve = sampleCubicBezier2D(-52.0'f32, 18.0'f32, -26.0'f32, -32.0'f32, 26.0'f32, -32.0'f32, 52.0'f32, 18.0'f32, 18'i32)
  Sprite2DNode(
    id: "vectorCompass", kind: s2Container, visible: true, x: ox, y: oy, scaleX: 1.0'f32, scaleY: 1.0'f32, alpha: 1.0'f32,
    children: @[
      Sprite2DNode(id: "vecOuterRing", kind: s2Circle, visible: true, x: 0, y: 0, scaleX: 1, scaleY: 1,
                   anchorX: 0.5'f32, anchorY: 0.5'f32, width: 98.0'f32, height: 98.0'f32, alpha: 0.9'f32,
                   color: Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 160'u8),
                   strokeColor: Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 230'u8), strokeWidth: 2.0'f32, zIndex: 1'i32),
      Sprite2DNode(id: "vecStar", kind: s2Polygon, visible: true, scaleX: 1, scaleY: 1, alpha: 0.95'f32,
                   color: Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 205'u8),
                   strokeColor: Color(r: 236'u8, g: 253'u8, b: 245'u8, a: 255'u8), strokeWidth: 1.6'f32,
                   points: starPts, zIndex: 2'i32),
      Sprite2DNode(id: "vecWingArc", kind: s2LineStrip, visible: true, scaleX: 1, scaleY: 1, alpha: 1.0'f32,
                   strokeColor: Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8), strokeWidth: 3.0'f32,
                   points: wingCurve, zIndex: 3'i32)
    ]
  )

proc buildAnimeCharacterSprites*(ox = 0.0'f32; oy = 0.0'f32; sc = 1.0'f32): Sprite2DNode =
  ## Builds a cel-shaded layered anime character with animated hair/scarf locks, cel highlights, and blinkable eyes.
  let outline = Color(r: 19'u8, g: 24'u8, b: 42'u8, a: 255'u8)
  let hairBase = Color(r: 56'u8, g: 189'u8, b: 248'u8, a: 255'u8)
  let hairShade = Color(r: 14'u8, g: 116'u8, b: 144'u8, a: 255'u8)
  let skin = Color(r: 255'u8, g: 228'u8, b: 204'u8, a: 255'u8)
  let iris = Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8)
  let scarf = Color(r: 244'u8, g: 63'u8, b: 94'u8, a: 255'u8)

  let eyeOpenL = Sprite2DNode(
    id: "animeEyeL", kind: s2Container, visible: true, x: -13.0'f32, y: 2.0'f32, scaleX: 1, scaleY: 1, alpha: 1, zIndex: 5'i32,
    children: @[
      Sprite2DNode(id: "eyeIrisL", kind: s2Circle, visible: true, scaleX: 1, scaleY: 1, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 11.0'f32, height: 14.0'f32, alpha: 1, color: iris, strokeColor: outline, strokeWidth: 1.6'f32, zIndex: 1'i32),
      Sprite2DNode(id: "eyeGlintL", kind: s2Circle, visible: true, x: -2.0'f32, y: -3.0'f32, scaleX: 1, scaleY: 1,
                   anchorX: 0.5'f32, anchorY: 0.5'f32, width: 4.5'f32, height: 4.5'f32, alpha: 1,
                   color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), zIndex: 2'i32)
    ]
  )
  let eyeOpenR = Sprite2DNode(
    id: "animeEyeR", kind: s2Container, visible: true, x: 13.0'f32, y: 2.0'f32, scaleX: 1, scaleY: 1, alpha: 1, zIndex: 5'i32,
    children: @[
      Sprite2DNode(id: "eyeIrisR", kind: s2Circle, visible: true, scaleX: 1, scaleY: 1, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 11.0'f32, height: 14.0'f32, alpha: 1, color: iris, strokeColor: outline, strokeWidth: 1.6'f32, zIndex: 1'i32),
      Sprite2DNode(id: "eyeGlintR", kind: s2Circle, visible: true, x: -2.0'f32, y: -3.0'f32, scaleX: 1, scaleY: 1,
                   anchorX: 0.5'f32, anchorY: 0.5'f32, width: 4.5'f32, height: 4.5'f32, alpha: 1,
                   color: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8), zIndex: 2'i32)
    ]
  )
  Sprite2DNode(
    id: "animeHero", kind: s2Container, visible: true, x: ox, y: oy, scaleX: sc, scaleY: sc, alpha: 1.0'f32, zIndex: 4'i32,
    children: @[
      Sprite2DNode(id: "animeAura", kind: s2Circle, visible: true, scaleX: 1, scaleY: 1, anchorX: 0.5'f32, anchorY: 0.5'f32,
                   width: 110.0'f32, height: 110.0'f32, alpha: 0.25'f32, color: hairBase, zIndex: 0'i32),
      Sprite2DNode(id: "animeHairBack", kind: s2Polygon, visible: true, scaleX: 1, scaleY: 1, alpha: 1, color: hairShade,
                   strokeColor: outline, strokeWidth: 2.0'f32, zIndex: 1'i32,
                   points: @[-36.0'f32, -26.0'f32, 0.0'f32, -48.0'f32, 36.0'f32, -26.0'f32, 44.0'f32, 34.0'f32,
                             20.0'f32, 44.0'f32, -20.0'f32, 44.0'f32, -44.0'f32, 34.0'f32]),
      Sprite2DNode(id: "animeScarf", kind: s2Polygon, visible: true, y: 30.0'f32, scaleX: 1, scaleY: 1, alpha: 1, color: scarf,
                   strokeColor: outline, strokeWidth: 1.8'f32, zIndex: 2'i32,
                   points: @[-28.0'f32, -6.0'f32, 28.0'f32, -6.0'f32, 48.0'f32, 22.0'f32, 16.0'f32, 18.0'f32, -16.0'f32, 20.0'f32]),
      Sprite2DNode(id: "animeFace", kind: s2Polygon, visible: true, scaleX: 1, scaleY: 1, alpha: 1, color: skin,
                   strokeColor: outline, strokeWidth: 2.0'f32, zIndex: 3'i32,
                   points: @[-25.0'f32, -22.0'f32, 25.0'f32, -22.0'f32, 22.0'f32, 10.0'f32, 0.0'f32, 26.0'f32, -22.0'f32, 10.0'f32]),
      Sprite2DNode(id: "animeBlushL", kind: s2Circle, visible: true, x: -15.0'f32, y: 12.0'f32, scaleX: 1, scaleY: 1,
                   anchorX: 0.5'f32, anchorY: 0.5'f32, width: 9.0'f32, height: 5.0'f32, alpha: 0.55'f32, color: scarf, zIndex: 4'i32),
      Sprite2DNode(id: "animeBlushR", kind: s2Circle, visible: true, x: 15.0'f32, y: 12.0'f32, scaleX: 1, scaleY: 1,
                   anchorX: 0.5'f32, anchorY: 0.5'f32, width: 9.0'f32, height: 5.0'f32, alpha: 0.55'f32, color: scarf, zIndex: 4'i32),
      eyeOpenL, eyeOpenR,
      Sprite2DNode(id: "animeSmile", kind: s2LineStrip, visible: true, scaleX: 1, scaleY: 1, alpha: 1,
                   strokeColor: outline, strokeWidth: 1.8'f32, zIndex: 5'i32,
                   points: @[-5.0'f32, 15.0'f32, 0.0'f32, 18.0'f32, 5.0'f32, 15.0'f32]),
      Sprite2DNode(id: "animeHairBangs", kind: s2Polygon, visible: true, scaleX: 1, scaleY: 1, alpha: 1, color: hairBase,
                   strokeColor: outline, strokeWidth: 2.0'f32, zIndex: 6'i32,
                   points: @[-32.0'f32, -16.0'f32, -18.0'f32, -40.0'f32, 0.0'f32, -44.0'f32, 20.0'f32, -38.0'f32,
                             32.0'f32, -14.0'f32, 16.0'f32, -4.0'f32, 6.0'f32, -18.0'f32, 0.0'f32, -2.0'f32, -10.0'f32, -18.0'f32, -20.0'f32, -4.0'f32])
    ]
  )

proc stepAnimeScene2D*(root: var Sprite2DNode; elapsedSec: float32) =
  ## Animates pixel sprite frame swap, vector compass spin, anime scarf flutter, aura pulse, and eye blinks.
  let blinkPhase = elapsedSec - floor(elapsedSec / 3.0'f32) * 3.0'f32
  let eyeScaleY = if blinkPhase > 2.82'f32: 0.14'f32 else: 1.0'f32
  let frameIdx = int(floor(elapsedSec * 3.0'f32)) mod 2
  if root.id == "pixelHeroSprite" and root.kind == s2Image:
    root.imageId = if frameIdx == 0: "pixel_knight_0" else: "pixel_knight_1"
  elif root.id == "vecStar":
    root.rotationRad = elapsedSec * 0.8'f32
  elif root.id == "animeHero":
    root.rotationRad = sin(elapsedSec * 1.4'f32) * 0.04'f32
  elif root.id == "animeScarf":
    root.rotationRad = sin(elapsedSec * 3.8'f32) * 0.14'f32
  elif root.id == "animeAura":
    let s = 0.94'f32 + 0.12'f32 * sin(elapsedSec * 2.5'f32)
    root.scaleX = s; root.scaleY = s
  elif root.id == "animeEyeL" or root.id == "animeEyeR":
    root.scaleY = eyeScaleY
  for i in 0 .. root.children.high:
    stepAnimeScene2D(root.children[i], elapsedSec)
