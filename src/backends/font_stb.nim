## UTF-8 font shaper/rasterizer and 1024x1024 lazy shelf-packed R8 glyph atlas.
## Layer 3 (backends): imports contracts/i18n_types ONLY; embeds src/vendor/stb_truetype.h.

import std/[hashes, math, os, strutils, tables, unicode]
import contracts/i18n_types
import ./font_ft_hinter
import ./font_harfbuzz
import ./font_config

const
  AtlasSize* = 2048'i32
  AtlasBandHeight* = 512'i32 ## ADR-016: atlas split into 4 horizontal bands;
  AtlasBandCount* = 4'i32 ## overflow evicts one band (never a 4 MB full clear)
  VendorDir = parentDir(parentDir(currentSourcePath())) / "vendor"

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

# float stbtt_ScaleForMappingEmToPixels(const stbtt_fontinfo *info, float pixels);
## ADR-016: EM-based scaling (CSS font-size = EM height) so stb advances match
## FreeType FT_Set_Pixel_Sizes rasterization (fixes the 21-36% mismatch, AUDIT #1).
proc stbttScaleForPixelHeight(info: ptr StbttFontInfo;
                              pixels: cfloat): cfloat {.importc: "stbtt_ScaleForMappingEmToPixels", header: "stb_truetype.h".}

# int stbtt_GetFontOffsetForIndex(const unsigned char *data, int index);
proc stbttGetFontOffsetForIndex(data: ptr uint8; index: cint): cint {.importc: "stbtt_GetFontOffsetForIndex", header: "stb_truetype.h".}

proc stbttFirstFontOffset(data: ptr uint8): cint {.inline.} =
  ## Offset of face 0 inside TTF/TTC data (0 for plain TTF; AUDIT #2 .ttc fix).
  result = stbttGetFontOffsetForIndex(data, 0)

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

# int stbtt_FindGlyphIndex(const stbtt_fontinfo *info, int unicode_codepoint);
proc stbttFindGlyphIndex(info: ptr StbttFontInfo; codepoint: cint): cint {.importc: "stbtt_FindGlyphIndex", header: "stb_truetype.h".}

type
  NamedFace* = object
    family*: string
    weight*: int32
    isMono*, isItalic*: bool
    holder: ref string
    info: StbttFontInfo
    ftIdx: int32
    hbFaceIdx: int32
    stbOk: bool

  GlyphKey = object
    codepoint: int32
    pixelHeight: int32
    isBold: bool
    isItalic: bool
    isMono: bool
    faceIdx: int32
    phase: int32 ## quarter-pixel subpixel phase 0..3 (0 when no FreeType)

  GlyphEntry* = object
    u0*, v0*, u1*, v1*: float32
    offX*, offY*: int32
    bmpW*, bmpH*: int32
    advanceLogical*: float32
    gy*: int32 ## atlas Y of this glyph's shelf row (band eviction)
    isColor*: bool
    colorPixels*: seq[uint8]

  GlyphUploadProc* = proc (x, y, w, h: int32; pixels: openArray[uint8]) {.closure, gcsafe, raises: [].}
  AtlasClearProc* = proc (y, h: int32) {.closure, gcsafe, raises: [].}

  SwAtlasSnapshot* = tuple[
    glyphs: Table[GlyphKey, GlyphEntry], cx, cy, rh, bi: int32,
    onUp: GlyphUploadProc, onClr: AtlasClearProc]
    ## Zeroes atlas rows [y, y+h) (one band at a time, ADR-016).

  FontEngine* = ref object
    ftHinter: FtHinter
    regBytes: string
    boldBytes: string
    monoBytes: string
    regInfo: StbttFontInfo
    boldInfo: StbttFontInfo
    monoInfo: StbttFontInfo
    fallbackBytes: seq[ref string]
    fallbackInfos: seq[StbttFontInfo]
    fallbackFtIdx: seq[int]
    fallbackHbIdx: seq[int32]
    namedFaces: seq[NamedFace]
    primaryFamily: string
    regFtIdx, boldFtIdx, monoFtIdx: int
    hasBold*: bool
    hasMono*: bool
    lcdMode*: bool ## Phase 1: LCD subpixel atlas (RGBA); env SHAPESHIFTER_LCD=rgb|bgr
    lcdBgr*: bool ## true when the panel is BGR-ordered (swap R/B on LCD upload)
    fontSettings*: FontRenderSettings ## Phase 4: settings snapshot used at init
    textGamma*: float32 ## Phase 4: fontconfig/env display gamma (default 1.0)
    stemDarkeningVerified*: bool ## Phase 5: probe proved stem darkening engages
    stemDarkeningDelta*: int32 ## Phase 5: coverage delta (on - off) from probe
    hbOn*: bool ## Phase 2: HarfBuzz shaping active (env SHAPESHIFTER_HARFBUZZ=1)
    hbEng: HbFontEngine
    glyphs: Table[GlyphKey, GlyphEntry]
    cursorX: int32
    cursorY: int32
    rowHeight: int32
    bandIdx: int32
    swAtlas*: seq[uint8] ## IMP-22: persistent CPU atlas buffer (zero per-frame 4-16MB alloc)
    swGlyphs: Table[GlyphKey, GlyphEntry]
    swCursorX, swCursorY, swRowHeight, swBandIdx: int32
    swAtlasBpp: int32
    scratchBuf: seq[uint8]
    onUpload*: GlyphUploadProc
    onClear*: AtlasClearProc

