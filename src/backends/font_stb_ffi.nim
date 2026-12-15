## stb_truetype C FFI declarations and single-header implementation for font_stb.
## Layer 3 (backends): imports std/os ONLY.

import std/os

const
  VendorDir* = parentDir(parentDir(currentSourcePath())) / "vendor"

{.passc: "-I\"" & VendorDir & "\"".}
{.emit: """
#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"
""".}

type
  StbttFontInfo* {.importc: "stbtt_fontinfo", header: "stb_truetype.h", bycopy.} = object


# int stbtt_InitFont(stbtt_fontinfo *info, const unsigned char *data, int offset);
proc stbttInitFont*(info: ptr StbttFontInfo; data: ptr uint8;
                   offset: cint): cint {.importc: "stbtt_InitFont", header: "stb_truetype.h".}

# float stbtt_ScaleForMappingEmToPixels(const stbtt_fontinfo *info, float pixels);
## ADR-016: EM-based scaling (CSS font-size = EM height) so stb advances match
## FreeType FT_Set_Pixel_Sizes rasterization (fixes the 21-36% mismatch, AUDIT #1).
proc stbttScaleForPixelHeight*(info: ptr StbttFontInfo;
                              pixels: cfloat): cfloat {.importc: "stbtt_ScaleForMappingEmToPixels", header: "stb_truetype.h".}

# int stbtt_GetFontOffsetForIndex(const unsigned char *data, int index);
proc stbttGetFontOffsetForIndex*(data: ptr uint8; index: cint): cint {.importc: "stbtt_GetFontOffsetForIndex", header: "stb_truetype.h".}

proc stbttFirstFontOffset*(data: ptr uint8): cint {.inline.} =
  ## Offset of face 0 inside TTF/TTC data (0 for plain TTF; AUDIT #2 .ttc fix).
  result = stbttGetFontOffsetForIndex(data, 0)

# void stbtt_GetFontVMetrics(const stbtt_fontinfo *info, int *ascent, int *descent, int *lineGap);
proc stbttGetFontVMetrics*(info: ptr StbttFontInfo; ascent, descent,
                          lineGap: ptr cint) {.importc: "stbtt_GetFontVMetrics", header: "stb_truetype.h".}

# void stbtt_GetCodepointHMetrics(const stbtt_fontinfo *info, int codepoint, int *advanceWidth, int *leftSideBearing);
proc stbttGetCodepointHMetrics*(info: ptr StbttFontInfo; codepoint: cint;
                               advanceWidth, leftSideBearing: ptr cint) {.importc: "stbtt_GetCodepointHMetrics", header: "stb_truetype.h".}

# int stbtt_GetCodepointKernAdvance(const stbtt_fontinfo *info, int ch1, int ch2);
proc stbttGetCodepointKernAdvance*(info: ptr StbttFontInfo; ch1,
                                  ch2: cint): cint {.importc: "stbtt_GetCodepointKernAdvance", header: "stb_truetype.h".}

# void stbtt_GetCodepointBitmapBox(const stbtt_fontinfo *info, int codepoint, float scale_x, float scale_y, int *ix0, int *iy0, int *ix1, int *iy1);
proc stbttGetCodepointBitmapBox*(info: ptr StbttFontInfo; codepoint: cint;
                                scaleX, scaleY: cfloat;
                                ix0, iy0, ix1, iy1: ptr cint) {.importc: "stbtt_GetCodepointBitmapBox", header: "stb_truetype.h".}

# void stbtt_MakeCodepointBitmap(const stbtt_fontinfo *info, unsigned char *output, int out_w, int out_h, int out_stride, float scale_x, float scale_y, int codepoint);
proc stbttMakeCodepointBitmap*(info: ptr StbttFontInfo; output: ptr uint8;
                              outW, outH, outStride: cint;
                              scaleX, scaleY: cfloat;
                              codepoint: cint) {.importc: "stbtt_MakeCodepointBitmap", header: "stb_truetype.h".}

# int stbtt_FindGlyphIndex(const stbtt_fontinfo *info, int unicode_codepoint);
proc stbttFindGlyphIndex*(info: ptr StbttFontInfo; codepoint: cint): cint {.importc: "stbtt_FindGlyphIndex", header: "stb_truetype.h".}