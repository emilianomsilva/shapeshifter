## Scrollable viewport widget constructors (ListView/GridView/PageView/Scroll).
## Layer 2.5 (widgets): imports contracts/*, ./[constraints, theme, widget_types] ONLY.

import ./[catalog, theme, widget_types]

proc listView*(id: string; itemCount: int32; rowHeight = 28.0'f32;
               axis = axVertical; physics = spClamping;
               fixedW = -1.0'f32; fixedH = -1.0'f32;
               theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "listView")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                           400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkListView, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true,
         listItemCount: max(0'i32, itemCount), listRowHeight: max(16.0'f32, rowHeight),
         scrollPhys: physics, axis: axis, accentColor: theme.accent, visible: true)

proc gridView*(id: string; itemCount: int32; crossCount: int32;
               childAspect = 1.0'f32; spacing = 8.0'f32;
               axis = axVertical; physics = spClamping;
               fixedW = -1.0'f32; fixedH = -1.0'f32;
               theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "gridView")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                           400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  let gapV = max(0.0'f32, spacing)
  Widget(id: id, kind: wkGridView, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, gap: gapV,
         listItemCount: max(0'i32, itemCount), scrollPhys: physics, axis: axis,
         crossCount: max(1'i32, crossCount),
         crossSpacing: gapV, childAspect: max(0.05'f32, childAspect),
         accentColor: theme.accent, visible: true)

proc pageView*(id: string; pageIndex: int32; pages: seq[Widget];
               axis = axHorizontal;
               fixedW = -1.0'f32; fixedH = -1.0'f32;
               theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "pageView")
  var ch: seq[Widget] = @[]
  if pageIndex >= 0'i32 and int(pageIndex) < pages.len:
    ch = @[pages[int(pageIndex)]]
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                           400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkPageView, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, pages: pages, pageIndex: pageIndex,
         listItemCount: int32(pages.len), scrollPhys: spClamping, axis: axis,
         accentColor: theme.accent, visible: true, children: ch)

proc singleChildScroll*(id: string; child: Widget; axis = axVertical;
                        physics = spClamping;
                        fixedW = -1.0'f32; fixedH = -1.0'f32;
                        theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "singleChildScroll")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                           400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkSingleChildScroll, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true,
         scrollPhys: physics, axis: axis,
         accentColor: theme.accent, visible: true, children: @[child])
