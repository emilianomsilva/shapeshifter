## FreeType hinted glyph rasterization and metrics helpers.
## Layer 3 (backends): imports sibling font modules and std/* ONLY.

import std/math
import ./[font_ft_color, font_ft_hinter_types, font_ft_types]

export font_ft_types

proc rasterizeHintedGlyphId*(h: FtHinter; faceIdx: int; glyphId: uint32;
                             pxHeight: int32; bold: bool;
                             offX, offY, bw, bh: var int32;
                             outPixels: var seq[uint8]; didEmbolden: var bool;
                             wasLcd: var bool; phase: int32 = 0'i32;
                             lcd: bool = false; bgr: bool = false): bool =
  ## Rasterizes glyph `glyphId` (grayscale, LCD subpixel, or BGRA color emoji).
  didEmbolden = false
  wasLcd = false
  if h != nil: (h.lastWasColor = false; h.lastDidShear = false)
  if h == nil or faceIdx < 0 or faceIdx > h.faces.high or pxHeight <= 0'i32: return false
  let face = h.faces[faceIdx]
  if face == nil: return false
  let gIdx = cuint(glyphId)
  if gIdx == 0'u32: return false
  h.ensureFacePx(faceIdx, pxHeight)
  var transformSet = false
  if (phase > 0'i32 or h.wantShear) and h.setTransform != nil:
    let xy = if h.wantShear: clong(0.22 * 65536.0) else: 0
    var mat = FtMatrixObj(xx: 1 shl 16, xy: xy, yx: 0, yy: 1 shl 16)
    var delta = FtVectorObj(x: clong(phase) * 16, y: 0)
    h.setTransform(face, addr mat, addr delta)
    transformSet = true; h.lastDidShear = h.wantShear
  defer:
    if transformSet:
      var ident2 = FtMatrixObj(xx: 1 shl 16, xy: 0, yx: 0, yy: 1 shl 16)
      var zero = FtVectorObj(x: 0, y: 0)
      h.setTransform(face, addr ident2, addr zero)
  let faceHdr = cast[ptr FtFaceRecHeader](face)
  let loadFlags = (if lcd: FtLoadTargetLcd else: h.hintLoad) or FtLoadColor
  if bold and h.emboldenSlot != nil and h.renderGlyph != nil:
    if h.loadGlyph(face, gIdx, loadFlags) != 0:
      return false
    let slotRaw = faceHdr.glyph
    if slotRaw == nil: return false
    h.emboldenSlot(slotRaw)
    let renderMode: cint = if lcd: FtRenderModeLcd.cint else: 0.cint
    if h.renderGlyph(slotRaw, renderMode) != 0:
      return false
    didEmbolden = true
  else:
    if h.loadGlyph(face, gIdx, FtLoadRender or loadFlags) != 0:
      return false
  let slotPtr = faceHdr.glyph
  if slotPtr == nil: return false
  let slot = cast[ptr FtGlyphSlotRecHeader](slotPtr)
  let bmp = slot.bitmap
  if bmp.pixelMode == FtPixelModeBgra:
    h.lastWasColor = true
    let rawBw = int32(bmp.width)
    let rawBh = int32(bmp.rows)
    if rawBw <= 0'i32 or rawBh <= 0'i32 or rawBw > 8192'i32 or rawBh > 8192'i32 or bmp.buffer == nil:
      bw = 0'i32; bh = 0'i32; outPixels.setLen(0); return true
    let targetH = if rawBh > pxHeight + 4'i32: max(1'i32, pxHeight) else: rawBh
    let targetW = if targetH != rawBh: max(1'i32, int32(round(float32(rawBw) * float32(targetH) / float32(rawBh)))) else: rawBw
    let sc = float32(targetH) / float32(rawBh)
    offX = int32(round(float32(slot.bitmapLeft) * sc))
    offY = -int32(round(float32(slot.bitmapTop) * sc))
    bw = targetW; bh = targetH
    convertAndScaleBgraToRgba(cast[uint](bmp.buffer), bmp.pitch, rawBw, rawBh, targetW, targetH, outPixels)
    return true
  if lcd and bmp.pixelMode == FtPixelModeLcd:
    ## Subpixel coverage bitmap: 1 byte per subpixel, 3x logical width.
    ## Convert to RGBA texels (R,G,B coverages from consecutive bytes).
    wasLcd = true
    offX = int32(slot.bitmapLeft)
    offY = -int32(slot.bitmapTop)
    bw = int32((int32(bmp.width) + 2'i32) div 3'i32)
    bh = int32(bmp.rows)
    if bw <= 0'i32 or bh <= 0'i32 or bw > 8192'i32 or bh > 8192'i32 or bmp.buffer == nil:
      outPixels.setLen(0)
      return true
    outPixels.setLen(int(bw * bh * 4))
    let pitchAbsL = abs(bmp.pitch)
    let srcBaseL = cast[uint](bmp.buffer)
    for r in 0 ..< int(bh):
      let srcRowL = if bmp.pitch < 0'i32: int(bh) - 1 - r else: r
      let rowPtrL = cast[ptr UncheckedArray[uint8]](srcBaseL + uint(srcRowL * pitchAbsL))
      for cIdx in 0 ..< int(bw):
        let srcIdx = cIdx * 3
        let dstIdx = (r * int(bw) + cIdx) * 4
        if bgr:
          outPixels[dstIdx + 0] = rowPtrL[srcIdx + 2]
          outPixels[dstIdx + 1] = rowPtrL[srcIdx + 1]
          outPixels[dstIdx + 2] = rowPtrL[srcIdx]
        else:
          outPixels[dstIdx + 0] = rowPtrL[srcIdx]
          outPixels[dstIdx + 1] = rowPtrL[srcIdx + 1]
          outPixels[dstIdx + 2] = rowPtrL[srcIdx + 2]
        outPixels[dstIdx + 3] = 255'u8
    return true
  if bmp.pixelMode != 2'u8: return false # 8-bit grayscale FT_PIXEL_MODE_GRAY
  offX = int32(slot.bitmapLeft)
  offY = -int32(slot.bitmapTop)
  bw = int32(bmp.width)
  bh = int32(bmp.rows)
  if bw <= 0'i32 or bh <= 0'i32 or bw > 8192'i32 or bh > 8192'i32 or bmp.buffer == nil:
    outPixels.setLen(0)
    return true
  outPixels.setLen(int(bw * bh))
  let pitchAbs = abs(bmp.pitch)
  let srcBase = cast[uint](bmp.buffer)
  for r in 0 ..< int(bh):
    let srcRow = if bmp.pitch < 0'i32: int(bh) - 1 - r else: r
    let rowPtr = cast[pointer](srcBase + uint(srcRow * pitchAbs))
    copyMem(addr outPixels[r * int(bw)], rowPtr, int(bw))
  result = true

proc rasterizeHintedGlyph*(h: FtHinter; faceIdx: int; codepoint, pxHeight: int32;
                           bold: bool; offX, offY, bw, bh: var int32;
                           outPixels: var seq[uint8]; didEmbolden: var bool;
                           wasLcd: var bool; phase: int32 = 0'i32;
                           lcd: bool = false; bgr: bool = false): bool =
  didEmbolden = false
  wasLcd = false
  if h == nil or faceIdx < 0 or faceIdx > h.faces.high or pxHeight <= 0'i32: return false
  let face = h.faces[faceIdx]
  if face == nil: return false
  let gIdx = h.getCharIdx(face, culong(codepoint))
  if gIdx == 0'u32: return false
  result = rasterizeHintedGlyphId(h, faceIdx, uint32(gIdx), pxHeight, bold,
                                  offX, offY, bw, bh, outPixels, didEmbolden,
                                  wasLcd, phase, lcd, bgr)

proc ftGlyphIndex*(h: FtHinter; faceIdx: int32; codepoint: int32): int32 {.gcsafe, raises: [].} =
  ## Glyph index for a codepoint in a registered face (0 = missing/unavailable).
  if h == nil or h.getCharIdx == nil or faceIdx < 0 or faceIdx > h.faces.high:
    return 0'i32
  let face = h.faces[int(faceIdx)]
  if face == nil: return 0'i32
  result = int32(h.getCharIdx(face, culong(codepoint)))

proc ftAdvanceLogical*(h: FtHinter; faceIdx: int32; codepoint: int32;
                       pxHeight: int32): float32 {.gcsafe, raises: [].} =
  ## Horizontal advance in pixels at pxHeight via FreeType metrics (26.6 fixed).
  ## Used for faces stb_truetype cannot parse (e.g. CFF/TTC collections).
  if h == nil or h.loadGlyph == nil or faceIdx < 0 or faceIdx > h.faces.high or pxHeight <= 0'i32:
    return 0.0'f32
  let face = h.faces[int(faceIdx)]
  if face == nil: return 0.0'f32
  let gIdx = h.getCharIdx(face, culong(codepoint))
  if gIdx == 0'u32: return 0.0'f32
  h.ensureFacePx(faceIdx, pxHeight)
  ## AUDIT IMP-09e: load with the rasterizer's hint target (light by default).
  ## Flags 0 meant full hinting, so FT-only advances drifted from the glyphs.
  if h.loadGlyph(face, gIdx, h.hintLoad) != 0: return 0.0'f32
  let faceHdr = cast[ptr FtFaceRecHeader](face)
  let slotPtr = faceHdr.glyph
  if slotPtr == nil: return 0.0'f32
  let slot = cast[ptr FtGlyphSlotRecHeader](slotPtr)
  result = float32(slot.advance.x) / 64.0'f32
  if result > float32(pxHeight) * 2.5'f32:
    result = float32(pxHeight) * 1.15'f32

proc ftFaceMetrics*(h: FtHinter; faceIdx: int32; pxHeight: int32):
    tuple[ascent, descent, underlinePos, underlineThickness: float32] {.gcsafe, raises: [].} =
  ## Face vertical metrics in px at EM size pxHeight (ADR-016 TextMetrics).
  ## FT_Face ascender/descender/underline fields are in font units.
  result = (0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32)
  if h == nil or h.setPixelSizes == nil or faceIdx < 0 or faceIdx > h.faces.high or pxHeight <= 0'i32:
    return result
  let face = h.faces[int(faceIdx)]
  if face == nil: return result
  h.ensureFacePx(faceIdx, pxHeight)
  let faceHdr = cast[ptr FtFaceRecHeader](face)
  let upem = max(1, int32(faceHdr.unitsPerEm))
  let sc = float32(pxHeight) / float32(upem)
  result = (float32(faceHdr.ascender) * sc, float32(faceHdr.descender) * sc,
            float32(faceHdr.underlinePosition) * sc, float32(faceHdr.underlineThickness) * sc)

