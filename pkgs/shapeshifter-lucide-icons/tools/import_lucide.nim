## Pure-Nim Lucide SVG -> shapeshifter icon-data importer.
## Reads Lucide `.svg` files (24x24 viewBox, stroke style) from a source
## directory and regenerates `src/lucide_data.nim` in this package:
## paths preserved as VectorPathOp polylines/quads/cubics (arcs flattened),
## coordinates normalized to [0..1], stroke width as viewBox fraction.
## The optional kind_map.txt (IconKind -> lucide basename lines) drives the
## generated `lucideIconForKind` mapping.
##
## Usage (from the package root):
##   nim c -r tools/import_lucide.nim -- --src assets/lucide --out src/lucide_data.nim
##   nim c -r tools/import_lucide.nim -- --src assets/lucide --out src/lucide_data.nim --kinds assets/lucide/kind_map.txt
##
## Icons: Lucide (ISC, with Feather-derived icons under MIT) - see ../LICENSE.

import std/[algorithm, math, os, strutils]

type
  OpRec = object
    kind: string          ## "poly" | "quad" | "cubic"
    pts: seq[float32]     ## normalized flat x,y pairs
    closed: bool

proc fmtF(v: float32): string =
  var s = formatFloat(float64(v), ffDecimal, 6)
  if '.' in s:
    while s.len > 0 and s[^1] == '0':
      s.setLen(s.len - 1)
    if s.len > 0 and s[^1] == '.':
      s.setLen(s.len - 1)
  if s.len == 0 or s == "-0":
    s = "0"
  s & "'f32"

proc attrValue(tag, name: string): string =
  ## Extract name="value" (or name='value') from one SVG tag's text.
  let key = name & "="
  var i = tag.find(key)
  if i < 0:
    return ""
  i += key.len
  if i >= tag.len:
    return ""
  let quote = tag[i]
  if quote notin {'"', '\''}:
    var j = i
    while j < tag.len and tag[j] notin {' ', '\t', '\n', '\r', '>', '/'}:
      inc j
    return tag[i ..< j]
  let start = i + 1
  var j = start
  while j < tag.len and tag[j] != quote:
    inc j
  tag[start ..< j]

proc parseFloats(s: string): seq[float32] =
  ## Lenient SVG number list (space/comma separators, signs, decimals).
  var i = 0
  while i < s.len:
    while i < s.len and s[i] in {' ', '\t', '\n', '\r', ','}:
      inc i
    if i >= s.len:
      break
    var j = i
    if s[j] in {'+', '-'}:
      inc j
    var seenDigit = false
    while j < s.len and s[j] in Digits:
      seenDigit = true
      inc j
    if j < s.len and s[j] == '.':
      inc j
      while j < s.len and s[j] in Digits:
        seenDigit = true
        inc j
    if j < s.len and s[j] in {'e', 'E'}:
      var k = j + 1
      if k < s.len and s[k] in {'+', '-'}:
        inc k
      var expDigits = false
      while k < s.len and s[k] in Digits:
        expDigits = true
        inc k
      if expDigits:
        j = k
    if seenDigit:
      result.add(float32(parseFloat(s[i ..< j])))
    i = max(j, i + 1)

