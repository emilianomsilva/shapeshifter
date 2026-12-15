## Media/text constructors: selectable text, decorated text field, image.
## Layer 2.5 (widgets): imports contracts/*, ./[theme, widget_types, catalog] ONLY.

import contracts/[events, geometry, style]
import ./[catalog, theme, widget_types]

func visW(w: Widget): bool {.inline.} =
  w.visible or w.id.len > 0 or w.children.len > 0

proc selectableText*(id: string; text = ""; i18nKey = "";
                     fixedW = -1.0'f32; fixedH = -1.0'f32;
                     theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "selectableText")
  let sty = baseVisualStyle(theme, Color(), Color(), theme.textMain, 500'i32, 0.0'f32, 0.0'f32, 0.0'f32, EdgeInsets(), taLeft)
  Widget(id: id, kind: wkSelectableText, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, cursor: ckText,
         text: text, i18nKey: i18nKey, overflowPolicy: opEllipsis,
         minFontSize: 10.0'f32, visible: true)

proc textField*(id: string; label = ""; placeholder = ""; helper = ""; errorText = "";
                leading: Widget = Widget(visible: false);
                trailing: Widget = Widget(visible: false);
                fixedW = -1.0'f32; fixedH = 34.0'f32; disabled = false;
                onEvent: proc (ev: UiEvent) {.closure.} = nil;
                theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "textField")
  var colCh: seq[Widget] = @[]
  if label.len > 0:
    colCh.add(text(id = id & ":label", text = label, theme = theme))
  var rowCh: seq[Widget] = @[]
  if visW(leading): rowCh.add(leading)
  var inputW = textInput(id = id & ":input", text = "", placeholder = placeholder,
                         fixedH = fixedH, disabled = disabled,
                         onEvent = onEvent, theme = theme)
  if errorText.len > 0:
    ## AUDIT §5.2: error state paints the input border + message in danger.
    inputW.styleNormal.borderColor = theme.danger
    inputW.styleHover.borderColor = theme.danger
    inputW.styleActive.borderColor = theme.danger
    inputW.styleFocus.borderColor = theme.danger
  rowCh.add(expanded(child = inputW))
  if visW(trailing): rowCh.add(trailing)
  colCh.add(row(id = id & ":row", gap = 8.0'f32, children = rowCh))
  let foot = if errorText.len > 0: errorText else: helper
  if foot.len > 0:
    var footW = text(id = id & ":helper", text = foot, theme = theme)
    if errorText.len > 0:
      footW.styleNormal.textColor = theme.danger
    else:
      footW.styleNormal.textColor = theme.textMuted
    colCh.add(footW)
  Widget(id: id, kind: wkTextField, fixedW: fixedW, fixedH: -1.0'f32,
         disabled: disabled, onEvent: onEvent, visible: true,
         children: @[column(id = id & ":col", gap = 4.0'f32, children = colCh)])

proc imageWidget*(id: string; imgId: string; w = -1.0'f32; h = -1.0'f32;
                  fit = bfContain; semanticLabel = "";
                  theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "imageWidget")
  let sty = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusSm)
  Widget(id: id, kind: wkImage, fixedW: w, fixedH: h,
         styleNormal: sty, hasExplicitStyle: true, cursor: ckDefault,
         imgId: imgId, fit: fit, semLabel: semanticLabel,
         accentColor: theme.accent, visible: true)

proc imageBox*(id: string; imageId: string; fit = bfContain;
               fixedW = -1.0'f32; fixedH = -1.0'f32;
               semanticLabel = ""; theme = defaultDarkTheme()): Widget =
  ## Alias for `imageWidget` with the catalog's parameter names.
  imageWidget(id = id, imgId = imageId, w = fixedW, h = fixedH, fit = fit,
              semanticLabel = semanticLabel, theme = theme)
