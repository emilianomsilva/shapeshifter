## IR validation helpers for Tables, Form Controls, Theme Tokens, IconSpec &
## 2D/3D Scenes. Imported cleanly by tools/extractor/ir_validator.nim.

import std/[json, strformat]
import ./ir_validator_strict

const
  IconKindValues = [
    "ikNone", "ikSettings", "ikSearch", "ikHome", "ikArrowLeft", "ikArrowRight",
    "ikArrowUp", "ikArrowDown", "ikChevronLeft", "ikChevronRight", "ikChevronDown",
    "ikChevronUp", "ikCheck", "ikClose", "ikAdd", "ikRemove", "ikDelete", "ikEdit",
    "ikMenu", "ikStar", "ikStarOutline", "ikPerson", "ikWarning", "ikInfo",
    "ikError", "ikFavorite", "ikFavoriteOutline", "ikLock", "ikUnlock",
    "ikVisibility", "ikVisibilityOff", "ikRefresh", "ikDownload", "ikUpload",
    "ikFolder", "ikFolderOpen", "ikFile", "ikImage", "ikCamera", "ikMic",
    "ikVolumeOn", "ikVolumeOff", "ikPlay", "ikPause", "ikStop", "ikMoreVertical",
    "ikMoreHorizontal", "ikSort", "ikFilter", "ikCalendar", "ikClock", "ikMail",
    "ikPhone"
  ]
  IconSourceValues = ["iksVector", "iksGlyph", "iksImage"]
  IconKeys* = [
    "kind", "source", "codepoint", "fontRole", "paths", "viewBoxW", "viewBoxH",
    "imageId", "useCurrentColor", "mirrorRtl"
  ]
  SpriteKeys = [
    "id", "kind", "visible", "x", "y", "scaleX", "scaleY", "rotationRad",
    "anchorX", "anchorY", "width", "height", "alpha", "color", "strokeColor",
    "strokeWidth", "cornerRadius", "imageId", "points", "blend", "zIndex", "children"
  ]
  Scene2DKeys = [
    "width", "height", "clearColor", "cameraX", "cameraY", "cameraZoom",
    "cameraRotRad", "root"
  ]
  Scene3DKeys = ["clearColor", "camera", "dirLight", "ambientColor", "meshes"]
  MeshKeys = [
    "id", "visible", "geometry", "px", "py", "pz", "rx", "ry", "rz", "sx", "sy",
    "sz", "material", "castShadow", "receiveShadow", "customVerts",
    "customIndices", "children"
  ]
  MaterialKeys = [
    "baseColor", "specularColor", "ambientStrength", "diffuseStrength",
    "specularStrength", "shininess", "metallic", "roughness", "wireframe"
  ]
  CameraKeys = [
    "px", "py", "pz", "targetX", "targetY", "targetZ", "upX", "upY", "upZ",
    "fovDeg", "nearClip", "farClip"
  ]
  LightKeys = ["dx", "dy", "dz", "color", "intensity"]
  VertexKeys = ["px", "py", "pz", "nx", "ny", "nz", "u", "v"]
  ThemeColorKeys = [
    "bgApp", "bgSurface", "bgElevated", "border", "textMain", "textMuted",
    "accent", "accentHover", "accentActive", "accentFg", "selectionColor",
    "danger", "dangerHover", "dangerActive", "onAccent", "onDanger", "onSuccess",
    "onWarning", "onInfo", "focusRing", "surfaceLow", "surfaceBase", "surfaceHigh",
    "surfaceHighest", "success", "successHover", "warning", "warningHover",
    "info", "infoHover"
  ]
  ThemeNumberRanges = [
    ("fontSizeBase", 10.0, 32.0), ("fontSizeTitle", 12.0, 48.0),
    ("radiusSm", 0.0, 24.0), ("spacingMd", 0.0, 64.0),
    ("radiusMd", 0.0, 24.0), ("radiusLg", 0.0, 40.0), ("radiusXl", 0.0, 40.0)
  ]
  ThemeKeys = [
    "bgApp", "bgSurface", "bgElevated", "border", "textMain", "textMuted",
    "accent", "accentHover", "accentActive", "accentFg", "selectionColor",
    "danger", "dangerHover", "dangerActive", "onAccent", "onDanger", "onSuccess",
    "onWarning", "onInfo", "focusRing", "surfaceLow", "surfaceBase", "surfaceHigh",
    "surfaceHighest", "success", "successHover", "warning", "warningHover",
    "info", "infoHover", "fontFamily", "fontSizeBase", "fontSizeTitle",
    "radiusSm", "spacingMd", "radiusMd", "radiusLg", "radiusXl"
  ]

