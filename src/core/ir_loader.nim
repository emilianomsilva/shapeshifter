## Pure headless ScreenIR parser & validator (no OS/file I/O imports).
## Layer 2 (core): imports contracts and pure stdlib (json, sets, strformat, unicode) only.

import std/[json, sets, strformat, strutils, unicode]
import contracts/[animation_types, geometry, layout_ext_types, layout_types, nodes, scene_types, style, typography_types, widget_types]
import ./[class_deltas, ir_loader_scene, ir_loader_v2, ir_loader_widgets]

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

proc parseScreenIrJson*(root: JsonNode): ScreenIR =
  ## Parses a pre-parsed ScreenIR JSON tree into a validated pure ScreenIR value.
  if root == nil or root.kind != JObject:
    raise newException(ValueError, "ScreenIR root must be a JSON object.")
  let ver = root["schemaVersion"].getStr()
  if ver != IrSchemaVersion and ver != IrSchemaVersionV2:
    raise newException(ValueError, fmt"Unsupported IR schemaVersion: {ver}")

  var parsedImages: seq[ImageAsset] = @[]
  if root.hasKey("images") and root["images"].kind == JArray:
    for im in root["images"]:
      var iw = 0'i32
      var ih = 0'i32
      if im.hasKey("width") and im["width"].kind == JInt:
        iw = int32(clamp(im["width"].getBiggestInt(), 0'i64, int64(high(int32))))
      if im.hasKey("height") and im["height"].kind == JInt:
        ih = int32(clamp(im["height"].getBiggestInt(), 0'i64, int64(high(int32))))
      parsedImages.add(ImageAsset(
        id: im["id"].getStr(),
        mimeType: im["mimeType"].getStr(),
        dataBase64: im["dataBase64"].getStr(),
        width: iw,
        height: ih
      ))

  var parsedAnims: seq[KeyframeDef] = @[]
  if root.hasKey("animations") and root["animations"].kind == JArray:
    parsedAnims = parseKeyframeDefs(root["animations"])

  let nodesArr = root["nodes"]
  if nodesArr.kind != JArray:
    raise newException(ValueError, "ScreenIR.nodes must be a JSON array.")

  var parsedNodes = newSeqOfCap[InteractiveNode](nodesArr.len)
  var seenIds = initHashSet[string]()
  var prevZ = 0'i32

  for i in 0 ..< nodesArr.len:
    let n = nodesArr[i]
    let idStr = n["id"].getStr()
    if idStr.len == 0 or idStr in seenIds:
      raise newException(ValueError, fmt"Empty or duplicate node id: '{idStr}'")
    let kind = parseNodeKind(n["kind"].getStr())
    let z = i32Clamped(n, "zOrder")
    if z < 0'i32 or z < prevZ:
      raise newException(ValueError, fmt"Non-monotonic zOrder at node '{idStr}'")
    prevZ = z

    let clipId = n["parentClipId"].getStr()
    if clipId.len > 0 and clipId notin seenIds:
      raise newException(ValueError, fmt"parentClipId '{clipId}' on '{idStr}' must reference an earlier node.")

    let baseRect = parseRect(n["baseRect"])
    let styleNorm = parseVisualStyle(n["styleNormal"])
    let styleHov = if n.hasKey("styleHover"): parseVisualStyle(n["styleHover"]) else: styleNorm
    let styleAct = if n.hasKey("styleActive"): parseVisualStyle(n["styleActive"]) else: styleNorm
    let styleFoc = if n.hasKey("styleFocus"): parseVisualStyle(n["styleFocus"]) else: styleNorm
    let textVal = n["text"].getStr()
    let phVal = n["placeholder"].getStr()
    let vpSpec =
      if kind == nkViewport: parseViewportSpec(n["viewport"])
      else: ViewportSpec(
        rowHeight: 0.0'f32, rowPaddingX: 0.0'f32,
        rowHoverColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
        rowSelectedColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
        scrollbarThumbColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
      )
    let caretEnd = int32(textVal.runeLen)

    let laySpec =
      if n.hasKey("layout"): parseContainerLayout(n["layout"])
      else: ContainerLayout(mode: lmNone, flexDirection: fdRow, flexWrap: fwNowrap,
                            justifyContent: jcFlexStart, alignItems: aiStretch)
    let fiSpec =
      if n.hasKey("flexItem"): parseFlexItemSpec(n["flexItem"])
      else: FlexItemSpec(grow: 0.0'f32, shrink: 1.0'f32, basis: -1.0'f32, colSpan: 1'i32, rowSpan: 1'i32)
    let bpList = if n.hasKey("breakpoints"): parseBreakpoints(n["breakpoints"]) else: @[]
    let isVis = n["visible"].getBool()
    let actCls = if n.hasKey("activeClasses"):
                   var cls: seq[string] = @[]
                   for cItem in n["activeClasses"]: cls.add(cItem.getStr())
                   cls
                 else: @[]
    let clsDeltas = if n.hasKey("classDeltas"): parseStyleDeltas(n["classDeltas"]) else: @[]
    let dockStr = if n.hasKey("dockZone"): n["dockZone"].getStr() else: ""
    let bindAttrStr = if n.hasKey("bindAttr"): n["bindAttr"].getStr() else: "text"
    let tblParsed = if kind == nkTable and n.hasKey("table"): parseTableSpec(n["table"])
                    else: (TableSpec(), TableState(selectedRow: -1'i32, hoveredRow: -1'i32, sortCol: -1'i32))
    let formSpec = if n.hasKey("form"): parseFormControlSpec(n["form"]) else: FormControlSpec(selectedIndex: -1'i32)
    parsedNodes.add(InteractiveNode(
      id: idStr, kind: kind, zOrder: z, parentClipId: clipId,
      baseRect: baseRect, anchor: parseAnchor(n["anchor"]),
      styleNormal: styleNorm, styleHover: styleHov,
      styleActive: styleAct, styleFocus: styleFoc,
      text: textVal, i18nKey: n["i18nKey"].getStr(),
      placeholder: phVal, placeholderI18nKey: n["placeholderI18nKey"].getStr(),
      placeholderColor: parseColor(n["placeholderColor"]),
      overflowPolicy: parseOverflowPolicy(n["overflowPolicy"].getStr()),
      minFontSize: numF32(n["minFontSize"]),
      textVAlign: parseTextVAlign(n["textVAlign"].getStr()),
      cursor: parseCursorKind(n["cursor"].getStr()),
      disabled: n["disabled"].getBool(),
      readOnly: (if n.hasKey("readOnly"): n["readOnly"].getBool() else: false),
      visible: isVis,
      viewport: vpSpec,
      imageId: (if n.hasKey("imageId"): n["imageId"].getStr() else: ""),
      fit: (if n.hasKey("fit"): parseBoxFit(n["fit"].getStr()) else: bfFill),
      svgPaths: (if n.hasKey("svgPaths"): parseSvgPaths(n["svgPaths"]) else: @[]),
      parentId: (if n.hasKey("parentId"): n["parentId"].getStr() else: ""),
      transitions: (if n.hasKey("transitions"): parseTransitions(n["transitions"]) else: @[]),
      animation: (if n.hasKey("animation"): parseAnimationSpec(n["animation"]) else: AnimationSpec()),
      overlay: (if n.hasKey("overlay"): parseOverlaySpec(n["overlay"]) else: OverlaySpec()),
      overlayInitialOpen: (if n.hasKey("overlayInitialOpen"): n["overlayInitialOpen"].getBool() else: true),
      textArea: (if n.hasKey("textArea"): parseTextAreaSpec(n["textArea"]) else: TextAreaSpec()),
      spans: (if n.hasKey("spans"): parseRichSpans(n["spans"]) else: @[]),
      baseVisible: isVis, baseLayout: laySpec, layout: laySpec,
      baseFlexItem: fiSpec, flexItem: fiSpec, breakpoints: bpList,
      a11yRole: (if n.hasKey("a11yRole"): n["a11yRole"].getStr() else: ""),
      a11yLabel: (if n.hasKey("a11yLabel"): n["a11yLabel"].getStr() else: ""),
      a11yHint: (if n.hasKey("a11yHint"): n["a11yHint"].getStr() else: ""),
      a11yValue: (if n.hasKey("a11yValue"): n["a11yValue"].getStr() else: ""),
      icon: (if n.hasKey("icon"): parseIconSpec(n["icon"]) else: IconSpec()),
      bindKey: (if n.hasKey("bindKey"): n["bindKey"].getStr() else: ""),
      bindAttr: parseBindTarget(bindAttrStr),
      activeClasses: actCls, classDeltas: clsDeltas,
      dockZone: parseDockZone(dockStr),
      dockTitle: (if n.hasKey("dockTitle"): n["dockTitle"].getStr() else: ""),
      splitRatio: (if n.hasKey("splitRatio"): numF32(n["splitRatio"]) else: 0.25'f32),
      baseStyleNormal: styleNorm,
      table: tblParsed.spec,
      tableState: tblParsed.initState,
      form: formSpec,
      scene2d: (if n.hasKey("scene2d"): parseScene2DSpec(n["scene2d"]) else: Scene2D(cameraZoom: 1.0'f32)),
      hasScene2d: n.hasKey("scene2d") and n["scene2d"].kind == JObject,
      scene3d: (if n.hasKey("scene3d"): parseScene3DSpec(n["scene3d"]) else: Scene3D()),
      hasScene3d: n.hasKey("scene3d") and n["scene3d"].kind == JObject,
      widgetHint: (if n.hasKey("widgetHint"): parseWidgetHint(n["widgetHint"]) else: WidgetHintSpec()),
      rect: baseRect, displayText: textVal, displayPlaceholder: phVal,
      caretRuneIdx: caretEnd, selectionAnchor: caretEnd, scrollOffsetX: 0.0'f32,
      list: VirtualListState(itemCount: 0'i32, scrollY: 0.0'f32,
                             selectedIndex: NoRow, hoveredIndex: NoRow)
    ))
    if actCls.len > 0:
      applyClassDeltas(parsedNodes[^1])
    seenIds.incl(idStr)

  result = ScreenIR(
    schemaVersion: ver,
    screenId: root["screenId"].getStr(),
    title: root["title"].getStr(),
    titleI18nKey: root["titleI18nKey"].getStr(),
    direction: parseLayoutDirection(root["direction"].getStr()),
    baseDirection: parseLayoutDirection(root["direction"].getStr()),
    mirroredRtl: false,
    backgroundColor: parseColor(root["backgroundColor"]),
    fontFamily: root["fontFamily"].getStr(),
    refW1: numF32(root["refW1"]), refH1: numF32(root["refH1"]),
    refW2: numF32(root["refW2"]), refH2: numF32(root["refH2"]),
    minWindowW: numF32(root["minWindowW"]), minWindowH: numF32(root["minWindowH"]),
    images: parsedImages,
    animations: parsedAnims,
    nodes: parsedNodes
  )

proc parseScreenIr*(jsonStr: string): ScreenIR =
  ## Parses raw *.ssir.json text into a ScreenIR.
  result = parseScreenIrJson(parseJson(jsonStr))
