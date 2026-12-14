## Optional runtime FreeType light-hinted glyph rasterizer (dynlib, zero -dev headers).
## AUDIT §1.3: FT_LOAD_TARGET_LIGHT (no forced X+Y autohint) + CFF stem darkening.
## Falls back cleanly when libfreetype.so.6 / freetype.dll is absent so stb_truetype always works.
## Layer 3 (backends): imports std/* ONLY.

import std/[dynlib, math]
import ./[font_config, font_ft_color]

const
  FtLoadRender* = 0x4'i32
  FtLoadForceAutohint* = 0x20'i32 ## legacy flag, retained for ABI compat (no longer used)
  FtLoadNoHinting* = 0x2'i32 ## FT_LOAD_NO_HINTING (Phase 4: hinting=none)
  FtLoadTargetLight* = 0x10000'i32 ## FT_LOAD_TARGET_LIGHT: horizontal proportions preserved
  FtLoadTargetNormal* = 0'i32 ## FT_LOAD_TARGET_NORMAL (Phase 4: hinting=full)
  FtLoadTargetLcd* = 0x30000'i32 ## FT_LOAD_TARGET_LCD (render mode 3 << 16)
  FtLoadColor* = 0x100000'i32 ## FT_LOAD_COLOR (COLR/CBDT/SBIX color emoji)
  FtPixelModeLcd* = 5'u8 ## FT_PIXEL_MODE_LCD (1 byte per subpixel, 3x wide)
  FtPixelModeBgra* = 7'u8 ## FT_PIXEL_MODE_BGRA (4 bytes per pixel, color emoji)
  FtRenderModeLcd* = 3'i32

type
  FtGenericObj {.bycopy.} = object
    data, finalizer: pointer

  FtVectorObj {.bycopy.} = object
    x, y: clong

  FtBBoxObj {.bycopy.} = object
    xMin, yMin, xMax, yMax: clong

  FtGlyphMetricsObj {.bycopy.} = object
    width, height, horiBearingX, horiBearingY, horiAdvance,
      vertBearingX, vertBearingY, vertAdvance: clong

  FtBitmapObj {.bycopy.} = object
    rows*, width*: uint32
    pitch*: int32
    buffer*: ptr uint8
    numGrays*: uint16
    pixelMode*, paletteMode*: uint8
    palette*: pointer

  FtFaceRecHeader {.bycopy.} = object
    numFaces, faceIndex, faceFlags, styleFlags, numGlyphs: clong
    familyName, styleName: pointer
    numFixedSizes: cint
    availableSizes: pointer
    numCharmaps: cint
    charmaps: pointer
    generic: FtGenericObj
    bbox: FtBBoxObj
    unitsPerEm: uint16
    ascender, descender, height, maxAdvanceWidth, maxAdvanceHeight,
      underlinePosition, underlineThickness: int16
    glyph, size, charmap: pointer

  FtGlyphSlotRecHeader {.bycopy.} = object
    library, face, next: pointer
    glyphIndex: cuint
    generic: FtGenericObj
    metrics: FtGlyphMetricsObj
    linearHoriAdvance, linearVertAdvance: clong
    advance: FtVectorObj
    format: cuint
    bitmap: FtBitmapObj
    bitmapLeft, bitmapTop: cint

  FtInitProc = proc (alibrary: ptr pointer): cint {.cdecl.}
  FtDoneProc = proc (library: pointer): cint {.cdecl, raises: [].}
  FtNewMemFaceProc = proc (library: pointer; fileBase: ptr uint8; fileSize, faceIdx: clong; aface: ptr pointer): cint {.cdecl.}
  FtDoneFaceProc = proc (face: pointer): cint {.cdecl, raises: [].}
  FtSetPixelSizesProc = proc (face: pointer; w, h: uint32): cint {.cdecl, gcsafe, raises: [].}
  FtSelectSizeProc = proc (face: pointer; strikeIndex: cint): cint {.cdecl, gcsafe, raises: [].}
  FtGetCharIdxProc = proc (face: pointer; charCode: culong): cuint {.cdecl, gcsafe, raises: [].}
  FtLoadGlyphProc = proc (face: pointer; glyphIdx: cuint; flags: int32): cint {.cdecl, gcsafe, raises: [].}
  FtEmboldenProc = proc (slot: pointer) {.cdecl.}
  FtRenderGlyphProc = proc (slot: pointer; renderMode: cint): cint {.cdecl.}
  FtPropertySetProc = proc (library: pointer; moduleName, propertyName: cstring;
                            value: pointer): cint {.cdecl.}
  FtMatrixObj {.bycopy.} = object
    xx, xy, yx, yy: clong
  FtSetTransformProc = proc (face: pointer; matrix: ptr FtMatrixObj; delta: ptr FtVectorObj) {.cdecl.}
  FtLcdFilterProc = proc (library: pointer; filter: cint): cint {.cdecl.}
  FtVarAxisObj {.bycopy.} = object
    name: cstring
    minimum, def, maximum: clong
    tag: culong
    strid: cuint
  FtMMVarObj {.bycopy.} = object
    numAxis, numDesigns, numNamedstyles: cuint
    axis: ptr FtVarAxisObj
    namedstyle: pointer
  FtGetMMVarProc = proc (face: pointer; amaster: ptr ptr FtMMVarObj): cint {.cdecl.}
  FtDoneMMVarProc = proc (library: pointer; master: ptr FtMMVarObj): cint {.cdecl.}
  FtSetVarDesignProc = proc (face: pointer; numCoords: cuint; coords: ptr clong): cint {.cdecl.}

  FtHinterObj = object
    libHandle: LibHandle
    ftLib: pointer
    faces: seq[pointer]
    doneFace: FtDoneFaceProc
    doneLib: FtDoneProc
    setPixelSizes: FtSetPixelSizesProc
    selectSize: FtSelectSizeProc
    getCharIdx: FtGetCharIdxProc
    loadGlyph: FtLoadGlyphProc
    newMemFace: FtNewMemFaceProc
    emboldenSlot: FtEmboldenProc
    renderGlyph: FtRenderGlyphProc
    propertySet: FtPropertySetProc
    setTransform: FtSetTransformProc
    lcdFilterSet: FtLcdFilterProc
    getMMVar: FtGetMMVarProc
    doneMMVar: FtDoneMMVarProc
    setVarDesign: FtSetVarDesignProc
    hintLoad*: int32 ## Phase 4: FT_LOAD_* target from font-render settings
    stemDarkening*: bool ## Phase 4/5: requested stem-darkening state
    stemPropErrors*: int32 ## Phase 5: summed FT_Property_Set errors (0 = accepted)
    lastWasColor*, wantShear*, lastDidShear*: bool

  FtHinter* = ref FtHinterObj

