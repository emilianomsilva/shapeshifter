## Software-renderer clip/layer/blend primitives (split from render_software for the audit line cap).
## Layer 3 (backends): imports contracts/*, ./visual_math, std/math ONLY.

import std/math
import contracts/geometry
import ./visual_math

type
  SoftwareSurface* = object
    width*: int32
    height*: int32
    rgba*: seq[uint8]

  SoftClip* = object
    rect*: Rect
    radii*: CornerRadii
    hasRadii*: bool
    rounded*: seq[tuple[rect: Rect, radii: CornerRadii]]

  SoftLayer* = object
    savedRgba*: seq[uint8]
    rect*: Rect
    radii*: CornerRadii
    hasRadii*: bool
    opacity*: float32
    blurRadius*: float32

const
  SrgbToLinLut: array[256, float32] = block:
    var t: array[256, float32]
    for i in 0 .. 255:
      let c = float32(i) / 255.0'f32
      t[i] = if c <= 0.04045'f32: c / 12.92'f32 else: pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)
    t

  LinToSrgbLut: array[4096, float32] = block:
    var t: array[4096, float32]
    for i in 0 .. 4095:
      let c = float32(i) / 4095.0'f32
      let s = if c <= 0.0031308'f32: c * 12.92'f32
              else: pow(c, 1.0'f32 / 2.4'f32) * 1.055'f32 - 0.055'f32
      t[i] = s * 255.0'f32
    t

