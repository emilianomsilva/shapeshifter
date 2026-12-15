## Strict IR validation (AUDIT IMP-05): unknown-key rejection per object type
## (spec/ir_schema_v1.json + v2 property sets), cross-reference checks
## (parentId / imageId / animation names), non-finite number rejection, empty
## node-list rejection, and v1-label consistency (a 1.0.0 file may not carry
## v2-only kinds or fields).

import std/[json, math, strformat, strutils]

const
  RootKeys* = [
    "schemaVersion", "screenId", "title", "titleI18nKey", "direction",
    "backgroundColor", "fontFamily", "refW1", "refH1", "refW2", "refH2",
    "minWindowW", "minWindowH", "nodes", "images", "animations",
    "themeTokens", "lightThemeTokens"
  ]
  V2OnlyRootKeys* = ["images", "animations", "themeTokens", "lightThemeTokens"]
  NodeKeys* = [
    "id", "kind", "zOrder", "parentClipId", "parentId", "baseRect", "anchor",
    "styleNormal", "styleHover", "styleActive", "styleFocus", "text", "i18nKey",
    "placeholder", "placeholderI18nKey", "placeholderColor", "overflowPolicy",
    "minFontSize", "textVAlign", "cursor", "disabled", "readOnly", "visible", "viewport",
    "a11yRole", "a11yLabel", "a11yHint", "a11yValue", "icon", "bindKey", "bindAttr",
    "activeClasses", "classDeltas", "dockZone", "dockTitle", "splitRatio", "overlay",
    "overlayInitialOpen", "imageId", "fit", "transitions", "animation", "spans",
    "svgPaths", "breakpoints", "layout", "flexItem", "textArea", "table", "form",
    "scene2d", "scene3d", "widgetHint"
  ]
  V2OnlyNodeKeys* = [
    "parentId", "a11yRole", "a11yLabel", "a11yHint", "a11yValue", "icon", "readOnly",
    "bindKey", "bindAttr", "activeClasses",
    "classDeltas", "dockZone", "dockTitle", "splitRatio", "overlay",
    "overlayInitialOpen", "imageId", "fit", "transitions", "animation", "spans",
    "svgPaths", "breakpoints", "layout", "flexItem", "textArea", "table", "form",
    "scene2d", "scene3d", "widgetHint"
  ]
  V1NodeKinds* = ["panel", "button", "textInput", "viewport"]
  StyleKeys* = [
    "bgColor", "borderColor", "textColor", "selectionColor", "borderWidth",
    "radius", "radii", "edgeWidths", "edgeColors", "fontSize", "lineHeight",
    "fontWeight", "letterSpacing", "monospace", "opacity", "padding", "textAlign",
    "gradient", "shadow", "shadows", "outlineColor", "outlineWidth", "outlineOffset",
    "transform"
  ]
  V2OnlyStyleKeys* = [
    "radii", "edgeWidths", "edgeColors", "gradient", "shadow", "shadows",
    "outlineColor", "outlineWidth", "outlineOffset", "letterSpacing", "monospace",
    "transform"
  ]
  AnchorKeys* = ["ax", "ay", "aw", "ah", "minW", "minH"]
  RectKeys* = ["x", "y", "w", "h"]
  ColorKeys* = ["r", "g", "b", "a"]
  EdgeKeys* = ["top", "right", "bottom", "left"]
  ViewportKeys* = [
    "rowHeight", "rowPaddingX", "rowHoverColor", "rowSelectedColor",
    "scrollbarThumbColor", "scrollbarTrackColor", "scrollbarWidth", "scrollbarRadius"
  ]
  TableKeys* = [
    "columns", "initialRows", "headerHeight", "rowHeight", "cellPaddingX",
    "headerBgColor", "headerTextColor", "rowEvenBgColor", "rowOddBgColor",
    "rowHoverColor", "rowSelectedColor", "gridLineColor", "scrollbarThumbColor",
    "scrollbarTrackColor", "scrollbarWidth", "scrollbarRadius"
  ]
  TableColKeys* = ["title", "width", "align", "sortable"]
  WidgetHintKeys* = [
    "widgetKind", "action", "variant", "gap", "wrap", "scrollY",
    "flexGrow", "crossAlign", "mainAlign", "docBlocks"
  ]
  DocBlockHintKeys* = [
    "kind", "headingLevel", "ordered", "taskChecked", "taskId", "spans"
  ]
  FormKeys* = [
    "checked", "radioGroup", "sliderMin", "sliderMax", "sliderStep",
    "sliderValue", "options", "selectedIndex", "accentColor"
  ]
  ImageKeys* = ["id", "mimeType", "dataBase64", "width", "height"]
  KeyframeDefKeys* = ["name", "stops"]
  KeyframeStopKeys* = ["offset", "bgColor", "borderColor", "textColor", "opacity", "transform", "radius"]
  AnimationSpecKeys* = [
    "name", "durationSec", "delaySec", "iterationCount", "direction",
    "fillMode", "timing", "paused"
  ]
  TransitionSpecKeys* = ["property", "durationSec", "delaySec", "timing"]
  OverlaySpecKeys* = [
    "kind", "triggerId", "closeOnClickOutside", "closeOnEsc", "trapFocus",
    "backdropColor", "openTransform", "closedTransform"
  ]
  RichSpanKeys* = ["text", "i18nKey", "bold", "italic", "code", "underline", "href", "color", "bgColor"]
  StyleDeltaKeys* = ["className", "bgColor", "borderColor", "textColor", "borderWidth", "radius", "opacity", "visible"]
  BreakpointKeys* = [
    "minWidth", "maxWidth", "minHeight", "maxHeight", "visible", "flexDirection",
    "flexWrap", "rowGap", "columnGap", "basis", "grow", "gridCols"
  ]
  LayoutKeys* = [
    "mode", "flexDirection", "flexWrap", "justifyContent", "alignItems",
    "rowGap", "columnGap", "autoHeight", "gridCols", "gridRows"
  ]
  GridTrackKeys* = ["kind", "value"]
  FlexItemKeys* = ["grow", "shrink", "basis", "minW", "minH", "maxW", "maxH", "order", "colSpan", "rowSpan"]
  TextAreaKeys* = ["showLineNumbers", "wordWrap", "gutterWidth", "lineNumberBgColor",
                   "lineNumberColor", "currentLineHighlight"]
  VectorOpKeys* = ["opKind", "points", "closed", "fillColor", "strokeColor",
                   "strokeWidth", "strokeCap", "strokeJoin"]
  ShadowKeys* = ["offsetX", "offsetY", "blurRadius", "spreadRadius", "color", "inset"]
  GradientKeys* = ["kind", "angleDeg", "cx", "cy", "stops"]
  GradientStopKeys* = ["offset", "color"]
  TransformKeys* = ["translateX", "translateY", "scaleX", "scaleY",
                    "rotationRad", "originX", "originY"]
  CornerRadiiKeys* = ["topLeft", "topRight", "bottomRight", "bottomLeft"]
  BezierKeys* = ["x1", "y1", "x2", "y2"]

