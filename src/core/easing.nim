## Pure CSS cubic-bezier solver, linear interpolation, 2D transform math, and @keyframes evaluation.
## Specification: docs/09_WEBVIEW_PARITY_VISION.md Phase 8 & spec/ir_schema_v2.json.

import std/[algorithm, math]
import contracts/[animation_types, geometry, style]

type
  ColorTrack* = object
    active*: bool
    fromVal*, curVal*, targetVal*: Color
    elapsed*, duration*, delay*: float32
    timing*: CubicBezier

  F32Track* = object
    active*: bool
    fromVal*, curVal*, targetVal*: float32
    elapsed*, duration*, delay*: float32
    timing*: CubicBezier

  TransformTrack* = object
    active*: bool
    fromVal*, curVal*, targetVal*: Transform2D
    elapsed*, duration*, delay*: float32
    timing*: CubicBezier

  ShadowTrack* = object
    active*: bool
    fromVal*, curVal*, targetVal*: BoxShadow
    elapsed*, duration*, delay*: float32
    timing*: CubicBezier

func solveCubicBezier*(b: CubicBezier; t: float32): float32 =
  ## Solves CSS cubic-bezier(x1, y1, x2, y2) for time t using Newton-Raphson + bisection.
  if t <= 0.0'f32: return 0.0'f32
  if t >= 1.0'f32: return 1.0'f32
  if abs(b.x1 - b.y1) < 0.0001'f32 and abs(b.x2 - b.y2) < 0.0001'f32:
    return t
  let cx = 3.0'f32 * b.x1
  let bx = 3.0'f32 * (b.x2 - b.x1) - cx
  let ax = 1.0'f32 - cx - bx
  let cy = 3.0'f32 * b.y1
  let by = 3.0'f32 * (b.y2 - b.y1) - cy
  let ay = 1.0'f32 - cy - by

  var u = t
  var solved = false
  for _ in 0 ..< 6:
    let xEst = ((ax * u + bx) * u + cx) * u - t
    if abs(xEst) < 0.00001'f32:
      solved = true
      break
    let dx = (3.0'f32 * ax * u + 2.0'f32 * bx) * u + cx
    if abs(dx) < 0.00001'f32:
      break
    u = clamp(u - xEst / dx, 0.0'f32, 1.0'f32)

  if not solved:
    var lo = 0.0'f32
    var hi = 1.0'f32
    u = t
    for _ in 0 ..< 14:
      let xEst = ((ax * u + bx) * u + cx) * u
      if abs(xEst - t) < 0.00001'f32:
        break
      if t > xEst: lo = u
      else: hi = u
      u = (lo + hi) * 0.5'f32
  result = ((ay * u + by) * u + cy) * u