func hash(k: GlyphKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.codepoint)
  h = h !& hash(k.pixelHeight)
  h = h !& hash(k.isBold)
  h = h !& hash(k.isItalic)
  h = h !& hash(k.isMono)
  h = h !& hash(k.faceIdx)
  h = h !& hash(k.phase)
  result = !$h

proc initFontEngine*(regFontBytes: string; boldFontBytes = "";
                     onUpload: GlyphUploadProc = nil;
                     onClear: AtlasClearProc = nil;
                     monoFontBytes = ""; useFreeType = true): FontEngine =
  ## Initializes stb_truetype font face(s) from embedded TTF byte buffers.
  if regFontBytes.len == 0:
    raise newException(ValueError, "Regular TTF font buffer must not be empty.")
  ## Phase 4: system settings (fontconfig/env) decide LCD order + gamma.
  let renderSettings = queryFontRenderSettings()
  let ftH = if useFreeType: initFtHinter() else: nil
  var eng = FontEngine(
    regBytes: regFontBytes, boldBytes: boldFontBytes, monoBytes: monoFontBytes,
    hasBold: false, hasMono: false,
    lcdMode: renderSettings.antialias and renderSettings.rgba in ["rgb", "bgr"],
    lcdBgr: renderSettings.rgba == "bgr",
    fontSettings: renderSettings, textGamma: renderSettings.gamma,
    stemDarkeningVerified: false, stemDarkeningDelta: 0'i32,
    hbOn: getEnv("SHAPESHIFTER_HARFBUZZ") == "1", hbEng: nil,
    fallbackBytes: @[], fallbackInfos: @[], fallbackFtIdx: @[], fallbackHbIdx: @[],
    namedFaces: @[], primaryFamily: "",
    ftHinter: ftH, regFtIdx: -1, boldFtIdx: -1, monoFtIdx: -1,
    glyphs: initTable[GlyphKey, GlyphEntry](),
    cursorX: 1'i32, cursorY: 1'i32, rowHeight: 0'i32, bandIdx: 0'i32, scratchBuf: @[],
    onUpload: onUpload, onClear: onClear
  )
  let regPtr = cast[ptr uint8](addr eng.regBytes[0])
  if stbttInitFont(addr eng.regInfo, regPtr, stbttFirstFontOffset(regPtr)) == 0:
    raise newException(IOError, "Failed to parse Regular TTF font with stb_truetype.")
  eng.regFtIdx = addMemoryFace(eng.ftHinter, eng.regBytes)
  ## Phase 5: empirically verify stem darkening on the regular face (once).
  if eng.ftHinter != nil and eng.regFtIdx >= 0:
    let probe = probeStemDarkening(eng.ftHinter, eng.regFtIdx)
    eng.stemDarkeningDelta = int32(probe.delta)
    ## Verified = darkening measurably adds ink (empirical); property errors
    ## for absent FT modules (type1/t1cid on most builds) do not negate it.
    eng.stemDarkeningVerified = probe.delta > 0
  if eng.boldBytes.len > 0:
    let boldPtr = cast[ptr uint8](addr eng.boldBytes[0])
    if stbttInitFont(addr eng.boldInfo, boldPtr, stbttFirstFontOffset(boldPtr)) == 0:
      raise newException(IOError, "Failed to parse Bold TTF font with stb_truetype.")
    eng.hasBold = true
    eng.boldFtIdx = addMemoryFace(eng.ftHinter, eng.boldBytes)
  if eng.monoBytes.len > 0:
    let monoPtr = cast[ptr uint8](addr eng.monoBytes[0])
    if stbttInitFont(addr eng.monoInfo, monoPtr, stbttFirstFontOffset(monoPtr)) == 0:
      raise newException(IOError, "Failed to parse Mono TTF font with stb_truetype.")
    eng.hasMono = true
    eng.monoFtIdx = addMemoryFace(eng.ftHinter, eng.monoBytes)
  result = eng

