## Chrome constructors: app/navigation bars, tabs, switch, chip, progress.
## Layer 2.5 (widgets): imports contracts/*, ./[theme, widget_types, catalog] ONLY.

import contracts/[events, geometry, style]
import ./[catalog, theme, widget_types]

func visW(w: Widget): bool {.inline.} =
  w.visible or w.id.len > 0 or w.children.len > 0

func selVariant(sel: bool): ButtonVariant {.inline.} =
  if sel: bvPrimary else: bvDefault

func navVariant(sel: bool): ButtonVariant {.inline.} =
  if sel: bvPrimary else: bvNav

proc appBar*(id: string; title = ""; leading: Widget = Widget(visible: false);
             actions: seq[Widget] = @[]; bottom: Widget = Widget(visible: false);
             theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "appBar")
  var rowCh: seq[Widget] = @[]
  if visW(leading): rowCh.add(leading)
  ## AUDIT §5.2: title uses the fontSizeTitle ramp (was body size).
  var titleW = text(id = id & ":title", text = title, theme = theme)
  titleW.styleNormal.fontSize = theme.fontSizeTitle
  titleW.styleNormal.lineHeight = theme.fontSizeTitle * 1.25'f32
  titleW.styleNormal.fontWeight = 600'i32
  rowCh.add(titleW)
  rowCh.add(expanded(child = sizedBox()))
  for a in actions:
    if visW(a): rowCh.add(a)
  let barRow = row(id = id & ":bar", gap = 8.0'f32, padding = padXY(12.0'f32, 8.0'f32),
                   children = rowCh)
  var ch: seq[Widget] = @[barRow]
  if visW(bottom):
    ch = @[column(id = id & ":col", gap = 0.0'f32, children = @[barRow, bottom])]
  var sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            600'i32, 0.0'f32, 1.0'f32, 0.0'f32)
  ## AUDIT §5.2: bottom hairline only (was a 4-sided border box).
  sty.hasEdgeBorders = true
  sty.edgeWidths = EdgeInsets(top: 0.0'f32, right: 0.0'f32, bottom: 1.0'f32, left: 0.0'f32)
  sty.edgeColors = EdgeColors(top: theme.border, right: theme.border,
                              bottom: theme.border, left: theme.border)
  sty.borderWidth = 0.0'f32
  Widget(id: id, kind: wkAppBar, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, text: title, visible: true, children: ch)

proc navigationBar*(id: string; labels: seq[string]; selectedIndex = 0'i32;
                    theme = defaultDarkTheme();
                    onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "navigationBar")
  var btns: seq[Widget] = @[]
  for i, lab in labels:
    var tb = button(id & ":tab:" & $i, lab, "", selVariant(int32(i) == selectedIndex),
                    onEvent = onEvent, theme = theme)
    tb.semRole = "tab"
    btns.add(tb)
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, 0.0'f32)
  Widget(id: id, kind: wkNavigationBar, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, onEvent: onEvent,
         hasTabSel: true, tabSel: selectedIndex, visible: true,
         children: @[row(id = id & ":row", gap = 4.0'f32, padding = padAll(6.0'f32), children = btns)])

proc navigationRail*(id: string; labels: seq[string]; selectedIndex = 0'i32;
                     fixedW = -1.0'f32; theme = defaultDarkTheme();
                     onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "navigationRail")
  var btns: seq[Widget] = @[]
  for i, lab in labels:
    var tb = button(id & ":tab:" & $i, lab, "", navVariant(int32(i) == selectedIndex),
                    onEvent = onEvent, theme = theme)
    tb.semRole = "tab"
    btns.add(tb)
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, 0.0'f32)
  Widget(id: id, kind: wkNavigationRail, fixedW: fixedW, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, onEvent: onEvent,
         hasTabSel: true, tabSel: selectedIndex, visible: true,
         children: @[column(id = id & ":col", gap = 6.0'f32, padding = padAll(8.0'f32), children = btns)])

proc tabBar*(id: string; labels: seq[string]; selectedIndex = 0'i32;
             onEvent: proc (ev: UiEvent) {.closure.} = nil;
             theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "tabBar")
  var btns: seq[Widget] = @[]
  for i, lab in labels:
    var tb = button(id & ":tab:" & $i, lab, "", selVariant(int32(i) == selectedIndex),
                    onEvent = onEvent, theme = theme)
    tb.semRole = "tab"
    btns.add(tb)
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, 0.0'f32)
  Widget(id: id, kind: wkTabBar, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, onEvent: onEvent,
         hasTabSel: true, tabSel: selectedIndex, visible: true,
         children: @[row(id = id & ":row", gap = 4.0'f32, padding = padAll(6.0'f32), children = btns)])

