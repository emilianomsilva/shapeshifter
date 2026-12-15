## HarfBuzz + FreeType runtime dynlib bindings for font_harfbuzz.
## Layer 3 (backends): zero imports (no -dev C headers required).

when defined(windows):
  const
    FtLibName = "freetype.dll"
    HbLibName = "harfbuzz.dll"
elif defined(macosx):
  const
    FtLibName = "libfreetype.6.dylib"
    HbLibName = "libharfbuzz.0.dylib"
else:
  const
    FtLibName = "libfreetype.so.6"
    HbLibName = "libharfbuzz.so.0"

const
  ## glyph rasterization relies on LP64 Linux x86_64 FreeType struct offsets
  HbGlyphRasterSupported* = defined(linux) and defined(amd64)

when HbGlyphRasterSupported:
  type
    FtBitmap* {.bycopy.} = object
      rows*, width*: uint32
      pitch*: int32
      buffer*: ptr uint8
      numGrays*: uint16
      pixelMode*, paletteMode*: uint8
      palette*: pointer
type
  FtLib* = pointer
  FtFace* = pointer
  HbFont* = pointer
  HbBuffer* = pointer

  HbGlyphInfo* {.bycopy.} = object
    codepoint*, mask*, cluster*, var1*, var2*: uint32

  HbGlyphPos* {.bycopy.} = object
    xAdv*, yAdv*, xOff*, yOff*: int32
    var1*: uint32

proc ftInitFreeType*(alibrary: ptr FtLib): cint {.importc: "FT_Init_FreeType", dynlib: FtLibName.}
proc ftDoneFreeType*(library: FtLib): cint {.importc: "FT_Done_FreeType", dynlib: FtLibName.}
proc ftNewMemoryFace*(library: FtLib; fileBase: ptr uint8; fileSize, faceIdx: clong;
                     aface: ptr FtFace): cint {.importc: "FT_New_Memory_Face", dynlib: FtLibName.}
proc ftNewFace*(library: FtLib; pathName: cstring; faceIdx: clong;
               aface: ptr FtFace): cint {.importc: "FT_New_Face", dynlib: FtLibName.}
proc ftDoneFace*(face: FtFace): cint {.importc: "FT_Done_Face", dynlib: FtLibName.}
proc ftSetPixelSizes*(face: FtFace; w, h: uint32): cint {.importc: "FT_Set_Pixel_Sizes", dynlib: FtLibName.}
proc ftSelectSize*(face: FtFace; strikeIdx: cint): cint {.importc: "FT_Select_Size", dynlib: FtLibName.}
proc ftGetCharIndex*(face: FtFace; charCode: culong): cuint {.importc: "FT_Get_Char_Index", dynlib: FtLibName.}
when HbGlyphRasterSupported:
  proc ftLoadGlyph*(face: FtFace; glyphIdx: cuint; flags: int32): cint {.importc: "FT_Load_Glyph", dynlib: FtLibName.}
  proc ftRenderGlyph*(slot: pointer; mode: cint): cint {.importc: "FT_Render_Glyph", dynlib: FtLibName.}

proc hbFtFontCreate*(ftFace: FtFace; destroyCb: pointer): HbFont {.importc: "hb_ft_font_create", dynlib: HbLibName.}
proc hbFtFontChanged*(font: HbFont) {.importc: "hb_ft_font_changed", dynlib: HbLibName.}
proc hbFtFontSetLoadFlags*(font: HbFont; flags: cint): void {.importc: "hb_ft_font_set_load_flags", dynlib: HbLibName.}
proc hbFontDestroy*(font: HbFont) {.importc: "hb_font_destroy", dynlib: HbLibName.}
proc hbBufferCreate*(): HbBuffer {.importc: "hb_buffer_create", dynlib: HbLibName.}
proc hbBufferDestroy*(buf: HbBuffer) {.importc: "hb_buffer_destroy", dynlib: HbLibName.}
proc hbBufferReset*(buf: HbBuffer) {.importc: "hb_buffer_reset", dynlib: HbLibName.}
proc hbBufferAddUtf8*(buf: HbBuffer; text: cstring; textLen: cint; itemOff: cuint;
                     itemLen: cint) {.importc: "hb_buffer_add_utf8", dynlib: HbLibName.}
proc hbBufferSetDirection*(buf: HbBuffer; dir: cint) {.importc: "hb_buffer_set_direction", dynlib: HbLibName.}
proc hbBufferGuessSegmentProperties*(buf: HbBuffer) {.importc: "hb_buffer_guess_segment_properties", dynlib: HbLibName.}
proc hbShape*(font: HbFont; buf: HbBuffer; features: pointer; numFeatures: cuint) {.importc: "hb_shape", dynlib: HbLibName.}
proc hbBufferGetGlyphInfos*(buf: HbBuffer; length: ptr cuint): ptr HbGlyphInfo {.importc: "hb_buffer_get_glyph_infos", dynlib: HbLibName.}
proc hbBufferGetGlyphPositions*(buf: HbBuffer; length: ptr cuint): ptr HbGlyphPos {.importc: "hb_buffer_get_glyph_positions", dynlib: HbLibName.}
