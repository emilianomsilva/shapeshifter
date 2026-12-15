## FreeType hinter callback/ref types and face pixel-size cache.
## Layer 3 (backends): imports std/dynlib, ./font_ft_types.

import std/dynlib
import ./font_ft_types

type
  FtInitProc* = proc (alibrary: ptr pointer): cint {.cdecl.}
  FtDoneProc* = proc (library: pointer): cint {.cdecl, raises: [].}
  FtNewMemFaceProc* = proc (library: pointer; fileBase: ptr uint8; fileSize, faceIdx: clong; aface: ptr pointer): cint {.cdecl.}
  FtDoneFaceProc* = proc (face: pointer): cint {.cdecl, raises: [].}
  FtSetPixelSizesProc* = proc (face: pointer; w, h: uint32): cint {.cdecl, gcsafe, raises: [].}
  FtSelectSizeProc* = proc (face: pointer; strikeIndex: cint): cint {.cdecl, gcsafe, raises: [].}
  FtGetCharIdxProc* = proc (face: pointer; charCode: culong): cuint {.cdecl, gcsafe, raises: [].}
  FtLoadGlyphProc* = proc (face: pointer; glyphIdx: cuint; flags: int32): cint {.cdecl, gcsafe, raises: [].}
  FtEmboldenProc* = proc (slot: pointer) {.cdecl.}
  FtRenderGlyphProc* = proc (slot: pointer; renderMode: cint): cint {.cdecl.}
  FtPropertySetProc* = proc (library: pointer; moduleName, propertyName: cstring;
                            value: pointer): cint {.cdecl.}
  FtSetTransformProc* = proc (face: pointer; matrix: ptr FtMatrixObj; delta: ptr FtVectorObj) {.cdecl.}
  FtLcdFilterProc* = proc (library: pointer; filter: cint): cint {.cdecl.}
  FtVarAxisObj* {.bycopy.} = object
    name*: cstring
    minimum*, def*, maximum*: clong
    tag*: culong
    strid*: cuint
  FtMMVarObj* {.bycopy.} = object
    numAxis*, numDesigns*, numNamedstyles*: cuint
    axis*: ptr FtVarAxisObj
    namedstyle*: pointer
  FtGetMMVarProc* = proc (face: pointer; amaster: ptr ptr FtMMVarObj): cint {.cdecl.}
  FtDoneMMVarProc* = proc (library: pointer; master: ptr FtMMVarObj): cint {.cdecl.}
  FtSetVarDesignProc* = proc (face: pointer; numCoords: cuint; coords: ptr clong): cint {.cdecl.}

  FtHinterObj = object
    libHandle*: LibHandle
    ftLib*: pointer
    faces*: seq[pointer]
    facePx*: seq[int32]  ## last FT_Set_Pixel_Sizes height per face (-1 = dirty)
    vf*: seq[FtVfState]  ## cached variable-font axes + last applied coordinates per face
    coordsScratch*: seq[clong]
    doneFace*: FtDoneFaceProc
    doneLib*: FtDoneProc
    setPixelSizes*: FtSetPixelSizesProc
    selectSize*: FtSelectSizeProc
    getCharIdx*: FtGetCharIdxProc
    loadGlyph*: FtLoadGlyphProc
    newMemFace*: FtNewMemFaceProc
    emboldenSlot*: FtEmboldenProc
    renderGlyph*: FtRenderGlyphProc
    propertySet*: FtPropertySetProc
    setTransform*: FtSetTransformProc
    lcdFilterSet*: FtLcdFilterProc
    getMMVar*: FtGetMMVarProc
    doneMMVar*: FtDoneMMVarProc
    setVarDesign*: FtSetVarDesignProc
    hintLoad*: int32  ## Phase 4: FT_LOAD_* target from font-render settings
    stemDarkening*: bool  ## Phase 4/5: requested stem-darkening state
    stemPropErrors*: int32  ## Phase 5: summed FT_Property_Set errors (0 = accepted)
    lastWasColor*, wantShear*, lastDidShear*: bool

  FtHinter* = ref FtHinterObj

proc `=destroy`(h: var FtHinterObj) =
  if h.ftLib != nil:
    if h.doneFace != nil:
      for f in h.faces:
        if f != nil: discard h.doneFace(f)
    h.faces.setLen(0)
    h.facePx.setLen(0)
    h.vf.setLen(0)
    if h.doneLib != nil: discard h.doneLib(h.ftLib)
    h.ftLib = nil
  if h.libHandle != nil:
    unloadLib(h.libHandle)
    h.libHandle = nil

proc ensureFacePx*(h: FtHinter; faceIdx: int; pxHeight: int32) =
  ## Avoids a redundant FT_Set_Pixel_Sizes call when the face is already at px.
  if faceIdx < 0 or faceIdx > h.faces.high: return
  if h.facePx.len < h.faces.len: h.facePx.setLen(h.faces.len)
  if h.facePx[faceIdx] == pxHeight: return
  if h.setPixelSizes(h.faces[faceIdx], 0'u32, uint32(pxHeight)) != 0 and h.selectSize != nil:
    discard h.selectSize(h.faces[faceIdx], 0.cint)
  h.facePx[faceIdx] = pxHeight

