## UTF-8 font shaper/rasterizer and 2048x2048 lazy shelf-packed glyph atlas.
## Layer 3 (backends): imports contracts/i18n_types ONLY; embeds src/vendor/stb_truetype.h.

import std/[math, os, tables]
import ./[font_cache_types, font_config, font_faces, font_ft_hinter, font_glyph_pack,
          font_metrics, font_shape_cache, font_stb_ffi, font_types]

export font_types, font_metrics, font_shape_cache

{.passc: "-I\"" & VendorDir & "\"".}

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
    faceCache: initTable[FaceReqKey, FaceReq](),
    vmetricsCache: initTable[VMetricsKey, tuple[ascent, descent: float32]](),
    shapeCache: initTable[uint64, seq[ShapeCacheEntry]](), shapeCacheCount: 0,
    faceGen: 0'u32,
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

proc registerNamedFont*(eng: FontEngine; family: string; weight: int32;
                        fontBytes: string; isMono = false; isItalic = false): bool =
  ## Registers a named family/weight face (CFF OTF ok: stb metrics + FT raster).
  if eng == nil or fontBytes.len == 0: return false
  var holder = new(string)
  holder[] = fontBytes
  registerNamedFace(eng, family, weight, holder, isMono, isItalic)

proc setAtlasCallbacks*(eng: FontEngine; onUpload: GlyphUploadProc;
                        onClear: AtlasClearProc) =
  eng.onUpload = onUpload
  eng.onClear = onClear
  eng.glyphs.clear()
  eng.bandIdx = 0'i32
  eng.cursorX = 1'i32
  eng.cursorY = 1'i32
  eng.rowHeight = 0'i32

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

  let pads = glyphPadding(eng, synthBold, ftDidBold, italic, req.realItalic, gotFt, rawW, bh, safeDpi)
  let boldPad = pads.boldPad
  let shearPad = pads.shearPad
  let bw = rawW + boldPad + shearPad

  if rawW <= 0'i32 or bh <= 0'i32 or bw >= AtlasSize - 2'i32 or bh >= AtlasBandHeight - 2'i32:
    let emptyEntry = GlyphEntry(
      u0: 0.0'f32, v0: 0.0'f32, u1: 0.0'f32, v1: 0.0'f32,
      offX: ix0, offY: iy0, bmpW: 0'i32, bmpH: 0'i32, advanceLogical: advLogical
    )
    eng.glyphs[key] = emptyEntry; return emptyEntry

  result = packGlyphBitmap(eng, key, ix0, iy0, rawW, bh, boldPad, shearPad, srcBmp,
                           gotFt, ftDidBold, wasLcd, synthBold, italic, req.realItalic,
                           advLogical, safeDpi, info, codepoint, scale)

proc cachedGlyphCount*(eng: FontEngine): int =
  eng.glyphs.len