proc `=destroy`(h: var FtHinterObj) =
  if h.ftLib != nil:
    if h.doneFace != nil:
      for f in h.faces:
        if f != nil: discard h.doneFace(f)
    h.faces.setLen(0)
    if h.doneLib != nil: discard h.doneLib(h.ftLib)
    h.ftLib = nil
  if h.libHandle != nil:
    unloadLib(h.libHandle)
    h.libHandle = nil

proc initFtHinter*(): FtHinter =
  const LibName =
    when defined(windows): "freetype.dll"
    elif defined(macosx): "libfreetype.6.dylib"
    else: "libfreetype.so.6"
  let lib = loadLib(LibName)
  if lib == nil: return nil
  let initFn = cast[FtInitProc](lib.symAddr("FT_Init_FreeType"))
  let doneFn = cast[FtDoneProc](lib.symAddr("FT_Done_FreeType"))
  let newFace = cast[FtNewMemFaceProc](lib.symAddr("FT_New_Memory_Face"))
  let doneFace = cast[FtDoneFaceProc](lib.symAddr("FT_Done_Face"))
  let setPx = cast[FtSetPixelSizesProc](lib.symAddr("FT_Set_Pixel_Sizes"))
  let selSz = cast[FtSelectSizeProc](lib.symAddr("FT_Select_Size"))
  let getIdx = cast[FtGetCharIdxProc](lib.symAddr("FT_Get_Char_Index"))
  let loadG = cast[FtLoadGlyphProc](lib.symAddr("FT_Load_Glyph"))
  let emb = cast[FtEmboldenProc](lib.symAddr("FT_GlyphSlot_Embolden"))
  let renG = cast[FtRenderGlyphProc](lib.symAddr("FT_Render_Glyph"))
  let propSet = cast[FtPropertySetProc](lib.symAddr("FT_Property_Set"))
  let setTr = cast[FtSetTransformProc](lib.symAddr("FT_Set_Transform"))
  let lcdFilt = cast[FtLcdFilterProc](lib.symAddr("FT_Library_SetLcdFilter"))
  let getMM = cast[FtGetMMVarProc](lib.symAddr("FT_Get_MM_Var"))
  let doneMM = cast[FtDoneMMVarProc](lib.symAddr("FT_Done_MM_Var"))
  let setVar = cast[FtSetVarDesignProc](lib.symAddr("FT_Set_Var_Design_Coordinates"))
  if initFn == nil or doneFn == nil or newFace == nil or doneFace == nil or
     setPx == nil or getIdx == nil or loadG == nil:
    unloadLib(lib); return nil
  var ftL: pointer = nil
  if initFn(addr ftL) != 0 or ftL == nil:
    unloadLib(lib); return nil
  ## Phase 4: system font-render settings drive hint target, LCD filter and
  ## stem darkening (fontconfig/env; defaults preserve the AUDIT behavior).
  let settings = queryFontRenderSettings()
  let hintLoad: int32 =
    case settings.hinting
    of "full": FtLoadTargetNormal
    of "none": FtLoadNoHinting
    else: FtLoadTargetLight ## "slight"/"medium" both map to FT light hinting
  result = FtHinter(
    libHandle: lib, ftLib: ftL, faces: @[], doneFace: doneFace, doneLib: doneFn,
    setPixelSizes: setPx, selectSize: selSz, getCharIdx: getIdx, loadGlyph: loadG, newMemFace: newFace,
    emboldenSlot: emb, renderGlyph: renG, propertySet: propSet, setTransform: setTr,
    lcdFilterSet: lcdFilt, getMMVar: getMM, doneMMVar: doneMM, setVarDesign: setVar,
    hintLoad: hintLoad,
    stemDarkening: settings.stemDarkening, stemPropErrors: 0'i32
  )
  ## LCD filter from settings (default 5-tap) so subpixel fringes stay balanced.
  if lcdFilt != nil:
    let filtCode: cint =
      case settings.lcdFilter
      of "none": 0.cint
      of "light": 2.cint
      of "legacy1": 3.cint
      of "legacy": 16.cint
      else: 1.cint ## FT_LCD_FILTER_DEFAULT
    discard lcdFilt(ftL, filtCode)
  ## AUDIT §1.3: enable stem darkening (no-stem-darkening = 0) so light-on-dark
  ## text keeps stroke weight. Per FreeType docs the property lives on the
  ## 'cff', 'autofit', 'type1' and 't1cid' modules (NOT 'truetype', which was
  ## set here before Phase 5 and silently did nothing for TTF fonts).
  ## Phase 5: capture FT_Property_Set errors instead of discarding them.
  if propSet != nil:
    var noStemDarkening: uint8 = if settings.stemDarkening: 0'u8 else: 1'u8
    for moduleName in ["cff", "autofit", "type1", "t1cid"]:
      result.stemPropErrors += int32(propSet(ftL, moduleName.cstring,
        "no-stem-darkening".cstring, addr noStemDarkening))

