## Cached face resolution + HarfBuzz shaping for the font engine.
## Layer 3 (backends): imports contracts/*, sibling font modules and std/* ONLY.

import std/[os, strutils, tables, unicode]
import ./[font_cache_types, font_faces, font_harfbuzz, font_stb_ffi, font_types]

const
  FaceCacheMax = 4096
  ShapeCacheMax = 512

proc faceForRequestRaw(eng: FontEngine; cp: int32; weight: int32; mono: bool;
                       italic: bool): FaceReq =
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

proc faceForRequest*(eng: FontEngine; cp: int32; weight: int32; mono: bool;
                    italic = false): FaceReq {.gcsafe, raises: [].} =
  let key = FaceReqKey(cp: cp, weight: weight, mono: mono, italic: italic)
  try:
    if key in eng.faceCache:
      return eng.faceCache.getOrDefault(key)
    result = faceForRequestRaw(eng, cp, weight, mono, italic)
    if eng.faceCache.len >= FaceCacheMax: eng.faceCache.clear()
    eng.faceCache[key] = result
  except CatchableError:
    result = faceForRequestRaw(eng, cp, weight, mono, italic)

proc enableHarfBuzz*(eng: FontEngine): bool =
  ## Phase 2: lazily create the HarfBuzz shaper over this engine's embedded
  ## faces (regular/bold/mono slots). Returns false when libharfbuzz or
  ## FreeType is unavailable; callers keep the stb path (deterministic).
  if eng == nil: return false
  if getEnv("SHAPESHIFTER_HARFBUZZ").toLowerAscii() in ["0", "false", "off"]:
    eng.hbOn = false
    return false
  if eng.hbEng != nil:
    eng.hbOn = true
    return true
  try:
    eng.hbEng = initHbFontEngine(eng.regBytes, eng.boldBytes, eng.monoBytes, @[])
    eng.hbOn = eng.hbEng != nil
  except CatchableError:
    eng.hbEng = nil
    eng.hbOn = false
  result = eng.hbOn

func isRtlCp(cp: int32): bool {.inline.} =
  (cp >= 0x0590'i32 and cp <= 0x08FF'i32) or
    (cp >= 0xFB1D'i32 and cp <= 0xFDFF'i32) or
    (cp >= 0xFE70'i32 and cp <= 0xFEFF'i32) or
    (cp >= 0x10800'i32 and cp <= 0x10FFF'i32) or
    (cp >= 0x1E800'i32 and cp <= 0x1EFFF'i32)

func isStrongLtrCp(cp: int32): bool {.inline.} =
  (cp >= 0x0041'i32 and cp <= 0x005A'i32) or
    (cp >= 0x0061'i32 and cp <= 0x007A'i32) or
    (cp >= 0x00C0'i32 and cp <= 0x02AF'i32) or
    (cp >= 0x0370'i32 and cp <= 0x058F'i32) or
    (cp >= 0x0900'i32 and cp <= 0x1FFF'i32) or
    (cp >= 0x3040'i32 and cp <= 0xD7AF'i32)

