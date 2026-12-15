## Pure JSON parsers for IR v2.0.0 Phase 8 motion, transition, transform, and overlay schemas.
## Layer 2 (core): imports contracts/* and std/[json, strformat] ONLY.

import std/[json, strformat]
import contracts/[animation_types, geometry, layout_types, nodes, reactive_types, typography_types]

func numF32*(n: JsonNode): float32 {.inline.} =
  if n == nil: 0.0'f32 # getOrDefault missing-key sentinel (audit hardening)
  elif n.kind == JInt: float32(n.getBiggestInt())
  elif n.kind == JFloat: float32(n.getFloat())
  else: raise newException(ValueError, "Expected numeric JSON field.")

proc parseColor*(n: JsonNode): Color =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected Color JSON object.")
  let r = n["r"].getBiggestInt()
  let g = n["g"].getBiggestInt()
  let b = n["b"].getBiggestInt()
  let a = n["a"].getBiggestInt()
  if r < 0 or r > 255 or g < 0 or g > 255 or b < 0 or b > 255 or a < 0 or a > 255:
    raise newException(ValueError, "Color channel out of 0..255 range.")
  result = Color(r: uint8(r), g: uint8(g), b: uint8(b), a: uint8(a))

proc parseTransform2D*(n: JsonNode): Transform2D =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected Transform2D JSON object.")
  result = Transform2D(
    translateX: numF32(n["translateX"]),
    translateY: numF32(n["translateY"]),
    scaleX: numF32(n["scaleX"]),
    scaleY: numF32(n["scaleY"]),
    rotationRad: (if n.hasKey("rotationRad"): numF32(n["rotationRad"]) else: 0.0'f32),
    originX: (if n.hasKey("originX"): numF32(n["originX"]) else: 0.0'f32),
    originY: (if n.hasKey("originY"): numF32(n["originY"]) else: 0.0'f32)
  )

proc parseCubicBezier*(n: JsonNode): CubicBezier =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected CubicBezier JSON object.")
  let x1 = numF32(n["x1"])
  let x2 = numF32(n["x2"])
  if x1 < 0.0'f32 or x1 > 1.0'f32 or x2 < 0.0'f32 or x2 > 1.0'f32:
    raise newException(ValueError, "CubicBezier x1/x2 must be in 0.0..1.0.")
  result = CubicBezier(x1: x1, y1: numF32(n["y1"]), x2: x2, y2: numF32(n["y2"]))

func parseTransitionProperty(s: string): TransitionProperty =
  case s
  of "all": tpAll
  of "background-color": tpBackgroundColor
  of "border-color": tpBorderColor
  of "color": tpColor
  of "opacity": tpOpacity
  of "transform": tpTransform
  of "border-radius": tpBorderRadius
  of "box-shadow": tpBoxShadow
  else: raise newException(ValueError, fmt"Unknown transitionProperty: {s}")

proc i32Clamped*(n: JsonNode; k: string; def = 0'i32): int32 {.inline.} =
  ## Range-checked int32 field read (audit hardening): malformed huge ints
  ## clamp instead of wrapping (release) or raising RangeDefect (debug).
  if n != nil and n.kind == JObject and n.hasKey(k) and n[k].kind == JInt:
    result = int32(clamp(n[k].getBiggestInt(), int64(low(int32)), int64(high(int32))))
  else:
    result = def

proc parseTransitions*(arr: JsonNode): seq[TransitionSpec] =
  if arr == nil or arr.kind != JArray:
    return @[]
  result = newSeqOfCap[TransitionSpec](arr.len)
  for item in arr:
    if item.kind != JObject: continue
    result.add(TransitionSpec(
      property: parseTransitionProperty(item["property"].getStr()),
      durationSec: max(0.0'f32, numF32(item["durationSec"])),
      delaySec: max(0.0'f32, numF32(item["delaySec"])),
      timing: parseCubicBezier(item["timing"])
    ))

func parseAnimationDirection(s: string): AnimationDirection =
  case s
  of "normal": adNormal
  of "reverse": adReverse
  of "alternate": adAlternate
  of "alternate-reverse": adAlternateReverse
  else: raise newException(ValueError, fmt"Unknown animation direction: {s}")

func parseAnimationFillMode(s: string): AnimationFillMode =
  case s
  of "none": afNone
  of "forwards": afForwards
  of "backwards": afBackwards
  of "both": afBoth
  else: raise newException(ValueError, fmt"Unknown animation fillMode: {s}")

proc parseKeyframeDefs*(arr: JsonNode): seq[KeyframeDef] =
  if arr == nil or arr.kind != JArray:
    return @[]
  result = newSeqOfCap[KeyframeDef](arr.len)
  for kd in arr:
    if kd.kind != JObject: continue
    var stops: seq[KeyframeStop] = @[]
    let stopsArr = if kd.hasKey("stops") and kd["stops"].kind == JArray: kd["stops"] else: newJArray()
    for st in stopsArr:
      if st.kind != JObject: continue
      stops.add(KeyframeStop(
        offset: clamp(numF32(st["offset"]), 0.0'f32, 1.0'f32),
        hasBgColor: st.hasKey("bgColor"),
        bgColor: (if st.hasKey("bgColor"): parseColor(st["bgColor"]) else: Color()),
        hasBorderColor: st.hasKey("borderColor"),
        borderColor: (if st.hasKey("borderColor"): parseColor(st["borderColor"]) else: Color()),
        hasTextColor: st.hasKey("textColor"),
        textColor: (if st.hasKey("textColor"): parseColor(st["textColor"]) else: Color()),
        hasOpacity: st.hasKey("opacity"),
        opacity: (if st.hasKey("opacity"): clamp(numF32(st["opacity"]), 0.0'f32, 1.0'f32) else: 1.0'f32),
        hasTransform: st.hasKey("transform"),
        transform: (if st.hasKey("transform"): parseTransform2D(st["transform"]) else: IdentityTransform),
        hasRadius: st.hasKey("radius"),
        radius: (if st.hasKey("radius"): max(0.0'f32, numF32(st["radius"])) else: 0.0'f32)
      ))
    result.add(KeyframeDef(name: kd["name"].getStr(), stops: stops))

proc parseAnimationSpec*(n: JsonNode): AnimationSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected AnimationSpec JSON object.")
  result = AnimationSpec(
    name: n["name"].getStr(),
    durationSec: max(0.0'f32, numF32(n["durationSec"])),
    delaySec: max(0.0'f32, numF32(n["delaySec"])),
    iterationCount: numF32(n["iterationCount"]),
    direction: parseAnimationDirection(n["direction"].getStr()),
    fillMode: parseAnimationFillMode(n["fillMode"].getStr()),
    timing: parseCubicBezier(n["timing"]),
    paused: n["paused"].getBool()
  )

func parseOverlayKind*(s: string): OverlayKind =
  case s
  of "none": okNone
  of "modal": okModal
  of "drawer": okDrawer
  of "popover": okPopover
  of "tooltip": okTooltip
  else: raise newException(ValueError, fmt"Unknown overlay kind: {s}")

proc parseOverlaySpec*(n: JsonNode): OverlaySpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected OverlaySpec JSON object.")
  result = OverlaySpec(
    kind: parseOverlayKind(n["kind"].getStr()),
    triggerId: n["triggerId"].getStr(),
    closeOnClickOutside: n["closeOnClickOutside"].getBool(),
    closeOnEsc: n["closeOnEsc"].getBool(),
    trapFocus: n["trapFocus"].getBool(),
    backdropColor: parseColor(n["backdropColor"]),
    openTransform: parseTransform2D(n["openTransform"]),
    closedTransform: parseTransform2D(n["closedTransform"])
  )

proc parseTextAreaSpec*(n: JsonNode): TextAreaSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected TextAreaSpec JSON object.")
  result = TextAreaSpec(
    showLineNumbers: n.getOrDefault("showLineNumbers").getBool(false),
    wordWrap: n.getOrDefault("wordWrap").getBool(true),
    gutterWidth: (if n.hasKey("gutterWidth"): max(0.0'f32, numF32(n["gutterWidth"])) else: 0.0'f32),
    lineNumberBgColor: parseColor(n["lineNumberBgColor"]),
    lineNumberColor: parseColor(n["lineNumberColor"]),
    currentLineHighlight: n.getOrDefault("currentLineHighlight").getBool(false)
  )

proc parseRichSpans*(arr: JsonNode): seq[RichSpan] =
  if arr == nil or arr.kind != JArray:
    return @[]
  result = newSeqOfCap[RichSpan](arr.len)
  for item in arr:
    if item.kind != JObject: continue
    result.add(RichSpan(
      text: item["text"].getStr(),
      i18nKey: (if item.hasKey("i18nKey"): item["i18nKey"].getStr() else: ""),
      bold: item.getOrDefault("bold").getBool(false),
      italic: item.getOrDefault("italic").getBool(false),
      code: item.getOrDefault("code").getBool(false),
      underline: item.getOrDefault("underline").getBool(false),
      href: (if item.hasKey("href"): item["href"].getStr() else: ""),
      hasColor: item.hasKey("color"),
      color: (if item.hasKey("color"): parseColor(item["color"]) else: Color()),
      hasBgColor: item.hasKey("bgColor"),
      bgColor: (if item.hasKey("bgColor"): parseColor(item["bgColor"]) else: Color())
    ))

func parseLayoutMode(s: string): LayoutMode =
  case s
  of "none": lmNone
  of "flex": lmFlex
  of "grid": lmGrid
  else: raise newException(ValueError, fmt"Unknown layoutMode: {s}")

func parseFlexDirection(s: string): FlexDirection =
  case s
  of "row": fdRow
  of "row-reverse": fdRowReverse
  of "column": fdColumn
  of "column-reverse": fdColumnReverse
  else: raise newException(ValueError, fmt"Unknown flexDirection: {s}")

func parseFlexWrap(s: string): FlexWrap =
  case s
  of "nowrap": fwNowrap
  of "wrap": fwWrap
  else: raise newException(ValueError, fmt"Unknown flexWrap: {s}")

func parseJustifyContent(s: string): JustifyContent =
  case s
  of "flex-start": jcFlexStart
  of "flex-end": jcFlexEnd
  of "center": jcCenter
  of "space-between": jcSpaceBetween
  of "space-around": jcSpaceAround
  of "space-evenly": jcSpaceEvenly
  else: raise newException(ValueError, fmt"Unknown justifyContent: {s}")

func parseAlignItems(s: string): AlignItems =
  case s
  of "stretch": aiStretch
  of "flex-start": aiFlexStart
  of "flex-end": aiFlexEnd
  of "center": aiCenter
  else: raise newException(ValueError, fmt"Unknown alignItems: {s}")

func parseGridTrackKind(s: string): GridTrackKind =
  case s
  of "px": gtkPx
  of "fr": gtkFr
  of "auto": gtkAuto
  of "percent": gtkPercent
  else: raise newException(ValueError, fmt"Unknown gridTrackKind: {s}")

proc parseGridTracks(arr: JsonNode): seq[GridTrack] =
  if arr == nil or arr.kind != JArray: return @[]
  result = newSeqOfCap[GridTrack](arr.len)
  for item in arr:
    result.add(GridTrack(
      kind: parseGridTrackKind(item["kind"].getStr()),
      value: max(0.0'f32, numF32(item["value"]))
    ))

proc parseContainerLayout*(n: JsonNode): ContainerLayout =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected ContainerLayout JSON object.")
  result = ContainerLayout(
    mode: parseLayoutMode(n["mode"].getStr()),
    flexDirection: parseFlexDirection(n["flexDirection"].getStr()),
    flexWrap: parseFlexWrap(n["flexWrap"].getStr()),
    justifyContent: parseJustifyContent(n["justifyContent"].getStr()),
    alignItems: parseAlignItems(n["alignItems"].getStr()),
    rowGap: max(0.0'f32, numF32(n["rowGap"])),
    columnGap: max(0.0'f32, numF32(n["columnGap"])),
    autoHeight: n.getOrDefault("autoHeight").getBool(false),
    gridCols: parseGridTracks(n.getOrDefault("gridCols")),
    gridRows: parseGridTracks(n.getOrDefault("gridRows"))
  )

proc parseFlexItemSpec*(n: JsonNode): FlexItemSpec =
  if n == nil or n.kind != JObject:
    raise newException(ValueError, "Expected FlexItemSpec JSON object.")
  result = FlexItemSpec(
    grow: max(0.0'f32, numF32(n.getOrDefault("grow"))),
    shrink: max(0.0'f32, numF32(n.getOrDefault("shrink"))),
    basis: numF32(n.getOrDefault("basis")),
    minW: (if n.hasKey("minW"): max(0.0'f32, numF32(n["minW"])) else: 0.0'f32),
    minH: (if n.hasKey("minH"): max(0.0'f32, numF32(n["minH"])) else: 0.0'f32),
    maxW: (if n.hasKey("maxW"): max(0.0'f32, numF32(n["maxW"])) else: 0.0'f32),
    maxH: (if n.hasKey("maxH"): max(0.0'f32, numF32(n["maxH"])) else: 0.0'f32),
    order: i32Clamped(n, "order"),
    colSpan: clamp(i32Clamped(n, "colSpan", 1'i32), 1'i32, 1024'i32),
    rowSpan: clamp(i32Clamped(n, "rowSpan", 1'i32), 1'i32, 1024'i32)
  )

proc parseBreakpoints*(arr: JsonNode): seq[BreakpointOverride] =
  if arr == nil or arr.kind != JArray: return @[]
  result = newSeqOfCap[BreakpointOverride](arr.len)
  for b in arr:
    result.add(BreakpointOverride(
      minWidth: (if b.hasKey("minWidth"): numF32(b["minWidth"]) else: 0.0'f32),
      maxWidth: (if b.hasKey("maxWidth"): numF32(b["maxWidth"]) else: 0.0'f32),
      minHeight: (if b.hasKey("minHeight"): numF32(b["minHeight"]) else: 0.0'f32),
      maxHeight: (if b.hasKey("maxHeight"): numF32(b["maxHeight"]) else: 0.0'f32),
      hasVisible: b.hasKey("visible"),
      visible: b.getOrDefault("visible").getBool(true),
      hasFlexDir: b.hasKey("flexDirection"),
      flexDirection: (if b.hasKey("flexDirection"): parseFlexDirection(b["flexDirection"].getStr()) else: fdRow),
      hasFlexWrap: b.hasKey("flexWrap"),
      flexWrap: (if b.hasKey("flexWrap"): parseFlexWrap(b["flexWrap"].getStr()) else: fwNowrap),
      hasRowGap: b.hasKey("rowGap"),
      rowGap: (if b.hasKey("rowGap"): max(0.0'f32, numF32(b["rowGap"])) else: 0.0'f32),
      hasColumnGap: b.hasKey("columnGap"),
      columnGap: (if b.hasKey("columnGap"): max(0.0'f32, numF32(b["columnGap"])) else: 0.0'f32),
      hasBasis: b.hasKey("basis"),
      basis: (if b.hasKey("basis"): numF32(b["basis"]) else: -1.0'f32),
      hasGrow: b.hasKey("grow"),
      grow: (if b.hasKey("grow"): max(0.0'f32, numF32(b["grow"])) else: 0.0'f32),
      hasGridCols: b.hasKey("gridCols"),
      gridCols: (if b.hasKey("gridCols"): parseGridTracks(b["gridCols"]) else: @[])
    ))

proc parseBindTarget*(s: string): BindTarget =
  case s
  of "", "text": btText
  of "value": btValue
  of "visible": btVisible
  of "disabled": btDisabled
  else: raise newException(ValueError, fmt"Unknown bindAttr: {s}")

proc parseDockZone*(s: string): DockZone =
  case s
  of "": dzNone
  of "left": dzLeft
  of "right": dzRight
  of "top": dzTop
  of "bottom": dzBottom
  of "center": dzCenter
  of "floating": dzFloating
  else: raise newException(ValueError, fmt"Unknown dockZone: {s}")

proc parseStyleDeltas*(arr: JsonNode): seq[StyleDelta] =
  if arr == nil or arr.kind != JArray: return @[]
  result = newSeqOfCap[StyleDelta](arr.len)
  for d in arr:
    if d == nil or d.kind != JObject or not d.hasKey("className") or d["className"].kind != JString:
      raise newException(ValueError, "StyleDelta requires string 'className'.")
    let cname = d["className"].getStr()
    if cname.len == 0:
      raise newException(ValueError, "StyleDelta.className must not be empty.")
    result.add(StyleDelta(
      className: cname,
      hasBgColor: d.hasKey("bgColor"),
      bgColor: (if d.hasKey("bgColor"): parseColor(d["bgColor"]) else: Color()),
      hasBorderColor: d.hasKey("borderColor"),
      borderColor: (if d.hasKey("borderColor"): parseColor(d["borderColor"]) else: Color()),
      hasTextColor: d.hasKey("textColor"),
      textColor: (if d.hasKey("textColor"): parseColor(d["textColor"]) else: Color()),
      hasBorderWidth: d.hasKey("borderWidth"),
      borderWidth: (if d.hasKey("borderWidth"): max(0.0'f32, numF32(d["borderWidth"])) else: 0.0'f32),
      hasRadius: d.hasKey("radius"),
      radius: (if d.hasKey("radius"): max(0.0'f32, numF32(d["radius"])) else: 0.0'f32),
      hasOpacity: d.hasKey("opacity"),
      opacity: (if d.hasKey("opacity"): clamp(numF32(d["opacity"]), 0.0'f32, 1.0'f32) else: 1.0'f32),
      hasVisible: d.hasKey("visible"),
      visible: d.getOrDefault("visible").getBool(true)
    ))

proc parseWidgetHint*(n: JsonNode): WidgetHintSpec =
  if n == nil or n.kind != JObject: return WidgetHintSpec()
  var dbs: seq[DocBlockHint] = @[]
  if n.hasKey("docBlocks") and n["docBlocks"].kind == JArray:
    for db in n["docBlocks"]:
      if db.kind != JObject: continue
      dbs.add(DocBlockHint(
        kind: db.getOrDefault("kind").getStr(""),
        headingLevel: int32(db.getOrDefault("headingLevel").getInt(1)),
        ordered: db.getOrDefault("ordered").getBool(false),
        taskChecked: db.getOrDefault("taskChecked").getBool(false),
        taskId: db.getOrDefault("taskId").getStr(""),
        spans: (if db.hasKey("spans"): parseRichSpans(db["spans"]) else: @[])
      ))
  WidgetHintSpec(
    hasHint: true,
    widgetKind: n.getOrDefault("widgetKind").getStr(""),
    action: n.getOrDefault("action").getStr(""),
    variant: n.getOrDefault("variant").getStr(""),
    gap: (if n.hasKey("gap"): max(0.0'f32, numF32(n["gap"])) else: 0.0'f32),
    wrap: n.getOrDefault("wrap").getBool(false),
    scrollY: n.getOrDefault("scrollY").getBool(false),
    flexGrow: (if n.hasKey("flexGrow"): max(0.0'f32, numF32(n["flexGrow"])) else: 0.0'f32),
    crossAlign: n.getOrDefault("crossAlign").getStr(""),
    mainAlign: n.getOrDefault("mainAlign").getStr(""),
    docBlocks: dbs
  )
