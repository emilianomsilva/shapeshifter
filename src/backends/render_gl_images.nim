## Incremental GL image-texture management (icons, thumbnails, video frames).
## Layer 3 (backends): imports contracts/nodes and sibling backend modules ONLY.
## Split out of render_gl so the replace-all startup path and the per-image
## incremental path share one upload implementation.

import std/tables
import contracts/nodes
import ./[gl_loader, image_stb]

type
  GlImageTex* = object
    texId*: GlUint
    w*: int32
    h*: int32
    srgb*: bool

proc deleteGlImage*(gl: GlProcs; images: var Table[string, GlImageTex]; id: string) =
  ## Deletes the texture registered under `id`, if any.
  if id in images:
    var tid = images[id].texId
    gl.deleteTextures(1, addr tid)
    images.del(id)

proc uploadRgbaImage*(gl: GlProcs; images: var Table[string, GlImageTex];
                      id: string; w, h: int32; rgba: openArray[uint8];
                      srgb = false) =
  ## Creates (or replaces) the texture for `id` from tightly packed RGBA8.
  ## Same-size updates reuse the texture via texSubImage2D (video frames);
  ## a size change deletes and recreates it. Invalid input is ignored.
  if id.len == 0 or w <= 0 or h <= 0 or rgba.len < int(w) * int(h) * 4: return
  if id in images and images[id].w == w and images[id].h == h and images[id].srgb == srgb:
    gl.bindTexture(GlTexture2D, images[id].texId)
    gl.pixelStorei(GlUnpackAlignment, 1)
    gl.texParameteri(GlTexture2D, GlTextureMinFilter, GlLinearMipmapLinear)
    gl.texSubImage2D(GlTexture2D, 0, 0, 0, GlInt(w), GlInt(h), GlRgba,
      GlUnsignedByte, unsafeAddr rgba[0])
    gl.generateMipmap(GlTexture2D)
    return
  deleteGlImage(gl, images, id)
  var tid: GlUint = 0
  gl.genTextures(1, addr tid)
  gl.bindTexture(GlTexture2D, tid)
  gl.pixelStorei(GlUnpackAlignment, 1)
  # Phase 18.2 trilinear minification; LINEAR magnification keeps pixel art crisp.
  for (param, value) in [(GlTextureMinFilter, GlLinearMipmapLinear), (GlTextureMagFilter, GlLinear),
                         (GlTextureWrapS, GlClampToEdge), (GlTextureWrapT, GlClampToEdge)]:
    gl.texParameteri(GlTexture2D, param, value)
  ## Phase 3: sRGB textures decode to linear on sample when linear is on.
  let internalFmt: GlInt = if srgb: GlSrgb8Alpha8 else: GlRgba8
  gl.texImage2D(GlTexture2D, 0, internalFmt, GlInt(w), GlInt(h), 0, GlRgba,
    GlUnsignedByte, unsafeAddr rgba[0])
  gl.generateMipmap(GlTexture2D)
  images[id] = GlImageTex(texId: tid, w: w, h: h, srgb: srgb)

proc uploadAssetImage*(gl: GlProcs; images: var Table[string, GlImageTex]; a: ImageAsset;
                       srgb = false) =
  ## Decodes one base64 asset and uploads it; corrupt assets are skipped
  ## (never abort startup), matching the original registerImages contract.
  if a.dataBase64.len == 0: return
  let decoded =
    try: decodeBase64Image(a.dataBase64)
    except CatchableError: DecodedImage()
  if decoded.width == 0: return
  uploadRgbaImage(gl, images, a.id, decoded.width, decoded.height, decoded.rgba, srgb)

proc replaceAllImages*(gl: GlProcs; images: var Table[string, GlImageTex];
                       assets: openArray[ImageAsset]; srgb = false) =
  ## Startup path: drop every texture, then upload the baked asset set.
  for _, info in images:
    var tid = info.texId
    gl.deleteTextures(1, addr tid)
  images.clear()
  for a in assets:
    uploadAssetImage(gl, images, a, srgb)