proc tabView*(id: string; selectedIndex: int32; pages: seq[Widget];
              onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "tabView")
  var ch: seq[Widget] = @[]
  if selectedIndex >= 0'i32 and int(selectedIndex) < pages.len:
    ch = @[pages[int(selectedIndex)]]
  Widget(id: id, kind: wkTabView, fixedW: -1.0'f32, fixedH: -1.0'f32,
         hasTabSel: true, tabSel: selectedIndex, pages: pages, onEvent: onEvent,
         visible: true, children: ch)

proc switchCtl*(id: string; on: bool; label = ""; disabled = false;
                onEvent: proc (ev: UiEvent) {.closure.} = nil;
                theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "switchCtl")
  let pad = EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 4.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  Widget(id: id, kind: wkSwitch, fixedW: -1.0'f32, fixedH: 28.0'f32,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sh,
         hasExplicitStyle: true, cursor: ckPointer, text: label,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         checked: on, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc chip*(id: string; label: string; selected = false;
           onEvent: proc (ev: UiEvent) {.closure.} = nil;
           theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "chip")
  ## AUDIT §5.2: distinct hover/active/focus state layers (was one style
  ## for every state); selected fg is the AA onAccent token.
  let bg = if selected: theme.accent else: theme.bgElevated
  let fg = if selected: theme.onAccent else: theme.textMain
  let pad = EdgeInsets(top: 4.0'f32, right: 10.0'f32, bottom: 4.0'f32, left: 10.0'f32)
  let sn = baseVisualStyle(theme, bg, theme.border, fg, 500'i32, 0.0'f32, 1.0'f32, theme.radiusLg, pad)
  let hovBg = if selected: theme.accentHover else: stateLayer(theme.bgElevated, theme.textMain, 0.08'f32)
  let actBg = if selected: theme.accentActive else: stateLayer(theme.bgElevated, theme.textMain, 0.16'f32)
  let sh = baseVisualStyle(theme, hovBg, theme.accent, fg, 500'i32, 0.0'f32, 1.0'f32, theme.radiusLg, pad)
  let sa = baseVisualStyle(theme, actBg, theme.accentActive, fg, 500'i32, 0.0'f32, 1.0'f32, theme.radiusLg, pad)
  var sf = sh
  sf.borderWidth = 2.0'f32
  sf.outlineColor = theme.focusRing
  sf.outlineWidth = 2.0'f32
  sf.outlineOffset = 2.0'f32
  Widget(id: id, kind: wkChip, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sn, styleHover: sh, styleActive: sa, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckPointer, text: label,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32,
         checked: selected, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc progressLinear*(id: string; value: float32; indeterminate = false;
                     fixedW = -1.0'f32; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "progressLinear")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusSm)
  Widget(id: id, kind: wkProgress, fixedW: fixedW, fixedH: 16.0'f32,
         styleNormal: sn, hasExplicitStyle: true, cursor: ckDefault,
         progValue: clamp(value, 0.0'f32, 1.0'f32), progIndeterminate: indeterminate,
         accentColor: theme.accent, visible: true)

proc progressCircular*(id: string; value: float32; indeterminate = false;
                       size = 40.0'f32; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "progressCircular")
  let d = max(8.0'f32, size)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, d * 0.5'f32)
  Widget(id: id, kind: wkProgress, fixedW: d, fixedH: d,
         styleNormal: sn, hasExplicitStyle: true, cursor: ckDefault,
         progValue: clamp(value, 0.0'f32, 1.0'f32), progIndeterminate: indeterminate,
         circular: true, accentColor: theme.accent, visible: true)

proc badge*(id: string; label: string; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "badge")
  # Radius stays literal 10.0 (pill-ish for a 20px badge; radiusMd would over-round).
  let sn = baseVisualStyle(theme, theme.danger, Color(), theme.onDanger,
                           600'i32, 11.0'f32, 0.0'f32, 10.0'f32)
  Widget(id: id, kind: wkBadge, fixedW: -1.0'f32, fixedH: 20.0'f32,
         styleNormal: sn, hasExplicitStyle: true, text: label,
         overflowPolicy: opClip, minFontSize: 10.0'f32, visible: true)

proc badgeOn*(id: string; child: Widget; label: string;
              theme = defaultDarkTheme()): Widget =
  ## AUDIT §5.2: badge anchored to a child's top-right corner via wkStack +
  ## wkPositioned (the standalone badge() pill could not overlay anything).
  requireWidgetId(id, "badgeOn")
  let posBadge = Widget(id: id & ":pos", kind: wkPositioned, posR: 0.0'f32, posT: 0.0'f32,
                        visible: true, children: @[badge(id & ":badge", label, theme)])
  stack(id = id, children = @[child, posBadge])

proc avatar*(id: string; imgId = ""; initials = ""; radius = 20.0'f32;
             theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "avatar")
  let d = max(4.0'f32, radius * 2.0'f32)
  let sn = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                           600'i32, 0.0'f32, 1.0'f32, radius, EdgeInsets(), taCenter)
  Widget(id: id, kind: wkAvatar, fixedW: d, fixedH: d,
         styleNormal: sn, hasExplicitStyle: true, text: initials, imgId: imgId,
         accentColor: theme.accent, visible: true)

proc searchBar*(id: string; hint = "";
                onEvent: proc (ev: UiEvent) {.closure.} = nil;
                theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "searchBar")
  let pad = EdgeInsets(top: 8.0'f32, right: 12.0'f32, bottom: 8.0'f32, left: 12.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sh = baseVisualStyle(theme, theme.bgSurface, theme.textMuted, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 2.0'f32, theme.radiusMd, pad)
  Widget(id: id, kind: wkSearchBar, fixedW: -1.0'f32, fixedH: 40.0'f32,
         styleNormal: sn, styleHover: sh, styleActive: sf, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckText, text: "", placeholder: hint,
         placeholderColor: theme.textMuted, overflowPolicy: opClip,
         minFontSize: theme.fontSizeBase, onEvent: onEvent, visible: true)

proc segmented*(id: string; options: seq[string]; selectedIndex = 0'i32;
                onEvent: proc (ev: UiEvent) {.closure.} = nil;
                theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "segmented")
  ## AUDIT §5.2: GTK `.linked` segmentation — outer corners rounded, inner
  ## corners square, and no doubled interior borders (left edge dropped on
  ## every segment after the first).
  var btns: seq[Widget] = @[]
  for i, opt in options:
    var seg = button(id & ":opt:" & $i, opt, "", selVariant(int32(i) == selectedIndex),
                     onEvent = onEvent, theme = theme)
    seg.semRole = "tab"
    let r = theme.radiusMd
    let tl = if i == 0: r else: 0.0'f32
    let tr = if i == options.len - 1: r else: 0.0'f32
    let segRadii = CornerRadii(topLeft: tl, topRight: tr, bottomRight: tr, bottomLeft: tl)
    proc joinify(st: var VisualStyle; dropLeft: bool) =
      st.hasRadii = true
      st.radii = segRadii
      st.radius = r
      if dropLeft:
        let bc = st.borderColor
        st.hasEdgeBorders = true
        st.edgeWidths = EdgeInsets(top: st.borderWidth, right: st.borderWidth,
                                   bottom: st.borderWidth, left: 0.0'f32)
        st.edgeColors = EdgeColors(top: bc, right: bc, bottom: bc, left: bc)
    joinify(seg.styleNormal, i > 0)
    joinify(seg.styleHover, i > 0)
    joinify(seg.styleActive, i > 0)
    joinify(seg.styleFocus, i > 0)
    btns.add(seg)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkSegmented, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sn, hasExplicitStyle: true, onEvent: onEvent,
         hasTabSel: true, tabSel: selectedIndex, visible: true, children: btns)

proc rangeSlider*(id: string; minValue: float32; maxValue: float32; lo: float32; hi: float32;
                  step = 0.0'f32; disabled = false;
                  onEvent: proc (ev: UiEvent) {.closure.} = nil;
                  theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "rangeSlider")
  let effMax = max(minValue + 0.0001'f32, maxValue)
  var loV = clamp(lo, minValue, effMax)
  var hiV = clamp(hi, minValue, effMax)
  if loV > hiV:
    let tmp = loV; loV = hiV; hiV = tmp
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  var sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 2.0'f32, theme.radiusMd)
  sf.outlineColor = theme.focusRing
  sf.outlineWidth = 2.0'f32
  sf.outlineOffset = 2.0'f32
  Widget(id: id, kind: wkRangeSlider, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckPointer,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase, disabled: disabled,
         sliderMin: minValue, sliderMax: effMax, sliderStep: max(0.0'f32, step),
         sliderValue: hiV, rangeLo: loV, rangeHi: hiV,
         accentColor: theme.accent, onEvent: onEvent, visible: true)