func srgbToLinear01*(v: float32): float32 {.inline.} =
  ## Phase 3 / IMP-22: exact O(1) LUT for integer byte inputs; fallback for fractional.
  let iv = int(v)
  if float32(iv) == v and iv >= 0 and iv <= 255:
    return SrgbToLinLut[iv]
  let c = clamp(v / 255.0'f32, 0.0'f32, 1.0'f32)
  if c <= 0.04045'f32: c / 12.92'f32
  else: pow((c + 0.055'f32) / 1.055'f32, 2.4'f32)

func linearToSrgb255*(v: float32): float32 {.inline.} =
  ## Phase 3 / IMP-22: 4096-entry LUT inverse EOTF (zero per-pixel pow).
  let idx = clamp(int(v * 4095.0'f32 + 0.5'f32), 0, 4095)
  result = LinToSrgbLut[idx]

func blendPxMode*(dst: var seq[uint8]; w, x, y: int32; r, g, b, alpha: float32; mode: int32) {.inline.} =
  ## mode mirrors DrawCmd.blend / GL blendFunc triples (Phase 18.1):
  ## 0 normal SRC_ALPHA/ONE_MINUS_SRC_ALPHA, 1 additive SRC_ALPHA/ONE,
  ## 2 multiply DST_COLOR/ZERO alpha-composited over the destination.
  ## Phase 3: all color math happens in LINEAR light (exact sRGB EOTF on
  ## source and destination, inverse EOTF on write); alpha is not gamma
  ## coded. Opaque (a=1) pixels round-trip to their exact input bytes.
  if alpha <= 0.001'f32: return
  let a = clamp(alpha, 0.0'f32, 1.0'f32)
  let off = (int(y) * int(w) + int(x)) * 4
  let inv = 1.0'f32 - a
  let s0 = srgbToLinear01(r); let s1 = srgbToLinear01(g); let s2 = srgbToLinear01(b)
  let d0 = srgbToLinear01(float32(dst[off + 0]))
  let d1 = srgbToLinear01(float32(dst[off + 1]))
  let d2 = srgbToLinear01(float32(dst[off + 2]))
  var o0 = s0 * a + d0 * inv
  var o1 = s1 * a + d1 * inv
  var o2 = s2 * a + d2 * inv
  var outA = 255.0'f32 * (a + (float32(dst[off + 3]) / 255.0'f32) * inv)
  if mode == 1'i32:
    o0 = s0 * a + d0; o1 = s1 * a + d1; o2 = s2 * a + d2
    outA = 255.0'f32 * a + float32(dst[off + 3])
  elif mode == 2'i32:
    # GL DST_COLOR/ZERO in linear space: rgb = src*dst, a = srcA*dstA.
    o0 = d0 * s0
    o1 = d1 * s1
    o2 = d2 * s2
    outA = a * float32(dst[off + 3])
  dst[off + 0] = uint8(clamp(int(round(linearToSrgb255(o0))), 0, 255))
  dst[off + 1] = uint8(clamp(int(round(linearToSrgb255(o1))), 0, 255))
  dst[off + 2] = uint8(clamp(int(round(linearToSrgb255(o2))), 0, 255))
  dst[off + 3] = uint8(clamp(int(round(outA)), 0, 255))

func blendPx*(dst: var seq[uint8]; w, x, y: int32; r, g, b, alpha: float32) {.inline.} =
  blendPxMode(dst, w, x, y, r, g, b, alpha, 0'i32)

func smoothstep01*(e0, e1, x: float32): float32 {.inline.} =
  let t = clamp((x - e0) / max(0.0001'f32, e1 - e0), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func clipBounds*(clip: SoftClip; surfW, surfH: int32): tuple[x0, y0, x1, y1: int32] =
  let clipRect = clip.rect
  (max(0'i32, int32(floor(clipRect.x))), max(0'i32, int32(floor(clipRect.y))),
   min(surfW, int32(ceil(clipRect.x + clipRect.w))), min(surfH, int32(ceil(clipRect.y + clipRect.h))))

func clipMaskAt*(clip: SoftClip; sx, sy: float32): float32 {.inline.} =
  ## ADR-015 rounded clip mask (1 inside, 0 outside, AA band at the SDF edge).
  result = 1.0'f32
  if clip.rounded.len > 0:
    for rc in clip.rounded:
      let hw = rc.rect.w * 0.5'f32; let hh = rc.rect.h * 0.5'f32
      if hw <= 0.0'f32 or hh <= 0.0'f32: return 0.0'f32
      let px = sx - (rc.rect.x + hw); let py = sy - (rc.rect.y + hh)
      result *= 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, sdBox4(px, py, hw, hh, rc.radii))
      if result <= 0.001'f32: return 0.0'f32
  elif clip.hasRadii:
    let hw = clip.rect.w * 0.5'f32; let hh = clip.rect.h * 0.5'f32
    if hw <= 0.0'f32 or hh <= 0.0'f32: return 0.0'f32
    let px = sx - (clip.rect.x + hw); let py = sy - (clip.rect.y + hh)
    result = 1.0'f32 - smoothstep01(-0.5'f32, 0.5'f32, sdBox4(px, py, hw, hh, clip.radii))


proc blurRegionInPlace*(rgba: var seq[uint8]; w, h: int32; x0, y0, x1, y1: int32; radius: int32) =
  ## Separable box blur restricted to a surface region (layer backdrop blur).
  ## Phase 3: RGB is averaged in linear light; alpha averages in byte space.
  if radius <= 0'i32 or x1 <= x0 or y1 <= y0: return
  var src = rgba
  for pass in 0 .. 1:
    var dst = src
    for y in y0 ..< y1:
      for x in x0 ..< x1:
        var acc: array[4, float32]
        var cnt = 0.0'f32
        if pass == 0:
          for dx in -radius .. radius:
            let xx = clamp(x + dx, x0, x1 - 1)
            let off = (int(y) * int(w) + int(xx)) * 4
            for ch in 0 .. 2: acc[ch] += srgbToLinear01(float32(src[off + ch]))
            acc[3] += float32(src[off + 3])
            cnt += 1.0'f32
        else:
          for dy in -radius .. radius:
            let yy = clamp(y + dy, y0, y1 - 1)
            let off = (int(yy) * int(w) + int(x)) * 4
            for ch in 0 .. 2: acc[ch] += srgbToLinear01(float32(src[off + ch]))
            acc[3] += float32(src[off + 3])
            cnt += 1.0'f32
        let off = (int(y) * int(w) + int(x)) * 4
        for ch in 0 .. 2:
          dst[off + ch] = uint8(clamp(int(round(linearToSrgb255(acc[ch] / cnt))), 0, 255))
        dst[off + 3] = uint8(clamp(int(round(acc[3] / cnt)), 0, 255))
    src = dst
  rgba = src

proc rasterPathEvenOdd*(surf: var SoftwareSurface; clip: SoftClip; pts: openArray[float32];
                       col: Color; blend: int32) =
  ## ADR-015 even-odd fill: per-pixel ray-cast parity (GL path approximates
  ## with nonzero triangulation; see render_gl.emitPath).
  if col.a == 0'u8 or pts.len < 6: return
  let n = pts.len div 2
  var minX = pts[0]; var maxX = pts[0]; var minY = pts[1]; var maxY = pts[1]
  for i in 1 ..< n:
    minX = min(minX, pts[i * 2]); maxX = max(maxX, pts[i * 2])
    minY = min(minY, pts[i * 2 + 1]); maxY = max(maxY, pts[i * 2 + 1])
  let cb = clipBounds(clip, surf.width, surf.height)
  let x0 = max(cb.x0, int32(floor(minX))); let x1 = min(cb.x1, int32(ceil(maxX)))
  let y0 = max(cb.y0, int32(floor(minY))); let y1 = min(cb.y1, int32(ceil(maxY)))
  let fa = float32(col.a) / 255.0'f32
  for y in y0 ..< y1:
    let py = float32(y) + 0.5'f32
    for x in x0 ..< x1:
      let px = float32(x) + 0.5'f32
      var crossings = 0
      for i in 0 ..< n:
        let j = (i + 1) mod n
        let ax = pts[i * 2]; let ay = pts[i * 2 + 1]
        let bx = pts[j * 2]; let by = pts[j * 2 + 1]
        if (ay > py) != (by > py):
          let xi = ax + (py - ay) * (bx - ax) / (by - ay)
          if px < xi:
            inc crossings
      if crossings mod 2 == 1:
        let cm = clipMaskAt(clip, px, py)
        if cm > 0.001'f32:
          surf.rgba.blendPxMode(surf.width, x, y, float32(col.r), float32(col.g),
                                float32(col.b), fa * cm, blend)

proc popOneSoftwareLayer*(surf: var SoftwareSurface; layerStack: var seq[SoftLayer];
                          clipStack: var seq[SoftClip]; logicalW, logicalH: int32) =
  ## ADR-015 group composite: restore the saved backdrop (optionally blurred),
  ## then blend the layer content over it once at group opacity. No-op when
  ## the layer stack is empty. Pops the layer's clip entry as well.
  if layerStack.len == 0: return
  let st = layerStack.pop()
  if clipStack.len > 0: discard clipStack.pop()
  let content = surf.rgba
  surf.rgba = st.savedRgba
  let region = if st.rect.w > 0.0'f32 and st.rect.h > 0.0'f32: st.rect
               else: Rect(x: 0.0'f32, y: 0.0'f32, w: float32(logicalW), h: float32(logicalH))
  let rx0 = clamp(int32(floor(region.x)), 0'i32, surf.width)
  let ry0 = clamp(int32(floor(region.y)), 0'i32, surf.height)
  let rx1 = clamp(int32(ceil(region.x + region.w)), 0'i32, surf.width)
  let ry1 = clamp(int32(ceil(region.y + region.h)), 0'i32, surf.height)
  if st.blurRadius > 0.0'f32:
    blurRegionInPlace(surf.rgba, surf.width, surf.height, rx0, ry0, rx1, ry1,
                      max(1'i32, int32(ceil(st.blurRadius))))
  let regionClip = SoftClip(rect: region, radii: st.radii, hasRadii: st.hasRadii)
  for yy in ry0 ..< ry1:
    for xx in rx0 ..< rx1:
      let off = (int(yy) * int(surf.width) + int(xx)) * 4
      let srcA = float32(content[off + 3]) / 255.0'f32 * clamp(st.opacity, 0.0'f32, 1.0'f32) *
                 clipMaskAt(regionClip, float32(xx) + 0.5'f32, float32(yy) + 0.5'f32)
      if srcA > 0.001'f32:
        blendPxMode(surf.rgba, surf.width, xx, yy,
                    float32(content[off + 0]), float32(content[off + 1]),
                    float32(content[off + 2]), srcA, 0'i32)

