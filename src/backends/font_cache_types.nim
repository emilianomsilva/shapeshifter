## Cache key/entry types and hashes for the font engine.
## Layer 3 (backends): imports sibling font modules and std/hashes ONLY.

import std/hashes
import ./[font_harfbuzz, font_stb_ffi]

type
  FaceReqKey* = object
    cp*: int32
    weight*: int32
    mono*, italic*: bool

  FaceReq* = tuple[info: ptr StbttFontInfo, ftIdx: int32, faceIdx: int32,
                  realBold: bool, realItalic: bool, stbValid: bool, namedIdx: int32]

  ShapeCacheEntry* = object
    text*: string
    fontSizeBits*: uint32
    fontWeight*: int32
    mono*, italic*: bool
    faceGen*: uint32
    shaped*: ref seq[ShapedGlyph]

  VMetricsKey* = object
    fontSizeBits*: uint32
    weight*: int32
    mono*: bool

func hash*(k: FaceReqKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.cp)
  h = h !& hash(k.weight)
  h = h !& hash(k.mono)
  h = h !& hash(k.italic)
  result = !$h

func shapeKeyHash*(text: string; fontSizeBits: uint32; fontWeight: int32;
                  mono, italic: bool; faceGen: uint32): uint64 =
  ## Alloc-free FNV-1a over the cached shape parameters.
  var h = 0xcbf29ce484222325'u64
  for ch in text:
    h = (h xor uint64(uint8(ch))) * 0x100000001b3'u64
  for v in [fontSizeBits, cast[uint32](fontWeight), uint32(ord(mono)),
            uint32(ord(italic)), faceGen]:
    h = (h xor uint64(v)) * 0x100000001b3'u64
  result = h

func hash*(k: VMetricsKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.fontSizeBits)
  h = h !& hash(k.weight)
  h = h !& hash(k.mono)
  result = !$h