proc numAsFloat(n: JsonNode): float =
  if n.kind == JInt: float(n.getBiggestInt()) else: n.getFloat()

proc checkOptionalNumber(n: JsonNode; key, p: string; errs: var seq[string]) =
  if n.hasKey(key):
    let v = n[key]
    if v.kind notin {JInt, JFloat}:
      errs.add(fmt"{p}.{key}: expected number.")

proc checkOptionalBool(n: JsonNode; key, p: string; errs: var seq[string]) =
  if n.hasKey(key) and n[key].kind != JBool:
    errs.add(fmt"{p}.{key}: expected boolean.")

proc checkOptionalString(n: JsonNode; key, p: string; errs: var seq[string]) =
  if n.hasKey(key) and n[key].kind != JString:
    errs.add(fmt"{p}.{key}: expected string.")

proc checkOptionalColor(n: JsonNode; key, p: string; errs: var seq[string]) =
  if n.hasKey(key): checkColorStrict(n[key], p & "." & key, errs)

proc checkSpriteSpec(sp: JsonNode; p: string; errs: var seq[string]) =
  if sp.kind != JObject:
    errs.add(fmt"{p}: expected Sprite2DNode object."); return
  checkUnknownKeys(sp, p, SpriteKeys, errs)
  let k = sp.getOrDefault("kind").getStr("container")
  if k notin ["container", "rect", "circle", "image", "polygon", "lineStrip", "linestrip"]:
    errs.add(fmt"{p}.kind: invalid Sprite2DKind '{k}'.")
  if sp.hasKey("blend"):
    let b = sp["blend"]
    if b.kind != JString or b.getStr() notin ["normal", "additive", "multiply"]:
      errs.add(fmt"{p}.blend: invalid Blend2DMode (expected normal/additive/multiply).")
  if sp.hasKey("alpha"):
    let a = sp["alpha"]
    if a.kind notin {JInt, JFloat} or numAsFloat(a) < 0.0 or numAsFloat(a) > 1.0:
      errs.add(fmt"{p}.alpha: expected number in 0..1.")
  for nk in ["x", "y", "scaleX", "scaleY", "rotationRad", "anchorX", "anchorY",
             "width", "height", "strokeWidth", "cornerRadius"]:
    checkOptionalNumber(sp, nk, p, errs)
  for bk in ["visible"]:
    checkOptionalBool(sp, bk, p, errs)
  for sk in ["id", "imageId"]:
    checkOptionalString(sp, sk, p, errs)
  for ck in ["color", "strokeColor"]:
    checkOptionalColor(sp, ck, p, errs)
  if sp.hasKey("zIndex") and sp["zIndex"].kind != JInt:
    errs.add(fmt"{p}.zIndex: expected integer.")
  if sp.hasKey("points"):
    let pts = sp["points"]
    if pts.kind != JArray:
      errs.add(fmt"{p}.points: expected array of numbers.")
    else:
      for pi in 0 ..< pts.len:
        if pts[pi].kind notin {JInt, JFloat}:
          errs.add(fmt"{p}.points[{pi}]: expected number.")
  if sp.hasKey("children"):
    let ch = sp["children"]
    if ch.kind != JArray:
      errs.add(fmt"{p}.children: expected array.")
    else:
      for ci in 0 ..< ch.len:
        checkSpriteSpec(ch[ci], fmt"{p}.children[{ci}]", errs)

