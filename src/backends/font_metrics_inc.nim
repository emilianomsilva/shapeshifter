## Text measurer + vertical-metrics exports for font_stb (split for the audit line cap).
## Textually included by font_stb.nim (shares its private scope); not a standalone module.

proc registerFallbackFontBytes*(eng: FontEngine; fontBytes: string) =
  ## Registers an optional fallback TTF (Arabic, CJK, symbols) searched when base face misses a glyph.
  if eng == nil or fontBytes.len == 0: return
  let idx = eng.fallbackBytes.len
  var holder = new(string)
  holder[] = fontBytes
  eng.fallbackBytes.add(holder)
  eng.fallbackInfos.setLen(idx + 1)
  let fbPtr = cast[ptr uint8](addr eng.fallbackBytes[idx][][0])
  if stbttInitFont(addr eng.fallbackInfos[idx], fbPtr, stbttFirstFontOffset(fbPtr)) == 0:
    eng.fallbackBytes.setLen(idx); eng.fallbackInfos.setLen(idx); return
  eng.fallbackFtIdx.add(addMemoryFace(eng.ftHinter, eng.fallbackBytes[idx][]))

proc registerNamedFontFile*(eng: FontEngine; family: string; weight: int32;
                            path: string; isMono = false): bool =
  if eng == nil or not fileExists(path): return false
  var bytes = ""
  try:
    bytes = readFile(path)
  except CatchableError:
    return false
  result = registerNamedFont(eng, family, weight, bytes, isMono)

proc setPrimaryFamily*(eng: FontEngine; family: string) =
  if eng == nil: return
  eng.primaryFamily = toLowerAscii(family)

proc registeredFaceCount*(eng: FontEngine): int {.inline.} =
  if eng == nil: 0 else: eng.namedFaces.len

proc primaryFamilyName*(eng: FontEngine): string {.inline.} =
  if eng == nil: "" else: eng.primaryFamily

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

func hasRtlRune(text: string): bool {.inline.} =
  ## RTL-script guard: HarfBuzz returns visual-order glyphs for RTL runs,
  ## which the per-rune pen loop cannot consume; those keep the stb path.
  for r in runes(text):
    let cp = int32(r)
    if (cp >= 0x0590'i32 and cp <= 0x08FF'i32) or
       (cp >= 0xFB1D'i32 and cp <= 0xFDFF'i32) or
       (cp >= 0xFE70'i32 and cp <= 0xFEFF'i32):
      return true
  result = false

proc shapeRun*(eng: FontEngine; text: string; fontSize: float32;
               fontWeight: int32; mono: bool): seq[ShapedGlyph] =
  ## HarfBuzz-shaped run (GPOS advances/offsets) or @[] when shaping is off
  ## or unavailable. Renderers use it when glyph count == rune count (no
  ## ligature/cluster merges), keeping codepoint rasterization exact.
  if eng == nil or not eng.hbOn or text.len == 0 or hasRtlRune(text):
    return @[]
  ## Face-consistency guard: HarfBuzz only knows the slot faces (regular /
  ## bold / mono byte buffers). When the rasterizer resolves any rune to a
  ## NAMED face (system or embedded weight faces) or a script fallback,
  ## shaped advances would come from a different font than the glyphs and
  ## pen positions drift (measured live: uneven bold letter spacing).
  ## Those runs keep the rasterizer-consistent stb/FT advance path.
  var slotFace = -2'i32
  for r in runes(text):
    let cp = int32(r)
    if cp <= 32'i32: continue
    let reqQ = faceForRequest(eng, cp, fontWeight, mono)
    if reqQ.namedIdx >= 0'i32: return @[]
    if slotFace == -2'i32: slotFace = reqQ.faceIdx
    elif reqQ.faceIdx != slotFace: return @[]
  if slotFace < 0'i32 or slotFace > 2'i32: return @[]
  if eng.hbEng == nil and not eng.enableHarfBuzz():
    return @[]
  try:
    result = eng.hbEng.shapeText(text, fontSize, fontWeight, mono)
  except CatchableError:
    result = @[]

