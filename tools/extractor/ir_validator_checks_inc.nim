func isValidIdent(s: string): bool =
  if s.len == 0:
    return false
  if s[0] notin {'A'..'Z', 'a'..'z', '_'}:
    return false
  for i in 1 ..< s.len:
    if s[i] notin {'A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-'}:
      return false
  result = true

func isNum(n: JsonNode): bool {.inline.} =
  n != nil and n.kind in {JInt, JFloat}

func numVal(n: JsonNode): float64 {.inline.} =
  if n.kind == JInt: float64(n.getInt()) else: n.getFloat()

proc checkColor(c: JsonNode; path: string; errs: var seq[string]) =
  if c == nil or c.kind != JObject:
    errs.add(fmt"{path}: expected Color object.")
    return
  for ch in ["r", "g", "b", "a"]:
    if not c.hasKey(ch) or c[ch].kind != JInt:
      errs.add(fmt"{path}.{ch}: expected integer in 0..255.")
    else:
      let v = c[ch].getBiggestInt()
      if v < 0 or v > 255:
        errs.add(fmt"{path}.{ch}: color value {v} is outside 0..255.")

proc checkRect(r: JsonNode; path: string; positiveSize: bool; errs: var seq[string]) =
  if r == nil or r.kind != JObject:
    errs.add(fmt"{path}: expected Rect object.")
    return
  for f in ["x", "y", "w", "h"]:
    if not r.hasKey(f) or not isNum(r[f]):
      errs.add(fmt"{path}.{f}: expected numeric field.")
  if r.hasKey("w") and isNum(r["w"]):
    let w = numVal(r["w"])
    if (positiveSize and w <= 0.0) or (not positiveSize and w < 0.0):
      errs.add(fmt"{path}.w: invalid width {w}.")
  if r.hasKey("h") and isNum(r["h"]):
    let h = numVal(r["h"])
    if (positiveSize and h <= 0.0) or (not positiveSize and h < 0.0):
      errs.add(fmt"{path}.h: invalid height {h}.")

proc checkStyle(st: JsonNode; path: string; errs: var seq[string]) =
  if st == nil or st.kind != JObject:
    errs.add(fmt"{path}: expected VisualStyle object.")
    return
  for cField in ["bgColor", "borderColor", "textColor", "selectionColor"]:
    checkColor(st.getOrDefault(cField), fmt"{path}.{cField}", errs)
  if not isNum(st.getOrDefault("borderWidth")) or numVal(st["borderWidth"]) < 0.0:
    errs.add(fmt"{path}.borderWidth: must be >= 0.")
  if not isNum(st.getOrDefault("radius")) or numVal(st["radius"]) < 0.0:
    errs.add(fmt"{path}.radius: must be >= 0.")
  if not isNum(st.getOrDefault("fontSize")) or numVal(st["fontSize"]) <= 0.0:
    errs.add(fmt"{path}.fontSize: must be > 0.")
  if not isNum(st.getOrDefault("lineHeight")) or numVal(st["lineHeight"]) <= 0.0:
    errs.add(fmt"{path}.lineHeight: must be > 0.")
  let fw = st.getOrDefault("fontWeight")
  if fw == nil or fw.kind != JInt or fw.getInt() < 100 or fw.getInt() > 900:
    errs.add(fmt"{path}.fontWeight: must be integer in 100..900.")
  let op = st.getOrDefault("opacity")
  if not isNum(op) or numVal(op) < 0.0 or numVal(op) > 1.0:
    errs.add(fmt"{path}.opacity: must be in 0.0..1.0.")
  let pad = st.getOrDefault("padding")
  if pad == nil or pad.kind != JObject:
    errs.add(fmt"{path}.padding: expected EdgeInsets object.")
  else:
    for side in ["top", "right", "bottom", "left"]:
      let sv = pad.getOrDefault(side)
      if not isNum(sv) or numVal(sv) < 0.0:
        errs.add(fmt"{path}.padding.{side}: must be >= 0.")
  let ta = st.getOrDefault("textAlign")
  if ta == nil or ta.kind != JString or ta.getStr() notin ["left", "center", "right"]:
    errs.add(fmt"{path}.textAlign: must be 'left', 'center', or 'right'.")

proc checkAnchor(a: JsonNode; path: string; errs: var seq[string]) =
  if a == nil or a.kind != JObject:
    errs.add(fmt"{path}: expected AnchorSpec object.")
    return
  for f in ["ax", "ay", "aw", "ah", "minW", "minH"]:
    if not isNum(a.getOrDefault(f)):
      errs.add(fmt"{path}.{f}: expected numeric field.")
  if isNum(a.getOrDefault("minW")) and numVal(a["minW"]) < 0.0:
    errs.add(fmt"{path}.minW: must be >= 0.")
  if isNum(a.getOrDefault("minH")) and numVal(a["minH"]) < 0.0:
    errs.add(fmt"{path}.minH: must be >= 0.")