proc checkMaterialSpec(mat: JsonNode; p: string; errs: var seq[string]) =
  if mat.kind != JObject:
    errs.add(fmt"{p}: expected object.")
    return
  checkUnknownKeys(mat, p, MaterialKeys, errs)
  for ck in ["baseColor", "specularColor"]:
    checkOptionalColor(mat, ck, p, errs)
  checkOptionalBool(mat, "wireframe", p, errs)
  for numKey in ["metallic", "roughness", "ambientStrength", "diffuseStrength", "specularStrength", "shininess"]:
    if mat.hasKey(numKey):
      let v = mat[numKey]
      if v.kind notin {JInt, JFloat}:
        errs.add(fmt"{p}.{numKey}: expected number.")
      elif numKey in ["metallic", "roughness"] and (numAsFloat(v) < 0.0 or numAsFloat(v) > 1.0):
        errs.add(fmt"{p}.{numKey}: expected number in 0..1.")

proc checkMeshSpec(m: JsonNode; p: string; errs: var seq[string]) =
  if m.kind != JObject:
    errs.add(fmt"{p}: expected Mesh3DNode object."); return
  checkUnknownKeys(m, p, MeshKeys, errs)
  let g = m.getOrDefault("geometry").getStr("box")
  if g notin ["box", "sphere", "plane", "cylinder", "cone", "torus", "icosphere", "helix", "customMesh"]:
    errs.add(fmt"{p}: invalid geometry kind '{g}'.")
  for nk in ["px", "py", "pz", "rx", "ry", "rz", "sx", "sy", "sz"]:
    checkOptionalNumber(m, nk, p, errs)
  for sk in ["id"]:
    checkOptionalString(m, sk, p, errs)
  checkOptionalBool(m, "visible", p, errs)
  if m.hasKey("material"):
    checkMaterialSpec(m["material"], p & ".material", errs)
  for boolKey in ["castShadow", "receiveShadow"]:
    if m.hasKey(boolKey) and m[boolKey].kind != JBool:
      errs.add(fmt"{p}.{boolKey}: expected boolean.")
  if m.hasKey("customVerts"):
    let verts = m["customVerts"]
    if verts.kind != JArray:
      errs.add(fmt"{p}.customVerts: expected array of Vertex3D objects.")
    else:
      for vi in 0 ..< verts.len:
        let vp = fmt"{p}.customVerts[{vi}]"
        if verts[vi].kind != JObject:
          errs.add(fmt"{vp}: expected Vertex3D object.")
        else:
          checkUnknownKeys(verts[vi], vp, VertexKeys, errs)
          for nk in VertexKeys: checkOptionalNumber(verts[vi], nk, vp, errs)
  if g == "customMesh" and m.hasKey("customIndices"):
    let vLen = if m.hasKey("customVerts") and m["customVerts"].kind == JArray: m["customVerts"].len else: 0
    if m["customIndices"].kind != JArray: errs.add(fmt"{p}.customIndices: expected array.")
    else:
      for ii, iv in m["customIndices"].getElems():
        if iv.kind != JInt or iv.getInt(-1) < 0 or iv.getInt(-1) >= vLen:
          errs.add(fmt"{p}.customIndices[{ii}]: index out of customVerts bounds.")
  if m.hasKey("children"):
    let ch = m["children"]
    if ch.kind != JArray:
      errs.add(fmt"{p}.children: expected array.")
    else:
      for ci in 0 ..< ch.len:
        checkMeshSpec(ch[ci], fmt"{p}.children[{ci}]", errs)

proc checkCameraSpec(c: JsonNode; p: string; errs: var seq[string]) =
  if c.kind != JObject:
    errs.add(fmt"{p}: expected Camera3D object.")
    return
  checkUnknownKeys(c, p, CameraKeys, errs)
  for k in CameraKeys: checkOptionalNumber(c, k, p, errs)

proc checkLightSpec(l: JsonNode; p: string; errs: var seq[string]) =
  if l.kind != JObject:
    errs.add(fmt"{p}: expected Light3D object.")
    return
  checkUnknownKeys(l, p, LightKeys, errs)
  for k in ["dx", "dy", "dz", "intensity"]: checkOptionalNumber(l, k, p, errs)
  checkOptionalColor(l, "color", p, errs)