proc hbFaceForFaceIdx(eng: FontEngine; faceIdx: int32): int =
  if eng.hbEng == nil: return -1
  if faceIdx == 0'i32: return 0
  if faceIdx == 1'i32:
    return if eng.hbEng.boldFaceIdx >= 0: eng.hbEng.boldFaceIdx else: 0
  if faceIdx == 2'i32:
    return if eng.hbEng.monoFaceIdx >= 0: eng.hbEng.monoFaceIdx else: 0
  if faceIdx >= 100'i32 and faceIdx < 200'i32:
    let ni = int(faceIdx - 100'i32)
    if ni >= 0 and ni <= eng.namedFaces.high:
      if eng.namedFaces[ni].hbFaceIdx < 0'i32 and eng.namedFaces[ni].holder != nil:
        eng.namedFaces[ni].hbFaceIdx = int32(addMemFacePublic(eng.hbEng, eng.namedFaces[ni].holder[]))
      return int(eng.namedFaces[ni].hbFaceIdx)
  if faceIdx >= 200'i32:
    let fi = int(faceIdx - 200'i32)
    if fi >= 0 and fi <= eng.fallbackBytes.high:
      while eng.fallbackHbIdx.len <= fi:
        eng.fallbackHbIdx.add(-1'i32)
      if eng.fallbackHbIdx[fi] < 0'i32 and eng.fallbackBytes[fi] != nil:
        eng.fallbackHbIdx[fi] = int32(addMemFacePublic(eng.hbEng, eng.fallbackBytes[fi][]))
      return int(eng.fallbackHbIdx[fi])
  result = 0

proc shapeRunCached*(eng: FontEngine; text: string; fontSize: float32;
                     fontWeight: int32; mono: bool; italic = false):
    ref seq[ShapedGlyph] =
  ## Cached HarfBuzz-shaped run view. Returns nil when shaping is disabled/empty.
  try:
    if eng == nil or not eng.hbOn or text.len == 0: return nil
    if eng.hbEng == nil and not eng.enableHarfBuzz(): return nil
    let fsBits = cast[uint32](fontSize)
    let h = shapeKeyHash(text, fsBits, fontWeight, mono, italic, eng.faceGen)
    let existing = addr eng.shapeCache.mgetOrPut(h, @[])
    for entry in existing[]:
      if entry.fontSizeBits == fsBits and entry.fontWeight == fontWeight and
         entry.mono == mono and entry.italic == italic and
         entry.faceGen == eng.faceGen and entry.text == text:
        return entry.shaped
    var holder = new(seq[ShapedGlyph])
    var runs: seq[tuple[text: string, rtl: bool, faceIdx: int32]] = @[]
    var curRtl = false
    var curSet = false
    var curFaceIdx = -1'i32
    var firstStrongRtl = false
    var sawStrong = false
    var runStart = 0
    var idx = 0
    while idx < text.len:
      let start = idx
      var r: Rune
      fastRuneAt(text, idx, r, true)
      let cp = int32(r)
      let rRtl = isRtlCp(cp)
      let rLtr = isStrongLtrCp(cp)
      let rFace = if cp <= 32'i32 and curFaceIdx >= 0'i32: curFaceIdx
                  else: faceForRequest(eng, cp, fontWeight, mono, italic).faceIdx
      if not sawStrong and (rRtl or rLtr):
        firstStrongRtl = rRtl
        sawStrong = true
      if not curSet:
        curFaceIdx = rFace
        if rRtl or rLtr:
          curRtl = rRtl
          curSet = true
      elif (rRtl and not curRtl) or (rLtr and curRtl) or rFace != curFaceIdx:
        if start > runStart:
          runs.add((text[runStart ..< start], curRtl, curFaceIdx))
        curRtl = rRtl
        curFaceIdx = rFace
        runStart = start
    if text.len > runStart:
      runs.add((text[runStart ..< text.len], curRtl, curFaceIdx))
    if firstStrongRtl and runs.len > 1:
      var rev: seq[tuple[text: string, rtl: bool, faceIdx: int32]] = @[]
      for i in countdown(runs.high, 0):
        rev.add(runs[i])
      runs = rev
    for run in runs:
      let hbIdx = eng.hbFaceForFaceIdx(run.faceIdx)
      if hbIdx < 0:
        holder[] = @[]
        break
      let shaped = eng.hbEng.shapeWithFaceCached(hbIdx, run.text, fontSize, rtl = run.rtl)
      var anyNonZero = false
      if shaped != nil:
        for i in 0 .. shaped[].high:
          if shaped[][i].glyphId != 0'u32: anyNonZero = true
          var sg = shaped[][i]
          sg.faceIdx = int(run.faceIdx)
          holder[].add(sg)
      if not anyNonZero and shaped != nil and shaped[].len > 0:
        holder[] = @[]
        break
    if eng.shapeCacheCount >= ShapeCacheMax:
      eng.shapeCache.clear()
      eng.shapeCacheCount = 0
    let bucket = addr eng.shapeCache.mgetOrPut(h, @[])
    bucket[].add(ShapeCacheEntry(text: text, fontSizeBits: fsBits,
      fontWeight: fontWeight, mono: mono, italic: italic,
      faceGen: eng.faceGen, shaped: holder))
    inc eng.shapeCacheCount
    result = holder
  except CatchableError:
    result = nil

proc shapeRun*(eng: FontEngine; text: string; fontSize: float32;
               fontWeight: int32; mono: bool; italic = false): seq[ShapedGlyph] =
  ## HarfBuzz-shaped run (GPOS kerning, ligatures, and Arabic/RTL joining)
  ## against the rasterizer's resolved face, or @[] when shaping is disabled.
  ## The shaped result is cached per text/font/face-generation; renderers use
  ## shapeRunCached to avoid copying the cached sequence.
  let cached = shapeRunCached(eng, text, fontSize, fontWeight, mono, italic)
  if cached != nil: result = cached[]
  else: result = @[]

