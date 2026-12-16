## ScreenIR -> Declarative Widget Tree Hydration (Phase B).
## Layer 2.5 (widgets): imports contracts/*, core/document_view, sibling widget
## modules, and pure std/[math, tables] ONLY.

import std/[math, tables]
import contracts/[geometry, layout_types, nodes, style, widget_types]
import core/document_view
import ./[catalog, catalog_chrome, catalog_media, constraints, scroll_widgets, theme, widget_types]

type
  WidgetActionMap* = Table[string, proc () {.closure.}]

func parseVariant(v: string): ButtonVariant =
  case v
  of "primary": bvPrimary
  of "danger": bvDanger
  of "ghost": bvGhost
  of "nav": bvNav
  else: bvDefault

func parseMainAlign(s: string): MainAxisAlignment =
  case s
  of "center": maaCenter
  of "end": maaEnd
  of "spaceBetween": maaSpaceBetween
  else: maaStart

func parseCrossAlign(s: string; def: CrossAxisAlignment): CrossAxisAlignment =
  case s
  of "start": caaStart
  of "center": caaCenter
  of "end": caaEnd
  of "stretch": caaStretch
  else: def

func toDocBlocks(hints: openArray[DocBlockHint]): seq[DocBlock] =
  result = newSeqOfCap[DocBlock](hints.len)
  for h in hints:
    let k = case h.kind
      of "heading": dbHeading
      of "listItem": dbListItem
      of "taskItem": dbTaskItem
      of "code": dbCode
      of "blockQuote": dbBlockQuote
      of "horizontalRule": dbHorizontalRule
      else: dbParagraph
    result.add(DocBlock(
      kind: k, headingLevel: h.headingLevel, ordered: h.ordered,
      taskChecked: h.taskChecked, taskId: h.taskId, spans: h.spans
    ))

