## Strict node/root IR validation (AUDIT IMP-05, second half): per-object
## unknown-key rejection, v2-only field/kind rejection in 1.0.0 files,
## cross-reference checks (parentId / imageId / animation names), empty node
## lists, and non-finite numbers. Types come from spec/ir_schema_v1.json + v2.

import std/[json, sets, strformat]
import ./ir_validator_strict

proc checkAnchorStrict(a: JsonNode; path: string; errs: var seq[string]) =
  if a == nil or a.kind != JObject: return
  checkUnknownKeys(a, path, AnchorKeys, errs)

proc checkRectStrict(r: JsonNode; path: string; errs: var seq[string]) =
  if r == nil or r.kind != JObject: return
  checkUnknownKeys(r, path, RectKeys, errs)

proc checkViewportStrict(vp: JsonNode; path: string; errs: var seq[string]) =
  if vp == nil or vp.kind != JObject: return
  checkUnknownKeys(vp, path, ViewportKeys, errs)
  discard numField(vp, "scrollbarWidth", path, errs, 1.0)
  discard numField(vp, "scrollbarRadius", path, errs, 0.0)
  for ck in ["scrollbarTrackColor", "scrollbarThumbColor", "rowHoverColor", "rowSelectedColor"]:
    if vp.hasKey(ck): checkColorStrict(vp[ck], path & "." & ck, errs)

proc checkTableStrict(t: JsonNode; path: string; errs: var seq[string]) =
  if t == nil or t.kind != JObject: return
  checkUnknownKeys(t, path, TableKeys, errs)
  discard numField(t, "headerHeight", path, errs, 0.0, Inf, true)
  discard numField(t, "rowHeight", path, errs, 0.0, Inf, true)
  discard numField(t, "cellPaddingX", path, errs, 0.0)
  discard numField(t, "scrollbarWidth", path, errs, 1.0)
  discard numField(t, "scrollbarRadius", path, errs, 0.0)
  for ck in ["scrollbarTrackColor", "scrollbarThumbColor"]:
    if t.hasKey(ck): checkColorStrict(t[ck], path & "." & ck, errs)
  if t.hasKey("initialRows"):
    let rows = t["initialRows"]
    if rows.kind != JArray:
      errs.add(fmt"{path}.initialRows: expected array of string arrays.")
    else:
      for ri in 0 ..< rows.len:
        let row = rows[ri]
        if row.kind != JArray:
          errs.add(fmt"{path}.initialRows[{ri}]: expected array of strings.")
        else:
          for ci in 0 ..< row.len:
            if row[ci].kind != JString:
              errs.add(fmt"{path}.initialRows[{ri}][{ci}]: expected string.")
  let cols = t.getOrDefault("columns")
  if cols != nil and cols.kind == JArray:
    for ci in 0 ..< cols.len:
      let c = cols[ci]
      let cp = fmt"{path}.columns[{ci}]"
      if c.kind != JObject:
        errs.add(fmt"{cp}: expected TableColSpec object.")
        continue
      checkUnknownKeys(c, cp, TableColKeys, errs)
      strField(c, "title", cp, errs)
      discard numField(c, "width", cp, errs, 0.0, Inf, true)
      enumField(c, "align", cp, ["left", "center", "right"], errs)
      boolField(c, "sortable", cp, errs)

proc checkFormStrict(f: JsonNode; path: string; errs: var seq[string]) =
  if f == nil or f.kind != JObject: return
  checkUnknownKeys(f, path, FormKeys, errs)
  boolField(f, "checked", path, errs)
  strField(f, "radioGroup", path, errs)
  discard numField(f, "sliderStep", path, errs, 0.0)
  for nk in ["sliderMin", "sliderMax", "sliderValue"]:
    discard numField(f, nk, path, errs)
  let sel = f.getOrDefault("selectedIndex")
  if sel != nil and sel.kind != JInt:
    errs.add(fmt"{path}.selectedIndex: expected integer.")
  if f.hasKey("options"):
    let opts = f["options"]
    if opts.kind != JArray:
      errs.add(fmt"{path}.options: expected array of strings.")
    else:
      for oi in 0 ..< opts.len:
        if opts[oi].kind != JString:
          errs.add(fmt"{path}.options[{oi}]: expected string.")
  if f.hasKey("accentColor"): checkColorStrict(f["accentColor"], path & ".accentColor", errs)
  if numField(f, "sliderMin", path, errs) and numField(f, "sliderMax", path, errs):
    let lo = if f["sliderMin"].kind == JInt: float64(f["sliderMin"].getInt()) else: f["sliderMin"].getFloat()
    let hi = if f["sliderMax"].kind == JInt: float64(f["sliderMax"].getInt()) else: f["sliderMax"].getFloat()
    if lo > hi:
      errs.add(fmt"{path}.sliderMin: {lo} is greater than sliderMax {hi}.")