proc checkUnknownKeys*(obj: JsonNode; path: string; allowed: openArray[string];
                      errs: var seq[string]) =
  if obj == nil or obj.kind != JObject: return
  for key in obj.keys:
    if key notin allowed:
      errs.add(fmt"{path}.{key}: unknown key (not declared in spec/ir_schema_v1.json / v2).")

proc checkFiniteTree*(n: JsonNode; path: string; errs: var seq[string]) =
  if n == nil: return
  case n.kind
  of JNull, JBool, JInt, JString:
    discard
  of JFloat:
    if classify(n.getFloat()) in {fcNan, fcInf, fcNegInf}:
      errs.add(fmt"{path}: non-finite number {n.getFloat()} is not allowed.")
  of JObject:
    for key in n.keys: checkFiniteTree(n[key], path & "." & key, errs)
  of JArray:
    for i in 0 ..< n.len: checkFiniteTree(n[i], fmt"{path}[{i}]", errs)

proc numField*(o: JsonNode; key, path: string; errs: var seq[string];
              minVal = -Inf; maxVal = Inf; minExclusive = false): bool =
  let n = o.getOrDefault(key)
  if n == nil: return false
  if n.kind notin {JInt, JFloat}:
    errs.add(fmt"{path}.{key}: expected number.")
    return false
  let v = if n.kind == JInt: float64(n.getInt()) else: n.getFloat()
  if v < minVal or (minExclusive and v == minVal) or v > maxVal:
    errs.add(fmt"{path}.{key}: value {v} is outside the schema range.")
  result = true