func weightBucket*(w: int32): int32 {.inline.} =
  if w <= 400'i32: 400'i32
  elif w <= 550'i32: 500'i32
  elif w <= 650'i32: 600'i32
  else: 700'i32

proc registerNamedFont*(eng: FontEngine; family: string; weight: int32;
                        fontBytes: string; isMono = false; isItalic = false): bool =
  ## Registers a named family/weight face (CFF OTF ok: stb metrics + FT raster).
  if eng == nil or fontBytes.len == 0: return false
  var face = NamedFace(family: toLowerAscii(family), weight: weightBucket(weight),
                       isMono: isMono, isItalic: isItalic, holder: new(string), ftIdx: -1'i32,
                       hbFaceIdx: -1'i32, stbOk: false)
  face.holder[] = fontBytes
  let facePtr = cast[ptr uint8](addr face.holder[][0])
  face.stbOk = stbttInitFont(addr face.info, facePtr, stbttFirstFontOffset(facePtr)) != 0
  face.ftIdx = int32(addMemoryFace(eng.ftHinter, face.holder[]))
  if not face.stbOk and face.ftIdx < 0'i32: return false
  eng.namedFaces.add(face)
  result = true

proc setAtlasCallbacks*(eng: FontEngine; onUpload: GlyphUploadProc;
                        onClear: AtlasClearProc) =
  eng.onUpload = onUpload
  eng.onClear = onClear
  eng.glyphs.clear()
  eng.bandIdx = 0'i32
  eng.cursorX = 1'i32
  eng.cursorY = 1'i32
  eng.rowHeight = 0'i32

func bandTopY(eng: FontEngine): int32 {.inline.} =
  eng.bandIdx * AtlasBandHeight

proc evictAtlasBand(eng: FontEngine; idx: int32) =
  ## ADR-016 band eviction: drop glyphs packed in band `idx`, zero its rows
  ## via the callback, and restart the shelf cursor at the band top.
  let y0 = idx * AtlasBandHeight
  var dead: seq[GlyphKey] = @[]
  for k, e in eng.glyphs.pairs:
    if e.gy >= y0 and e.gy < y0 + AtlasBandHeight:
      dead.add(k)
  for k in dead:
    eng.glyphs.del(k)
  if eng.onClear != nil:
    eng.onClear(y0, AtlasBandHeight)
  eng.bandIdx = idx
  eng.cursorX = 1'i32
  eng.cursorY = y0 + 1'i32
  eng.rowHeight = 0'i32

proc facePtr(eng: FontEngine; fontWeight: int32; mono = false): tuple[info: ptr StbttFontInfo, isBold: bool] {.inline.} =
  if mono and eng.hasMono:
    result = (addr eng.monoInfo, false)
  elif fontWeight >= 600'i32 and eng.hasBold:
    result = (addr eng.boldInfo, true)
  else:
    result = (addr eng.regInfo, false)

include ./font_faces_inc

proc faceForRequest(eng: FontEngine; cp: int32; weight: int32; mono: bool; italic = false):
    tuple[info: ptr StbttFontInfo, ftIdx: int32, faceIdx: int32, realBold: bool,
          realItalic: bool, stbValid: bool, namedIdx: int32] =
  let bucket = weightBucket(weight)
  var namedIdx = -1'i32
  if eng.primaryFamily.len > 0:
    namedIdx = findNamedFace(eng, cp, bucket, mono, 0'i32, italic)
    if namedIdx < 0'i32:
      namedIdx = findNamedFace(eng, cp, bucket, mono, 1'i32, italic)
  if namedIdx < 0'i32:
    namedIdx = findNamedFace(eng, cp, bucket, mono, 2'i32, italic)
  if namedIdx < 0'i32:
    namedIdx = findNamedFace(eng, cp, bucket, mono, 3'i32, italic)
  if namedIdx >= 0'i32:
    let face = eng.namedFaces[int(namedIdx)]
    return (addr eng.namedFaces[int(namedIdx)].info, face.ftIdx,
            100'i32 + namedIdx, face.weight >= 600'i32, face.isItalic, face.stbOk, namedIdx)
  let (slotInfo, slotBold) = facePtr(eng, weight, mono)
  var slotFaceIdx = 0'i32; var slotFtIdx = eng.regFtIdx
  if mono and eng.hasMono:
    slotFaceIdx = 2'i32; slotFtIdx = eng.monoFtIdx
  elif weight >= 600'i32 and eng.hasBold:
    slotFaceIdx = 1'i32; slotFtIdx = eng.boldFtIdx
  if cp <= 32'i32 or stbttFindGlyphIndex(slotInfo, cint(cp)) != 0:
    return (slotInfo, int32(slotFtIdx), slotFaceIdx, slotBold, false, true, -1'i32)
  for i in 0 .. eng.fallbackInfos.high:
    if stbttFindGlyphIndex(addr eng.fallbackInfos[i], cint(cp)) != 0:
      let fbFt = if i < eng.fallbackFtIdx.len: eng.fallbackFtIdx[i] else: -1
      return (addr eng.fallbackInfos[i], int32(fbFt), 200'i32 + int32(i), slotBold,
              false, true, -1'i32)
  result = (slotInfo, int32(slotFtIdx), slotFaceIdx, slotBold, false, true, -1'i32)

proc ensureGlyph*(eng: FontEngine; codepoint: int32; fontSize: float32;
                  fontWeight: int32; dpiScale: float32;
                  italic = false; monospace = false; phase = 0'i32): GlyphEntry =
  ## Looks up or lazily rasterizes + shelf-packs a glyph into the atlas.
  ## `phase` (0..3): quarter-pixel subpixel phase (FreeType only; else 0).
  let safeDpi = max(0.5'f32, dpiScale)
  let pxHeight = max(1'i32, int32(round(fontSize * safeDpi)))
  ## LCD subpixel rendering only below ~1.5x (hidpi panels prefer grayscale).
  let useLcd = eng.lcdMode and safeDpi < 1.5'f32
  ## LCD glyphs also carry the fractional pen position: the hinter shifts
  ## the outline by phase/4 px before subpixel rasterization (verified:
  ## coverage centroid moves +0.25px per phase, bearing stays integral),
  ## so placement stays smooth instead of snapping each glyph to whole
  ## pixels (uneven spacing) like the old phase-0-only LCD path.
  let effPhase = if eng.ftHinter == nil: 0'i32 else: clamp(phase, 0'i32, 3'i32)
  let wantBold = fontWeight >= 600'i32
  let req = faceForRequest(eng, codepoint, fontWeight, monospace, italic)
  let synthBold = wantBold and not req.realBold and not monospace
  let info = req.info
  let key = GlyphKey(codepoint: codepoint, pixelHeight: pxHeight,
                     isBold: wantBold, isItalic: italic, isMono: monospace,
                     faceIdx: req.faceIdx, phase: effPhase)
  if key in eng.glyphs:
    return eng.glyphs[key]
  if pxHeight > 1024'i32:
    return GlyphEntry() ## reject absurd pixel heights before rasterizing

  let boldExtraAdv = if synthBold: max(0.5'f32, fontSize * 0.04'f32) else: 0.0'f32
  var scale = 1.0'f32
  var advLogical = boldExtraAdv
  if req.stbValid:
    scale = float32(stbttScaleForPixelHeight(info, cfloat(pxHeight)))
    let scaleLogical = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
    var adv, lsb: cint
    stbttGetCodepointHMetrics(info, cint(codepoint), addr adv, addr lsb)
    advLogical = float32(adv) * scaleLogical + boldExtraAdv
  else:
    ## AUDIT bug #2: FT advances are physical px; convert to logical px.
    advLogical += ftAdvanceLogical(eng.ftHinter, req.ftIdx, codepoint, pxHeight) / safeDpi

  var ix0, iy0, rawW, bh: int32
  var srcBmp: seq[uint8] = @[]
  var ftDidBold = false
  var wasLcd = false
  let ftIdx = int(req.ftIdx)
  discard ftSetVarDesign(eng.ftHinter, ftIdx, fontWeight, italic)
  if eng.ftHinter != nil: eng.ftHinter.wantShear = italic and not req.realItalic
  defer:
    if eng.ftHinter != nil: eng.ftHinter.wantShear = false
  var gotFt = rasterizeHintedGlyph(eng.ftHinter, ftIdx, codepoint, pxHeight, synthBold, ix0, iy0, rawW, bh, srcBmp, ftDidBold, wasLcd, effPhase, useLcd, eng.lcdBgr)
  if useLcd and not wasLcd and (eng.ftHinter == nil or not eng.ftHinter.lastWasColor):
    gotFt = rasterizeHintedGlyph(eng.ftHinter, ftIdx, codepoint, pxHeight, synthBold, ix0, iy0, rawW, bh, srcBmp, ftDidBold, wasLcd, effPhase, false, false)
  if gotFt and eng.ftHinter != nil and eng.ftHinter.lastWasColor:
    result = GlyphEntry(offX: ix0, offY: iy0, bmpW: rawW, bmpH: bh,
                        advanceLogical: advLogical, isColor: true, colorPixels: srcBmp)
    eng.glyphs[key] = result
    return result
  if not gotFt:
    if not req.stbValid:
      let emptyEntry = GlyphEntry(advanceLogical: advLogical)
      eng.glyphs[key] = emptyEntry
      return emptyEntry
    var c0, c1, c2, c3: cint
    stbttGetCodepointBitmapBox(info, cint(codepoint), cfloat(scale), cfloat(scale),
                               addr c0, addr c1, addr c2, addr c3)
    ix0 = int32(c0); iy0 = int32(c1); rawW = int32(c2 - c0); bh = int32(c3 - c1)

  let boldPad = if synthBold and not ftDidBold and rawW > 0'i32 and bh > 0'i32: max(1'i32, int32(round(safeDpi))) else: 0'i32
  let shearPad = if italic and not req.realItalic and (not gotFt or eng.ftHinter == nil or not eng.ftHinter.lastDidShear) and bh > 0'i32: int32(ceil(float32(bh) * 0.22'f32)) else: 0'i32
  let bw = rawW + boldPad + shearPad

  if rawW <= 0'i32 or bh <= 0'i32 or bw >= AtlasSize - 2'i32 or bh >= AtlasBandHeight - 2'i32:
    let emptyEntry = GlyphEntry(
      u0: 0.0'f32, v0: 0.0'f32, u1: 0.0'f32, v1: 0.0'f32,
      offX: ix0, offY: iy0, bmpW: 0'i32, bmpH: 0'i32, advanceLogical: advLogical
    )
    eng.glyphs[key] = emptyEntry; return emptyEntry

  if eng.cursorX + bw + 1'i32 >= AtlasSize:
    eng.cursorX = 1'i32; eng.cursorY += eng.rowHeight + 1'i32; eng.rowHeight = 0'i32
  if eng.cursorY + bh + 1'i32 > bandTopY(eng) + AtlasBandHeight:
    ## Band full: evict the next band only (ADR-016) instead of clearing the
    ## whole 2048x2048 atlas + 4 MB re-upload on the frame thread.
    evictAtlasBand(eng, (eng.bandIdx + 1'i32) mod AtlasBandCount)

  let gx = eng.cursorX; let gy = eng.cursorY
  eng.cursorX += bw + 1'i32
  if bh > eng.rowHeight: eng.rowHeight = bh

  let bpp = if wasLcd: 4 else: 1
  let byteCount = int(bw * bh * int32(bpp))
  eng.scratchBuf.setLen(byteCount)
  if not gotFt and shearPad == 0'i32 and boldPad == 0'i32:
    stbttMakeCodepointBitmap(info, addr eng.scratchBuf[0], cint(bw), cint(bh), cint(bw),
                             cfloat(scale), cfloat(scale), cint(codepoint))
  elif gotFt and shearPad == 0'i32 and boldPad == 0'i32:
    copyMem(addr eng.scratchBuf[0], addr srcBmp[0], byteCount)
  else:
    for i in 0 ..< byteCount: eng.scratchBuf[i] = 0'u8
    if not gotFt:
      srcBmp.setLen(int(rawW * bh))
      stbttMakeCodepointBitmap(info, addr srcBmp[0], cint(rawW), cint(bh),
                               cint(rawW), cfloat(scale), cfloat(scale), cint(codepoint))
    for r in 0 ..< int(bh):
      let shift = if shearPad > 0'i32: int(round(float32(int(bh) - 1 - r) * 0.22'f32)) else: 0
      for c in 0 ..< int(rawW):
        let dstC = c + shift
        if dstC < 0 or dstC >= int(bw):
          continue
        for ch in 0 ..< bpp:
          let v = srcBmp[(r * int(rawW) + c) * bpp + ch]
          let dstIdx = (r * int(bw) + dstC) * bpp + ch
          if v > eng.scratchBuf[dstIdx]:
            eng.scratchBuf[dstIdx] = v
          if boldPad > 0'i32:
            let boosted = uint8(min(255, int(round(float32(v) * 0.72'f32))))
            for step in 1 .. int(boldPad):
              if dstC + step < int(bw):
                let bIdx = (r * int(bw) + dstC + step) * bpp + ch
                if boosted > eng.scratchBuf[bIdx]:
                  eng.scratchBuf[bIdx] = boosted
  if eng.lcdMode and bpp == 1:
    ## Grayscale glyph inside the RGBA atlas: expand (cov,cov,cov,255).
    var rgba = newSeq[uint8](int(bw * bh * 4))
    for i in 0 ..< int(bw * bh):
      let v = eng.scratchBuf[i]
      rgba[i * 4 + 0] = v; rgba[i * 4 + 1] = v; rgba[i * 4 + 2] = v; rgba[i * 4 + 3] = 255'u8
    eng.scratchBuf = rgba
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
    advanceLogical: advLogical,
    gy: gy
  )
  eng.glyphs[key] = entry
  result = entry

include ./font_metrics_inc
proc cachedGlyphCount*(eng: FontEngine): int =
  eng.glyphs.len
