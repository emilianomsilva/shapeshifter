## Shared compact-JSON builders for conformance vector extension runners.
## Pure, deterministic helpers: no OS/GPU/display dependencies.
## Scalar/primitive spec decoders live here; node/widget decoders live in
## conformance_vectors_common_widgets.nim.

import std/[json, strutils]
import contracts/[animation_types, geometry, layout_ext_types, nodes, style]

const
  VecTol* = 0.01'f32

proc near*(a, b: float32; tol = VecTol): bool {.inline.} =
  abs(a - b) <= tol

proc jF*(n: JsonNode): float32 {.inline.} =
  if n == nil: 0.0'f32
  elif n.kind == JInt: float32(n.getBiggestInt())
  elif n.kind == JFloat: float32(n.getFloat())
  else: 0.0'f32

proc jF*(n: JsonNode; key: string; def = 0.0'f32): float32 {.inline.} =
  if n != nil and n.hasKey(key): jF(n[key]) else: def

proc jRect*(n: JsonNode): Rect =
  if n == nil or n.kind != JObject:
    return Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  Rect(x: jF(n["x"]), y: jF(n["y"]), w: jF(n["w"]), h: jF(n["h"]))

proc jColor*(n: JsonNode; def = Color()): Color =
  if n == nil or n.kind != JObject:
    return def
  Color(r: uint8(clamp(n["r"].getInt(), 0, 255)),
        g: uint8(clamp(n["g"].getInt(), 0, 255)),
        b: uint8(clamp(n["b"].getInt(), 0, 255)),
        a: uint8(clamp(n["a"].getInt(), 0, 255)))

proc jColor*(n: JsonNode; key: string; def: Color): Color {.inline.} =
  if n != nil and n.hasKey(key): jColor(n[key], def) else: def

proc jEdges*(n: JsonNode): EdgeInsets =
  if n == nil or n.kind != JObject: return EdgeInsets()
  EdgeInsets(top: jF(n["top"]), right: jF(n["right"]),
             bottom: jF(n["bottom"]), left: jF(n["left"]))

proc jRadii*(n: JsonNode): CornerRadii =
  if n == nil or n.kind != JObject: return CornerRadii()
  CornerRadii(topLeft: jF(n["topLeft"]), topRight: jF(n["topRight"]),
              bottomRight: jF(n["bottomRight"]), bottomLeft: jF(n["bottomLeft"]))

proc jTransform*(n: JsonNode): Transform2D =
  if n == nil or n.kind != JObject: return IdentityTransform
  Transform2D(
    translateX: jF(n, "translateX"), translateY: jF(n, "translateY"),
    scaleX: jF(n, "scaleX", 1.0'f32), scaleY: jF(n, "scaleY", 1.0'f32),
    rotationRad: jF(n, "rotationRad"),
    originX: jF(n, "originX"), originY: jF(n, "originY")
  )

proc jShadow*(n: JsonNode): BoxShadow =
  if n == nil or n.kind != JObject: return BoxShadow()
  BoxShadow(offsetX: jF(n, "offsetX"), offsetY: jF(n, "offsetY"),
            blurRadius: jF(n, "blurRadius"), spreadRadius: jF(n, "spreadRadius"),
            color: jColor(n, "color", Color()), inset: n.getOrDefault("inset").getBool(false))

proc parseBoxFit*(s: string): BoxFit =
  case s
  of "fill": bfFill
  of "contain": bfContain
  of "cover": bfCover
  of "fitWidth": bfFitWidth
  of "fitHeight": bfFitHeight
  of "none": bfNoneFit
  of "scaleDown": bfScaleDown
  else: raise newException(ValueError, "Unknown fit: " & s)

proc parseNodeKind*(s: string): NodeKind =
  case s
  of "panel": nkPanel
  of "button": nkButton
  of "textInput": nkTextInput
  of "viewport": nkViewport
  of "textArea": nkTextArea
  of "richText": nkRichText
  of "table": nkTable
  of "checkbox": nkCheckbox
  of "radio": nkRadio
  of "select": nkSelect
  of "slider": nkSlider
  of "switch": nkSwitch
  of "progress": nkProgress
  of "icon": nkIcon
  of "document": nkDocument
  else: raise newException(ValueError, "Unknown node kind: " & s)

proc jIntOrEnum*(n: JsonNode; names: openArray[string]): int32 =
  if n == nil: return 0'i32
  if n.kind == JInt: return int32(n.getBiggestInt())
  if n.kind == JString:
    let s = n.getStr()
    for i, name in names:
      if name == s: return int32(i)
  raise newException(ValueError, "Unknown enum token")

proc parseVectorOpKind(n: JsonNode): VectorOpKind =
  let v = jIntOrEnum(n, ["polyline", "quad", "cubic", "arc"])
  case v
  of 1'i32: voQuad
  of 2'i32: voCubic
  of 3'i32: voArc
  else: voPolyline

proc jVectorOp*(n: JsonNode): VectorPathOp =
  var pts: seq[float32] = @[]
  if n.hasKey("points") and n["points"].kind == JArray:
    for v in n["points"]: pts.add(jF(v))
  VectorPathOp(
    opKind: parseVectorOpKind(n.getOrDefault("opKind")),
    points: pts,
    closed: n.getOrDefault("closed").getBool(false),
    fillColor: jColor(n, "fillColor", Color()),
    strokeColor: jColor(n, "strokeColor", Color()),
    strokeWidth: jF(n, "strokeWidth"),
    strokeCap: jIntOrEnum(n.getOrDefault("strokeCap"), ["butt", "round", "square"]),
    strokeJoin: jIntOrEnum(n.getOrDefault("strokeJoin"), ["miter", "round", "bevel"])
  )

proc jIconSpec*(n: JsonNode): IconSpec =
  if n == nil or n.kind != JObject: return IconSpec()
  var paths: seq[VectorPathOp] = @[]
  if n.hasKey("paths"):
    for p in n["paths"]: paths.add(jVectorOp(p))
  let kindStr = n.getOrDefault("kind").getStr("ikNone")
  var kind = ikNone
  try:
    kind = parseEnum[IconKind](kindStr)
  except ValueError:
    kind = ikNone
  let srcStr = n.getOrDefault("source").getStr("iksVector")
  let source = case srcStr
    of "iksGlyph", "glyph": iksGlyph
    of "iksImage", "image": iksImage
    else: iksVector
  IconSpec(kind: kind, source: source,
           codepoint: int32(n.getOrDefault("codepoint").getInt(0)),
           fontRole: int32(n.getOrDefault("fontRole").getInt(0)),
           paths: paths,
           viewBoxW: jF(n, "viewBoxW", 24.0'f32), viewBoxH: jF(n, "viewBoxH", 24.0'f32),
           imageId: n.getOrDefault("imageId").getStr(""),
           useCurrentColor: n.getOrDefault("useCurrentColor").getBool(false),
           mirrorRtl: n.getOrDefault("mirrorRtl").getBool(false))

proc jGradient*(n: JsonNode): GradientSpec =
  if n == nil or n.kind != JObject: return GradientSpec()
  var stops: seq[GradientStop] = @[]
  if n.hasKey("stops"):
    for s in n["stops"]:
      stops.add(GradientStop(offset: jF(s["offset"]), color: jColor(s["color"])))
  let kind = case n.getOrDefault("kind").getStr("none")
    of "linear": gkLinear
    of "radial": gkRadial
    else: gkNone
  GradientSpec(kind: kind, angleDeg: jF(n, "angleDeg"), cx: jF(n, "cx", 0.5'f32),
               cy: jF(n, "cy", 0.5'f32), stops: stops)
