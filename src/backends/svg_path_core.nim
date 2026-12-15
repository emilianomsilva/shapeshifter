## SVG parser core types, paint/attribute helpers, and polyline emit.
## Layer 3 (backends): imports contracts/* and std/* ONLY.

import std/[math, strutils]
import contracts/[geometry, nodes]

const
  SvgWhite* = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  SvgClear* = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)

type
  SvgPaint* = object
    fill*: Color
    fillSet*: bool
    stroke*: Color
    strokeSet*: bool
    strokeW*: float32
    opacity*: float32

proc parseHexColor(s: string): tuple[col: Color, ok: bool] =
  result = (Color(), false)
  let t = s.strip().toLowerAscii()
  if t == "none" or t == "transparent":
    return (SvgClear, true)
  if t == "currentcolor" or t == "white":
    return (SvgWhite, true)
  if t == "black":
    return (Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8), true)
  if t.startsWith("#"):
    let h = t[1 .. ^1]
    try:
      if h.len == 3:
        let r = parseHexInt(h[0] & h[0]); let g = parseHexInt(h[1] & h[1]); let b = parseHexInt(h[2] & h[2])
        return (Color(r: uint8(r), g: uint8(g), b: uint8(b), a: 255'u8), true)
      if h.len >= 6:
        let r = parseHexInt(h[0 .. 1]); let g = parseHexInt(h[2 .. 3]); let b = parseHexInt(h[4 .. 5])
        return (Color(r: uint8(r), g: uint8(g), b: uint8(b), a: 255'u8), true)
    except ValueError:
      return result
    return result
  if t.startsWith("rgb"):
    var nums: seq[int] = @[]
    var cur = ""
    for ch in t:
      if ch.isDigit:
        cur.add(ch)
      else:
        if cur.len > 0: nums.add(parseInt(cur)); cur = ""
    if cur.len > 0: nums.add(parseInt(cur))
    if nums.len >= 3:
      return (Color(r: uint8(clamp(nums[0], 0, 255)), g: uint8(clamp(nums[1], 0, 255)),
                    b: uint8(clamp(nums[2], 0, 255)), a: 255'u8), true)
    return result
  case t
  of "red": result = (Color(r: 255'u8, g: 0'u8, b: 0'u8, a: 255'u8), true)
  of "green": result = (Color(r: 0'u8, g: 128'u8, b: 0'u8, a: 255'u8), true)
  of "blue": result = (Color(r: 0'u8, g: 0'u8, b: 255'u8, a: 255'u8), true)
  of "gray", "grey": result = (Color(r: 128'u8, g: 128'u8, b: 128'u8, a: 255'u8), true)
  else: discard

proc withAlpha*(c: Color; a01: float32): Color {.inline.} =
  Color(r: c.r, g: c.g, b: c.b,
        a: uint8(clamp(int(round(float32(c.a) * clamp(a01, 0.0'f32, 1.0'f32))), 0, 255)))

proc attrOf*(tag: string; name: string): string =
  var i = 0
  while i < tag.len:
    var j = i
    while j < tag.len and (tag[j].isAlphaAscii or tag[j] == '-'):
      inc j
    if j > i and tag[i ..< j] == name:
      var k = j
      while k < tag.len and tag[k] == ' ': inc k
      if k < tag.len and tag[k] == '=':
        inc k
        while k < tag.len and tag[k] == ' ': inc k
        if k < tag.len and (tag[k] == '"' or tag[k] == '\''):
          let q = tag[k]; inc k
          let start = k
          while k < tag.len and tag[k] != q: inc k
          return tag[start ..< k]
        let start = k
        while k < tag.len and tag[k] != ' ' and tag[k] != '/' and tag[k] != '>': inc k
        return tag[start ..< k]
    i = j + 1
  result = ""

proc styleAttrOf*(tag: string; name: string): string =
  let st = attrOf(tag, "style")
  if st.len == 0: return ""
  for part in st.split(';'):
    let kv = part.split(':', 1)
    if kv.len == 2 and kv[0].strip().toLowerAscii() == name:
      return kv[1].strip()
  result = ""

proc paintFrom*(tag: string; parent: SvgPaint): SvgPaint =
  result = parent
  for (nm, isFill) in [("fill", true), ("stroke", false)]:
    var v = attrOf(tag, nm)
    if v.len == 0: v = styleAttrOf(tag, nm)
    if v.len > 0:
      let (c, ok) = parseHexColor(v)
      if ok:
        if isFill: result.fill = c; result.fillSet = true
        else: result.stroke = c; result.strokeSet = true
  var sw = attrOf(tag, "stroke-width")
  if sw.len == 0: sw = styleAttrOf(tag, "stroke-width")
  if sw.len > 0:
    try: result.strokeW = parseFloat(sw).float32
    except CatchableError: discard
  var op = attrOf(tag, "opacity")
  if op.len > 0:
    try: result.opacity = clamp(parseFloat(op).float32, 0.0'f32, 1.0'f32)
    except CatchableError: discard
  let fo = attrOf(tag, "fill-opacity")
  if fo.len > 0:
    try: result.fill = withAlpha(result.fill, parseFloat(fo).float32)
    except CatchableError: discard
  let so = attrOf(tag, "stroke-opacity")
  if so.len > 0:
    try: result.stroke = withAlpha(result.stroke, parseFloat(so).float32)
    except CatchableError: discard

proc parseNums*(s: string): seq[float32] =
  result = @[]
  var i = 0
  while i < s.len:
    let ch = s[i]
    if ch.isDigit or ch == '-' or ch == '+' or ch == '.':
      var j = i
      if s[j] == '-' or s[j] == '+': inc j
      var seenDot = false
      while j < s.len and (s[j].isDigit or s[j] == '.'):
        if s[j] == '.':
          if seenDot: break
          seenDot = true
        inc j
      if j < s.len and (s[j] == 'e' or s[j] == 'E'):
        var k = j + 1
        if k < s.len and (s[k] == '-' or s[k] == '+'): inc k
        while k < s.len and s[k].isDigit: inc k
        j = k
      try: result.add(parseFloat(s[i ..< j]).float32)
      except CatchableError: discard
      i = j
    else:
      inc i

proc numAttr*(tag: string; name: string; fallback = 0.0'f32): float32 =
  let v = attrOf(tag, name)
  if v.len == 0: return fallback
  try: result = parseFloat(v).float32
  except CatchableError: result = fallback

type
  Mat2* = object
    ## SVG affine transform: x' = a*x + c*y + e, y' = b*x + d*y + f.
    a*, b*, c*, d*, e*, f*: float32

  SvgBuilder* = object
    minX*, minY*, vw*, vh*: float32
    mat*: Mat2
    ops*: seq[VectorPathOp]

const IdentityMat2* = Mat2(a: 1.0'f32, b: 0.0'f32, c: 0.0'f32, d: 1.0'f32, e: 0.0'f32, f: 0.0'f32)

proc normPt(b: SvgBuilder; x, y: float32): tuple[x, y: float32] {.inline.} =
  let tx = b.mat.a * x + b.mat.c * y + b.mat.e
  let ty = b.mat.b * x + b.mat.d * y + b.mat.f
  result = ((tx - b.minX) / max(0.0001'f32, b.vw), (ty - b.minY) / max(0.0001'f32, b.vh))

proc emitPoly*(b: var SvgBuilder; pts: openArray[float32]; closed: bool; p: SvgPaint) =
  if pts.len < 4: return
  var norm = newSeqOfCap[float32](pts.len)
  var i = 0
  while i + 1 < pts.len:
    let (nx, ny) = b.normPt(pts[i], pts[i + 1])
    norm.add(nx); norm.add(ny)
    i += 2
  let fillC = if p.fillSet: withAlpha(p.fill, p.opacity) else: SvgClear
  let strokeC = if p.strokeSet: withAlpha(p.stroke, p.opacity) else: SvgClear
  b.ops.add(VectorPathOp(
    opKind: voPolyline, points: norm, closed: closed,
    fillColor: fillC, strokeColor: strokeC,
    strokeWidth: if strokeC.a > 0'u8: max(0.0'f32, p.strokeW / max(0.0001'f32, b.vw)) else: 0.0'f32,
    strokeCap: 1'i32, strokeJoin: 1'i32))
