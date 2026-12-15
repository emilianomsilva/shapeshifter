## Pure headless ScreenIR parser & validator (no OS/file I/O imports).
## Layer 2 (core): imports contracts and pure stdlib (json, sets, strformat, unicode) only.

import std/[json, sets, strformat, strutils, unicode]
import contracts/[animation_types, geometry, layout_ext_types, layout_types, nodes, scene_types, style, typography_types, widget_types]
import ./[class_deltas, ir_loader_scene, ir_loader_v2, ir_loader_widgets]

include ./ir_loader_parse_inc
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
