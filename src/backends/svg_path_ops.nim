## SVG path-data scanner: curves/arcs/transforms (split from svg_path).
## Layer 3 (backends): imports contracts/* via svg_path_core and std/*.

import std/[math, strutils]
import ./svg_path_core

proc mulMat*(o, i: Mat2): Mat2 =
  ## Composition: point -> i first, then o (SVG transform list order).
  Mat2(a: o.a * i.a + o.c * i.b, b: o.b * i.a + o.d * i.b,
       c: o.a * i.c + o.c * i.d, d: o.b * i.c + o.d * i.d,
       e: o.a * i.e + o.c * i.f + o.e, f: o.b * i.e + o.d * i.f + o.f)

proc parseTransform*(s: string): Mat2 =
  ## Parses an SVG transform list: translate/scale/rotate/matrix
  ## (skewX/skewY approximated as tan shears).
  result = IdentityMat2
  var i = 0
  while i < s.len:
    while i < s.len and not s[i].isAlphaAscii: inc i
    if i >= s.len: break
    var j = i
    while j < s.len and s[j].isAlphaAscii: inc j
    let fnName = s[i ..< j].toLowerAscii()
    i = j
    while i < s.len and s[i] != '(':
      if s[i].isAlphaAscii: break
      inc i
    if i >= s.len or s[i] != '(': break
    inc i
    let argStart = i
    while i < s.len and s[i] != ')': inc i
    let args = parseNums(s[argStart ..< i])
    if i < s.len: inc i
    var m = IdentityMat2
    case fnName
    of "translate":
      if args.len >= 1: m.e = args[0]
      if args.len >= 2: m.f = args[1]
    of "scale":
      if args.len >= 1: m.a = args[0]
      m.d = if args.len >= 2: args[1] else: m.a
      if args.len == 0: m.a = 1.0'f32; m.d = 1.0'f32
    of "rotate":
      if args.len >= 1:
        let rad = args[0] * (PI / 180.0'f32)
        let cs = cos(rad); let sn = sin(rad)
        m = Mat2(a: cs, b: sn, c: -sn, d: cs, e: 0.0'f32, f: 0.0'f32)
        if args.len >= 3:
          let cx = args[1]; let cy = args[2]
          m = mulMat(Mat2(a: 1.0'f32, b: 0.0'f32, c: 0.0'f32, d: 1.0'f32, e: cx, f: cy),
                     mulMat(m, Mat2(a: 1.0'f32, b: 0.0'f32, c: 0.0'f32, d: 1.0'f32, e: -cx, f: -cy)))
    of "matrix":
      if args.len >= 6:
        m = Mat2(a: args[0], b: args[1], c: args[2], d: args[3], e: args[4], f: args[5])
    of "skewx":
      if args.len >= 1: m.c = tan(args[0] * (PI / 180.0'f32))
    of "skewy":
      if args.len >= 1: m.b = tan(args[0] * (PI / 180.0'f32))
    else:
      discard
    result = mulMat(result, m)

proc nextSvgFlag(s: string; i: var int): bool =
  ## Arc flags are single '0'/'1' characters (may be packed, e.g. "0110").
  while i < s.len and s[i] != '0' and s[i] != '1':
    inc i
  if i >= s.len: return false
  result = s[i] == '1'
  inc i

proc flattenQuad(outPts: var seq[float32]; x0, y0, cx, cy, x1, y1: float32) =
  let steps = 32
  for i in 1 .. steps:
    let t = float32(i) / float32(steps); let u = 1.0'f32 - t
    outPts.add(u * u * x0 + 2.0'f32 * u * t * cx + t * t * x1)
    outPts.add(u * u * y0 + 2.0'f32 * u * t * cy + t * t * y1)

proc flattenCubic(outPts: var seq[float32]; x0, y0, c1x, c1y, c2x, c2y, x1, y1: float32) =
  let steps = 32
  for i in 1 .. steps:
    let t = float32(i) / float32(steps); let u = 1.0'f32 - t
    outPts.add(u * u * u * x0 + 3.0'f32 * u * u * t * c1x + 3.0'f32 * u * t * t * c2x + t * t * t * x1)
    outPts.add(u * u * u * y0 + 3.0'f32 * u * u * t * c1y + 3.0'f32 * u * t * t * c2y + t * t * t * y1)

proc nextSvgFloat(s: string; i: var int): float32 =
  while i < s.len and not (s[i].isDigit or s[i] == '-' or s[i] == '+' or s[i] == '.'):
    inc i
  if i >= s.len: return 0.0'f32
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
    var anyDigit = false
    while k < s.len and s[k].isDigit: anyDigit = true; inc k
    if anyDigit: j = k
  result = 0.0'f32
  try: result = parseFloat(s[i ..< j]).float32
  except CatchableError: discard
  i = j

proc parsePathData*(b: var SvgBuilder; d: string; p: SvgPaint) =
  var i = 0
  var cmd = 'M'
  var firstPair = true
  var cx = 0.0'f32; var cy = 0.0'f32
  var sx = 0.0'f32; var sy = 0.0'f32
  var pcx = 0.0'f32; var pcy = 0.0'f32
  var pqx = 0.0'f32; var pqy = 0.0'f32
  var cur: seq[float32] = @[]
  var closed = false
  while i < d.len:
    let ch = d[i]
    if ch.isAlphaAscii:
      cmd = ch
      firstPair = true
      inc i
      if cmd == 'Z' or cmd == 'z':
        if cur.len >= 2:
          cur.add(sx); cur.add(sy)
          cx = sx; cy = sy
        closed = true
        if cur.len >= 4:
          b.emitPoly(cur, closed, p)
        cur = @[]; closed = false
      continue
    if not (ch.isDigit or ch == '-' or ch == '+' or ch == '.'):
      inc i
      continue
    let rel = cmd.isLowerAscii()
    var up = toUpperAscii(cmd)
    if up == 'M' and not firstPair:
      up = 'L'
    firstPair = false
    case up
    of 'M':
      if cur.len >= 4:
        b.emitPoly(cur, closed, p)
      cur = @[]; closed = false
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      cx = if rel: cx + x else: x
      cy = if rel: cy + y else: y
      sx = cx; sy = cy
      cur = @[cx, cy]
      pcx = cx; pcy = cy; pqx = cx; pqy = cy
    of 'L':
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      cx = if rel: cx + x else: x
      cy = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      else: cur.add(cx); cur.add(cy)
      pcx = cx; pcy = cy; pqx = cx; pqy = cy
    of 'H':
      let x = nextSvgFloat(d, i)
      cx = if rel: cx + x else: x
      if cur.len == 0: cur = @[cx, cy]
      else: cur.add(cx); cur.add(cy)
      pcx = cx; pcy = cy; pqx = cx; pqy = cy
    of 'V':
      let y = nextSvgFloat(d, i)
      cy = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      else: cur.add(cx); cur.add(cy)
      pcx = cx; pcy = cy; pqx = cx; pqy = cy
    of 'C':
      let c1x = nextSvgFloat(d, i); let c1y = nextSvgFloat(d, i)
      let c2x = nextSvgFloat(d, i); let c2y = nextSvgFloat(d, i)
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      let nc1x = if rel: cx + c1x else: c1x
      let nc1y = if rel: cy + c1y else: c1y
      let nc2x = if rel: cx + c2x else: c2x
      let nc2y = if rel: cy + c2y else: c2y
      let nx = if rel: cx + x else: x
      let ny = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      flattenCubic(cur, cx, cy, nc1x, nc1y, nc2x, nc2y, nx, ny)
      pcx = nc2x; pcy = nc2y; pqx = nc2x; pqy = nc2y
      cx = nx; cy = ny
    of 'S':
      let c2x = nextSvgFloat(d, i); let c2y = nextSvgFloat(d, i)
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      let nc1x = 2.0'f32 * cx - pcx; let nc1y = 2.0'f32 * cy - pcy
      let nc2x = if rel: cx + c2x else: c2x
      let nc2y = if rel: cy + c2y else: c2y
      let nx = if rel: cx + x else: x
      let ny = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      flattenCubic(cur, cx, cy, nc1x, nc1y, nc2x, nc2y, nx, ny)
      pcx = nc2x; pcy = nc2y; pqx = nc2x; pqy = nc2y
      cx = nx; cy = ny
    of 'Q':
      let qx = nextSvgFloat(d, i); let qy = nextSvgFloat(d, i)
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      let nqx = if rel: cx + qx else: qx
      let nqy = if rel: cy + qy else: qy
      let nx = if rel: cx + x else: x
      let ny = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      flattenQuad(cur, cx, cy, nqx, nqy, nx, ny)
      pqx = nqx; pqy = nqy; pcx = nqx; pcy = nqy
      cx = nx; cy = ny
    of 'T':
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      let nqx = 2.0'f32 * cx - pqx; let nqy = 2.0'f32 * cy - pqy
      let nx = if rel: cx + x else: x
      let ny = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      flattenQuad(cur, cx, cy, nqx, nqy, nx, ny)
      pqx = nqx; pqy = nqy; pcx = nqx; pcy = nqy
      cx = nx; cy = ny
    of 'A':
      # Proper elliptical arc: endpoint->center conversion (SVG F.6.5)
      # with rotation and large-arc/sweep flags read flag-aware.
      var rx = abs(nextSvgFloat(d, i)); var ry = abs(nextSvgFloat(d, i))
      let rotDeg = nextSvgFloat(d, i)
      let largeArc = nextSvgFlag(d, i)
      let sweepFlag = nextSvgFlag(d, i)
      let x = nextSvgFloat(d, i); let y = nextSvgFloat(d, i)
      let nx = if rel: cx + x else: x
      let ny = if rel: cy + y else: y
      if cur.len == 0: cur = @[cx, cy]
      if rx < 0.0001'f32 or ry < 0.0001'f32:
        cur.add(nx); cur.add(ny)
      else:
        let phi = rotDeg * (PI / 180.0'f32)
        let cosP = cos(phi); let sinP = sin(phi)
        let dx2 = (cx - nx) * 0.5'f32; let dy2 = (cy - ny) * 0.5'f32
        let x1p = cosP * dx2 + sinP * dy2
        let y1p = -sinP * dx2 + cosP * dy2
        let lam = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lam > 1.0'f32:
          let sq = sqrt(lam)
          rx *= sq; ry *= sq
        let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var co = if den > 0.0001'f32: sqrt(max(0.0'f32, num / den)) else: 0.0'f32
        if largeArc == sweepFlag:
          co = -co
        let cxp = co * rx * y1p / ry
        let cyp = -co * ry * x1p / rx
        let ccx = cosP * cxp - sinP * cyp + (cx + nx) * 0.5'f32
        let ccy = sinP * cxp + cosP * cyp + (cy + ny) * 0.5'f32
        let th1 = arctan2((y1p - cyp) / ry, (x1p - cxp) / rx)
        var dth = arctan2((-y1p - cyp) / ry, (-x1p - cxp) / rx) - th1
        if not sweepFlag and dth > 0.0'f32:
          dth -= 2.0'f32 * float32(PI)
        elif sweepFlag and dth < 0.0'f32:
          dth += 2.0'f32 * float32(PI)
        let steps = clamp(int(abs(dth) / (PI / 16.0'f32)), 8, 96)
        for si in 1 .. steps:
          let ang = th1 + dth * float32(si) / float32(steps)
          let ex = rx * cos(ang); let ey = ry * sin(ang)
          cur.add(ccx + ex * cosP - ey * sinP)
          cur.add(ccy + ex * sinP + ey * cosP)
      pcx = cx; pcy = cy; pqx = cx; pqy = cy
      cx = nx; cy = ny
    else:
      discard nextSvgFloat(d, i)
  if cur.len >= 4:
    b.emitPoly(cur, closed, p)
