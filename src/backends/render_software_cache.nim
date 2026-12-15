## Bounded decoded-asset cache for the software renderer (renderToRgba).
## Layer 3 (backends): imports ./image_stb ONLY.

import ./image_stb

const MaxDecodedAssets = 64

type
  DecodedAssetEntry = object
    id: string
    b64: string
    img: ref DecodedImage

var gDecodedAssets {.threadvar.}: seq[DecodedAssetEntry]

proc decodedAssetCached*(imageId, b64: string): ref DecodedImage =
  ## Returns a shared decoded image for (id, base64 payload), decoding once.
  ## Entries are kept bounded; a changed payload for the same id re-decodes.
  if imageId.len == 0 or b64.len == 0: return nil
  for i in 0 ..< gDecodedAssets.len:
    if gDecodedAssets[i].id == imageId and gDecodedAssets[i].b64 == b64:
      return gDecodedAssets[i].img
  var decoded = decodeBase64Image(b64)
  if gDecodedAssets.len >= MaxDecodedAssets:
    gDecodedAssets.setLen(0)
  var img = new(DecodedImage)
  img[] = move(decoded)
  gDecodedAssets.add(DecodedAssetEntry(id: imageId, b64: b64, img: img))
  result = img