proc checkRichSpanStrict(s: JsonNode; sp: string; errs: var seq[string]) =
  if s.kind != JObject:
    errs.add(fmt"{sp}: expected RichSpan object.")
    return
  checkUnknownKeys(s, sp, RichSpanKeys, errs)
  strField(s, "text", sp, errs)
  strField(s, "i18nKey", sp, errs)
  strField(s, "href", sp, errs)
  for bk in ["bold", "italic", "code", "underline"]: boolField(s, bk, sp, errs)
  for ck in ["color", "bgColor"]:
    if s.hasKey(ck): checkColorStrict(s[ck], sp & "." & ck, errs)

proc isIdentString(s: string): bool =
  if s.len == 0: return false
  if s[0] notin {'A'..'Z', 'a'..'z', '_'}: return false
  for ch in s:
    if ch notin {'A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-'}: return false
  true

proc checkNodeStrict(node: JsonNode; path: string; isV1: bool; errs: var seq[string]) =
  if node == nil or node.kind != JObject: return
  checkUnknownKeys(node, path, NodeKeys, errs)
  if isV1:
    for k in V2OnlyNodeKeys:
      if node.hasKey(k):
        errs.add(fmt"{path}.{k}: v2-only field in a file labelled schemaVersion 1.0.0.")
    let kindNode = node.getOrDefault("kind")
    if kindNode != nil and kindNode.kind == JString and kindNode.getStr() notin V1NodeKinds:
      errs.add(fmt"{path}.kind: '{kindNode.getStr()}' is not a v1 node kind.")
  strField(node, "parentId", path, errs)
  strField(node, "imageId", path, errs)
  enumField(node, "fit", path, ["fill", "contain", "cover", "fitWidth", "fitHeight", "none", "scaleDown"], errs)
  strField(node, "a11yHint", path, errs)
  strField(node, "a11yValue", path, errs)
  boolField(node, "overlayInitialOpen", path, errs)
  boolField(node, "readOnly", path, errs)
  checkRectStrict(node.getOrDefault("baseRect"), path & ".baseRect", errs)
  checkAnchorStrict(node.getOrDefault("anchor"), path & ".anchor", errs)
  for stName in ["styleNormal", "styleHover", "styleActive", "styleFocus"]:
    if node.hasKey(stName):
      checkStyleStrict(node[stName], path & "." & stName, isV1, errs)
  if node.hasKey("viewport"):
    checkViewportStrict(node["viewport"], path & ".viewport", errs)
  if node.hasKey("table"): checkTableStrict(node["table"], path & ".table", errs)
  if node.hasKey("form"): checkFormStrict(node["form"], path & ".form", errs)
  if node.hasKey("textArea"):
    let ta = node["textArea"]
    let tp = path & ".textArea"
    if ta.kind == JObject:
      checkUnknownKeys(ta, tp, TextAreaKeys, errs)
      boolField(ta, "showLineNumbers", tp, errs)
      boolField(ta, "wordWrap", tp, errs)
      boolField(ta, "currentLineHighlight", tp, errs)
      discard numField(ta, "gutterWidth", tp, errs, 0.0)
      for ck in ["lineNumberBgColor", "lineNumberColor"]:
        if ta.hasKey(ck): checkColorStrict(ta[ck], tp & "." & ck, errs)
  if node.hasKey("flexItem"):
    let fi = node["flexItem"]
    let fp = path & ".flexItem"
    if fi.kind == JObject:
      checkUnknownKeys(fi, fp, FlexItemKeys, errs)
      for k in ["grow", "shrink", "minW", "minH", "maxW", "maxH"]:
        discard numField(fi, k, fp, errs, 0.0)
      discard numField(fi, "basis", fp, errs)
      for k in ["order", "colSpan", "rowSpan"]:
        let n = fi.getOrDefault(k)
        if n != nil and n.kind != JInt:
          errs.add(fmt"{fp}.{k}: expected integer.")
      for k in ["colSpan", "rowSpan"]:
        let n = fi.getOrDefault(k)
        if n != nil and n.kind == JInt and n.getInt() < 1:
          errs.add(fmt"{fp}.{k}: must be >= 1.")
  if node.hasKey("layout"):
    let lo = node["layout"]
    let lp = path & ".layout"
    if lo.kind == JObject:
      checkUnknownKeys(lo, lp, LayoutKeys, errs)
      enumField(lo, "mode", lp, ["none", "flex", "grid"], errs)
      enumField(lo, "flexDirection", lp, ["row", "row-reverse", "column", "column-reverse"], errs)
      enumField(lo, "flexWrap", lp, ["nowrap", "wrap"], errs)
      enumField(lo, "justifyContent", lp, ["flex-start", "flex-end", "center", "space-between", "space-around", "space-evenly"], errs)
      enumField(lo, "alignItems", lp, ["stretch", "flex-start", "flex-end", "center"], errs)
      discard numField(lo, "rowGap", lp, errs, 0.0)
      discard numField(lo, "columnGap", lp, errs, 0.0)
      boolField(lo, "autoHeight", lp, errs)
      checkGridTracks(lo.getOrDefault("gridCols"), lp & ".gridCols", errs)
      checkGridTracks(lo.getOrDefault("gridRows"), lp & ".gridRows", errs)
  if node.hasKey("spans"):
    let spans = node["spans"]
    if spans.kind == JArray:
      for i in 0 ..< spans.len:
        checkRichSpanStrict(spans[i], fmt"{path}.spans[{i}]", errs)
  if node.hasKey("transitions"):
    let trs = node["transitions"]
    if trs.kind == JArray:
      for i in 0 ..< trs.len:
        let t = trs[i]
        let tp = fmt"{path}.transitions[{i}]"
        if t.kind != JObject:
          errs.add(fmt"{tp}: expected TransitionSpec object.")
          continue
        checkUnknownKeys(t, tp, TransitionSpecKeys, errs)
        enumField(t, "property", tp, ["all", "background-color", "border-color", "color",
          "opacity", "transform", "border-radius", "box-shadow"], errs)
        discard numField(t, "durationSec", tp, errs, 0.0)
        discard numField(t, "delaySec", tp, errs, 0.0)
        if t.hasKey("timing"): checkBezierStrict(t["timing"], tp & ".timing", errs)
  if node.hasKey("animation"):
    let an = node["animation"]
    let ap = path & ".animation"
    if an.kind == JObject:
      checkUnknownKeys(an, ap, AnimationSpecKeys, errs)
      strField(an, "name", ap, errs)
      discard numField(an, "durationSec", ap, errs, 0.0)
      discard numField(an, "delaySec", ap, errs, 0.0)
      discard numField(an, "iterationCount", ap, errs)
      enumField(an, "direction", ap, ["normal", "reverse", "alternate", "alternate-reverse"], errs)
      enumField(an, "fillMode", ap, ["none", "forwards", "backwards", "both"], errs)
      boolField(an, "paused", ap, errs)
      if an.hasKey("timing"): checkBezierStrict(an["timing"], ap & ".timing", errs)
  if node.hasKey("overlay"):
    let ov = node["overlay"]
    let op = path & ".overlay"
    if ov.kind == JObject:
      checkUnknownKeys(ov, op, OverlaySpecKeys, errs)
      enumField(ov, "kind", op, ["none", "modal", "drawer", "popover", "tooltip"], errs)
      strField(ov, "triggerId", op, errs)
      for bk in ["closeOnClickOutside", "closeOnEsc", "trapFocus"]: boolField(ov, bk, op, errs)
      if ov.hasKey("backdropColor"): checkColorStrict(ov["backdropColor"], op & ".backdropColor", errs)
      for tk in ["openTransform", "closedTransform"]:
        if ov.hasKey(tk): checkTransformStrict(ov[tk], op & "." & tk, errs)
  if node.hasKey("svgPaths"):
    let paths = node["svgPaths"]
    if paths.kind == JArray:
      for i in 0 ..< paths.len:
        let v = paths[i]
        let vp = fmt"{path}.svgPaths[{i}]"
        if v.kind != JObject:
          errs.add(fmt"{vp}: expected VectorPathOp object.")
          continue
        checkUnknownKeys(v, vp, VectorOpKeys, errs)
        enumField(v, "opKind", vp, ["polyline", "quad", "cubic", "arc"], errs)
        enumField(v, "strokeCap", vp, ["butt", "round", "square"], errs)
        enumField(v, "strokeJoin", vp, ["miter", "round", "bevel"], errs)
        boolField(v, "closed", vp, errs)
        discard numField(v, "strokeWidth", vp, errs, 0.0)
        for ck in ["fillColor", "strokeColor"]:
          if v.hasKey(ck): checkColorStrict(v[ck], vp & "." & ck, errs)
        let pts = v.getOrDefault("points")
        if pts != nil and pts.kind == JArray:
          for pi in 0 ..< pts.len:
            if pts[pi].kind notin {JInt, JFloat}:
              errs.add(fmt"{vp}.points[{pi}]: expected number.")
  if node.hasKey("classDeltas"):
    let cds = node["classDeltas"]
    if cds.kind == JArray:
      for i in 0 ..< cds.len:
        let d = cds[i]
        let dp = fmt"{path}.classDeltas[{i}]"
        if d.kind != JObject:
          errs.add(fmt"{dp}: expected StyleDelta object.")
          continue
        checkUnknownKeys(d, dp, StyleDeltaKeys, errs)
        for ck in ["bgColor", "borderColor", "textColor"]:
          if d.hasKey(ck): checkColorStrict(d[ck], dp & "." & ck, errs)
  if node.hasKey("breakpoints"):
    let bps = node["breakpoints"]
    if bps.kind == JArray:
      for i in 0 ..< bps.len:
        let b = bps[i]
        let bp = fmt"{path}.breakpoints[{i}]"
        if b.kind != JObject:
          errs.add(fmt"{bp}: expected BreakpointOverride object.")
          continue
        checkUnknownKeys(b, bp, BreakpointKeys, errs)
        for k in ["minWidth", "maxWidth", "minHeight", "maxHeight", "rowGap", "columnGap", "grow"]:
          discard numField(b, k, bp, errs, 0.0)
        discard numField(b, "basis", bp, errs)
        boolField(b, "visible", bp, errs)
        enumField(b, "flexDirection", bp, ["row", "row-reverse", "column", "column-reverse"], errs)
        enumField(b, "flexWrap", bp, ["nowrap", "wrap"], errs)
        checkGridTracks(b.getOrDefault("gridCols"), bp & ".gridCols", errs)
  if node.hasKey("widgetHint"):
    let wh = node["widgetHint"]
    let wp = path & ".widgetHint"
    if wh.kind != JObject:
      errs.add(fmt"{wp}: expected WidgetHint object.")
    else:
      checkUnknownKeys(wh, wp, WidgetHintKeys, errs)
      enumField(wh, "widgetKind", wp, ["", "row", "column", "wrap", "progress", "document"], errs)
      enumField(wh, "variant", wp, ["", "default", "primary", "nav", "ghost", "danger"], errs)
      enumField(wh, "crossAlign", wp, ["", "start", "center", "end", "stretch"], errs)
      enumField(wh, "mainAlign", wp, ["", "start", "center", "end", "spaceBetween"], errs)
      let actNode = wh.getOrDefault("action")
      if actNode != nil:
        if actNode.kind != JString:
          errs.add(fmt"{wp}.action: expected string.")
        elif actNode.getStr().len > 0 and not isIdentString(actNode.getStr()):
          errs.add(fmt"{wp}.action: invalid action identifier '{actNode.getStr()}'.")
      for bk in ["wrap", "scrollY"]:
        boolField(wh, bk, wp, errs)
      for nk in ["gap", "flexGrow"]:
        discard numField(wh, nk, wp, errs, 0.0)
      if wh.hasKey("docBlocks"):
        let dbs = wh["docBlocks"]
        if dbs.kind != JArray:
          errs.add(fmt"{wp}.docBlocks: expected array.")
        else:
          for di in 0 ..< dbs.len:
            let db = dbs[di]
            let dp = fmt"{wp}.docBlocks[{di}]"
            if db.kind != JObject:
              errs.add(fmt"{dp}: expected DocBlockHint object.")
              continue
            checkUnknownKeys(db, dp, DocBlockHintKeys, errs)
            enumField(db, "kind", dp, ["heading", "paragraph", "blockQuote", "code",
              "horizontalRule", "listItem", "taskItem"], errs)
            strField(db, "taskId", dp, errs)
            for bk in ["ordered", "taskChecked"]: boolField(db, bk, dp, errs)
            discard numField(db, "headingLevel", dp, errs, 1.0, 6.0)
            if db.hasKey("spans"):
              let sps = db["spans"]
              if sps.kind != JArray:
                errs.add(fmt"{dp}.spans: expected array.")
              else:
                for si in 0 ..< sps.len:
                  checkRichSpanStrict(sps[si], fmt"{dp}.spans[{si}]", errs)