proc checkSceneSpecs*(node: JsonNode; p: string; errs: var seq[string]) =
  if node.hasKey("scene2d"):
    let s2 = node["scene2d"]
    if s2.kind != JObject or not s2.hasKey("root") or s2["root"].kind != JObject:
      errs.add(fmt"{p}.scene2d: expected Scene2DSpec object with root.")
    else:
      checkUnknownKeys(s2, p & ".scene2d", Scene2DKeys, errs)
      for nk in ["width", "height", "cameraX", "cameraY", "cameraZoom", "cameraRotRad"]:
        checkOptionalNumber(s2, nk, p & ".scene2d", errs)
      checkOptionalColor(s2, "clearColor", p & ".scene2d", errs)
      checkSpriteSpec(s2["root"], fmt"{p}.scene2d.root", errs)
  if node.hasKey("scene3d"):
    let s3 = node["scene3d"]
    if s3.kind != JObject or not s3.hasKey("meshes") or s3["meshes"].kind != JArray:
      errs.add(fmt"{p}.scene3d: expected Scene3DSpec object with meshes array.")
    else:
      checkUnknownKeys(s3, p & ".scene3d", Scene3DKeys, errs)
      for ck in ["clearColor", "ambientColor"]:
        checkOptionalColor(s3, ck, p & ".scene3d", errs)
      if s3.hasKey("camera"): checkCameraSpec(s3["camera"], p & ".scene3d.camera", errs)
      if s3.hasKey("dirLight"): checkLightSpec(s3["dirLight"], p & ".scene3d.dirLight", errs)
      for mi in 0 ..< s3["meshes"].len:
        checkMeshSpec(s3["meshes"][mi], fmt"{p}.scene3d.meshes[{mi}]", errs)

proc checkIconSpec*(icon: JsonNode; p: string; errs: var seq[string]) =
  if icon.kind != JObject:
    errs.add(fmt"{p}.icon: expected IconSpec object.")
    return
  let ip = p & ".icon"
  checkUnknownKeys(icon, ip, IconKeys, errs)
  enumField(icon, "kind", ip, IconKindValues, errs)
  enumField(icon, "source", ip, IconSourceValues, errs)
  for nk in ["codepoint", "fontRole"]:
    let v = icon.getOrDefault(nk)
    if v != nil and (v.kind != JInt or v.getBiggestInt() < 0):
      errs.add(fmt"{ip}.{nk}: expected integer >= 0.")
  for nk in ["viewBoxW", "viewBoxH"]:
    let v = icon.getOrDefault(nk)
    if v != nil and (v.kind notin {JInt, JFloat} or numAsFloat(v) < 0.0):
      errs.add(fmt"{ip}.{nk}: expected number >= 0.")
  checkOptionalString(icon, "imageId", ip, errs)
  for bk in ["useCurrentColor", "mirrorRtl"]: checkOptionalBool(icon, bk, ip, errs)
  if icon.hasKey("paths"):
    let paths = icon["paths"]
    if paths.kind != JArray:
      errs.add(fmt"{ip}.paths: expected array of VectorPathOp objects.")
    else:
      for pi in 0 ..< paths.len:
        let op = paths[pi]
        let opPath = fmt"{ip}.paths[{pi}]"
        if op.kind != JObject:
          errs.add(fmt"{opPath}: expected VectorPathOp object.")
          continue
        checkUnknownKeys(op, opPath, VectorOpKeys, errs)
        enumField(op, "opKind", opPath, ["polyline", "quad", "cubic", "arc"], errs)
        enumField(op, "strokeCap", opPath, ["butt", "round", "square"], errs)
        enumField(op, "strokeJoin", opPath, ["miter", "round", "bevel"], errs)
        checkOptionalBool(op, "closed", opPath, errs)
        checkOptionalNumber(op, "strokeWidth", opPath, errs)
        for ck in ["fillColor", "strokeColor"]: checkOptionalColor(op, ck, opPath, errs)
        if op.hasKey("points"):
          if op["points"].kind != JArray:
            errs.add(fmt"{opPath}.points: expected array of numbers.")
          else:
            for vi in 0 ..< op["points"].len:
              if op["points"][vi].kind notin {JInt, JFloat}:
                errs.add(fmt"{opPath}.points[{vi}]: expected number.")

