## Shared catalog conformance builders for tests/conformance_vectors_catalog.nim.

import std/[json, tables]
import contracts/[geometry]
import widgets/widgets
import ./conformance_vectors_common

proc themeColorKey*(th: ThemeData; key: string): Color =
  case key
  of "accent": th.accent
  of "bgElevated": th.bgElevated
  of "danger": th.danger
  else: raise newException(ValueError, "Unknown theme color key: " & key)

proc buildCatalogWidget*(spec: JsonNode; th: ThemeData): Widget =
  let id = spec["id"].getStr()
  let ctor = spec["ctor"].getStr()
  case ctor
  of "appBar":
    var actions: seq[Widget] = @[]
    if spec.hasKey("actions"):
      var i = 0
      for a in spec["actions"]:
        actions.add(button(id & "Act" & $i, a.getStr(), "", bvGhost, theme = th))
        inc i
    let lead = if spec.hasKey("leadingText"):
      button(id & "Lead", spec["leadingText"].getStr(), "", bvGhost, theme = th)
    else: Widget(visible: false)
    appBar(id = id, title = spec.getOrDefault("title").getStr(""),
           leading = lead, actions = actions, theme = th)
  of "navigationBar":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    navigationBar(id = id, labels = labels,
                  selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
                  theme = th)
  of "navigationRail":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    navigationRail(id = id, labels = labels,
                   selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
                   theme = th)
  of "tabBar":
    var labels: seq[string] = @[]
    for v in spec["labels"]: labels.add(v.getStr())
    tabBar(id = id, labels = labels,
           selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
           theme = th)
  of "tabView":
    var pages: seq[Widget] = @[]
    if spec.hasKey("pages"):
      for p in spec["pages"]:
        pages.add(text(id = p["id"].getStr(), text = p["text"].getStr(), theme = th))
    tabView(id = id, selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
            pages = pages)
  of "switchCtl":
    switchCtl(id = id, on = spec.getOrDefault("on").getBool(false),
              label = spec.getOrDefault("label").getStr(""), theme = th)
  of "chip":
    chip(id = id, label = spec.getOrDefault("label").getStr(""),
         selected = spec.getOrDefault("selected").getBool(false), theme = th)
  of "progressLinear":
    progressLinear(id = id, value = jF(spec, "value"), theme = th)
  of "progressCircular":
    progressCircular(id = id, value = jF(spec, "value"), theme = th)
  of "rangeSlider":
    rangeSlider(id = id, minValue = jF(spec, "minValue"), maxValue = jF(spec, "maxValue"),
                lo = jF(spec, "lo"), hi = jF(spec, "hi"), theme = th)
  of "segmented":
    var options: seq[string] = @[]
    for v in spec["options"]: options.add(v.getStr())
    segmented(id = id, options = options,
              selectedIndex = int32(spec.getOrDefault("selectedIndex").getInt(0)),
              theme = th)
  of "badge":
    badge(id = id, label = spec.getOrDefault("label").getStr(""), theme = th)
  of "avatar":
    avatar(id = id, initials = spec.getOrDefault("initials").getStr(""), theme = th)
  of "searchBar":
    searchBar(id = id, hint = spec.getOrDefault("hint").getStr(""), theme = th)
  of "card":
    card(id = id, child = text(id = id & ":txt",
      text = spec.getOrDefault("childText").getStr(""), theme = th), theme = th)
  of "expansionTile":
    expansionTile(id = id,
      header = text(id = id & ":head", text = spec.getOrDefault("headerText").getStr(""), theme = th),
      body = text(id = id & ":body", text = spec.getOrDefault("bodyText").getStr(""), theme = th),
      initiallyExpanded = spec.getOrDefault("initiallyExpanded").getBool(false),
      theme = th)
  else:
    raise newException(ValueError, "Unknown catalog ctor: " & ctor)

type
  SeenBox* = ref object
    intSeen*: Table[string, seq[int]]
    strSeen*: Table[string, seq[string]]

proc makeIntListener*(box: SeenBox; label: string): proc (v: int) {.closure.} =
  proc (v: int) {.closure.} =
    if label notin box.intSeen: box.intSeen[label] = @[]
    box.intSeen[label].add(v)

proc makeStrListener*(box: SeenBox; label: string): proc (v: string) {.closure.} =
  proc (v: string) {.closure.} =
    if label notin box.strSeen: box.strSeen[label] = @[]
    box.strSeen[label].add(v)

proc makeAdder*(delta: int): proc (v: int): int {.closure.} =
  proc (v: int): int {.closure.} = v + delta

