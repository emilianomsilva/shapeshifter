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