proc boolField*(o: JsonNode; key, path: string; errs: var seq[string]) =
  let n = o.getOrDefault(key)
  if n != nil and n.kind != JBool:
    errs.add(fmt"{path}.{key}: expected boolean.")

proc strField*(o: JsonNode; key, path: string; errs: var seq[string]) =
  let n = o.getOrDefault(key)
  if n != nil and n.kind != JString:
    errs.add(fmt"{path}.{key}: expected string.")

proc enumField*(o: JsonNode; key, path: string; allowed: openArray[string];
               errs: var seq[string]) =
  let n = o.getOrDefault(key)
  if n != nil and (n.kind != JString or n.getStr() notin allowed):
    let joined = allowed.join(", ")
    errs.add(fmt"{path}.{key}: invalid value (expected one of {joined}).")

proc checkColorStrict*(c: JsonNode; path: string; errs: var seq[string]) =
  if c == nil or c.kind != JObject:
    errs.add(fmt"{path}: expected Color object.")
    return
  checkUnknownKeys(c, path, ColorKeys, errs)
  for ch in ColorKeys:
    let n = c.getOrDefault(ch)
    if n == nil or n.kind != JInt:
      errs.add(fmt"{path}.{ch}: expected integer 0..255.")
    elif n.getBiggestInt() < 0 or n.getBiggestInt() > 255:
      errs.add(fmt"{path}.{ch}: color value outside 0..255.")

proc checkShadowStrict*(sh: JsonNode; sp: string; errs: var seq[string]) =
  if sh == nil or sh.kind != JObject: return
  checkUnknownKeys(sh, sp, ShadowKeys, errs)
  discard numField(sh, "offsetX", sp, errs)
  discard numField(sh, "offsetY", sp, errs)
  discard numField(sh, "blurRadius", sp, errs, 0.0)
  discard numField(sh, "spreadRadius", sp, errs)
  boolField(sh, "inset", sp, errs)
  if sh.hasKey("color"): checkColorStrict(sh["color"], sp & ".color", errs)

proc checkTransformStrict*(t: JsonNode; path: string; errs: var seq[string]) =
  if t == nil or t.kind != JObject:
    errs.add(fmt"{path}: expected Transform2D object.")
    return
  checkUnknownKeys(t, path, TransformKeys, errs)
  for k in TransformKeys: discard numField(t, k, path, errs)

proc checkBezierStrict*(t: JsonNode; path: string; errs: var seq[string]) =
  if t == nil or t.kind != JObject:
    errs.add(fmt"{path}: expected CubicBezier object.")
    return
  checkUnknownKeys(t, path, BezierKeys, errs)
  discard numField(t, "x1", path, errs, 0.0, 1.0)
  discard numField(t, "x2", path, errs, 0.0, 1.0)
  discard numField(t, "y1", path, errs)
  discard numField(t, "y2", path, errs)

