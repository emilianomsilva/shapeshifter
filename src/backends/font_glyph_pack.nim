## Shared glyph atlas shelf-packing, band eviction, and bitmap upload.
## Layer 3 (backends): imports sibling font modules and std/* ONLY.

import std/[math, tables]
import ./[font_stb_ffi, font_types]

func bandTopY*(eng: FontEngine): int32 {.inline.} =
  eng.bandIdx * AtlasBandHeight

proc evictAtlasBand*(eng: FontEngine; idx: int32) =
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
proc glyphPadding*(eng: FontEngine; synthBold, ftDidBold, italic, realItalic: bool;
                   gotFt: bool; rawW, bh: int32; safeDpi: float32):
                   tuple[boldPad, shearPad: int32] =
  result.boldPad =
    if synthBold and not ftDidBold and rawW > 0'i32 and bh > 0'i32:
      max(1'i32, int32(round(safeDpi)))
    else: 0'i32
  result.shearPad =
    if italic and not realItalic and
       (not gotFt or eng.ftHinter == nil or not eng.ftHinter.lastDidShear) and bh > 0'i32:
      int32(ceil(float32(bh) * 0.22'f32))
    else: 0'i32

proc packGlyphBitmap*(eng: FontEngine; key: GlyphKey; ix0, iy0, rawW, bh, boldPad,
                      shearPad: int32; srcBmp: var seq[uint8]; gotFt, ftDidBold,
                      wasLcd, synthBold, italic, realItalic: bool;
                      advLogical, safeDpi: float32; info: ptr StbttFontInfo = nil;
                      codepoint: int32 = 0; scale: float32 = 0.0'f32): GlyphEntry =
  ## Shelf-packs a rasterized/stb bitmap with synth-bold/shear padding, optional
  ## LCD expansion, upload callback, and glyph table insertion.
  let bw = rawW + boldPad + shearPad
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

