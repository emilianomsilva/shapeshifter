## Shared compact-JSON builders for conformance vector extension runners.
## Pure, deterministic helpers: no OS/GPU/display dependencies.

import std/[json, strutils]
import contracts/[animation_types, draw_cmd, events, geometry, layout_ext_types,
                   nodes, style, typography_types, widget_types]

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

proc jVisualStyle*(n: JsonNode): VisualStyle =
  if n == nil or n.kind != JObject: return VisualStyle()
  var st = VisualStyle(
    bgColor: jColor(n, "bgColor", Color()),
    borderColor: jColor(n, "borderColor", Color()),
    textColor: jColor(n, "textColor", Color()),
    selectionColor: jColor(n, "selectionColor", Color()),
    borderWidth: jF(n, "borderWidth"), radius: jF(n, "radius"),
    fontSize: jF(n, "fontSize", 14.0'f32), lineHeight: jF(n, "lineHeight", 18.0'f32),
    fontWeight: int32(n.getOrDefault("fontWeight").getInt(400)),
    letterSpacing: jF(n, "letterSpacing"),
    monospace: n.getOrDefault("monospace").getBool(false),
    opacity: jF(n, "opacity", 1.0'f32),
    padding: jEdges(n.getOrDefault("padding")),
    textAlign: case n.getOrDefault("textAlign").getStr("left")
      of "center": taCenter
      of "right": taRight
      else: taLeft,
    shadow: jShadow(n.getOrDefault("shadow")),
    outlineColor: jColor(n, "outlineColor", Color()),
    outlineWidth: jF(n, "outlineWidth"),
    outlineOffset: jF(n, "outlineOffset"),
    gradient: jGradient(n.getOrDefault("gradient"))
  )
  if n.hasKey("radii"):
    st.hasRadii = true; st.radii = jRadii(n["radii"])
  if n.hasKey("shadows"):
    for s in n["shadows"]: st.shadows.add(jShadow(s))
  if n.hasKey("edgeWidths") or n.hasKey("edgeColors"):
    st.hasEdgeBorders = true
    if n.hasKey("edgeWidths"): st.edgeWidths = jEdges(n["edgeWidths"])
    if n.hasKey("edgeColors"):
      let ec = n["edgeColors"]
      st.edgeColors = EdgeColors(
        top: jColor(ec, "top", Color()), right: jColor(ec, "right", Color()),
        bottom: jColor(ec, "bottom", Color()), left: jColor(ec, "left", Color()))
  if n.hasKey("transform"):
    st.hasTransform = true; st.transform = jTransform(n["transform"])
  result = st

proc jForm*(n: JsonNode): FormControlSpec =
  if n == nil or n.kind != JObject: return FormControlSpec(selectedIndex: -1'i32)
  var opts: seq[string] = @[]
  if n.hasKey("options"):
    for o in n["options"]: opts.add(o.getStr())
  FormControlSpec(
    checked: n.getOrDefault("checked").getBool(false),
    radioGroup: n.getOrDefault("radioGroup").getStr(""),
    sliderMin: jF(n, "sliderMin"), sliderMax: jF(n, "sliderMax", 100.0'f32),
    sliderStep: jF(n, "sliderStep"), sliderValue: jF(n, "sliderValue"),
    options: opts,
    selectedIndex: int32(n.getOrDefault("selectedIndex").getInt(
      if opts.len > 0: 0 else: -1)),
    accentColor: jColor(n, "accentColor", Color()),
    open: n.getOrDefault("open").getBool(false),
    progressValue: jF(n, "progressValue"),
    indeterminate: n.getOrDefault("indeterminate").getBool(false),
    rangeMin: jF(n, "rangeMin"), rangeMax: jF(n, "rangeMax"),
    isRange: n.getOrDefault("isRange").getBool(false),
    circular: n.getOrDefault("circular").getBool(false)
  )

proc jTextAreaSpec*(n: JsonNode): TextAreaSpec =
  if n == nil or n.kind != JObject: return TextAreaSpec()
  TextAreaSpec(
    showLineNumbers: n.getOrDefault("showLineNumbers").getBool(false),
    wordWrap: n.getOrDefault("wordWrap").getBool(true),
    gutterWidth: jF(n, "gutterWidth"),
    lineNumberBgColor: jColor(n, "lineNumberBgColor", Color()),
    lineNumberColor: jColor(n, "lineNumberColor", Color()),
    currentLineHighlight: n.getOrDefault("currentLineHighlight").getBool(false))

proc jRichSpan*(n: JsonNode): RichSpan =
  RichSpan(text: n.getOrDefault("text").getStr(""),
           i18nKey: n.getOrDefault("i18nKey").getStr(""),
           bold: n.getOrDefault("bold").getBool(false),
           italic: n.getOrDefault("italic").getBool(false),
           code: n.getOrDefault("code").getBool(false),
           underline: n.getOrDefault("underline").getBool(false),
           href: n.getOrDefault("href").getStr(""),
           hasColor: n.hasKey("color"), color: jColor(n, "color", Color()),
           hasBgColor: n.hasKey("bgColor"), bgColor: jColor(n, "bgColor", Color()))

proc jList*(n: JsonNode): VirtualListState =
  if n == nil or n.kind != JObject:
    return VirtualListState(selectedIndex: NoRow, hoveredIndex: NoRow)
  let phys = case n.getOrDefault("physics").getStr("spClamping")
    of "spBouncing": spBouncing
    of "spNeverScroll": spNeverScroll
    else: spClamping
  VirtualListState(
    itemCount: int32(n.getOrDefault("itemCount").getInt(0)),
    scrollY: jF(n, "scrollY"), scrollX: jF(n, "scrollX"),
    axisHorizontal: n.getOrDefault("axisHorizontal").getBool(false),
    pageIndex: int32(n.getOrDefault("pageIndex").getInt(0)),
    crossCount: int32(n.getOrDefault("crossCount").getInt(0)),
    crossSpacing: jF(n, "crossSpacing"), childAspect: jF(n, "childAspect"),
    isPageView: n.getOrDefault("isPageView").getBool(false),
    hasScrollContent: n.getOrDefault("hasScrollContent").getBool(false),
    physics: phys,
    selectedIndex: int32(n.getOrDefault("selectedIndex").getInt(-1)),
    hoveredIndex: int32(n.getOrDefault("hoveredIndex").getInt(-1)),
    scrollTargetY: jF(n, "scrollTargetY"), scrollTargetX: jF(n, "scrollTargetX"),
    hasScrollTarget: n.getOrDefault("hasScrollTarget").getBool(false))

proc jOverlaySpec*(n: JsonNode): OverlaySpec =
  if n == nil or n.kind != JObject: return OverlaySpec()
  let kind = case n.getOrDefault("kind").getStr("none")
    of "modal": okModal
    of "drawer": okDrawer
    of "popover": okPopover
    of "tooltip": okTooltip
    else: okNone
  OverlaySpec(
    kind: kind, triggerId: n.getOrDefault("triggerId").getStr(""),
    closeOnClickOutside: n.getOrDefault("closeOnClickOutside").getBool(false),
    closeOnEsc: n.getOrDefault("closeOnEsc").getBool(false),
    trapFocus: n.getOrDefault("trapFocus").getBool(false),
    backdropColor: jColor(n, "backdropColor", Color()),
    openTransform: jTransform(n.getOrDefault("openTransform")),
    closedTransform: jTransform(n.getOrDefault("closedTransform")))

proc jTransitions*(arr: JsonNode): seq[TransitionSpec] =
  if arr == nil or arr.kind != JArray: return @[]
  for item in arr:
    let prop = case item.getOrDefault("property").getStr("all")
      of "background-color": tpBackgroundColor
      of "border-color": tpBorderColor
      of "color": tpColor
      of "opacity": tpOpacity
      of "transform": tpTransform
      of "border-radius": tpBorderRadius
      of "box-shadow": tpBoxShadow
      else: tpAll
    let t = item.getOrDefault("timing")
    let timing = if t != nil and t.kind == JObject:
      CubicBezier(x1: jF(t, "x1"), y1: jF(t, "y1"),
                  x2: jF(t, "x2", 1.0'f32), y2: jF(t, "y2", 1.0'f32))
    else: BezierLinear
    result.add(TransitionSpec(property: prop, durationSec: jF(item, "durationSec"),
      delaySec: jF(item, "delaySec"), timing: timing))

proc jNode*(n: JsonNode): InteractiveNode =
  let rect = jRect(n["rect"])
  var style = jVisualStyle(n.getOrDefault("style"))
  result = InteractiveNode(
    id: n["id"].getStr(),
    kind: parseNodeKind(n.getOrDefault("kind").getStr("panel")),
    zOrder: int32(n.getOrDefault("zOrder").getInt(0)),
    parentId: n.getOrDefault("parentId").getStr(""),
    parentClipId: n.getOrDefault("parentClipId").getStr(""),
    baseRect: rect, rect: rect,
    styleNormal: style,
    styleHover: if n.hasKey("styleHover"): jVisualStyle(n["styleHover"]) else: style,
    styleActive: if n.hasKey("styleActive"): jVisualStyle(n["styleActive"]) else: style,
    styleFocus: if n.hasKey("styleFocus"): jVisualStyle(n["styleFocus"]) else: style,
    text: n.getOrDefault("text").getStr(""),
    displayText: n.getOrDefault("displayText").getStr(n.getOrDefault("text").getStr("")),
    i18nKey: n.getOrDefault("i18nKey").getStr(""),
    placeholder: n.getOrDefault("placeholder").getStr(""),
    displayPlaceholder: n.getOrDefault("displayPlaceholder").getStr(
      n.getOrDefault("placeholder").getStr("")),
    placeholderColor: jColor(n, "placeholderColor", Color()),
    overflowPolicy: case n.getOrDefault("overflowPolicy").getStr("ellipsis")
      of "clip": opClip
      of "shrinkToFit": opShrinkToFit
      else: opEllipsis,
    minFontSize: jF(n, "minFontSize", 10.0'f32),
    textVAlign: if n.getOrDefault("textVAlign").getStr("center") == "top": tvTop else: tvCenter,
    cursor: case n.getOrDefault("cursor").getStr("default")
      of "pointer": ckPointer
      of "text": ckText
      of "grabbing": ckGrabbing
      of "grab": ckGrab
      else: ckDefault,
    disabled: n.getOrDefault("disabled").getBool(false),
    visible: n.getOrDefault("visible").getBool(true),
    baseVisible: n.getOrDefault("visible").getBool(true),
    readOnly: n.getOrDefault("readOnly").getBool(false),
    caretRuneIdx: int32(n.getOrDefault("caretRuneIdx").getInt(0)),
    selectionAnchor: int32(n.getOrDefault("selectionAnchor").getInt(0)),
    scrollOffsetX: jF(n, "scrollOffsetX"),
    imageId: n.getOrDefault("imageId").getStr(""),
    fit: parseBoxFit(n.getOrDefault("fit").getStr("fill")),
    icon: jIconSpec(n.getOrDefault("icon")),
    form: jForm(n.getOrDefault("form")),
    textArea: jTextAreaSpec(n.getOrDefault("textArea")),
    list: jList(n.getOrDefault("list")),
    a11yRole: n.getOrDefault("a11yRole").getStr(""),
    a11yLabel: n.getOrDefault("a11yLabel").getStr(""),
    a11yHint: n.getOrDefault("a11yHint").getStr(""),
    a11yValue: n.getOrDefault("a11yValue").getStr(""),
    focusGroup: n.getOrDefault("focusGroup").getStr(""),
    skipFocus: n.getOrDefault("skipFocus").getBool(false),
    excludeSemantics: n.getOrDefault("excludeSemantics").getBool(false),
    overlay: jOverlaySpec(n.getOrDefault("overlay")),
    overlayInitialOpen: n.getOrDefault("overlayInitialOpen").getBool(false),
    transitions: jTransitions(n.getOrDefault("transitions")),
    spans: block:
      var sp: seq[RichSpan] = @[]
      if n.hasKey("spans"):
        for s in n["spans"]: sp.add(jRichSpan(s))
      sp
  )
  if n.hasKey("viewport"):
    let vp = n["viewport"]
    result.viewport = ViewportSpec(
      rowHeight: jF(vp, "rowHeight"), rowPaddingX: jF(vp, "rowPaddingX"),
      rowHoverColor: jColor(vp, "rowHoverColor", Color()),
      rowSelectedColor: jColor(vp, "rowSelectedColor", Color()),
      scrollbarThumbColor: jColor(vp, "scrollbarThumbColor", Color()),
      scrollbarTrackColor: jColor(vp, "scrollbarTrackColor", Color()),
      scrollbarWidth: jF(vp, "scrollbarWidth"), scrollbarRadius: jF(vp, "scrollbarRadius"))
  if n.hasKey("svgPaths"):
    for p in n["svgPaths"]: result.svgPaths.add(jVectorOp(p))
  if n.hasKey("selectionAnchor") == false and n.hasKey("text"):
    result.selectionAnchor = result.caretRuneIdx

proc buildScreen*(nodes: seq[InteractiveNode]; images: seq[ImageAsset] = @[];
                  width = 1000.0'f32; height = 700.0'f32;
                  bg = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)): ScreenIR =
  ScreenIR(schemaVersion: "2.0.0", screenId: "vector", title: "vector",
           direction: ldLtr, baseDirection: ldLtr,
           backgroundColor: bg, refW1: width, refH1: height,
           refW2: width, refH2: height, minWindowW: 100.0'f32, minWindowH: 100.0'f32,
           images: images, nodes: nodes)

proc cmdTag*(k: DrawCmdKind): string =
  case k
  of cmdRect: "rect"
  of cmdText: "text"
  of cmdClipPush: "clipPush"
  of cmdClipPop: "clipPop"
  of cmdShadow: "shadow"
  of cmdGradient: "gradient"
  of cmdImage: "image"
  of cmdPath: "path"
  of cmdLayerPush: "layerPush"
  of cmdLayerPop: "layerPop"

proc assertRectNear*(got, exp: Rect; ctx: string; tol = VecTol) =
  doAssert near(got.x, exp.x, tol), ctx & " x: got " & $got.x & " exp " & $exp.x
  doAssert near(got.y, exp.y, tol), ctx & " y: got " & $got.y & " exp " & $exp.y
  doAssert near(got.w, exp.w, tol), ctx & " w: got " & $got.w & " exp " & $exp.w
  doAssert near(got.h, exp.h, tol), ctx & " h: got " & $got.h & " exp " & $exp.h

proc assertCmdTags*(cmds: openArray[DrawCmd]; exp: JsonNode; ctx: string) =
  doAssert cmds.len == exp.len, ctx & " cmd count: got " & $cmds.len & " exp " & $exp.len
  for i in 0 ..< cmds.len:
    doAssert cmdTag(cmds[i].kind) == exp[i].getStr(),
      ctx & " cmd[" & $i & "]: got " & cmdTag(cmds[i].kind) & " exp " & exp[i].getStr()
