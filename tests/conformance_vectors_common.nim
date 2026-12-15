## Shared compact-JSON builders for conformance vector extension runners.
## Pure, deterministic helpers: no OS/GPU/display dependencies.

import std/[json]
import contracts/[draw_cmd, geometry, nodes, style, typography_types]
import ./conformance_vectors_common_primitives
export conformance_vectors_common_primitives

const
  VecTol* = 0.01'f32

proc near*(a, b: float32; tol = VecTol): bool {.inline.} =
  abs(a - b) <= tol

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
