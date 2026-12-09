## UTF-8 font shaper/rasterizer and 1024x1024 lazy shelf-packed R8 glyph atlas.
## Layer 3 (backends): imports contracts/i18n_types ONLY; embeds vendor/stb_truetype.h.

import std/[hashes, math, os, tables, unicode]
import contracts/i18n_types

const
  AtlasSize* = 1024'i32
  VendorDir = parentDir(parentDir(parentDir(currentSourcePath()))) / "vendor"

{.passc: "-I\"" & VendorDir & "\"".}
{.emit: """
#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"
""".}

type
  StbttFontInfo {.importc: "stbtt_fontinfo", header: "stb_truetype.h", bycopy.} = object

# int stbtt_InitFont(stbtt_fontinfo *info, const unsigned char *data, int offset);
proc stbttInitFont(info: ptr StbttFontInfo; data: ptr uint8;
                   offset: cint): cint {.importc: "stbtt_InitFont", header: "stb_truetype.h".}

# float stbtt_ScaleForPixelHeight(const stbtt_fontinfo *info, float pixels);
proc stbttScaleForPixelHeight(info: ptr StbttFontInfo;
                              pixels: cfloat): cfloat {.importc: "stbtt_ScaleForPixelHeight", header: "stb_truetype.h".}

# void stbtt_GetFontVMetrics(const stbtt_fontinfo *info, int *ascent, int *descent, int *lineGap);
proc stbttGetFontVMetrics(info: ptr StbttFontInfo; ascent, descent,
                          lineGap: ptr cint) {.importc: "stbtt_GetFontVMetrics", header: "stb_truetype.h".}

# void stbtt_GetCodepointHMetrics(const stbtt_fontinfo *info, int codepoint, int *advanceWidth, int *leftSideBearing);
proc stbttGetCodepointHMetrics(info: ptr StbttFontInfo; codepoint: cint;
                               advanceWidth, leftSideBearing: ptr cint) {.importc: "stbtt_GetCodepointHMetrics", header: "stb_truetype.h".}

# int stbtt_GetCodepointKernAdvance(const stbtt_fontinfo *info, int ch1, int ch2);
proc stbttGetCodepointKernAdvance(info: ptr StbttFontInfo; ch1,
                                  ch2: cint): cint {.importc: "stbtt_GetCodepointKernAdvance", header: "stb_truetype.h".}

# void stbtt_GetCodepointBitmapBox(const stbtt_fontinfo *info, int codepoint, float scale_x, float scale_y, int *ix0, int *iy0, int *ix1, int *iy1);
proc stbttGetCodepointBitmapBox(info: ptr StbttFontInfo; codepoint: cint;
                                scaleX, scaleY: cfloat;
                                ix0, iy0, ix1, iy1: ptr cint) {.importc: "stbtt_GetCodepointBitmapBox", header: "stb_truetype.h".}

# void stbtt_MakeCodepointBitmap(const stbtt_fontinfo *info, unsigned char *output, int out_w, int out_h, int out_stride, float scale_x, float scale_y, int codepoint);
proc stbttMakeCodepointBitmap(info: ptr StbttFontInfo; output: ptr uint8;
                              outW, outH, outStride: cint;
                              scaleX, scaleY: cfloat;
                              codepoint: cint) {.importc: "stbtt_MakeCodepointBitmap", header: "stb_truetype.h".}

type
  GlyphKey = object
    codepoint: int32
    pixelHeight: int32
    isBold: bool

  GlyphEntry* = object
    u0*, v0*, u1*, v1*: float32
    offX*, offY*: int32
    bmpW*, bmpH*: int32
    advanceLogical*: float32

  GlyphUploadProc* = proc (x, y, w, h: int32; pixels: openArray[uint8]) {.closure, gcsafe, raises: [].}
  AtlasClearProc* = proc () {.closure, gcsafe, raises: [].}

  FontEngine* = ref object
    regBytes: string
    boldBytes: string
    regInfo: StbttFontInfo
    boldInfo: StbttFontInfo
    hasBold*: bool
    glyphs: Table[GlyphKey, GlyphEntry]
    cursorX: int32
    cursorY: int32
    rowHeight: int32
    scratchBuf: seq[uint8]
    onUpload: GlyphUploadProc
    onClear: AtlasClearProc