proc checkTableAndFormSpecs*(node: JsonNode; p, kindStr: string; errs: var seq[string]) =
  checkSceneSpecs(node, p, errs)
  if node.hasKey("icon"): checkIconSpec(node["icon"], p, errs)
  if kindStr == "table":
    let t = node.getOrDefault("table")
    if t == nil or t.kind != JObject:
      errs.add(fmt"{p}.table: required TableSpec object for kind='table'.")
    else:
      for k in ["headerHeight", "rowHeight", "cellPaddingX"]:
        let fv = t.getOrDefault(k)
        if fv == nil or fv.kind notin {JInt, JFloat}: errs.add(fmt"{p}.table.{k}: required number.")
      for ck in ["headerBgColor", "headerTextColor", "rowEvenBgColor", "rowOddBgColor",
                 "rowHoverColor", "rowSelectedColor", "gridLineColor", "scrollbarThumbColor"]:
        let cv = t.getOrDefault(ck)
        if cv == nil or cv.kind != JObject: errs.add(fmt"{p}.table.{ck}: required Color object.")
      let cols = t.getOrDefault("columns")
      if cols == nil or cols.kind != JArray or cols.len == 0:
        errs.add(fmt"{p}.table.columns: required non-empty array.")
      else:
        for ci in 0 ..< cols.len:
          let c = cols[ci]
          if c.kind != JObject or c.getOrDefault("title").kind != JString or
             c.getOrDefault("align").getStr() notin ["left", "center", "right"]:
            errs.add(fmt"{p}.table.columns[{ci}]: invalid column spec.")
  if node.hasKey("form"):
    let f = node["form"]
    if f.kind != JObject:
      errs.add(fmt"{p}.form: expected FormControlSpec object.")
    else:
      if f.hasKey("options") and f["options"].kind != JArray:
        errs.add(fmt"{p}.form.options: expected array.")
      for nk in ["sliderMin", "sliderMax", "sliderStep", "sliderValue"]:
        if f.hasKey(nk) and f[nk].kind notin {JInt, JFloat}:
          errs.add(fmt"{p}.form.{nk}: expected number.")

proc checkRootThemeTokens*(root: JsonNode; errs: var seq[string]) =
  for tk in ["themeTokens", "lightThemeTokens"]:
    if not root.hasKey(tk): continue
    let tt = root[tk]
    if tt.kind != JObject:
      errs.add(fmt"{tk}: expected object.")
      continue
    for key in tt.keys:
      if key notin ThemeKeys:
        errs.add(fmt"{tk}.{key}: unknown theme token key.")
    for ck in ThemeColorKeys:
      if tt.hasKey(ck):
        let cv = tt[ck]
        if cv.kind != JObject:
          errs.add(fmt"{tk}.{ck}: expected Color object.")
        else:
          for ch in ["r", "g", "b", "a"]:
            if not cv.hasKey(ch) or cv[ch].kind != JInt:
              errs.add(fmt"{tk}.{ck}.{ch}: expected int 0..255.")
            else:
              let v = cv[ch].getBiggestInt()
              if v < 0 or v > 255: errs.add(fmt"{tk}.{ck}.{ch}: outside 0..255.")
    if tt.hasKey("fontFamily"):
      if tt["fontFamily"].kind != JString or tt["fontFamily"].getStr().len == 0:
        errs.add(fmt"{tk}.fontFamily: expected non-empty string.")
    for (nk, lo, hi) in ThemeNumberRanges:
      if tt.hasKey(nk):
        let v = tt[nk]
        if v.kind notin {JInt, JFloat} or numAsFloat(v) < lo or numAsFloat(v) > hi:
          errs.add(fmt"{tk}.{nk}: expected numeric value in {int(lo)}..{int(hi)}.")
