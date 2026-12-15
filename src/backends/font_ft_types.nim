## FreeType struct/constant definitions shared by font_ft_hinter.
## Layer 3 (backends): system types only.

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
  FtGenericObj* {.bycopy.} = object
    data, finalizer: pointer

  FtVectorObj* {.bycopy.} = object
    x*, y*: clong

  FtBBoxObj* {.bycopy.} = object
    xMin, yMin, xMax, yMax: clong

  FtGlyphMetricsObj* {.bycopy.} = object
    width, height, horiBearingX, horiBearingY, horiAdvance,
      vertBearingX, vertBearingY, vertAdvance: clong

  FtBitmapObj* {.bycopy.} = object
    rows*, width*: uint32
    pitch*: int32
    buffer*: ptr uint8
    numGrays*: uint16
    pixelMode*, paletteMode*: uint8
    palette*: pointer

  FtFaceRecHeader* {.bycopy.} = object
    numFaces, faceIndex, faceFlags, styleFlags, numGlyphs: clong
    familyName, styleName: pointer
    numFixedSizes: cint
    availableSizes: pointer
    numCharmaps: cint
    charmaps: pointer
    generic: FtGenericObj
    bbox: FtBBoxObj
    unitsPerEm*: uint16
    ascender*, descender*, height*, maxAdvanceWidth*, maxAdvanceHeight*,
      underlinePosition*, underlineThickness*: int16
    glyph*, size, charmap: pointer

  FtGlyphSlotRecHeader* {.bycopy.} = object
    library, face, next: pointer
    glyphIndex: cuint
    generic: FtGenericObj
    metrics: FtGlyphMetricsObj
    linearHoriAdvance, linearVertAdvance: clong
    advance*: FtVectorObj
    format: cuint
    bitmap*: FtBitmapObj
    bitmapLeft*, bitmapTop*: cint

  FtMatrixObj* {.bycopy.} = object
    xx*, xy*, yx*, yy*: clong

  FtAxisRec* = object
    tag*: uint32
    minimum*, def*, maximum*: clong

  FtVfState* = object
    checked*, isVf*, hasApplied*: bool
    lastWeight*: int32
    lastItalic*: bool
    axes*: seq[FtAxisRec]
