proc parseRect(n: JsonNode): Rect =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected Rect JSON object.")
  result = Rect(
    x: numF32(n["x"]), y: numF32(n["y"]),
    w: numF32(n["w"]), h: numF32(n["h"])
  )

proc parseEdgeInsets(n: JsonNode): EdgeInsets =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected EdgeInsets JSON object.")
  result = EdgeInsets(
    top: numF32(n["top"]), right: numF32(n["right"]),
    bottom: numF32(n["bottom"]), left: numF32(n["left"])
  )

proc parseAnchor(n: JsonNode): AnchorSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected AnchorSpec JSON object.")
  result = AnchorSpec(
    ax: numF32(n["ax"]), ay: numF32(n["ay"]),
    aw: numF32(n["aw"]), ah: numF32(n["ah"]),
    minW: numF32(n["minW"]), minH: numF32(n["minH"])
  )

func parseTextAlign(s: string): TextAlign =
  case s
  of "left": taLeft
  of "center": taCenter
  of "right": taRight
  else: raise newException(ValueError, fmt"Unknown textAlign: {s}")

func parseTextVAlign(s: string): TextVAlign =
  case s
  of "top": tvTop
  of "center": tvCenter
  else: raise newException(ValueError, fmt"Unknown textVAlign: {s}")

func parseOverflowPolicy(s: string): OverflowPolicy =
  case s
  of "ellipsis": opEllipsis
  of "clip": opClip
  of "shrinkToFit": opShrinkToFit
  else: raise newException(ValueError, fmt"Unknown overflowPolicy: {s}")

func parseBoxFit(s: string): BoxFit =
  case s
  of "fill": bfFill
  of "contain": bfContain
  of "cover": bfCover
  of "fitWidth": bfFitWidth
  of "fitHeight": bfFitHeight
  of "none", "noneFit", "bfNoneFit": bfNoneFit
  of "scaleDown": bfScaleDown
  else: raise newException(ValueError, fmt"Unknown fit: {s}")

func parseCursorKind(s: string): CursorKind =
  case s
  of "default": ckDefault
  of "pointer": ckPointer
  of "text": ckText
  of "resizeEW", "ew-resize": ckResizeEW
  of "resizeNS", "ns-resize": ckResizeNS
  of "resizeNWSE", "nwse-resize": ckResizeNWSE
  of "resizeNESW", "nesw-resize": ckResizeNESW
  of "grab": ckGrab
  of "grabbing": ckGrabbing
  of "notAllowed", "not-allowed": ckNotAllowed
  of "wait": ckWait
  of "crosshair": ckCrosshair
  of "move": ckMove
  else: raise newException(ValueError, fmt"Unknown cursor: {s}")

func parseNodeKind(s: string): NodeKind =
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
  of "document": nkDocument
  else: raise newException(ValueError, fmt"Unknown node kind: {s}")

func parseLayoutDirection(s: string): LayoutDirection =
  case s
  of "ltr": ldLtr
  of "rtl": ldRtl
  else: raise newException(ValueError, fmt"Unknown direction: {s}")

proc parseRadii(n: JsonNode): CornerRadii =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected CornerRadii JSON object.")
  result = CornerRadii(
    topLeft: numF32(n["topLeft"]), topRight: numF32(n["topRight"]),
    bottomRight: numF32(n["bottomRight"]), bottomLeft: numF32(n["bottomLeft"])
  )

proc parseEdgeColors(n: JsonNode): EdgeColors =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected EdgeColors JSON object.")
  result = EdgeColors(
    top: parseColor(n["top"]), right: parseColor(n["right"]),
    bottom: parseColor(n["bottom"]), left: parseColor(n["left"])
  )