proc arcFlatten(x1, y1, rx0, ry0, rotDeg, largeArc, sweep, x2, y2: float32): seq[tuple[x, y: float32]] =
  ## SVG endpoint->center arc conversion (spec F.6.5), flattened to points
  ## excluding the start point, including the endpoint.
  var rx = abs(rx0)
  var ry = abs(ry0)
  if rx < 0.000001'f32 or ry < 0.000001'f32 or (x1 == x2 and y1 == y2):
    return @[(x2, y2)]
  let phi = rotDeg * PI / 180.0'f32
  let cosPhi = cos(phi)
  let sinPhi = sin(phi)
  let dx = (x1 - x2) / 2.0'f32
  let dy = (y1 - y2) / 2.0'f32
  let x1p = cosPhi * dx + sinPhi * dy
  let y1p = -sinPhi * dx + cosPhi * dy
  var lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
  if lambda > 1.0'f32:
    let s = sqrt(lambda)
    rx *= s
    ry *= s
    lambda = 1.0'f32
  let num = max(0.0'f32, rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p)
  let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
  var co = if den == 0.0'f32: 0.0'f32 else: sqrt(num / den)
  if largeArc == sweep:
    co = -co
  let cxp = co * rx * y1p / ry
  let cyp = co * -ry * x1p / rx
  let cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2.0'f32
  let cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2.0'f32
  let ux = (x1p - cxp) / rx
  let uy = (y1p - cyp) / ry
  let vx = (-x1p - cxp) / rx
  let vy = (-y1p - cyp) / ry
  let theta1 = arctan2(uy, ux)
  var dTheta = arctan2(ux * vy - uy * vx, ux * vx + uy * vy)
  if sweep == 0.0'f32 and dTheta > 0.0'f32:
    dTheta -= 2.0'f32 * PI
  if sweep == 1.0'f32 and dTheta < 0.0'f32:
    dTheta += 2.0'f32 * PI
  let steps = max(2, int32(ceil(abs(dTheta) / (PI / 8.0'f32))))
  for i in 1 .. steps:
    let ang = theta1 + dTheta * float32(i) / float32(steps)
    let px = cx + rx * cos(ang) * cosPhi - ry * sin(ang) * sinPhi
    let py = cy + rx * cos(ang) * sinPhi + ry * sin(ang) * cosPhi
    result.add((float32(px), float32(py)))

proc parsePathData(d: string; scaleX, scaleY, minX, minY: float32): seq[OpRec] =
  ## Parse one SVG path `d` into normalized ops (polylines flushed at curves,
  ## single quad/cubic ops per segment, arcs flattened into the polyline).
  proc nx(x: float32): float32 = (x - minX) * scaleX
  proc ny(y: float32): float32 = (y - minY) * scaleY
  var buf: seq[float32] = @[]
  var ops: seq[OpRec] = @[]
  var cx = 0.0'f32
  var cy = 0.0'f32
  var sx = 0.0'f32
  var sy = 0.0'f32
  var prevC2x = 0.0'f32
  var prevC2y = 0.0'f32
  var prevQx = 0.0'f32
  var prevQy = 0.0'f32
  var prevCmd = '\0'
  proc flushPoly(closed: bool) =
    if buf.len >= 4:
      ops.add(OpRec(kind: "poly", pts: buf, closed: closed))
    buf = @[]
  proc readNums(s: string; start: var int; count: int): seq[float32] =
    ## Read up to `count` numbers starting at `start` (advances start).
    var got: seq[float32] = @[]
    while got.len < count:
      while start < s.len and s[start] in {' ', '\t', '\n', '\r', ','}:
        inc start
      if start >= s.len or s[start] in Letters:
        break
      var j = start
      if s[j] in {'+', '-'}:
        inc j
      var seenDigit = false
      while j < s.len and s[j] in Digits:
        seenDigit = true
        inc j
      if j < s.len and s[j] == '.':
        inc j
        while j < s.len and s[j] in Digits:
          seenDigit = true
          inc j
      if j < s.len and s[j] in {'e', 'E'}:
        var k = j + 1
        if k < s.len and s[k] in {'+', '-'}:
          inc k
        var expDigits = false
        while k < s.len and s[k] in Digits:
          expDigits = true
          inc k
        if expDigits:
          j = k
      if not seenDigit:
        break
      got.add(float32(parseFloat(s[start ..< j])))
      start = j
    result = got
  var i = 0
  var cmd = '\0'
  while i < d.len:
    while i < d.len and d[i] in {' ', '\t', '\n', '\r', ','}:
      inc i
    if i >= d.len:
      break
    if d[i] in Letters:
      cmd = d[i]
      inc i
      if cmd in {'Z', 'z'}:
        if buf.len >= 4:
          buf.add(buf[0])
          buf.add(buf[1])
        flushPoly(true)
        cx = sx
        cy = sy
        prevCmd = cmd
        continue
    if cmd == '\0':
      break
    let rel = cmd in {'m', 'l', 'h', 'v', 'c', 's', 'q', 't', 'a'}
    case cmd.toUpperAscii()
    of 'M':
      let nums = readNums(d, i, 2)
      if nums.len < 2:
        break
      flushPoly(false)
      cx = (if rel: cx + nums[0] else: nums[0])
      cy = (if rel: cy + nums[1] else: nums[1])
      sx = cx
      sy = cy
      buf.add(nx(cx))
      buf.add(ny(cy))
      cmd = (if rel: 'l' else: 'L') ## subsequent pairs are implicit lineto
    of 'L':
      let nums = readNums(d, i, 2)
      if nums.len < 2:
        break
      cx = (if rel: cx + nums[0] else: nums[0])
      cy = (if rel: cy + nums[1] else: nums[1])
      buf.add(nx(cx))
      buf.add(ny(cy))
    of 'H':
      let nums = readNums(d, i, 1)
      if nums.len < 1:
        break
      cx = (if rel: cx + nums[0] else: nums[0])
      buf.add(nx(cx))
      buf.add(ny(cy))
    of 'V':
      let nums = readNums(d, i, 1)
      if nums.len < 1:
        break
      cy = (if rel: cy + nums[0] else: nums[0])
      buf.add(nx(cx))
      buf.add(ny(cy))
    of 'C':
      let nums = readNums(d, i, 6)
      if nums.len < 6:
        break
      let x1 = (if rel: cx + nums[0] else: nums[0])
      let y1 = (if rel: cy + nums[1] else: nums[1])
      let x2 = (if rel: cx + nums[2] else: nums[2])
      let y2 = (if rel: cy + nums[3] else: nums[3])
      let x = (if rel: cx + nums[4] else: nums[4])
      let y = (if rel: cy + nums[5] else: nums[5])
      flushPoly(false)
      ops.add(OpRec(kind: "cubic",
        pts: @[nx(cx), ny(cy), nx(x1), ny(y1), nx(x2), ny(y2), nx(x), ny(y)],
        closed: false))
      prevC2x = x2
      prevC2y = y2
      cx = x
      cy = y
    of 'S':
      let nums = readNums(d, i, 4)
      if nums.len < 4:
        break
      let x1 = (if prevCmd in {'C', 'c', 'S', 's'}: 2.0'f32 * cx - prevC2x else: cx)
      let y1 = (if prevCmd in {'C', 'c', 'S', 's'}: 2.0'f32 * cy - prevC2y else: cy)
      let x2 = (if rel: cx + nums[0] else: nums[0])
      let y2 = (if rel: cy + nums[1] else: nums[1])
      let x = (if rel: cx + nums[2] else: nums[2])
      let y = (if rel: cy + nums[3] else: nums[3])
      flushPoly(false)
      ops.add(OpRec(kind: "cubic",
        pts: @[nx(cx), ny(cy), nx(x1), ny(y1), nx(x2), ny(y2), nx(x), ny(y)],
        closed: false))
      prevC2x = x2
      prevC2y = y2
      cx = x
      cy = y
    of 'Q':
      let nums = readNums(d, i, 4)
      if nums.len < 4:
        break
      let qx = (if rel: cx + nums[0] else: nums[0])
      let qy = (if rel: cy + nums[1] else: nums[1])
      let x = (if rel: cx + nums[2] else: nums[2])
      let y = (if rel: cy + nums[3] else: nums[3])
      flushPoly(false)
      ops.add(OpRec(kind: "quad",
        pts: @[nx(cx), ny(cy), nx(qx), ny(qy), nx(x), ny(y)], closed: false))
      prevQx = qx
      prevQy = qy
      cx = x
      cy = y
    of 'T':
      let nums = readNums(d, i, 2)
      if nums.len < 2:
        break
      let qx = (if prevCmd in {'Q', 'q', 'T', 't'}: 2.0'f32 * cx - prevQx else: cx)
      let qy = (if prevCmd in {'Q', 'q', 'T', 't'}: 2.0'f32 * cy - prevQy else: cy)
      let x = (if rel: cx + nums[0] else: nums[0])
      let y = (if rel: cy + nums[1] else: nums[1])
      flushPoly(false)
      ops.add(OpRec(kind: "quad",
        pts: @[nx(cx), ny(cy), nx(qx), ny(qy), nx(x), ny(y)], closed: false))
      prevQx = qx
      prevQy = qy
      cx = x
      cy = y
    of 'A':
      let nums = readNums(d, i, 7)
      if nums.len < 7:
        break
      let x = (if rel: cx + nums[5] else: nums[5])
      let y = (if rel: cy + nums[6] else: nums[6])
      for pt in arcFlatten(cx, cy, nums[0], nums[1], nums[2], nums[3], nums[4], x, y):
        buf.add(nx(pt.x))
        buf.add(ny(pt.y))
      cx = x
      cy = y
    else:
      inc i
      prevCmd = cmd
      continue
    prevCmd = cmd
  flushPoly(false)
  ops

proc shapeToOps(tag, attrs: string; scaleX, scaleY, minX, minY: float32): seq[OpRec] =
  ## Convert one non-path SVG element to normalized ops (closed shapes are
  ## flattened to polylines; coordinates normalized by the caller scales).
  proc nx(x: float32): float32 = (x - minX) * scaleX
  proc ny(y: float32): float32 = (y - minY) * scaleY
  proc f(name: string; fallback = 0.0'f32): float32 =
    let v = attrValue(attrs, name)
    if v.len == 0: fallback else: float32(parseFloat(v))
  case tag
  of "line":
    result.add(OpRec(kind: "poly", closed: false,
      pts: @[nx(f("x1")), ny(f("y1")), nx(f("x2")), ny(f("y2"))]))
  of "polyline", "polygon":
    let nums = parseFloats(attrValue(attrs, "points"))
    var pts: seq[float32] = @[]
    var k = 0
    while k + 1 < nums.len:
      pts.add(nx(nums[k]))
      pts.add(ny(nums[k + 1]))
      k += 2
    if pts.len >= 4:
      result.add(OpRec(kind: "poly", pts: pts, closed: tag == "polygon"))
  of "circle":
    let cx = f("cx")
    let cy = f("cy")
    let r = f("r")
    var pts: seq[float32] = @[]
    for s in 0 ..< 24:
      let a = 6.283185307179586'f32 * float32(s) / 24.0'f32
      pts.add(nx(cx + r * cos(a)))
      pts.add(ny(cy + r * sin(a)))
    result.add(OpRec(kind: "poly", pts: pts, closed: true))
  of "ellipse":
    let cx = f("cx")
    let cy = f("cy")
    let rx = f("rx")
    let ry = f("ry")
    var pts: seq[float32] = @[]
    for s in 0 ..< 24:
      let a = 6.283185307179586'f32 * float32(s) / 24.0'f32
      pts.add(nx(cx + rx * cos(a)))
      pts.add(ny(cy + ry * sin(a)))
    result.add(OpRec(kind: "poly", pts: pts, closed: true))
  of "rect":
    let x = f("x")
    let y = f("y")
    let w = f("width")
    let h = f("height")
    let rx = min(f("rx"), min(w, h) / 2.0'f32)
    var pts: seq[float32] = @[]
    proc ryOf(a: float32): float32 = rx * sin(a)
    proc corner(cx, cy, a0: float32) =
      let steps = (if rx > 0.0'f32: 4 else: 0)
      for s in 0 .. steps:
        let a = a0 + (PI / 2.0'f32) * float32(s) / float32(max(1, steps))
        pts.add(nx(cx + rx * cos(a)))
        pts.add(ny(cy + ryOf(a)))
    pts.add(nx(x + rx))
    pts.add(ny(y))
    corner(x + w - rx, y + rx, -PI / 2.0'f32)
    corner(x + w - rx, y + h - rx, 0.0'f32)
    corner(x + rx, y + h - rx, PI / 2.0'f32)
    corner(x + rx, y + rx, PI)
    result.add(OpRec(kind: "poly", pts: pts, closed: true))
  else:
    discard

proc parseSvg(svg: string): tuple[ops: seq[OpRec], viewW, viewH, strokeW: float32] =
  ## Parse one Lucide-style SVG document into normalized ops + stroke width.
  var vb = parseFloats(attrValue(svg, "viewBox"))
  if vb.len < 4:
    vb = @[0.0'f32, 0.0'f32, 24.0'f32, 24.0'f32]
  let minX = vb[0]
  let minY = vb[1]
  let vw = (if vb[2] != 0.0'f32: vb[2] else: 24.0'f32)
  let vh = (if vb[3] != 0.0'f32: vb[3] else: 24.0'f32)
  let scaleX = 1.0'f32 / vw
  let scaleY = 1.0'f32 / vh
  var strokeW = 2.0'f32
  let swText = attrValue(svg, "stroke-width")
  if swText.len > 0:
    strokeW = float32(parseFloat(swText))
  var i = svg.find('<')
  while i >= 0 and i < svg.len:
    var j = i + 1
    if j < svg.len and svg[j] == '/':
      let closeEnd = svg.find('>', j)
      if closeEnd < 0:
        break
      i = svg.find('<', closeEnd + 1)
      continue
    while j < svg.len and svg[j] notin {' ', '\t', '\n', '\r', '>', '/'}:
      inc j
    let tag = svg[i + 1 ..< j]
    let tagEnd = svg.find('>', j)
    if tagEnd < 0:
      break
    let attrs = svg[j ..< tagEnd]
    if tag == "path":
      let d = attrValue(attrs, "d")
      if d.len > 0:
        for op in parsePathData(d, scaleX, scaleY, minX, minY):
          result.ops.add(op)
    elif tag in ["circle", "rect", "line", "polyline", "polygon", "ellipse"]:
      for op in shapeToOps(tag, attrs, scaleX, scaleY, minX, minY):
        result.ops.add(op)
    i = svg.find('<', tagEnd + 1)
  result.viewW = vw
  result.viewH = vh
  result.strokeW = strokeW / vw

proc opNim(op: OpRec; strokeFrac: float32): string =
  let kindName = case op.kind
    of "quad": "voQuad"
    of "cubic": "voCubic"
    else: "voPolyline"
  var pts = ""
  for k, v in op.pts:
    if k > 0:
      pts.add(", ")
    pts.add(fmtF(v))
  result = "VectorPathOp(opKind: " & kindName & ", points: @[" & pts &
    "], closed: " & (if op.closed: "true" else: "false") &
    ", fillColor: LucideClear, strokeColor: LucideWhite, strokeWidth: " &
    fmtF(strokeFrac) & ", strokeCap: 1'i32, strokeJoin: 1'i32)"

proc main() =
  var srcDir = "assets/lucide"
  var outPath = "src/lucide_data.nim"
  var kindsPath = ""
  let args = commandLineParams()
  var ai = 0
  while ai < args.len:
    case args[ai]
    of "--src":
      if ai + 1 < args.len: srcDir = args[ai + 1]; inc ai
    of "--out":
      if ai + 1 < args.len: outPath = args[ai + 1]; inc ai
    of "--kinds":
      if ai + 1 < args.len: kindsPath = args[ai + 1]; inc ai
    else: discard
    inc ai
  var names: seq[string] = @[]
  for kind, path in walkDir(srcDir):
    if kind == pcFile and path.endsWith(".svg"):
      names.add(path.extractFilename().split('.')[0])
  names.sort()
  if names.len == 0:
    stderr.writeLine("import_lucide: no .svg files in " & srcDir)
    quit(1)
  var body = ""
  body.add("## GENERATED by tools/import_lucide.nim - do not edit by hand.\n")
  body.add("## Source: Lucide icons (ISC; Feather-derived icons MIT) - see ../LICENSE.\n")
  body.add("## Regenerate: nim c -r tools/import_lucide.nim -- --src assets/lucide --out src/lucide_data.nim\n\n")
  body.add("import contracts/[geometry, nodes]\n\n")
  body.add("const\n")
  body.add("  LucideWhite = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)\n")
  body.add("  LucideClear = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)\n\n")
  body.add("proc lucidePaths*(name: string): seq[VectorPathOp] =\n")
  body.add("  case name\n")
  for name in names:
    let svg = readFile(srcDir / (name & ".svg"))
    let parsed = parseSvg(svg)
    body.add("  of \"" & name & "\":\n")
    if parsed.ops.len == 0:
      body.add("    @[]\n")
    else:
      body.add("    @[\n")
      for op in parsed.ops:
        body.add("      " & opNim(op, parsed.strokeW) & ",\n")
      body.add("    ]\n")
  body.add("  else: @[]\n\n")
  body.add("proc lucideIconSpec*(name: string): IconSpec =\n")
  body.add("  ## IconSpec by Lucide name; unknown names yield an empty ikNone vector spec.\n")
  body.add("  let paths = lucidePaths(name)\n")
  body.add("  if paths.len == 0:\n")
  body.add("    return IconSpec(kind: ikNone, source: iksVector)\n")
  body.add("  IconSpec(kind: ikNone, source: iksVector, codepoint: 0'i32, fontRole: 0'i32,\n")
  body.add("           paths: paths, viewBoxW: 24.0'f32, viewBoxH: 24.0'f32,\n")
  body.add("           imageId: \"\", useCurrentColor: true, mirrorRtl: false)\n\n")
  body.add("const LucideIconNames*: array[" & $names.len & ", string] = [")
  for idx, name in names:
    if idx > 0:
      body.add(", ")
    body.add("\"" & name & "\"")
  body.add("]\n")
  if kindsPath.len > 0 and fileExists(kindsPath):
    body.add("\nproc lucideIconForKind*(kind: IconKind): IconSpec =\n")
    body.add("  ## IconSpec for a framework IconKind via the Lucide name map;\n")
    body.add("  ## unmapped kinds yield an empty ikNone spec (caller falls back).\n")
    body.add("  result = lucideIconSpec(case kind\n")
    for line in readFile(kindsPath).splitLines():
      let trimmed = line.strip()
      if trimmed.len == 0 or trimmed.startsWith("#"):
        continue
      let parts = trimmed.splitWhitespace()
      if parts.len >= 2:
        body.add("    of " & parts[0] & ": \"" & parts[1] & "\"\n")
    body.add("    else: \"\")\n")
    body.add("  if result.paths.len > 0:\n")
    body.add("    result.kind = kind\n")
    body.add("    case kind\n")
    for mk in ["ikArrowLeft", "ikArrowRight", "ikChevronLeft", "ikChevronRight"]:
      body.add("    of " & mk & ": result.mirrorRtl = true\n")
    body.add("    else: discard\n")
  createDir(parentDir(outPath))
  writeFile(outPath, body)
  echo "import_lucide: wrote ", names.len, " icons to ", outPath

when isMainModule:
  main()
