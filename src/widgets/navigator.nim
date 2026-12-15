## Route-stack host and overlay surface constructors (Wave C, Phase 6).
## Layer 2.5 (widgets): imports ./[catalog, theme, widget_types] ONLY.
## Navigator page route id == page widget id; the reconciler keeps only
## the top-of-stack page in the emitted node stream.

import std/tables
import ./[catalog, theme, widget_types]

proc initRouteStack*(initial: string): seq[string] =
  if initial.len > 0: @[initial] else: @[]

proc pushRoute*(stack: var seq[string]; routeId: string) =
  if routeId.len > 0:
    stack.add(routeId)

proc popRoute*(stack: var seq[string]): string =
  if stack.len == 0:
    return ""
  result = stack[^1]
  stack.setLen(stack.len - 1)

proc routeTop*(stack: seq[string]): string =
  if stack.len == 0: "" else: stack[^1]

proc popRoute*(retained: var RetainedStateStore; id: string;
               resultPayload = ""): string =
  ## Pops the top route of a retained navigator and records the popped route
  ## result payload in `routeResult` (separate from AnimatedSwitcher state,
  ## WF-08). Returns the popped route id ("" when absent/empty).
  if id.len == 0 or id notin retained:
    return ""
  var st = retained[id]
  result = popRoute(st.routeStack)
  st.routeResult = resultPayload
  retained[id] = st

proc replaceRoute*(stack: var seq[string]; routeId: string) =
  if stack.len == 0:
    stack.add(routeId)
  else:
    stack[^1] = routeId

proc navigator*(id: string; initialRoute: string; pages: seq[Widget]): Widget =
  ## Route-stack host. Page route id == page widget id; only the
  ## top-of-stack page is emitted by the reconciler.
  requireWidgetId(id, "navigator")
  Widget(id: id, kind: wkNavigator, fixedW: -1.0'f32, fixedH: -1.0'f32,
         initialRoute: initialRoute, visible: true, children: pages)

proc dialog*(id: string; child: Widget; title = "";
             theme = defaultDarkTheme(); open = true; triggerId = ""): Widget =
  requireWidgetId(id, "dialog")
  let sty = withElevation(baseVisualStyle(theme, theme.bgElevated, theme.border,
                          theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusXl), 3'i32)
  ## AUDIT §5.2: title sits ABOVE the body in a column (was painted behind
  ## the child at the same origin); the reconciler wires okModal overlay.
  var body = child
  if title.len > 0:
    var titleW = text(id = id & ":title", text = title, theme = theme)
    titleW.styleNormal.fontSize = theme.fontSizeTitle
    titleW.styleNormal.lineHeight = theme.fontSizeTitle * 1.25'f32
    titleW.styleNormal.fontWeight = 600'i32
    body = column(id = id & ":col", gap = 8.0'f32, children = @[titleW, child])
  Widget(id: id, kind: wkDialog, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true,
         text: title, visible: true, overlayOpen: open, hasOverlayOpen: true,
         triggerId: triggerId, children: @[body])

proc bottomSheet*(id: string; child: Widget; theme = defaultDarkTheme();
                  open = true; triggerId = ""): Widget =
  requireWidgetId(id, "bottomSheet")
  let sty = withElevation(baseVisualStyle(theme, theme.bgElevated, theme.border,
                          theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusLg), 2'i32)
  Widget(id: id, kind: wkBottomSheet, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true,
         visible: true, overlayOpen: open, hasOverlayOpen: true,
         triggerId: triggerId, children: @[child])

proc popupMenu*(id: string; items: seq[string]; theme = defaultDarkTheme();
                open = true; triggerId = ""): Widget =
  requireWidgetId(id, "popupMenu")
  var btns: seq[Widget] = @[]
  for i, item in items:
    ## AUDIT §5.2: compact menu rows (tight padding, small radius) instead
    ## of bulky pill buttons.
    var itemBtn = button(id = id & ":item:" & $i, text = item, variant = bvGhost, theme = theme)
    let itemPad = padAll(6.0'f32)
    itemBtn.styleNormal.padding = itemPad
    itemBtn.styleHover.padding = itemPad
    itemBtn.styleActive.padding = itemPad
    itemBtn.styleFocus.padding = itemPad
    itemBtn.styleNormal.radius = theme.radiusSm
    itemBtn.styleHover.radius = theme.radiusSm
    itemBtn.styleActive.radius = theme.radiusSm
    itemBtn.styleFocus.radius = theme.radiusSm
    btns.add(itemBtn)
  var menuCol = column(id = id & ":menu", gap = 2.0'f32, children = btns)
  menuCol.styleNormal = withElevation(baseVisualStyle(theme, theme.bgElevated, theme.border,
                                theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusLg), 2'i32)
  menuCol.hasExplicitStyle = true
  Widget(id: id, kind: wkPopupMenu, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, overlayOpen: open, hasOverlayOpen: true,
         triggerId: triggerId, children: @[menuCol])

proc toolTip*(id: string; child: Widget; text: string;
              triggerId = ""; open = false): Widget =
  requireWidgetId(id, "toolTip")
  Widget(id: id, kind: wkTooltip, fixedW: -1.0'f32, fixedH: -1.0'f32,
         text: text, visible: true, overlayOpen: open, hasOverlayOpen: true,
         triggerId: triggerId, children: @[child])
