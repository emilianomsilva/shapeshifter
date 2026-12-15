## JSON -> Widget parser helpers for tests/conformance_v2_widgets.nim.

import std/[json]
import contracts/[geometry, style, typography_types, widget_types]
import widgets/widgets

proc jWFloat*(n: JsonNode; def = 0.0'f32): float32 =
  if n == nil: def
  elif n.kind == JInt: float32(n.getBiggestInt())
  elif n.kind == JFloat: float32(n.getFloat())
  else: def

proc parseMainAlign(s: string): MainAxisAlignment =
  case s
  of "start": maaStart
  of "center": maaCenter
  of "end": maaEnd
  of "spaceBetween": maaSpaceBetween
  of "spaceAround": maaSpaceAround
  of "spaceEvenly": maaSpaceEvenly
  else: maaStart

proc parseCrossAlign(s: string): CrossAxisAlignment =
  case s
  of "start": caaStart
  of "center": caaCenter
  of "end": caaEnd
  of "stretch": caaStretch
  else: caaCenter

proc parseTextAlign(s: string): TextAlign =
  case s
  of "center": taCenter
  of "right": taRight
  else: taLeft

proc parseWidgetNode*(j: JsonNode; theme: ThemeData): Widget =
  let kindStr = j["kind"].getStr()
  let id = j.getOrDefault("id").getStr()
  let fw = if j.hasKey("fixedW"): jWFloat(j["fixedW"]) else: -1.0'f32
  let fh = if j.hasKey("fixedH"): jWFloat(j["fixedH"]) else: -1.0'f32
  var pad = EdgeInsets()
  if j.hasKey("padding"):
    let pj = j["padding"]
    pad = padTRBL(jWFloat(pj.getOrDefault("top")), jWFloat(pj.getOrDefault("right")),
                  jWFloat(pj.getOrDefault("bottom")), jWFloat(pj.getOrDefault("left")))
  var ch: seq[Widget] = @[]
  if j.hasKey("children"):
    for idx in 0 ..< j["children"].len: ch.add(parseWidgetNode(j["children"][idx], theme))
  elif j.hasKey("child"):
    ch.add(parseWidgetNode(j["child"], theme))

  case kindStr
  of "row":
    row(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
        mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
        crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("center")),
        fixedW = fw, fixedH = fh, children = ch)
  of "column":
    column(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
           mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
           crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("stretch")),
           fixedW = fw, fixedH = fh, children = ch)
  of "wrap":
    wrap(id = id, gap = jWFloat(j.getOrDefault("gap")), padding = pad,
         mainAlign = parseMainAlign(j.getOrDefault("mainAlign").getStr("start")),
         crossAlign = parseCrossAlign(j.getOrDefault("crossAlign").getStr("start")),
         fixedW = fw, fixedH = fh, children = ch)
  of "spacer":
    spacer(id = id)
  of "stack":
    stack(id = id, padding = pad, alignX = jWFloat(j.getOrDefault("alignX")),
          alignY = jWFloat(j.getOrDefault("alignY")), fixedW = fw, fixedH = fh, children = ch)
  of "expanded":
    expanded(flex = int32(j.getOrDefault("flex").getInt(1)),
             child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "flexible":
    flexible(flex = int32(j.getOrDefault("flex").getInt(1)),
             child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "padding":
    padding(pad = pad, child = if ch.len > 0: ch[0] else: sizedBox(), id = id)
  of "align":
    align(alignX = jWFloat(j.getOrDefault("alignX"), 0.5'f32),
          alignY = jWFloat(j.getOrDefault("alignY"), 0.5'f32),
          child = if ch.len > 0: ch[0] else: sizedBox(), id = id, fixedW = fw, fixedH = fh)
  of "sizedBox":
    sizedBox(w = fw, h = fh, child = if ch.len > 0: ch[0] else: Widget(visible: false), id = id)
  of "container":
    container(id = id, padding = pad, fixedW = fw, fixedH = fh, theme = theme,
              child = if ch.len > 0: ch[0] else: Widget(visible: false))
  of "divider":
    divider(id = id, thickness = if fh > 0.0'f32: fh else: 1.0'f32, theme = theme)
  of "text":
    text(id = id, text = j.getOrDefault("text").getStr(),
         fontSize = jWFloat(j.getOrDefault("fontSize"), 13.0'f32),
         fixedW = fw, fixedH = fh, theme = theme)
  of "button":
    button(id = id, text = j.getOrDefault("text").getStr(), fixedW = fw, fixedH = fh, theme = theme)
  of "textInput":
    textInput(id = id, text = j.getOrDefault("text").getStr(), fixedW = fw,
              fixedH = if fh >= 0.0'f32: fh else: 34.0'f32, theme = theme)
  of "checkbox":
    checkbox(id = id, checked = j.getOrDefault("checked").getBool(false),
             label = j.getOrDefault("text").getStr(), fixedW = fw,
             fixedH = if fh >= 0.0'f32: fh else: 28.0'f32, theme = theme)
  of "virtualList":
    virtualList(id = id, itemCount = int32(j.getOrDefault("itemCount").getInt(0)),
                rowHeight = jWFloat(j.getOrDefault("rowHeight"), 28.0'f32), fixedW = fw, fixedH = fh, theme = theme)
  of "customViewport":
    customViewport(id = id, fixedW = fw, fixedH = fh, theme = theme)
  of "scaffold":
    let topW = if ch.len > 0: ch[0] else: Widget(visible: false)
    let sideW = if ch.len > 1: ch[1] else: Widget(visible: false)
    let bodyW = if ch.len > 2: ch[2] else: Widget(visible: false)
    let stW = if ch.len > 3: ch[3] else: Widget(visible: false)
    scaffold(id = id, theme = theme, topBar = topW, sidebar = sideW, body = bodyW, statusBar = stW)
  of "bakedView":
    bakedView(id = id, bakedScreenId = j.getOrDefault("bakedScreenId").getStr(), fixedW = fw, fixedH = fh)
  of "table":
    var cols: seq[TableColSpec] = @[]
    if j.hasKey("columns"):
      for ci in 0 ..< j["columns"].len:
        let cj = j["columns"][ci]
        cols.add(TableColSpec(title: cj.getOrDefault("title").getStr(),
                              width: jWFloat(cj.getOrDefault("width")),
                              align: parseTextAlign(cj.getOrDefault("align").getStr("left")),
                              sortable: cj.getOrDefault("sortable").getBool(true)))
    var rows: seq[seq[string]] = @[]
    if j.hasKey("rows"):
      for ri in 0 ..< j["rows"].len:
        var row: seq[string] = @[]
        for vi in 0 ..< j["rows"][ri].len:
          row.add(j["rows"][ri][vi].getStr())
        rows.add(row)
    table(id = id, columns = cols, rows = rows,
          headerHeight = jWFloat(j.getOrDefault("headerHeight"), 30.0'f32),
          rowHeight = jWFloat(j.getOrDefault("rowHeight"), 24.0'f32),
          fixedW = fw, fixedH = fh, theme = theme)
  of "textArea":
    textArea(id = id, text = j.getOrDefault("text").getStr(),
             placeholder = j.getOrDefault("placeholder").getStr(),
             fixedW = fw, fixedH = fh, theme = theme)
  of "richText":
    var spans: seq[RichSpan] = @[]
    if j.hasKey("spans"):
      for si in 0 ..< j["spans"].len:
        let sj = j["spans"][si]
        spans.add(RichSpan(text: sj.getOrDefault("text").getStr(),
                           i18nKey: sj.getOrDefault("i18nKey").getStr(),
                           bold: sj.getOrDefault("bold").getBool(false),
                           italic: sj.getOrDefault("italic").getBool(false),
                           code: sj.getOrDefault("code").getBool(false),
                           underline: sj.getOrDefault("underline").getBool(false),
                           href: sj.getOrDefault("href").getStr()))
    richText(id = id, spans = spans, fixedW = fw, fixedH = fh, theme = theme)
  of "radio":
    radio(id = id, checked = j.getOrDefault("checked").getBool(false),
          label = j.getOrDefault("text").getStr(),
          group = j.getOrDefault("group").getStr(), fixedW = fw, fixedH = fh, theme = theme)
  of "select":
    var opts: seq[string] = @[]
    if j.hasKey("options"):
      for oi in 0 ..< j["options"].len:
        opts.add(j["options"][oi].getStr())
    select(id = id, options = opts,
           selectedIndex = int32(j.getOrDefault("selectedIndex").getInt(0)),
           fixedW = fw, fixedH = fh, theme = theme)
  of "slider":
    slider(id = id, minValue = jWFloat(j.getOrDefault("sliderMin")),
           maxValue = jWFloat(j.getOrDefault("sliderMax"), 100.0'f32),
           step = jWFloat(j.getOrDefault("sliderStep")),
           value = jWFloat(j.getOrDefault("sliderValue")),
           fixedW = fw, fixedH = fh, theme = theme)
  else:
    sizedBox(w = fw, h = fh, id = id)
