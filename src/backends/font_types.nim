## Shared font engine types, atlas constants, and cache invalidation.
## Layer 3 (backends): imports contracts/*, sibling font modules and std/* ONLY.

import std/[hashes, tables]
import ./[font_cache_types, font_config, font_ft_hinter, font_harfbuzz, font_stb_ffi]

const
  AtlasSize* = 2048'i32
  AtlasBandHeight* = 512'i32 ## ADR-016: atlas split into 4 horizontal bands;
  AtlasBandCount* = 4'i32 ## overflow evicts one band (never a 4 MB full clear)

type
  NamedFace* = object
    family*: string
    weight*: int32
    isMono*, isItalic*: bool
    holder*: ref string
    info*: StbttFontInfo
    ftIdx*: int32
    hbFaceIdx*: int32
    stbOk*: bool

  GlyphKey* = object
    codepoint*: int32
    pixelHeight*: int32
    isBold*: bool
    isItalic*: bool
    isMono*: bool
    faceIdx*: int32
    phase*: int32 ## quarter-pixel subpixel phase 0..3 (0 when no FreeType)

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

  SwAtlasSnapshot* = tuple[onUp: GlyphUploadProc, onClr: AtlasClearProc]
    ## O(1) swap snapshot: callbacks are saved; tables/cursors swap in place.

  FontEngine* = ref object
    ftHinter*: FtHinter
    regBytes*: string
    boldBytes*: string
    monoBytes*: string
    regInfo*: StbttFontInfo
    boldInfo*: StbttFontInfo
    monoInfo*: StbttFontInfo
    fallbackBytes*: seq[ref string]
    fallbackInfos*: seq[StbttFontInfo]
    fallbackFtIdx*: seq[int]
    fallbackHbIdx*: seq[int32]
    namedFaces*: seq[NamedFace]
    primaryFamily*: string
    regFtIdx*, boldFtIdx*, monoFtIdx*: int
    hasBold*: bool
    hasMono*: bool
    lcdMode*: bool  ## Phase 1: LCD subpixel atlas (RGBA); env SHAPESHIFTER_LCD=rgb|bgr
    lcdBgr*: bool  ## true when the panel is BGR-ordered (swap R/B on LCD upload)
    fontSettings*: FontRenderSettings  ## Phase 4: settings snapshot used at init
    textGamma*: float32  ## Phase 4: fontconfig/env display gamma (default 1.0)
    stemDarkeningVerified*: bool  ## Phase 5: probe proved stem darkening engages
    stemDarkeningDelta*: int32  ## Phase 5: coverage delta (on - off) from probe
    hbOn*: bool  ## Phase 2: HarfBuzz shaping active (env SHAPESHIFTER_HARFBUZZ=1)
    hbEng*: HbFontEngine
    glyphs*: Table[GlyphKey, GlyphEntry]
    cursorX*: int32
    cursorY*: int32
    rowHeight*: int32
    bandIdx*: int32
    swAtlas*: seq[uint8]  ## IMP-22: persistent CPU atlas buffer (zero per-frame 4-16MB alloc)
    swGlyphs*: Table[GlyphKey, GlyphEntry]
    swCursorX*, swCursorY*, swRowHeight*, swBandIdx*: int32
    swAtlasBpp*: int32
    scratchBuf*: seq[uint8]
    faceCache*: Table[FaceReqKey, FaceReq]
    vmetricsCache*: Table[VMetricsKey, tuple[ascent, descent: float32]]
    shapeCache*: Table[uint64, seq[ShapeCacheEntry]]
    shapeCacheCount*: int
    faceGen*: uint32
    onUpload*: GlyphUploadProc
    onClear*: AtlasClearProc

func hash*(k: GlyphKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.codepoint)
  h = h !& hash(k.pixelHeight)
  h = h !& hash(k.isBold)
  h = h !& hash(k.isItalic)
  h = h !& hash(k.isMono)
  h = h !& hash(k.faceIdx)
  h = h !& hash(k.phase)
  result = !$h

func weightBucket*(w: int32): int32 {.inline.} =
  if w <= 400'i32: 400'i32
  elif w <= 550'i32: 500'i32
  elif w <= 650'i32: 600'i32
  else: 700'i32

proc invalidateFaceCaches*(eng: FontEngine) =
  if eng == nil: return
  eng.faceCache.clear()
  eng.vmetricsCache.clear()
  eng.shapeCache.clear()
  eng.shapeCacheCount = 0
  inc eng.faceGen