func hash(k: GlyphKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.codepoint)
  h = h !& hash(k.pixelHeight)
  h = h !& hash(k.isBold)
  result = !$h

proc initFontEngine*(regFontBytes: string; boldFontBytes = "";
                     onUpload: GlyphUploadProc = nil;
                     onClear: AtlasClearProc = nil): FontEngine =
  ## Initializes stb_truetype font face(s) from embedded TTF byte buffers.
  if regFontBytes.len == 0:
    raise newException(ValueError, "Regular TTF font buffer must not be empty.")
  var eng = FontEngine(
    regBytes: regFontBytes,
    boldBytes: boldFontBytes,
    hasBold: false,
    glyphs: initTable[GlyphKey, GlyphEntry](),
    cursorX: 1'i32,
    cursorY: 1'i32,
    rowHeight: 0'i32,
    scratchBuf: @[],
    onUpload: onUpload,
    onClear: onClear
  )
  # Nim string buffer holds immutable TTF bytes inside FontEngine; stbtt_InitFont reads uint8*.
  let regPtr = cast[ptr uint8](addr eng.regBytes[0])
  if stbttInitFont(addr eng.regInfo, regPtr, 0) == 0:
    raise newException(IOError, "Failed to parse Regular TTF font with stb_truetype.")
  if eng.boldBytes.len > 0:
    let boldPtr = cast[ptr uint8](addr eng.boldBytes[0])
    if stbttInitFont(addr eng.boldInfo, boldPtr, 0) == 0:
      raise newException(IOError, "Failed to parse Bold TTF font with stb_truetype.")
    eng.hasBold = true
  result = eng

proc setAtlasCallbacks*(eng: FontEngine; onUpload: GlyphUploadProc;
                        onClear: AtlasClearProc) =
  eng.onUpload = onUpload
  eng.onClear = onClear
  eng.glyphs.clear()
  eng.cursorX = 1'i32
  eng.cursorY = 1'i32
  eng.rowHeight = 0'i32

proc facePtr(eng: FontEngine; fontWeight: int32): tuple[info: ptr StbttFontInfo, isBold: bool] {.inline.} =
  if fontWeight >= 600'i32 and eng.hasBold:
    result = (addr eng.boldInfo, true)
  else:
    result = (addr eng.regInfo, false)

proc getVerticalMetrics*(eng: FontEngine; fontSize: float32;
                         fontWeight: int32): tuple[ascent, descent: float32] =
  let (info, _) = facePtr(eng, fontWeight)
  let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
  var asc, desc, gap: cint
  stbttGetFontVMetrics(info, addr asc, addr desc, addr gap)
  result = (ascent: float32(asc) * scale, descent: float32(desc) * scale)

proc getKernLogical*(eng: FontEngine; prevCp, cp: int32;
                     fontSize: float32; fontWeight: int32): float32 =
  let (info, _) = facePtr(eng, fontWeight)
  let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
  result = float32(stbttGetCodepointKernAdvance(info, cint(prevCp), cint(cp))) * scale

