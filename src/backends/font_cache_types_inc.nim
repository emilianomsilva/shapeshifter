## Cache key/entry types for font_stb (textually included; shares its scope).

type
  FaceReqKey = object
    cp: int32
    weight: int32
    mono, italic: bool

  FaceReq = tuple[info: ptr StbttFontInfo, ftIdx: int32, faceIdx: int32,
                  realBold: bool, realItalic: bool, stbValid: bool, namedIdx: int32]

  ShapeKey = object
    text: string
    fontSizeBits: uint32
    fontWeight: int32
    mono, italic: bool
    faceGen: uint32

  VMetricsKey = object
    fontSizeBits: uint32
    weight: int32
    mono: bool

func hash(k: FaceReqKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.cp)
  h = h !& hash(k.weight)
  h = h !& hash(k.mono)
  h = h !& hash(k.italic)
  result = !$h

func hash(k: ShapeKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.text)
  h = h !& hash(k.fontSizeBits)
  h = h !& hash(k.fontWeight)
  h = h !& hash(k.mono)
  h = h !& hash(k.italic)
  h = h !& hash(k.faceGen)
  result = !$h

func hash(k: VMetricsKey): Hash =
  var h: Hash = 0
  h = h !& hash(k.fontSizeBits)
  h = h !& hash(k.weight)
  h = h !& hash(k.mono)
  result = !$h
