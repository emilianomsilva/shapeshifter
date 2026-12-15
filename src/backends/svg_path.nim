## Pure-Nim SVG icon parser (ADR-015 follow-up, AUDIT Tier 1 §3):
## <path>/<circle>/<rect>/<line>/<polyline>/<polygon>/<ellipse> -> flattened
## normalized VectorPathOp polylines. Layer 3 (backends): imports contracts only.
## Curves/arcs flatten at parse time so consumers get backend-neutral vectors.

import std/[math, strutils]
import contracts/nodes
import ./[svg_path_core, svg_path_ops]
export svg_path_core.Mat2, svg_path_core.IdentityMat2

proc parseSvgIcon*(svgText: string): tuple[ops: seq[VectorPathOp], viewBoxW, viewBoxH: float32] =
  result = (@[], 24.0'f32, 24.0'f32)
  if not svgText.contains("<svg"):
    return result
  var b = SvgBuilder(minX: 0.0'f32, minY: 0.0'f32, vw: 24.0'f32, vh: 24.0'f32,
                     mat: IdentityMat2, ops: @[])
  let vb = attrOf(svgText, "viewBox")
  if vb.len > 0:
    let nums = parseNums(vb)
    if nums.len >= 4:
      b.minX = nums[0]; b.minY = nums[1]; b.vw = max(0.0001'f32, nums[2]); b.vh = max(0.0001'f32, nums[3])
  result.viewBoxW = b.vw; result.viewBoxH = b.vh

  var paintStack: seq[SvgPaint] = @[]
  var matStack: seq[Mat2] = @[]
  var curPaint = SvgPaint(fill: SvgWhite, fillSet: false, stroke: SvgClear,
                          strokeSet: false, strokeW: 1.0'f32, opacity: 1.0'f32)
  var i = 0
  while i < svgText.len:
    let lt = svgText.find('<', i)
    if lt < 0: break
    let gt = svgText.find('>', lt)
    if gt < 0: break
    let tag = svgText[lt + 1 ..< gt]
    i = gt + 1
    if tag.startsWith("?") or tag.startsWith("!"): continue
    if tag.startsWith("/"):
      let nm = tag[1 ..< tag.len].strip().toLowerAscii()
      if nm == "g" and paintStack.len > 0:
        curPaint = paintStack.pop()
        if matStack.len > 0:
          b.mat = matStack.pop()
      continue
    let selfClose = tag.endsWith("/")
    var nameEnd = 0
    while nameEnd < tag.len and tag[nameEnd].isAlphaAscii: inc nameEnd
    let name = tag[0 ..< nameEnd].toLowerAscii()
    if name == "svg":
      curPaint = paintFrom(tag, curPaint)
      continue
    if name == "g":
      if not selfClose:
        paintStack.add(curPaint)
        matStack.add(b.mat)
      curPaint = paintFrom(tag, curPaint)
      let gtr = attrOf(tag, "transform")
      if gtr.len > 0:
        b.mat = mulMat(b.mat, parseTransform(gtr))
      continue
    let p = paintFrom(tag, curPaint)
    let savedMat = b.mat
    let elemTr = attrOf(tag, "transform")
    if elemTr.len > 0:
      b.mat = mulMat(b.mat, parseTransform(elemTr))
    case name
    of "path":
      let d = attrOf(tag, "d")
      if d.len > 0:
        parsePathData(b, d, p)
    of "circle":
      let cx = numAttr(tag, "cx", b.minX); let cy = numAttr(tag, "cy", b.minY)
      let r = numAttr(tag, "r")
      if r > 0.0'f32:
        var pts: seq[float32] = @[]
        for si in 0 ..< 48:
          let ang = 6.283185307179586'f32 * float32(si) / 48.0'f32
          pts.add(cx + r * cos(ang)); pts.add(cy + r * sin(ang))
        b.emitPoly(pts, true, p)
    of "ellipse":
      let cx = numAttr(tag, "cx", b.minX); let cy = numAttr(tag, "cy", b.minY)
      let rx = numAttr(tag, "rx"); let ry = numAttr(tag, "ry")
      if rx > 0.0'f32 and ry > 0.0'f32:
        var pts: seq[float32] = @[]
        for si in 0 ..< 48:
          let ang = 6.283185307179586'f32 * float32(si) / 48.0'f32
          pts.add(cx + rx * cos(ang)); pts.add(cy + ry * sin(ang))
        b.emitPoly(pts, true, p)
    of "rect":
      let x = numAttr(tag, "x", b.minX); let y = numAttr(tag, "y", b.minY)
      let w = numAttr(tag, "width"); let h = numAttr(tag, "height")
      if w > 0.0'f32 and h > 0.0'f32:
        b.emitPoly(@[x, y, x + w, y, x + w, y + h, x, y + h], true, p)
    of "line":
      b.emitPoly(@[numAttr(tag, "x1", b.minX), numAttr(tag, "y1", b.minY),
                   numAttr(tag, "x2", b.minX), numAttr(tag, "y2", b.minY)], false, p)
    of "polyline", "polygon":
      let nums = parseNums(attrOf(tag, "points"))
      if nums.len >= 4:
        b.emitPoly(nums, name == "polygon", p)
    else:
      discard
    b.mat = savedMat
  result.ops = b.ops

proc svgHasCurrentColor*(svgText: string): bool =
  svgText.contains("currentColor")
