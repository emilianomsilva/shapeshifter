## Optional swappable HarfBuzz + FreeType text shaper & fallback font backend.
## Layer 3 (backends): runtime dynlib bindings (no -dev C headers required); zero src/core/ imports.

import std/[math, os, tables, unicode]
import contracts/i18n_types

when defined(windows):
  const
    FtLibName = "freetype.dll"
    HbLibName = "harfbuzz.dll"
elif defined(macosx):
  const
    FtLibName = "libfreetype.6.dylib"
    HbLibName = "libharfbuzz.0.dylib"
else:
  const
    FtLibName = "libfreetype.so.6"
    HbLibName = "libharfbuzz.so.0"

const
  HbDirectionLtr* = 4.cint
  HbDirectionRtl* = 5.cint
  ## glyph rasterization relies on LP64 Linux x86_64 FreeType struct offsets
  HbGlyphRasterSupported* = defined(linux) and defined(amd64)
when HbGlyphRasterSupported:
  const
    FtLoadDefault = 0'i32
    FtRenderModeNormal = 0.cint
    # Verified LP64 offsets on Linux x86_64 FreeType 2.13 headers:
    FtFaceGlyphOff = 152
    FtSlotBmpOff = 152
    FtSlotBmpLeftOff = 192
    FtSlotBmpTopOff = 196

when HbGlyphRasterSupported:
  type
    FtBitmap {.bycopy.} = object
      rows*, width*: uint32
      pitch*: int32
      buffer*: ptr uint8
      numGrays*: uint16
      pixelMode*, paletteMode*: uint8
      palette*: pointer

type
  FtLib = pointer
  FtFace = pointer
  HbFont = pointer
  HbBuffer = pointer

  HbGlyphInfo* {.bycopy.} = object
    codepoint*, mask*, cluster*, var1*, var2*: uint32

  HbGlyphPos* {.bycopy.} = object
    xAdv*, yAdv*, xOff*, yOff*: int32
    var1*: uint32

  HbFaceSlot = object
    memBytes: string
    ftFace: FtFace
    hbFont: HbFont
    lastPx: uint32

  ShapedGlyph* = object
    glyphId*: uint32
    cluster*: uint32
    faceIdx*: int
    xAdvance*, xOffset*, yOffset*: float32

  HbShapeEntry = object
    fIdx: int
    text: string
    fontSizeBits: uint32
    rtl: bool
    shaped: ref seq[ShapedGlyph]

  HbFontEngineObj = object
    ftLib: FtLib
    faces: seq[HbFaceSlot]
    boldFaceIdx*: int
    monoFaceIdx*: int
    buf: HbBuffer
    shapeCache: Table[uint64, seq[HbShapeEntry]]
    shapeCacheCount: int

  HbFontEngine* = ref HbFontEngineObj

func hbShapeKeyHash(fIdx: int; text: string; fontSizeBits: uint32; rtl: bool): uint64 =
  var h = 0xcbf29ce484222325'u64
  for ch in text:
    h = (h xor uint64(uint8(ch))) * 0x100000001b3'u64
  for v in [uint32(fIdx), fontSizeBits, uint32(ord(rtl))]:
    h = (h xor uint64(v)) * 0x100000001b3'u64
  result = h

proc ftInitFreeType(alibrary: ptr FtLib): cint {.importc: "FT_Init_FreeType", dynlib: FtLibName.}
proc ftDoneFreeType(library: FtLib): cint {.importc: "FT_Done_FreeType", dynlib: FtLibName.}
proc ftNewMemoryFace(library: FtLib; fileBase: ptr uint8; fileSize, faceIdx: clong;
                     aface: ptr FtFace): cint {.importc: "FT_New_Memory_Face", dynlib: FtLibName.}
proc ftNewFace(library: FtLib; pathName: cstring; faceIdx: clong;
               aface: ptr FtFace): cint {.importc: "FT_New_Face", dynlib: FtLibName.}