proc parseBoxShadow(n: JsonNode): BoxShadow =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected BoxShadow JSON object.")
  result = BoxShadow(
    offsetX: numF32(n["offsetX"]), offsetY: numF32(n["offsetY"]),
    blurRadius: max(0.0'f32, numF32(n["blurRadius"])),
    spreadRadius: numF32(n["spreadRadius"]),
    color: parseColor(n["color"]),
    inset: n["inset"].getBool()
  )

func parseGradientKind(s: string): GradientKind =
  case s
  of "none": gkNone
  of "linear": gkLinear
  of "radial": gkRadial
  else: raise newException(ValueError, fmt"Unknown gradient kind: {s}")

proc parseGradient(n: JsonNode): GradientSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected GradientSpec JSON object.")
  let stopsArr = n["stops"]
  var stops = newSeqOfCap[GradientStop](stopsArr.len)
  for s in stopsArr:
    stops.add(GradientStop(
      offset: clamp(numF32(s["offset"]), 0.0'f32, 1.0'f32),
      color: parseColor(s["color"])
    ))
  result = GradientSpec(
    kind: parseGradientKind(n["kind"].getStr()),
    angleDeg: numF32(n["angleDeg"]),
    cx: numF32(n["cx"]), cy: numF32(n["cy"]),
    stops: stops
  )

func parseVectorOpKind(s: string): VectorOpKind =
  case s
  of "polyline", "voPolyline": voPolyline
  of "quad", "voQuad": voQuad
  of "cubic", "voCubic": voCubic
  of "arc", "voArc": voArc
  else: raise newException(ValueError, fmt"Unknown vector opKind: {s}")

func parseStrokeCap(s: string): int32 =
  case s
  of "", "butt": 0'i32
  of "round": 1'i32
  of "square": 2'i32
  else: raise newException(ValueError, fmt"Unknown strokeCap: {s}")

func parseStrokeJoin(s: string): int32 =
  case s
  of "", "miter": 0'i32
  of "round": 1'i32
  of "bevel": 2'i32
  else: raise newException(ValueError, fmt"Unknown strokeJoin: {s}")

func parseIconKind(s: string): IconKind =
  try:
    result = parseEnum[IconKind](s)
  except ValueError:
    raise newException(ValueError, fmt"Unknown icon kind: {s}")

func parseIconSource(s: string): IconSourceKind =
  case s
  of "iksVector", "vector": iksVector
  of "iksGlyph", "glyph": iksGlyph
  of "iksImage", "image": iksImage
  else: raise newException(ValueError, fmt"Unknown icon source: {s}")

proc parseSvgPaths(arr: JsonNode): seq[VectorPathOp] =
  if arr == nil or arr.kind != JArray:
    return @[]
  result = newSeqOfCap[VectorPathOp](arr.len)
  for p in arr:
    if p.kind != JObject: continue
    var pts: seq[float32] = @[]
    let ptsArr = if p.hasKey("points") and p["points"].kind == JArray: p["points"] else: newJArray()
    for v in ptsArr:
      pts.add(numF32(v))
    result.add(VectorPathOp(
      opKind: (if p.hasKey("opKind"): parseVectorOpKind(p["opKind"].getStr()) else: voPolyline),
      points: pts,
      closed: p["closed"].getBool(),
      fillColor: parseColor(p["fillColor"]),
      strokeColor: parseColor(p["strokeColor"]),
      strokeWidth: max(0.0'f32, numF32(p["strokeWidth"])),
      strokeCap: (if p.hasKey("strokeCap"): parseStrokeCap(p["strokeCap"].getStr()) else: 0'i32),
      strokeJoin: (if p.hasKey("strokeJoin"): parseStrokeJoin(p["strokeJoin"].getStr()) else: 0'i32)
    ))

proc parseIconSpec(n: JsonNode): IconSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected IconSpec JSON object.")
  result = IconSpec(
    kind: (if n.hasKey("kind"): parseIconKind(n["kind"].getStr()) else: ikNone),
    source: (if n.hasKey("source"): parseIconSource(n["source"].getStr()) else: iksVector),
    codepoint: (if n.hasKey("codepoint"): int32(n["codepoint"].getBiggestInt()) else: 0'i32),
    fontRole: (if n.hasKey("fontRole"): int32(n["fontRole"].getBiggestInt()) else: 0'i32),
    paths: (if n.hasKey("paths"): parseSvgPaths(n["paths"]) else: @[]),
    viewBoxW: (if n.hasKey("viewBoxW"): numF32(n["viewBoxW"]) else: 0.0'f32),
    viewBoxH: (if n.hasKey("viewBoxH"): numF32(n["viewBoxH"]) else: 0.0'f32),
    imageId: n.getOrDefault("imageId").getStr(""),
    useCurrentColor: n.getOrDefault("useCurrentColor").getBool(false),
    mirrorRtl: n.getOrDefault("mirrorRtl").getBool(false)
  )

proc parseVisualStyle(n: JsonNode): VisualStyle =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected VisualStyle JSON object.")
  let fw = n["fontWeight"].getInt()
  if fw < 100 or fw > 900:
    raise newException(ValueError, fmt"fontWeight out of 100..900 range: {fw}")
  result = VisualStyle(
    bgColor: parseColor(n["bgColor"]),
    borderColor: parseColor(n["borderColor"]),
    textColor: parseColor(n["textColor"]),
    selectionColor: parseColor(n["selectionColor"]),
    borderWidth: numF32(n["borderWidth"]),
    radius: numF32(n["radius"]),
    fontSize: clamp(numF32(n["fontSize"]), 0.0'f32, 512.0'f32), # audit hardening: bound rasterizer input
    lineHeight: numF32(n["lineHeight"]),
    fontWeight: int32(fw),
    letterSpacing: (if n.hasKey("letterSpacing"): numF32(n["letterSpacing"]) else: 0.0'f32),
    monospace: n.getOrDefault("monospace").getBool(false),
    opacity: numF32(n["opacity"]),
    padding: parseEdgeInsets(n["padding"]),
    textAlign: parseTextAlign(n["textAlign"].getStr()),
    hasRadii: n.hasKey("radii"),
    radii: (if n.hasKey("radii"): parseRadii(n["radii"]) else: CornerRadii()),
    hasEdgeBorders: n.hasKey("edgeWidths") or n.hasKey("edgeColors"),
    edgeWidths: (if n.hasKey("edgeWidths"): parseEdgeInsets(n["edgeWidths"]) else: EdgeInsets()),
    edgeColors: (if n.hasKey("edgeColors"): parseEdgeColors(n["edgeColors"]) else: EdgeColors()),
    shadow: (if n.hasKey("shadow"): parseBoxShadow(n["shadow"]) else: BoxShadow()),
    shadows: (if n.hasKey("shadows") and n["shadows"].kind == JArray:
                var ss: seq[BoxShadow] = @[]
                for s in n["shadows"]: ss.add(parseBoxShadow(s))
                ss
              else: @[]),
    outlineColor: (if n.hasKey("outlineColor"): parseColor(n["outlineColor"]) else: Color()),
    outlineWidth: (if n.hasKey("outlineWidth"): max(0.0'f32, numF32(n["outlineWidth"])) else: 0.0'f32),
    outlineOffset: (if n.hasKey("outlineOffset"): numF32(n["outlineOffset"]) else: 0.0'f32),
    gradient: (if n.hasKey("gradient"): parseGradient(n["gradient"]) else: GradientSpec(kind: gkNone, stops: @[])),
    hasTransform: n.hasKey("transform"),
    transform: (if n.hasKey("transform"): parseTransform2D(n["transform"]) else: IdentityTransform)
  )

proc zeroViewportSpec(): ViewportSpec =
  ## Zero viewport spec for non-viewport nodes (single construction site).
  ViewportSpec(
    rowHeight: 0.0'f32, rowPaddingX: 0.0'f32,
    rowHoverColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
    rowSelectedColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
    scrollbarThumbColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  )

proc parseViewportSpec(n: JsonNode): ViewportSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected ViewportSpec JSON object.")
  result = ViewportSpec(
    rowHeight: numF32(n["rowHeight"]),
    rowPaddingX: numF32(n["rowPaddingX"]),
    rowHoverColor: parseColor(n["rowHoverColor"]),
    rowSelectedColor: parseColor(n["rowSelectedColor"]),
    scrollbarThumbColor: parseColor(n["scrollbarThumbColor"]),
    scrollbarTrackColor: (if n.hasKey("scrollbarTrackColor"): parseColor(n["scrollbarTrackColor"]) else: Color()),
    scrollbarWidth: (if n.hasKey("scrollbarWidth"): numF32(n["scrollbarWidth"]) else: 0.0'f32),
    scrollbarRadius: (if n.hasKey("scrollbarRadius"): numF32(n["scrollbarRadius"]) else: 0.0'f32)
  )