proc checkGridTracks*(arr: JsonNode; path: string; errs: var seq[string]) =
  if arr == nil or arr.kind != JArray: return
  for i in 0 ..< arr.len:
    let tr = arr[i]
    let tp = fmt"{path}[{i}]"
    if tr.kind != JObject:
      errs.add(fmt"{tp}: expected GridTrack object.")
      continue
    checkUnknownKeys(tr, tp, GridTrackKeys, errs)
    enumField(tr, "kind", tp, ["px", "fr", "auto", "percent"], errs)
    discard numField(tr, "value", tp, errs, 0.0)

proc checkStyleStrict*(st: JsonNode; path: string; isV1: bool; errs: var seq[string]) =
  if st == nil or st.kind != JObject: return
  checkUnknownKeys(st, path, StyleKeys, errs)
  if isV1:
    for k in V2OnlyStyleKeys:
      if st.hasKey(k):
        errs.add(fmt"{path}.{k}: v2-only field in a file labelled schemaVersion 1.0.0.")
  if st.hasKey("padding"):
    let pad = st["padding"]
    if pad.kind == JObject:
      checkUnknownKeys(pad, path & ".padding", EdgeKeys, errs)
      for side in EdgeKeys: discard numField(pad, side, path & ".padding", errs, 0.0)
  if st.hasKey("radii"):
    let r = st["radii"]
    if r.kind == JObject:
      checkUnknownKeys(r, path & ".radii", CornerRadiiKeys, errs)
      for k in CornerRadiiKeys: discard numField(r, k, path & ".radii", errs, 0.0)
  if st.hasKey("edgeWidths"):
    let ew = st["edgeWidths"]
    if ew.kind == JObject:
      checkUnknownKeys(ew, path & ".edgeWidths", EdgeKeys, errs)
      for side in EdgeKeys: discard numField(ew, side, path & ".edgeWidths", errs, 0.0)
  if st.hasKey("edgeColors"):
    let ec = st["edgeColors"]
    if ec.kind == JObject:
      checkUnknownKeys(ec, path & ".edgeColors", EdgeKeys, errs)
      for side in EdgeKeys: checkColorStrict(ec.getOrDefault(side), path & ".edgeColors." & side, errs)
  if st.hasKey("shadow"):
    let sh = st["shadow"]
    if sh.kind == JObject:
      checkShadowStrict(sh, path & ".shadow", errs)
  if st.hasKey("shadows"):
    let arr = st["shadows"]
    if arr.kind != JArray:
      errs.add(fmt"{path}.shadows: expected array of BoxShadow objects.")
    else:
      for i in 0 ..< arr.len:
        checkShadowStrict(arr[i], fmt"{path}.shadows[{i}]", errs)
  if st.hasKey("letterSpacing"): discard numField(st, "letterSpacing", path, errs)
  if st.hasKey("monospace"): boolField(st, "monospace", path, errs)
  if st.hasKey("outlineColor"): checkColorStrict(st["outlineColor"], path & ".outlineColor", errs)
  discard numField(st, "outlineWidth", path, errs, 0.0)
  discard numField(st, "outlineOffset", path, errs)
  if st.hasKey("gradient"):
    let g = st["gradient"]
    if g.kind == JObject:
      let gp = path & ".gradient"
      checkUnknownKeys(g, gp, GradientKeys, errs)
      enumField(g, "kind", gp, ["none", "linear", "radial"], errs)
      discard numField(g, "angleDeg", gp, errs)
      discard numField(g, "cx", gp, errs)
      discard numField(g, "cy", gp, errs)
      let stops = g.getOrDefault("stops")
      if stops != nil and stops.kind == JArray:
        for i in 0 ..< stops.len:
          let s = stops[i]
          let sPath = fmt"{gp}.stops[{i}]"
          if s.kind != JObject:
            errs.add(fmt"{sPath}: expected GradientStop object.")
            continue
          checkUnknownKeys(s, sPath, GradientStopKeys, errs)
          discard numField(s, "offset", sPath, errs, 0.0, 1.0)
          if s.hasKey("color"): checkColorStrict(s["color"], sPath & ".color", errs)
  if st.hasKey("transform"): checkTransformStrict(st["transform"], path & ".transform", errs)