proc ftDoneFace(face: FtFace): cint {.importc: "FT_Done_Face", dynlib: FtLibName.}
proc ftSetPixelSizes(face: FtFace; w, h: uint32): cint {.importc: "FT_Set_Pixel_Sizes", dynlib: FtLibName.}
proc ftSelectSize(face: FtFace; strikeIdx: cint): cint {.importc: "FT_Select_Size", dynlib: FtLibName.}
proc ftGetCharIndex(face: FtFace; charCode: culong): cuint {.importc: "FT_Get_Char_Index", dynlib: FtLibName.}
when HbGlyphRasterSupported:
  proc ftLoadGlyph(face: FtFace; glyphIdx: cuint; flags: int32): cint {.importc: "FT_Load_Glyph", dynlib: FtLibName.}
  proc ftRenderGlyph(slot: pointer; mode: cint): cint {.importc: "FT_Render_Glyph", dynlib: FtLibName.}

proc hbFtFontCreate(ftFace: FtFace; destroyCb: pointer): HbFont {.importc: "hb_ft_font_create", dynlib: HbLibName.}
proc hbFtFontChanged(font: HbFont) {.importc: "hb_ft_font_changed", dynlib: HbLibName.}
proc hbFtFontSetLoadFlags(font: HbFont; flags: cint): void {.importc: "hb_ft_font_set_load_flags", dynlib: HbLibName.}
proc hbFontDestroy(font: HbFont) {.importc: "hb_font_destroy", dynlib: HbLibName.}
proc hbBufferCreate(): HbBuffer {.importc: "hb_buffer_create", dynlib: HbLibName.}
proc hbBufferDestroy(buf: HbBuffer) {.importc: "hb_buffer_destroy", dynlib: HbLibName.}
proc hbBufferReset(buf: HbBuffer) {.importc: "hb_buffer_reset", dynlib: HbLibName.}
proc hbBufferAddUtf8(buf: HbBuffer; text: cstring; textLen: cint; itemOff: cuint;
                     itemLen: cint) {.importc: "hb_buffer_add_utf8", dynlib: HbLibName.}
proc hbBufferSetDirection(buf: HbBuffer; dir: cint) {.importc: "hb_buffer_set_direction", dynlib: HbLibName.}
proc hbBufferGuessSegmentProperties(buf: HbBuffer) {.importc: "hb_buffer_guess_segment_properties", dynlib: HbLibName.}
proc hbShape(font: HbFont; buf: HbBuffer; features: pointer; numFeatures: cuint) {.importc: "hb_shape", dynlib: HbLibName.}
proc hbBufferGetGlyphInfos(buf: HbBuffer; length: ptr cuint): ptr HbGlyphInfo {.importc: "hb_buffer_get_glyph_infos", dynlib: HbLibName.}
proc hbBufferGetGlyphPositions(buf: HbBuffer; length: ptr cuint): ptr HbGlyphPos {.importc: "hb_buffer_get_glyph_positions", dynlib: HbLibName.}

proc defaultSystemFallbackFontPaths*(): seq[string] =
  const Candidates = [
    "/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf",
    "/usr/share/fonts/truetype/noto/NotoSansArabicUI-Regular.ttf",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/noto/NotoSansMono-Regular.ttf",
    "/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
  ]
  result = @[]
  for p in Candidates:
    if fileExists(p):
      result.add(p)