proc ensureGlyph*(eng: FontEngine; codepoint: int32; fontSize: float32;
                  fontWeight: int32; dpiScale: float32): GlyphEntry =
  ## Looks up or lazily rasterizes + shelf-packs a glyph into the 1024x1024 atlas.
  let safeDpi = max(0.5'f32, dpiScale)
  let pxHeight = max(1'i32, int32(round(fontSize * safeDpi)))
  let (info, isBold) = facePtr(eng, fontWeight)
  let key = GlyphKey(codepoint: codepoint, pixelHeight: pxHeight, isBold: isBold)
  if key in eng.glyphs:
    return eng.glyphs[key]

  let scale = float32(stbttScaleForPixelHeight(info, cfloat(pxHeight)))
  var adv, lsb: cint
  stbttGetCodepointHMetrics(info, cint(codepoint), addr adv, addr lsb)
  let advLogical = float32(adv) * scale / safeDpi

  var ix0, iy0, ix1, iy1: cint
  stbttGetCodepointBitmapBox(info, cint(codepoint), cfloat(scale), cfloat(scale),
                             addr ix0, addr iy0, addr ix1, addr iy1)
  let bw = int32(ix1 - ix0)
  let bh = int32(iy1 - iy0)

  if bw <= 0'i32 or bh <= 0'i32 or bw >= AtlasSize - 2'i32 or bh >= AtlasSize - 2'i32:
    let emptyEntry = GlyphEntry(
      u0: 0.0'f32, v0: 0.0'f32, u1: 0.0'f32, v1: 0.0'f32,
      offX: int32(ix0), offY: int32(iy0), bmpW: 0'i32, bmpH: 0'i32,
      advanceLogical: advLogical
    )
    eng.glyphs[key] = emptyEntry
    return emptyEntry

  if eng.cursorX + bw + 1'i32 >= AtlasSize:
    eng.cursorX = 1'i32
    eng.cursorY += eng.rowHeight + 1'i32
    eng.rowHeight = 0'i32

  if eng.cursorY + bh + 1'i32 >= AtlasSize:
    eng.glyphs.clear()
    eng.cursorX = 1'i32
    eng.cursorY = 1'i32
    eng.rowHeight = 0'i32
    if eng.onClear != nil:
      eng.onClear()

  let gx = eng.cursorX
  let gy = eng.cursorY
  eng.cursorX += bw + 1'i32
  if bh > eng.rowHeight:
    eng.rowHeight = bh

  let byteCount = int(bw * bh)
  eng.scratchBuf.setLen(byteCount)
  stbttMakeCodepointBitmap(info, addr eng.scratchBuf[0], cint(bw), cint(bh),
                           cint(bw), cfloat(scale), cfloat(scale), cint(codepoint))
  if eng.onUpload != nil:
    eng.onUpload(gx, gy, bw, bh, eng.scratchBuf)

  let invAtlas = 1.0'f32 / float32(AtlasSize)
  let entry = GlyphEntry(
    u0: float32(gx) * invAtlas,
    v0: float32(gy) * invAtlas,
    u1: float32(gx + bw) * invAtlas,
    v1: float32(gy + bh) * invAtlas,
    offX: int32(ix0),
    offY: int32(iy0),
    bmpW: bw,
    bmpH: bh,
    advanceLogical: advLogical
  )
  eng.glyphs[key] = entry
  result = entry

proc makeTextMeasurer*(eng: FontEngine): TextMeasurer =
  ## Exports a UTF-8 rune-safe TextMeasurer matching src/contracts/i18n_types.nim.
  result = proc (text: string; fontSize: float32; fontWeight: int32): float32 =
    if text.len == 0:
      return 0.0'f32
    let (info, _) = facePtr(eng, fontWeight)
    let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
    var total = 0.0'f32
    var prevCp = 0'i32
    var hasPrev = false
    for r in runes(text):
      let cp = int32(r)
      if hasPrev:
        total += float32(stbttGetCodepointKernAdvance(info, cint(prevCp), cint(cp))) * scale
      var adv, lsb: cint
      stbttGetCodepointHMetrics(info, cint(cp), addr adv, addr lsb)
      total += float32(adv) * scale
      prevCp = cp
      hasPrev = true
    result = total

proc cachedGlyphCount*(eng: FontEngine): int =
  eng.glyphs.len
