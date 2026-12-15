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