proc getVerticalMetrics*(eng: FontEngine; fontSize: float32;
                         fontWeight: int32; mono = false): tuple[ascent, descent: float32] =
  let req0 = faceForRequest(eng, 0'i32, fontWeight, mono)
  if not req0.stbValid and req0.ftIdx >= 0'i32:
    ## FT-only face (.ttc/CFF): metrics come from FreeType directly (ADR-016).
    let ftm = ftFaceMetrics(eng.ftHinter, req0.ftIdx, max(1'i32, int32(round(fontSize))))
    return (ascent: ftm.ascent, descent: ftm.descent)
  let info = if req0.stbValid: req0.info else: facePtr(eng, fontWeight, mono).info
  let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
  var asc, desc, gap: cint
  stbttGetFontVMetrics(info, addr asc, addr desc, addr gap)
  result = (ascent: float32(asc) * scale, descent: float32(desc) * scale)

proc getKernLogical*(eng: FontEngine; prevCp, cp: int32;
                     fontSize: float32; fontWeight: int32; mono = false): float32 =
  let reqK = faceForRequest(eng, cp, fontWeight, mono)
  if not reqK.stbValid: return 0.0'f32
  let info = reqK.info
  let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
  result = float32(stbttGetCodepointKernAdvance(info, cint(prevCp), cint(cp))) * scale


proc stemDarkeningReport*(eng: FontEngine):
    tuple[verified: bool; delta: int32; propErrors: int32; hintLoad: int32] =
  ## Phase 5 diagnostics: empirical probe result on the regular face plus the
  ## summed FT_Property_Set errors and the resolved hint load flags.
  ## Note: FreeType stem darkening exists only for CFF/autofit/type1 drivers;
  ## TrueType native hinting (embedded Inter TTF) legitimately reports
  ## delta=0 — identical to Cairo/GTK on the same build.
  if eng == nil or eng.ftHinter == nil:
    return (verified: false, delta: 0'i32, propErrors: -1'i32, hintLoad: 0'i32)
  result = (verified: eng.stemDarkeningVerified, delta: eng.stemDarkeningDelta,
            propErrors: eng.ftHinter.stemPropErrors, hintLoad: eng.ftHinter.hintLoad)

proc makeTextMeasurer*(eng: FontEngine): TextMeasurer =
  ## Exports a UTF-8 rune-safe TextMeasurer matching src/contracts/i18n_types.nim.
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): float32 =
    if text.len == 0:
      return 0.0'f32
    ## Phase 2: HarfBuzz advances (GPOS kerning) when shaping is enabled —
    ## layout and renderers share the same shaped advances (Pango parity).
    if eng.hbOn:
      let shaped = eng.shapeRun(text, fontSize, fontWeight, mono)
      ## AUDIT IMP-09e: same guard as the renderers (glyph count == rune count);
      ## ligature/cluster merges fall back to the per-rune advance path so the
      ## measured width always matches the rendered pens.
      if shaped.len > 0 and shaped.len == text.runeLen:
        var shapedTotal = 0.0'f32
        for sg in shaped:
          shapedTotal += sg.xAdvance
        return shapedTotal
    var total = 0.0'f32
    var prevCp = 0'i32
    var hasPrev = false
    for r in runes(text):
      let cp = int32(r)
      let req = faceForRequest(eng, cp, fontWeight, mono)
      let info = req.info
      ## Mirror ensureGlyph: synthetic bold is suppressed for monospace runs.
      let boldExtra = if fontWeight >= 600'i32 and not req.realBold and not mono:
                        max(0.5'f32, fontSize * 0.04'f32) else: 0.0'f32
      if req.stbValid:
        let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
        if hasPrev:
          total += float32(stbttGetCodepointKernAdvance(info, cint(prevCp), cint(cp))) * scale
        var adv, lsb: cint
        stbttGetCodepointHMetrics(info, cint(cp), addr adv, addr lsb)
        total += float32(adv) * scale + boldExtra
      else:
        total += ftAdvanceLogical(eng.ftHinter, req.ftIdx, cp,
                                  max(1'i32, int32(round(fontSize)))) + boldExtra
      prevCp = cp
      hasPrev = true
    result = total

proc makeTextMetricsMeasurer*(eng: FontEngine): TextMetricsMeasurer =
  ## ADR-016 vertical metrics for baseline alignment / cap-height centering.
  ## stb faces: hhea ascent/descent/lineGap + 'H'/'x' bitmap-box heights;
  ## FT-only faces: FreeType face metrics (cap/x heights estimated).
  let measureW = makeTextMeasurer(eng)
  result = proc (text: string; fontSize: float32; fontWeight: int32; mono: bool): TextMetrics =
    result.width = measureW(text, fontSize, fontWeight, mono)
    let px = max(1'i32, int32(round(fontSize)))
    let reqH = faceForRequest(eng, 72'i32, fontWeight, mono) ## 'H'
    if reqH.stbValid:
      let info = reqH.info
      let scale = float32(stbttScaleForPixelHeight(info, cfloat(fontSize)))
      var asc, desc, gap: cint
      stbttGetFontVMetrics(info, addr asc, addr desc, addr gap)
      result.ascent = float32(asc) * scale
      result.descent = float32(desc) * scale
      result.lineGap = float32(gap) * scale
      var ix0, iy0, ix1, iy1: cint
      stbttGetCodepointBitmapBox(info, 72, cfloat(scale), cfloat(scale),
                                 addr ix0, addr iy0, addr ix1, addr iy1)
      result.capHeight = float32(iy1 - iy0)
      stbttGetCodepointBitmapBox(info, 120, cfloat(scale), cfloat(scale),
                                 addr ix0, addr iy0, addr ix1, addr iy1)
      result.xHeight = float32(iy1 - iy0)
      if reqH.ftIdx >= 0'i32:
        let ftm = ftFaceMetrics(eng.ftHinter, reqH.ftIdx, px)
        result.underlinePosition = ftm.underlinePos
        result.underlineThickness = ftm.underlineThickness
      else:
        result.underlinePosition = result.descent * 0.85'f32
        result.underlineThickness = max(1.0'f32, fontSize * 0.07'f32)
    elif reqH.ftIdx >= 0'i32:
      let ftm = ftFaceMetrics(eng.ftHinter, reqH.ftIdx, px)
      result.ascent = ftm.ascent
      result.descent = ftm.descent
      result.capHeight = ftm.ascent * 0.72'f32
      result.xHeight = ftm.ascent * 0.52'f32
      result.underlinePosition = ftm.underlinePos
      result.underlineThickness = ftm.underlineThickness