proc addMemFace(eng: HbFontEngine; bytes: string): int =
  if bytes.len == 0: return -1
  var slot = HbFaceSlot(memBytes: bytes, lastPx: 0'u32)
  let basePtr = cast[ptr uint8](addr slot.memBytes[0])
  if ftNewMemoryFace(eng.ftLib, basePtr, clong(slot.memBytes.len), 0, addr slot.ftFace) != 0:
    return -1
  if ftSetPixelSizes(slot.ftFace, 0'u32, 16'u32) != 0:
    discard ftSelectSize(slot.ftFace, 0.cint)
  slot.hbFont = hbFtFontCreate(slot.ftFace, nil)
  ## Unhinted advances: our rasterizer light-hints glyphs (fractional
  ## bearings), so hinted FT advances would drift against glyph widths.
  if slot.hbFont != nil:
    hbFtFontSetLoadFlags(slot.hbFont, 2.cint) ## FT_LOAD_NO_HINTING
  eng.faces.add(slot)
  result = eng.faces.high

proc addFileFace(eng: HbFontEngine; path: string): int =
  if not fileExists(path): return -1
  var slot = HbFaceSlot(memBytes: "", lastPx: 0'u32)
  if ftNewFace(eng.ftLib, path.cstring, 0, addr slot.ftFace) != 0:
    return -1
  if ftSetPixelSizes(slot.ftFace, 0'u32, 16'u32) != 0:
    discard ftSelectSize(slot.ftFace, 0.cint)
  slot.hbFont = hbFtFontCreate(slot.ftFace, nil)
  if slot.hbFont != nil:
    hbFtFontSetLoadFlags(slot.hbFont, 2.cint) ## FT_LOAD_NO_HINTING
  eng.faces.add(slot)
  result = eng.faces.high

proc destroyEngineObj(eng: var HbFontEngineObj) =
  if eng.buf != nil:
    hbBufferDestroy(eng.buf)
    eng.buf = nil
  eng.shapeCache.clear()
  eng.shapeCacheCount = 0
  for i in 0 .. eng.faces.high:
    if eng.faces[i].hbFont != nil:
      hbFontDestroy(eng.faces[i].hbFont)
      eng.faces[i].hbFont = nil
    if eng.faces[i].ftFace != nil:
      discard ftDoneFace(eng.faces[i].ftFace)
      eng.faces[i].ftFace = nil
  if eng.ftLib != nil:
    discard ftDoneFreeType(eng.ftLib)
    eng.ftLib = nil

proc `=destroy`*(eng: var HbFontEngineObj) =
  destroyEngineObj(eng)

proc initHbFontEngine*(regFontBytes: string; boldFontBytes = ""; monoFontBytes = "";
                       fallbackPaths: openArray[string] = defaultSystemFallbackFontPaths()): HbFontEngine =
  if regFontBytes.len == 0:
    raise newException(ValueError, "Regular TTF buffer must not be empty.")
  var lib: FtLib = nil
  if ftInitFreeType(addr lib) != 0:
    raise newException(IOError, "Failed to initialize FreeType.")
  var eng = HbFontEngine(ftLib: lib, faces: @[], boldFaceIdx: -1, monoFaceIdx: -1,
                         shapeCache: initTable[uint64, seq[HbShapeEntry]]())
  if eng.addMemFace(regFontBytes) < 0:
    ## AUDIT IMP-09b: clear eng.ftLib before the manual done, otherwise the
    ## `=destroy` that runs while the exception unwinds frees the library twice.
    eng.ftLib = nil
    discard ftDoneFreeType(lib)
    raise newException(IOError, "Failed to load Regular TTF via FreeType.")
  if boldFontBytes.len > 0:
    eng.boldFaceIdx = eng.addMemFace(boldFontBytes)
  if monoFontBytes.len > 0:
    eng.monoFaceIdx = eng.addMemFace(monoFontBytes)
  for fp in fallbackPaths:
    discard eng.addFileFace(fp)
  result = eng

proc pickFaceForText(eng: HbFontEngine; text: string; fontWeight: int32; mono: bool): int =
  var baseIdx = 0
  if mono and eng.monoFaceIdx >= 0: baseIdx = eng.monoFaceIdx
  elif fontWeight >= 600'i32 and eng.boldFaceIdx >= 0: baseIdx = eng.boldFaceIdx
  for r in runes(text):
    let cp = culong(r)
    if cp <= 32'u32: continue
    if ftGetCharIndex(eng.faces[baseIdx].ftFace, cp) != 0'u32:
      return baseIdx
    for i in 0 .. eng.faces.high:
      if ftGetCharIndex(eng.faces[i].ftFace, cp) != 0'u32:
        return i
    break
  result = baseIdx

proc ensureFacePx(eng: HbFontEngine; faceIdx: int; px: uint32) =
  if eng.faces[faceIdx].lastPx != px:
    if ftSetPixelSizes(eng.faces[faceIdx].ftFace, 0'u32, px) != 0:
      discard ftSelectSize(eng.faces[faceIdx].ftFace, 0.cint)
    if eng.faces[faceIdx].hbFont != nil:
      hbFtFontChanged(eng.faces[faceIdx].hbFont)
    eng.faces[faceIdx].lastPx = px

proc addMemFacePublic*(eng: HbFontEngine; bytes: string): int =
  ## Registers an in-memory TTF/OTF buffer as a HarfBuzz face and returns its index.
  if eng == nil or eng.ftLib == nil: return -1
  result = eng.addMemFace(bytes)

proc shapeWithFaceCached*(eng: HbFontEngine; fIdx: int; text: string; fontSize: float32;
                          rtl = false): ref seq[ShapedGlyph] =
  ## Shapes UTF-8 text against an explicit HarfBuzz face index, reusing the
  ## engine's hb_buffer and a bounded per-face shape cache.
  if eng == nil or text.len == 0 or fIdx < 0 or fIdx > eng.faces.high or
     eng.faces[fIdx].hbFont == nil:
    return nil
  let fsBits = cast[uint32](fontSize)
  let h = hbShapeKeyHash(fIdx, text, fsBits, rtl)
  let existing = addr eng.shapeCache.mgetOrPut(h, @[])
  for entry in existing[]:
    if entry.fIdx == fIdx and entry.fontSizeBits == fsBits and entry.rtl == rtl and
       entry.text == text:
      return entry.shaped
  let px = uint32(max(1, int(round(fontSize))))
  let pxScale = fontSize / float32(px)
  eng.ensureFacePx(fIdx, px)
  if eng.buf == nil:
    eng.buf = hbBufferCreate()
  let buf = eng.buf
  if buf == nil: return nil
  hbBufferReset(buf)
  hbBufferAddUtf8(buf, text.cstring, cint(text.len), 0'u32, cint(text.len))
  hbBufferSetDirection(buf, if rtl: HbDirectionRtl else: HbDirectionLtr)
  hbBufferGuessSegmentProperties(buf)
  hbShape(eng.faces[fIdx].hbFont, buf, nil, 0'u32)

  var count: cuint = 0
  let infos = hbBufferGetGlyphInfos(buf, addr count)
  let posns = hbBufferGetGlyphPositions(buf, addr count)
  let n = int(count)
  var holder = new(seq[ShapedGlyph])
  holder[].setLen(n)
  let iArr = cast[ptr UncheckedArray[HbGlyphInfo]](infos)
  let pArr = cast[ptr UncheckedArray[HbGlyphPos]](posns)
  for i in 0 ..< n:
    var xAdv = (float32(pArr[i].xAdv) / 64.0'f32) * pxScale
    var xOff = (float32(pArr[i].xOff) / 64.0'f32) * pxScale
    var yOff = (float32(pArr[i].yOff) / 64.0'f32) * pxScale
    if xAdv > fontSize * 2.5'f32:
      xAdv = fontSize * 1.15'f32
      xOff = 0.0'f32
      yOff = 0.0'f32
    holder[][i] = ShapedGlyph(
      glyphId: iArr[i].codepoint,
      cluster: iArr[i].cluster,
      faceIdx: fIdx,
      xAdvance: xAdv,
      xOffset: xOff,
      yOffset: yOff
    )
  if eng.shapeCacheCount >= 512:
    eng.shapeCache.clear()
    eng.shapeCacheCount = 0
  let bucket = addr eng.shapeCache.mgetOrPut(h, @[])
  bucket[].add(HbShapeEntry(fIdx: fIdx, text: text, fontSizeBits: fsBits,
                            rtl: rtl, shaped: holder))
  inc eng.shapeCacheCount
  result = holder

proc shapeWithFace*(eng: HbFontEngine; fIdx: int; text: string; fontSize: float32;
                    rtl = false): seq[ShapedGlyph] =
  ## Shapes UTF-8 text against an explicit HarfBuzz face index.
  let cached = eng.shapeWithFaceCached(fIdx, text, fontSize, rtl)
  if cached != nil: result = cached[]
  else: result = @[]

proc shapeText*(eng: HbFontEngine; text: string; fontSize: float32;
                fontWeight = 400'i32; mono = false; rtl = false): seq[ShapedGlyph] =
  ## Shapes UTF-8 text via HarfBuzz with FreeType glyph metrics & fallback face selection.
  if eng == nil or text.len == 0 or eng.faces.len == 0 or eng.faces[0].hbFont == nil:
    return @[]
  let fIdx = eng.pickFaceForText(text, fontWeight, mono)
  result = eng.shapeWithFace(fIdx, text, fontSize, rtl)

proc rasterizeHbGlyph*(eng: HbFontEngine; faceIdx: int; glyphId: uint32; fontSize: float32): tuple[
    w, h, left, top: int32, alpha: seq[uint8]] =
  result = (0'i32, 0'i32, 0'i32, 0'i32, @[])
  when not HbGlyphRasterSupported:
    # Audited guard: the FtFace/FtSlot offsets below are verified only for
    # LP64 Linux x86_64 FreeType 2.13. Elsewhere return an empty glyph
    # (callers degrade to the stb measurer) instead of reading garbage.
    discard eng; discard faceIdx; discard glyphId; discard fontSize
  else:
    if eng == nil or faceIdx < 0 or faceIdx > eng.faces.high: return
    let px = uint32(max(1, int(round(fontSize))))
    eng.ensureFacePx(faceIdx, px)
    let ftFace = eng.faces[faceIdx].ftFace
    if ftLoadGlyph(ftFace, cuint(glyphId), FtLoadDefault) != 0:
      return (0'i32, 0'i32, 0'i32, 0'i32, @[])
    let slot = cast[ptr pointer](cast[uint](ftFace) + uint(FtFaceGlyphOff))[]
    if slot == nil or ftRenderGlyph(slot, FtRenderModeNormal) != 0:
      return (0'i32, 0'i32, 0'i32, 0'i32, @[])
    let bmp = cast[ptr FtBitmap](cast[uint](slot) + uint(FtSlotBmpOff))[]
    let left = cast[ptr int32](cast[uint](slot) + uint(FtSlotBmpLeftOff))[]
    let top = cast[ptr int32](cast[uint](slot) + uint(FtSlotBmpTopOff))[]
    let bw = int32(bmp.width)
    let bh = int32(bmp.rows)
    if bw <= 0'i32 or bh <= 0'i32 or bw > 4096'i32 or bh > 4096'i32 or bmp.buffer == nil:
      return (0'i32, 0'i32, left, top, @[])
    var alpha = newSeq[uint8](int(bw * bh))
    let buf = cast[ptr UncheckedArray[uint8]](bmp.buffer)
    let pitch = abs(bmp.pitch)
    for r in 0 ..< int(bh):
      let srcRow = if bmp.pitch < 0: int(bh) - 1 - r else: r
      for c in 0 ..< int(bw):
        alpha[r * int(bw) + c] = buf[srcRow * pitch + c]
    result = (bw, bh, left, top, alpha)

proc makeTextMeasurer*(eng: HbFontEngine): TextMeasurer =
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 {.gcsafe, raises: [].} =
    if text.len == 0: return 0.0'f32
    try:
      var w = 0.0'f32
      for g in eng.shapeText(text, fontSize, fontWeight, mono):
        w += g.xAdvance
      result = w
    except CatchableError:
      result = float32(text.runeLen) * fontSize * 0.5'f32

proc faceCount*(eng: HbFontEngine): int =
  eng.faces.len



proc destroy*(eng: HbFontEngine) =
  if eng != nil:
    destroyEngineObj(eng[])
