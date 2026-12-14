## BGRA color-emoji bitmap conversion and bilinear downsampling (Layer 3 backends).

import std/math

proc convertAndScaleBgraToRgba*(srcBase: uint; pitch: int32; bw, bh, targetW, targetH: int32;
                                outPixels: var seq[uint8]) =
  ## Converts FreeType FT_PIXEL_MODE_BGRA (premultiplied) to straight RGBA8,
  ## downsampling fixed-strike emoji bitmaps (e.g. NotoColorEmoji 136x128) to targetW x targetH.
  if bw <= 0'i32 or bh <= 0'i32 or targetW <= 0'i32 or targetH <= 0'i32 or srcBase == 0'u:
    outPixels.setLen(0); return
  var srcRgba = newSeq[uint8](int(bw * bh * 4))
  let pitchAbs = abs(pitch)
  for r in 0 ..< int(bh):
    let srcRow = if pitch < 0'i32: int(bh) - 1 - r else: r
    let rowPtr = cast[ptr UncheckedArray[uint8]](srcBase + uint(srcRow * pitchAbs))
    for c in 0 ..< int(bw):
      let s = c * 4
      let d = (r * int(bw) + c) * 4
      let a = rowPtr[s + 3]
      var rr = int(rowPtr[s + 2])
      var gg = int(rowPtr[s + 1])
      var bb = int(rowPtr[s + 0])
      if a > 0'u8 and a < 255'u8:
        rr = min(255, (rr * 255) div int(a))
        gg = min(255, (gg * 255) div int(a))
        bb = min(255, (bb * 255) div int(a))
      srcRgba[d + 0] = uint8(rr)
      srcRgba[d + 1] = uint8(gg)
      srcRgba[d + 2] = uint8(bb)
      srcRgba[d + 3] = a
  if targetW == bw and targetH == bh:
    outPixels = srcRgba
    return
  outPixels.setLen(int(targetW * targetH * 4))
  let sx = float32(bw) / float32(targetW)
  let sy = float32(bh) / float32(targetH)
  for y in 0 ..< int(targetH):
    let fy = (float32(y) + 0.5'f32) * sy - 0.5'f32
    let y0 = clamp(int(floor(fy)), 0, int(bh) - 1)
    let y1 = min(y0 + 1, int(bh) - 1)
    let wy = clamp(fy - float32(y0), 0.0'f32, 1.0'f32)
    for x in 0 ..< int(targetW):
      let fx = (float32(x) + 0.5'f32) * sx - 0.5'f32
      let x0 = clamp(int(floor(fx)), 0, int(bw) - 1)
      let x1 = min(x0 + 1, int(bw) - 1)
      let wx = clamp(fx - float32(x0), 0.0'f32, 1.0'f32)
      let i00 = (y0 * int(bw) + x0) * 4
      let i10 = (y0 * int(bw) + x1) * 4
      let i01 = (y1 * int(bw) + x0) * 4
      let i11 = (y1 * int(bw) + x1) * 4
      let d = (y * int(targetW) + x) * 4
      for ch in 0 .. 3:
        let top = float32(srcRgba[i00 + ch]) * (1.0'f32 - wx) + float32(srcRgba[i10 + ch]) * wx
        let bot = float32(srcRgba[i01 + ch]) * (1.0'f32 - wx) + float32(srcRgba[i11 + ch]) * wx
        outPixels[d + ch] = uint8(clamp(int(round(top * (1.0'f32 - wy) + bot * wy)), 0, 255))