proc addMemoryFace*(h: FtHinter; bytes: var string): int =
  ## Caller MUST guarantee `bytes` remains alive and un-reallocated while FtHinter lives.
  if h == nil or h.ftLib == nil or bytes.len == 0: return -1
  var f: pointer = nil
  if h.newMemFace(h.ftLib, cast[ptr uint8](addr bytes[0]), clong(bytes.len), 0, addr f) != 0 or f == nil:
    return -1
  h.faces.add(f)
  result = h.faces.high

proc ftSetVarDesign*(h: FtHinter; faceIdx: int; weight: int32; italic = false): bool =
  ## Applies FreeType variable-font axes (wght, ital, slnt) when the face is a VF.
  if h == nil or h.getMMVar == nil or h.doneMMVar == nil or h.setVarDesign == nil:
    return false
  if faceIdx < 0 or faceIdx > h.faces.high or h.faces[faceIdx] == nil:
    return false
  let face = h.faces[faceIdx]
  var mm: ptr FtMMVarObj = nil
  if h.getMMVar(face, addr mm) != 0 or mm == nil or mm.numAxis == 0'u32 or mm.axis == nil:
    return false
  defer: discard h.doneMMVar(h.ftLib, mm)
  let n = int(mm.numAxis)
  let axes = cast[ptr UncheckedArray[FtVarAxisObj]](mm.axis)
  var coords = newSeq[clong](n)
  var changed = false
  for i in 0 ..< n:
    coords[i] = axes[i].def
    let tag = axes[i].tag
    if tag == 0x77676874'u32: # 'wght'
      coords[i] = clamp(clong(weight) shl 16, axes[i].minimum, axes[i].maximum)
      changed = true
    elif tag == 0x6974616C'u32: # 'ital'
      coords[i] = clamp(clong(if italic: 1 shl 16 else: 0), axes[i].minimum, axes[i].maximum)
      changed = true
    elif tag == 0x736C6E74'u32: # 'slnt'
      coords[i] = clamp(clong(if italic: -(12 shl 16) else: 0), axes[i].minimum, axes[i].maximum)
      changed = true
  if changed:
    result = h.setVarDesign(face, cuint(n), addr coords[0]) == 0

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
  if h.setPixelSizes(face, 0'u32, uint32(pxHeight)) != 0 and h.selectSize != nil:
    discard h.selectSize(face, 0.cint)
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
  if h.setPixelSizes(face, 0'u32, uint32(pxHeight)) != 0 and h.selectSize != nil:
    discard h.selectSize(face, 0.cint)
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
  discard h.setPixelSizes(face, 0'u32, uint32(pxHeight))
  let faceHdr = cast[ptr FtFaceRecHeader](face)
  let upem = max(1, int32(faceHdr.unitsPerEm))
  let sc = float32(pxHeight) / float32(upem)
  result = (float32(faceHdr.ascender) * sc, float32(faceHdr.descender) * sc,
            float32(faceHdr.underlinePosition) * sc, float32(faceHdr.underlineThickness) * sc)

proc coverageSum(h: FtHinter; faceIdx: int; codepoint, pxHeight: int32): int =
  ## Total grayscale coverage of one glyph (stem-darkening probe metric).
  var ox, oy, bw, bh: int32
  var px: seq[uint8] = @[]
  var didBold = false
  var wasLcd = false
  if rasterizeHintedGlyph(h, faceIdx, codepoint, pxHeight, false, ox, oy, bw, bh,
                          px, didBold, wasLcd, 0'i32, false):
    for v in px: result += int(v)

proc probeStemDarkening*(h: FtHinter; faceIdx: int):
    tuple[delta: int; propErrors: int32] =
  ## Phase 5: empirically verify stem darkening actually takes effect.
  ## Rasterizes 'H' at small text sizes (where darkening matters) with the
  ## `no-stem-darkening` property off/on, and reports the coverage delta
  ## (darkening can only add ink) plus summed FT_Property_Set errors.
  ## The requested state (settings) is restored before returning.
  result = (delta: 0, propErrors: -1'i32)
  if h == nil or h.propertySet == nil or faceIdx < 0 or faceIdx > h.faces.high:
    return result
  var errs = 0'i32
  var disableSD: uint8 = 1'u8 ## no-stem-darkening = 1 disables darkening
  var enableSD: uint8 = 0'u8
  for moduleName in ["cff", "autofit", "type1", "t1cid"]:
    errs += int32(h.propertySet(h.ftLib, moduleName.cstring, "no-stem-darkening".cstring, addr disableSD))
  let sumOff = coverageSum(h, faceIdx, int32(ord('H')), 12'i32) +
    coverageSum(h, faceIdx, int32(ord('i')), 12'i32)
  for moduleName in ["cff", "autofit", "type1", "t1cid"]:
    errs += int32(h.propertySet(h.ftLib, moduleName.cstring, "no-stem-darkening".cstring, addr enableSD))
  let sumOn = coverageSum(h, faceIdx, int32(ord('H')), 12'i32) +
    coverageSum(h, faceIdx, int32(ord('i')), 12'i32)
  let restore = if h.stemDarkening: enableSD else: disableSD
  for moduleName in ["cff", "autofit", "type1", "t1cid"]:
    errs += int32(h.propertySet(h.ftLib, moduleName.cstring, "no-stem-darkening".cstring, addr restore))
  h.stemPropErrors = errs
  result = (delta: sumOn - sumOff, propErrors: errs)
