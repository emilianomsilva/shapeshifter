## PNG/JPEG/GIF image decoder wrapping vendored src/vendor/stb_image.h.
## GIF support is first-frame only (stbi_load_from_memory semantics).
## Layer 3 (backends): imports contracts/nodes and std/[base64, os] ONLY.

import std/[base64, os]
import contracts/nodes
import ./image_webp
export image_webp.isWebpBytes, image_webp.decodeWebpBytes

const
  VendorDirImg = parentDir(parentDir(currentSourcePath())) / "vendor"

{.passc: "-I\"" & VendorDirImg & "\"".}
{.emit: """
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_ONLY_GIF
#define STBI_NO_STDIO
#include "stb_image.h"
""".}

# unsigned char *stbi_load_from_memory(stbi_uc const *buffer, int len, int *x, int *y, int *channels_in_file, int desired_channels);
proc stbiLoadFromMemory(buffer: ptr uint8; length: cint;
                        x, y, channelsInFile: ptr cint;
                        desiredChannels: cint): ptr uint8 {.importc: "stbi_load_from_memory", header: "stb_image.h".}

# void stbi_image_free(void *retval_from_stbi_load);
proc stbiImageFree(retval: pointer) {.importc: "stbi_image_free", header: "stb_image.h".}

# int stbi_info_from_memory(stbi_uc const *buffer, int len, int *x, int *y, int *comp);
proc stbiInfoFromMemory(buffer: ptr uint8; length: cint;
                        x, y, comp: ptr cint): cint {.importc: "stbi_info_from_memory", header: "stb_image.h".}

const MaxImagePixels* = 64_000_000'i64 ## hard decode cap (audit hardening)

type
  DecodedImage* = object
    width*: int32
    height*: int32
    rgba*: seq[uint8]

proc decodeImageBytes*(rawBytes: string): DecodedImage =
  ## Decodes PNG, JPEG, GIF (first frame) or WebP bytes into RGBA8 pixels.
  if rawBytes.len == 0:
    raise newException(ValueError, "Empty image buffer.")
  if isWebpBytes(rawBytes):
    let webp = decodeWebpBytes(rawBytes)
    if webp.ok and int64(webp.width) * int64(webp.height) <= MaxImagePixels:
      return DecodedImage(width: webp.width, height: webp.height, rgba: webp.rgba)
  var w, h, comp: cint
  let ptrBuf = cast[ptr uint8](unsafeAddr rawBytes[0])
  if stbiInfoFromMemory(ptrBuf, cint(rawBytes.len), addr w, addr h, addr comp) == 0 or
     w <= 0 or h <= 0 or int64(w) * int64(h) > MaxImagePixels:
    raise newException(IOError, "stb_image failed to decode PNG/JPEG/GIF image (bad header or oversized).")
  let pixels = stbiLoadFromMemory(ptrBuf, cint(rawBytes.len), addr w, addr h, addr comp, 4.cint)
  if pixels == nil or w <= 0 or h <= 0:
    raise newException(IOError, "stb_image failed to decode PNG/JPEG/GIF image.")
  defer:
    stbiImageFree(pixels)
  let totalBytes = int(w) * int(h) * 4
  var outBuf = newSeq[uint8](totalBytes)
  copyMem(addr outBuf[0], pixels, totalBytes)
  result = DecodedImage(width: int32(w), height: int32(h), rgba: outBuf)

proc decodeBase64Image*(b64: string): DecodedImage =
  ## Decodes base64-encoded PNG/JPEG/GIF asset into RGBA8 pixels.
  if b64.len == 0:
    raise newException(ValueError, "Empty base64 image payload.")
  if b64.len > 0x7FFFFFFF:
    raise newException(ValueError, "Base64 image payload too large.")
  result = decodeImageBytes(decode(b64))

proc decodeAssetImage*(asset: ImageAsset): DecodedImage =
  ## Decodes one baked ImageAsset; empty/corrupt payloads yield an empty image.
  if asset.dataBase64.len == 0: return DecodedImage()
  try: decodeBase64Image(asset.dataBase64)
  except CatchableError: DecodedImage()