proc checkRootStrict*(root: JsonNode; errs: var seq[string]) =
  ## Strict pass over a parsed ScreenIR: unknown keys, version consistency,
  ## cross-references, empty node lists and non-finite numbers.
  if root == nil or root.kind != JObject: return
  checkFiniteTree(root, "", errs)
  checkUnknownKeys(root, "root", RootKeys, errs)
  let sv = root.getOrDefault("schemaVersion")
  let isV1 = sv != nil and sv.kind == JString and sv.getStr() == "1.0.0"
  if isV1:
    for k in V2OnlyRootKeys:
      if root.hasKey(k):
        errs.add(fmt"root.{k}: v2-only field in a file labelled schemaVersion 1.0.0.")

  var imageIds = initHashSet[string]()
  let imgs = root.getOrDefault("images")
  if imgs != nil and imgs.kind == JArray:
    for i in 0 ..< imgs.len:
      let im = imgs[i]
      let ip = fmt"images[{i}]"
      if im.kind != JObject:
        errs.add(fmt"{ip}: expected ImageAsset object.")
        continue
      checkUnknownKeys(im, ip, ImageKeys, errs)
      strField(im, "id", ip, errs)
      strField(im, "mimeType", ip, errs)
      strField(im, "dataBase64", ip, errs)
      for dk in ["width", "height"]:
        let dn = im.getOrDefault(dk)
        if dn != nil and (dn.kind != JInt or dn.getInt() < 1):
          errs.add(fmt"{ip}.{dk}: expected integer >= 1.")
      let idNode = im.getOrDefault("id")
      if idNode != nil and idNode.kind == JString and idNode.getStr().len > 0:
        if idNode.getStr() in imageIds:
          errs.add(fmt"{ip}.id: duplicate image id '{idNode.getStr()}'.")
        imageIds.incl(idNode.getStr())

  var animNames = initHashSet[string]()
  let anims = root.getOrDefault("animations")
  if anims != nil and anims.kind == JArray:
    for i in 0 ..< anims.len:
      let kd = anims[i]
      let kp = fmt"animations[{i}]"
      if kd.kind != JObject:
        errs.add(fmt"{kp}: expected KeyframeDef object.")
        continue
      checkUnknownKeys(kd, kp, KeyframeDefKeys, errs)
      strField(kd, "name", kp, errs)
      let nameNode = kd.getOrDefault("name")
      if nameNode != nil and nameNode.kind == JString and nameNode.getStr().len > 0:
        if nameNode.getStr() in animNames:
          errs.add(fmt"{kp}.name: duplicate keyframe name '{nameNode.getStr()}'.")
        animNames.incl(nameNode.getStr())
      let stops = kd.getOrDefault("stops")
      if stops != nil and stops.kind == JArray:
        for si in 0 ..< stops.len:
          let st = stops[si]
          let sp = fmt"{kp}.stops[{si}]"
          if st.kind != JObject:
            errs.add(fmt"{sp}: expected KeyframeStop object.")
            continue
          checkUnknownKeys(st, sp, KeyframeStopKeys, errs)
          discard numField(st, "offset", sp, errs, 0.0, 1.0)
          discard numField(st, "opacity", sp, errs, 0.0, 1.0)
          discard numField(st, "radius", sp, errs, 0.0)
          for ck in ["bgColor", "borderColor", "textColor"]:
            if st.hasKey(ck): checkColorStrict(st[ck], sp & "." & ck, errs)
          if st.hasKey("transform"): checkTransformStrict(st["transform"], sp & ".transform", errs)

  let nodes = root.getOrDefault("nodes")
  if nodes == nil or nodes.kind != JArray: return
  if nodes.len == 0:
    errs.add("nodes: a screen must contain at least one node.")
    return
  var nodeIds = initHashSet[string]()
  for i in 0 ..< nodes.len:
    let idNode = nodes[i].getOrDefault("id")
    if idNode != nil and idNode.kind == JString and idNode.getStr().len > 0:
      nodeIds.incl(idNode.getStr())
  for i in 0 ..< nodes.len:
    let node = nodes[i]
    let p = fmt"nodes[{i}]"
    checkNodeStrict(node, p, isV1, errs)
    let pid = node.getOrDefault("parentId")
    if pid != nil and pid.kind == JString and pid.getStr().len > 0 and
       pid.getStr() notin nodeIds:
      errs.add(fmt"{p}.parentId: '{pid.getStr()}' does not reference any node id.")
    let iid = node.getOrDefault("imageId")
    if iid != nil and iid.kind == JString and iid.getStr().len > 0 and
       iid.getStr() notin imageIds:
      errs.add(fmt"{p}.imageId: '{iid.getStr()}' does not reference any images[].id.")
    let an = node.getOrDefault("animation")
    if an != nil and an.kind == JObject:
      let anName = an.getOrDefault("name")
      if anName != nil and anName.kind == JString and anName.getStr().len > 0 and
         anName.getStr() notin animNames:
        errs.add(fmt"{p}.animation.name: '{anName.getStr()}' does not reference any animations[].name.")