proc wrapLayoutMods(n: InteractiveNode; w: Widget; theme: ThemeData): Widget =
  var cur = w
  if n.widgetHint.scrollY and cur.kind != wkSingleChildScroll and cur.kind != wkDocument:
    cur = singleChildScroll(id = n.id & ":scroll", child = cur, theme = theme)
  if n.widgetHint.flexGrow > 0.0'f32:
    let fl = max(1'i32, int32(round(n.widgetHint.flexGrow)))
    cur = expanded(flex = fl, child = cur, id = n.id & ":exp")
  cur

proc hydrateNode(idx: int; screen: ScreenIR; byParent: Table[string, seq[int]];
                 actions: WidgetActionMap; theme: ThemeData): Widget =
  let n = screen.nodes[idx]
  let wh = n.widgetHint
  let actKey = if wh.action.len > 0: wh.action else: n.id
  let onAct = if actKey in actions: actions[actKey] else: nil

  var childWidgets: seq[Widget] = @[]
  if n.id in byParent:
    for ci in byParent[n.id]:
      childWidgets.add(hydrateNode(ci, screen, byParent, actions, theme))

  if wh.widgetKind == "document" and wh.docBlocks.len > 0:
    let dw = documentView(id = n.id, blocks = toDocBlocks(wh.docBlocks),
                          fixedH = (if n.baseRect.h > 0.0'f32: n.baseRect.h else: 220.0'f32),
                          disabled = n.disabled, theme = theme)
    return wrapLayoutMods(n, dw, theme)
  if wh.widgetKind == "progress":
    let pw = progressLinear(id = n.id, value = clamp(n.form.sliderValue, 0.0'f32, 1.0'f32), theme = theme)
    return wrapLayoutMods(n, pw, theme)

  var w: Widget
  case n.kind
  of nkButton:
    w = button(id = n.id, text = n.text, i18nKey = n.i18nKey,
               variant = parseVariant(wh.variant), disabled = n.disabled,
               onPress = onAct, theme = theme)
  of nkTextInput:
    w = textField(id = n.id, placeholder = n.placeholder,
                  disabled = n.disabled, theme = theme)
    if n.text.len > 0:
      for ci in 0 ..< w.children.len:
        if w.children[ci].kind == wkTextInput: w.children[ci].text = n.text
  of nkTextArea:
    w = textArea(id = n.id, text = n.text, placeholder = n.placeholder,
                 placeholderI18nKey = n.placeholderI18nKey,
                 fixedH = (if n.baseRect.h > 0.0'f32: n.baseRect.h else: 100.0'f32),
                 theme = theme)
  of nkRichText:
    w = richText(id = n.id, spans = n.spans, theme = theme)
  of nkCheckbox:
    w = checkbox(id = n.id, checked = n.form.checked, label = n.text,
                 i18nKey = n.i18nKey, disabled = n.disabled, theme = theme)
  of nkRadio:
    w = radio(id = n.id, checked = n.form.checked, label = n.text,
              i18nKey = n.i18nKey, group = n.form.radioGroup,
              disabled = n.disabled, theme = theme)
  of nkSelect:
    w = select(id = n.id, options = n.form.options, selectedIndex = n.form.selectedIndex,
               disabled = n.disabled, theme = theme)
  of nkSlider:
    w = slider(id = n.id, minValue = n.form.sliderMin, maxValue = n.form.sliderMax,
               step = n.form.sliderStep, value = n.form.sliderValue,
               disabled = n.disabled, theme = theme)
  of nkSwitch:
    w = switchCtl(id = n.id, on = n.form.checked, label = n.text,
                  disabled = n.disabled, theme = theme)
  of nkProgress:
    w = progressLinear(id = n.id, value = clamp(n.form.sliderValue, 0.0'f32, 1.0'f32), theme = theme)
  of nkTable:
    w = table(id = n.id, columns = n.table.columns, rows = n.tableState.rows, theme = theme)
  of nkIcon:
    w = Widget(id: n.id, kind: wkIcon, iconSpec: n.icon,
               fixedW: max(16.0'f32, n.baseRect.w), fixedH: max(16.0'f32, n.baseRect.h), visible: n.visible)
  of nkDocument:
    w = documentView(id = n.id, blocks = toDocBlocks(wh.docBlocks),
                     fixedH = (if n.baseRect.h > 0.0'f32: n.baseRect.h else: 220.0'f32),
                     disabled = n.disabled, theme = theme)
  of nkTerminal:
    w = Widget(id: n.id, kind: wkTerminal, termSpec: n.termSpec,
               fixedW: (if n.baseRect.w > 0.0'f32: n.baseRect.w else: -1.0'f32),
               fixedH: (if n.baseRect.h > 0.0'f32: n.baseRect.h else: 220.0'f32),
               disabled: n.disabled, visible: n.visible)
  of nkViewport:
    if n.hasScene2d:
      w = scene2dView(id = n.id, scene = n.scene2d, fixedH = max(120.0'f32, n.baseRect.h), theme = theme)
    elif n.hasScene3d:
      w = scene3dView(id = n.id, scene = n.scene3d, fixedH = max(160.0'f32, n.baseRect.h), theme = theme)
    elif childWidgets.len > 0:
      let inner = column(id = n.id & ":col", gap = wh.gap, children = childWidgets)
      w = singleChildScroll(id = n.id, child = inner, theme = theme)
    else:
      w = listView(id = n.id, itemCount = max(0'i32, n.list.itemCount),
                   rowHeight = max(24.0'f32, n.viewport.rowHeight),
                   fixedH = max(120.0'f32, n.baseRect.h), theme = theme)
  of nkPanel:
    let st = n.styleNormal
    if childWidgets.len == 0 and (n.text.len > 0 or n.i18nKey.len > 0) and st.bgColor.a == 0'u8 and st.borderWidth <= 0.0'f32:
      w = text(id = n.id, text = n.text, i18nKey = n.i18nKey,
               fontSize = st.fontSize, fontWeight = st.fontWeight, theme = theme)
    else:
      let g = if wh.gap > 0.0'f32: wh.gap elif n.layout.columnGap > 0.0'f32: n.layout.columnGap else: n.layout.rowGap
      let ma = parseMainAlign(wh.mainAlign)
      var inner: Widget
      if wh.widgetKind == "wrap" or wh.wrap:
        inner = wrap(id = n.id & ":wrap", gap = g, mainAlign = ma,
                     crossAlign = parseCrossAlign(wh.crossAlign, caaStart), children = childWidgets)
      elif wh.widgetKind == "row" or (wh.widgetKind.len == 0 and n.layout.mode == lmFlex and n.layout.flexDirection == fdRow):
        inner = row(id = n.id & ":row", gap = g, mainAlign = ma,
                    crossAlign = parseCrossAlign(wh.crossAlign, caaCenter), children = childWidgets)
      elif wh.widgetKind == "column" or (wh.widgetKind.len == 0 and n.layout.mode == lmFlex and n.layout.flexDirection == fdColumn) or childWidgets.len > 1:
        inner = column(id = n.id & ":col", gap = g, mainAlign = ma,
                       crossAlign = parseCrossAlign(wh.crossAlign, caaStretch), children = childWidgets)
      elif childWidgets.len == 1:
        inner = childWidgets[0]
      elif n.text.len > 0 or n.i18nKey.len > 0:
        inner = text(id = n.id & ":txt", text = n.text, i18nKey = n.i18nKey,
                     fontSize = st.fontSize, fontWeight = st.fontWeight, theme = theme)
      else:
        inner = Widget(visible: false)
      if wh.scrollY and inner.visible:
        inner = singleChildScroll(id = n.id & ":scroll", child = inner, theme = theme)
      let bg = if st.bgColor.a > 0'u8: theme.bgSurface else: Color()
      let brd = if st.borderWidth > 0.0'f32: theme.border else: Color()
      w = container(id = n.id, bg = bg, border = brd, borderWidth = st.borderWidth,
                    radius = st.radius, padding = st.padding, theme = theme, child = inner)
      if wh.flexGrow > 0.0'f32:
        w = expanded(flex = max(1'i32, int32(round(wh.flexGrow))), child = w, id = n.id & ":exp")
      return w
  wrapLayoutMods(n, w, theme)

proc hydrateWidgetTree*(screen: ScreenIR;
                        actions: WidgetActionMap = initTable[string, proc () {.closure.}]();
                        theme = defaultDarkTheme()): Widget =
  ## Hydrates a baked ScreenIR (`.ssir.json`) directly into a live Widget tree
  ## using extracted `widgetHint` metadata and `actions` bindings.
  if screen.nodes.len == 0:
    return column(id = (if screen.screenId.len > 0: screen.screenId else: "screen") & ":empty")
  var byParent = initTable[string, seq[int]]()
  var roots: seq[int] = @[]
  for i in 0 .. screen.nodes.high:
    let pid = screen.nodes[i].parentId
    if pid.len == 0:
      roots.add(i)
    else:
      if pid notin byParent: byParent[pid] = @[]
      byParent[pid].add(i)
  if roots.len == 1:
    return hydrateNode(roots[0], screen, byParent, actions, theme)
  var ch: seq[Widget] = @[]
  for ri in roots:
    ch.add(hydrateNode(ri, screen, byParent, actions, theme))
  column(id = (if screen.screenId.len > 0: screen.screenId else: "screen") & ":root",
         gap = 8.0'f32, children = ch)