func lerpF32*(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

func lerpU8(a, b: uint8; t: float32): uint8 {.inline.} =
  uint8(clamp(int(round(lerpF32(float32(a), float32(b), t))), 0, 255))

func lerpColor*(a, b: Color; t: float32): Color {.inline.} =
  Color(r: lerpU8(a.r, b.r, t), g: lerpU8(a.g, b.g, t),
        b: lerpU8(a.b, b.b, t), a: lerpU8(a.a, b.a, t))

func lerpTransform*(a, b: Transform2D; t: float32): Transform2D {.inline.} =
  Transform2D(
    translateX: lerpF32(a.translateX, b.translateX, t),
    translateY: lerpF32(a.translateY, b.translateY, t),
    scaleX: lerpF32(a.scaleX, b.scaleX, t),
    scaleY: lerpF32(a.scaleY, b.scaleY, t),
    rotationRad: lerpF32(a.rotationRad, b.rotationRad, t),
    originX: lerpF32(a.originX, b.originX, t),
    originY: lerpF32(a.originY, b.originY, t)
  )

func effectiveTransform*(st: VisualStyle): Transform2D {.inline.} =
  if st.hasTransform: st.transform else: IdentityTransform

func composeTransform*(outerT, innerT: Transform2D): Transform2D {.inline.} =
  ## Full 2D affine composition (AUDIT IMP-12): the inner transform is applied
  ## first, then the outer one. The previous shortcut added rotations and
  ## scaled the inner rotation by the outer scaleX (scale2 . rot45 == rot90)
  ## and ignored the outer rotation when translating. `origin` is folded into
  ## the translation because applyTransformToRect treats both identically.
  let sox = max(0.001'f32, outerT.scaleX); let soy = max(0.001'f32, outerT.scaleY)
  let six = max(0.001'f32, innerT.scaleX); let siy = max(0.001'f32, innerT.scaleY)
  let oc = cos(outerT.rotationRad); let os = sin(outerT.rotationRad)
  let ic = cos(innerT.rotationRad); let isn = sin(innerT.rotationRad)
  ## M = (R_outer * S_outer) * (R_inner * S_inner)
  let o00 = oc * sox; let o01 = -os * soy
  let o10 = os * sox; let o11 = oc * soy
  let i00 = ic * six; let i01 = -isn * siy
  let i10 = isn * six; let i11 = ic * siy
  let m00 = o00 * i00 + o01 * i10
  let m01 = o00 * i01 + o01 * i11
  let m10 = o10 * i00 + o11 * i10
  let m11 = o10 * i01 + o11 * i11
  let itx = innerT.translateX + innerT.originX
  let ity = innerT.translateY + innerT.originY
  let otx = outerT.translateX + outerT.originX
  let oty = outerT.translateY + outerT.originY
  result = Transform2D(
    translateX: o00 * itx + o01 * ity + otx,
    translateY: o10 * itx + o11 * ity + oty,
    scaleX: sqrt(m00 * m00 + m10 * m10),
    scaleY: sqrt(m01 * m01 + m11 * m11),
    rotationRad: arctan2(m10, m00),
    originX: 0.0'f32,
    originY: 0.0'f32
  )

func applyTransformToRect*(r: Rect; t: Transform2D): Rect {.inline.} =
  ## ADR-015: origin is an offset from the rect center ((0,0) = center pivot,
  ## the legacy behavior). With rotation, returns the AABB of the rotated rect.
  let sx = max(0.001'f32, t.scaleX)
  let sy = max(0.001'f32, t.scaleY)
  let cx = r.x + r.w * 0.5'f32 + t.originX
  let cy = r.y + r.h * 0.5'f32 + t.originY
  let hw = r.w * 0.5'f32; let hh = r.h * 0.5'f32
  let cs = cos(t.rotationRad); let sn = sin(t.rotationRad)
  var minX = 1.0e9'f32; var minY = 1.0e9'f32; var maxX = -1.0e9'f32; var maxY = -1.0e9'f32
  for (ox, oy) in [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]:
    let px = ox * sx; let py = oy * sy
    let wx = cx + px * cs - py * sn + t.translateX
    let wy = cy + px * sn + py * cs + t.translateY
    minX = min(minX, wx); maxX = max(maxX, wx)
    minY = min(minY, wy); maxY = max(maxY, wy)
  result = Rect(x: minX, y: minY, w: maxX - minX, h: maxY - minY)

func scaleStyleByTransform*(style: VisualStyle; t: Transform2D): VisualStyle =
  result = style
  let s = clamp((max(0.001'f32, t.scaleX) + max(0.001'f32, t.scaleY)) * 0.5'f32, 0.05'f32, 10.0'f32)
  if abs(s - 1.0'f32) < 0.001'f32: return
  result.fontSize = max(1.0'f32, style.fontSize * s)
  result.lineHeight = max(1.0'f32, style.lineHeight * s)
  result.radius = style.radius * s
  result.borderWidth = style.borderWidth * s
  result.padding = EdgeInsets(
    top: style.padding.top * s, right: style.padding.right * s,
    bottom: style.padding.bottom * s, left: style.padding.left * s
  )
  if style.hasRadii:
    result.radii = CornerRadii(
      topLeft: style.radii.topLeft * s, topRight: style.radii.topRight * s,
      bottomRight: style.radii.bottomRight * s, bottomLeft: style.radii.bottomLeft * s
    )

func isReversed*(dir: AnimationDirection; iterIdx: int): bool {.inline.} =
  case dir
  of adNormal: false
  of adReverse: true
  of adAlternate: (iterIdx mod 2) == 1
  of adAlternateReverse: (iterIdx mod 2) == 0

proc sampleKeyframes*(def: KeyframeDef; spec: AnimationSpec; elapsed: float32;
                      style: var VisualStyle; outTransform: var Transform2D;
                      hasAnimTransform: var bool) =
  if def.stops.len == 0 or spec.durationSec <= 0.0'f32 or spec.iterationCount == 0.0'f32:
    return
  if elapsed < spec.delaySec and spec.fillMode notin {afBackwards, afBoth}:
    return
  let localT = max(0.0'f32, elapsed - spec.delaySec)
  let finite = spec.iterationCount > 0.0'f32
  let totalDur = if finite: spec.durationSec * spec.iterationCount else: 0.0'f32
  var rawPhase: float32
  var iterIdx: int
  if finite and localT >= totalDur:
    if spec.fillMode notin {afForwards, afBoth}:
      return
    iterIdx = max(0, int(ceil(spec.iterationCount)) - 1)
    let rem = spec.iterationCount - floor(spec.iterationCount)
    rawPhase = if rem > 0.0001'f32: rem else: 1.0'f32
  else:
    let fIter = floor(localT / spec.durationSec)
    iterIdx = int(fIter)
    rawPhase = clamp((localT - fIter * spec.durationSec) / spec.durationSec, 0.0'f32, 1.0'f32)
  let phase = if isReversed(spec.direction, iterIdx): 1.0'f32 - rawPhase else: rawPhase
  var stops = def.stops
  stops.sort(proc(a, b: KeyframeStop): int = cmp(a.offset, b.offset))
  var i0 = 0
  var i1 = 0
  for i in 0 .. stops.high:
    if stops[i].offset <= phase: i0 = i
    if stops[i].offset >= phase: i1 = i; break
  if stops[i1].offset < phase: i1 = stops.high
  let span = stops[i1].offset - stops[i0].offset
  let segT =
    if span > 0.0001'f32:
      solveCubicBezier(spec.timing, clamp((phase - stops[i0].offset) / span, 0.0'f32, 1.0'f32))
    else: 0.0'f32
  let s0 = stops[i0]
  let s1 = stops[i1]
  if s0.hasBgColor and s1.hasBgColor: style.bgColor = lerpColor(s0.bgColor, s1.bgColor, segT)
  elif s0.hasBgColor: style.bgColor = s0.bgColor
  if s0.hasBorderColor and s1.hasBorderColor: style.borderColor = lerpColor(s0.borderColor, s1.borderColor, segT)
  elif s0.hasBorderColor: style.borderColor = s0.borderColor
  if s0.hasTextColor and s1.hasTextColor: style.textColor = lerpColor(s0.textColor, s1.textColor, segT)
  elif s0.hasTextColor: style.textColor = s0.textColor
  if s0.hasOpacity and s1.hasOpacity: style.opacity = clamp(lerpF32(s0.opacity, s1.opacity, segT), 0.0'f32, 1.0'f32)
  elif s0.hasOpacity: style.opacity = s0.opacity
  if s0.hasRadius and s1.hasRadius: style.radius = max(0.0'f32, lerpF32(s0.radius, s1.radius, segT))
  elif s0.hasRadius: style.radius = s0.radius
  if s0.hasTransform and s1.hasTransform:
    outTransform = lerpTransform(s0.transform, s1.transform, segT)
    hasAnimTransform = true
  elif s0.hasTransform:
    outTransform = s0.transform
    hasAnimTransform = true
