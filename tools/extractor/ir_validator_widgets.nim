## IR validation helpers for Phase 13 Formatted Tables & Form Controls.
## Imported cleanly by tools/extractor/ir_validator.nim.

import std/[json, strformat]

proc checkTableAndFormSpecs*(node: JsonNode; p, kindStr: string; errs: var seq[string]) =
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
  if not root.hasKey("themeTokens"): return
  let tt = root["themeTokens"]
  if tt.kind != JObject:
    errs.add("themeTokens: expected object.")
    return
  for ck in ["bgApp", "bgSurface", "bgElevated", "border", "textMain", "textMuted",
             "accent", "accentHover", "accentActive", "selectionColor"]:
    if tt.hasKey(ck):
      let cv = tt[ck]
      if cv.kind != JObject: errs.add(fmt"themeTokens.{ck}: expected Color object.")
      else:
        for ch in ["r", "g", "b", "a"]:
          if not cv.hasKey(ch) or cv[ch].kind != JInt:
            errs.add(fmt"themeTokens.{ck}.{ch}: expected int 0..255.")
          else:
            let v = cv[ch].getBiggestInt()
            if v < 0 or v > 255: errs.add(fmt"themeTokens.{ck}.{ch}: outside 0..255.")
  if tt.hasKey("fontSizeBase"):
    if tt["fontSizeBase"].kind notin {JInt, JFloat} or tt["fontSizeBase"].getFloat() < 10.0 or tt["fontSizeBase"].getFloat() > 32.0:
      errs.add("themeTokens.fontSizeBase: expected numeric value in 10..32.")
  if tt.hasKey("radiusMd"):
    if tt["radiusMd"].kind notin {JInt, JFloat} or tt["radiusMd"].getFloat() < 0.0 or tt["radiusMd"].getFloat() > 24.0:
      errs.add("themeTokens.radiusMd: expected numeric value in 0..24.")
