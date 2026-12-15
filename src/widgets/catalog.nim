## Declarative Ergonomic Widget Constructors (Flutter-style API over Pure Contracts).
## Layer 2.5 (widgets): imports contracts/*, ./[constraints, theme, widget_types] ONLY.

import std/tables
import contracts/[events, geometry, nodes, scene_types, style, typography_types, widget_types]
import core/document_view
import ./[constraints, theme, widget_types]

func padAll*(v: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: v, right: v, bottom: v, left: v)

func padXY*(hx, vy: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: vy, right: hx, bottom: vy, left: hx)

func padTRBL*(t, r, b, l: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: t, right: r, bottom: b, left: l)

proc requireWidgetId*(id: string; ctor: string) {.inline.} =
  ## Phase 17: interactive widgets MUST have a stable explicit id (retained
  ## state is keyed by id; empty ids fall back to fragile positional paths).
  doAssert id.len > 0, ctor & " requires a non-empty id (retained state is keyed by id)"

proc row*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
          mainAlign = maaStart; crossAlign = caaCenter;
          fixedW = -1.0'f32; fixedH = -1.0'f32;
          children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkRow, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc column*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
             mainAlign = maaStart; crossAlign = caaStretch;
             fixedW = -1.0'f32; fixedH = -1.0'f32;
             children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkColumn, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc wrap*(id = ""; gap = 0.0'f32; padding = EdgeInsets();
           mainAlign = maaStart; crossAlign = caaStart;
           fixedW = -1.0'f32; fixedH = -1.0'f32;
           children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkWrap, gap: gap, padding: padding, mainAlign: mainAlign, crossAlign: crossAlign,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc stack*(id = ""; padding = EdgeInsets(); alignX = 0.0'f32; alignY = 0.0'f32;
            fixedW = -1.0'f32; fixedH = -1.0'f32;
            children: seq[Widget] = @[]; visible = true): Widget =
  Widget(id: id, kind: wkStack, padding: padding, alignX: alignX, alignY: alignY,
         fixedW: fixedW, fixedH: fixedH, visible: visible, children: children)

proc expanded*(flex = 1'i32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkExpanded, flex: max(1'i32, flex), fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc flexible*(flex = 1'i32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFlexible, flex: max(1'i32, flex), fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc padding*(pad: EdgeInsets; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkPadding, padding: pad, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc paddingBox*(pad: EdgeInsets; child: Widget; id = ""): Widget =
  ## Alias for `padding(pad, child, id)` (matches documented widget catalog name).
  padding(pad, child, id)

proc positioned*(posL = -1.0'f32; posT = -1.0'f32; posR = -1.0'f32; posB = -1.0'f32;
                child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkPositioned, posL: posL, posT: posT, posR: posR, posB: posB,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc constrainedBox*(minW = 0.0'f32; maxW = -1.0'f32; minH = 0.0'f32;
                     maxH = -1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkConstrainedBox,
         minW: (if minW > 0.0'f32: minW else: 0.0'f32),
         maxW: (if maxW > 0.0'f32: maxW else: 0.0'f32),
         minH: (if minH > 0.0'f32: minH else: 0.0'f32),
         maxH: (if maxH > 0.0'f32: maxH else: 0.0'f32),
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc aspectRatio*(ratio = 1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkAspectRatio, aspect: ratio,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc fittedBox*(fit = bfContain; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFittedBox, fit: fit,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc fractionallySized*(wFactor = -1.0'f32; hFactor = -1.0'f32;
                        child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkFractionallySized, fracW: wFactor, fracH: hFactor,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc overflowBox*(maxW = -1.0'f32; maxH = -1.0'f32; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkOverflowBox,
         maxW: (if maxW > 0.0'f32: maxW else: 0.0'f32),
         maxH: (if maxH > 0.0'f32: maxH else: 0.0'f32),
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc intrinsicWidthBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkIntrinsicWidth, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc intrinsicHeightBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkIntrinsicHeight, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc offstage*(offstage = true; child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkOffstage, offstage: offstage,
         fixedW: -1.0'f32, fixedH: -1.0'f32, visible: true, children: @[child])

proc baselineBox*(child: Widget; id = ""): Widget =
  Widget(id: id, kind: wkBaseline, fixedW: -1.0'f32, fixedH: -1.0'f32,
         visible: true, children: @[child])

proc align*(alignX = 0.5'f32; alignY = 0.5'f32; child: Widget; id = "";
            fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  Widget(id: id, kind: wkAlign, alignX: alignX, alignY: alignY, fixedW: fixedW, fixedH: fixedH,
         visible: true, children: @[child])

proc center*(child: Widget; id = ""): Widget =
  align(0.5'f32, 0.5'f32, child, id = id)

proc sizedBox*(w = -1.0'f32; h = -1.0'f32; child: Widget = Widget(visible: false); id = ""): Widget =
  let ch = if child.visible or child.id.len > 0 or child.children.len > 0: @[child] else: @[]
  Widget(id: id, kind: wkSizedBox, fixedW: w, fixedH: h, visible: true, children: ch)

proc spacer*(id = ""): Widget =
  ## Expanding empty space: `expanded(child = sizedBox())` sugar (Phase 17).
  expanded(flex = 1'i32, child = sizedBox(), id = id)

proc container*(id = ""; bg = Color(); border = Color(); borderWidth = 0.0'f32; radius = 0.0'f32;
                padding = EdgeInsets(); fixedW = -1.0'f32; fixedH = -1.0'f32;
                clipChildren = false; theme = defaultDarkTheme();
                child: Widget = Widget(visible: false)): Widget =
  let sty = baseVisualStyle(theme, bg, border, theme.textMain, 500'i32, 0.0'f32, borderWidth, radius, EdgeInsets())
  let ch = if child.visible or child.id.len > 0 or child.children.len > 0: @[child] else: @[]
  Widget(id: id, kind: wkContainer, padding: padding, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, clipChildren: clipChildren, visible: true, children: ch)

proc divider*(id = ""; thickness = 1.0'f32; color = Color(); theme = defaultDarkTheme()): Widget =
  let c = if color.a > 0'u8: color else: theme.border
  let sty = baseVisualStyle(theme, c, Color(), theme.textMain, 400'i32, 12.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkDivider, fixedW: -1.0'f32, fixedH: max(1.0'f32, thickness),
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc text*(id = ""; text = ""; i18nKey = ""; i18nArgs = initTable[string, string]();
           fontSize = 0.0'f32; fontWeight = 500'i32; color = Color();
           overflow = opEllipsis; minFontSize = 10.0'f32;
           align = taLeft; fixedW = -1.0'f32; fixedH = -1.0'f32; wrapText = false;
           theme = defaultDarkTheme()): Widget =
  let fg = if color.a > 0'u8: color else: theme.textMain
  let sty = baseVisualStyle(theme, Color(), Color(), fg, fontWeight, fontSize, 0.0'f32, 0.0'f32, EdgeInsets(), align)
  Widget(id: id, kind: wkText, fixedW: fixedW, fixedH: fixedH, styleNormal: sty, hasExplicitStyle: true,
         text: text, i18nKey: i18nKey, i18nArgs: i18nArgs, overflowPolicy: overflow,
         minFontSize: minFontSize, wrapText: wrapText, visible: true)

proc button*(id: string; text = ""; i18nKey = ""; variant = bvDefault;
             disabled = false; fixedW = -1.0'f32; fixedH = -1.0'f32;
             onPress: proc () {.closure.} = nil;
             onEvent: proc (ev: UiEvent) {.closure.} = nil;
             theme = defaultDarkTheme(); icon: seq[VectorPathOp] = @[]): Widget =
  requireWidgetId(id, "button")
  let (sn, sh, sa) = buttonThemeStyles(theme, variant)
  var sf = sh
  sf.borderWidth = 2.0'f32
  sf.borderColor = theme.accent
  Widget(id: id, kind: wkButton, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sa, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckPointer, text: text, i18nKey: i18nKey,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         variant: variant, iconPaths: icon, onPress: onPress, onEvent: onEvent, visible: true)

proc textInput*(id: string; text = ""; placeholder = ""; placeholderI18nKey = "";
                fixedW = -1.0'f32; fixedH = 40.0'f32; disabled = false;
                onEvent: proc (ev: UiEvent) {.closure.} = nil;
                theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "textInput")
  let pad = EdgeInsets(top: 8.0'f32, right: 12.0'f32, bottom: 8.0'f32, left: 12.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sh = baseVisualStyle(theme, theme.bgSurface, theme.textMuted, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 2.0'f32, theme.radiusMd, pad)
  Widget(id: id, kind: wkTextInput, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sf, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckText, text: text, placeholder: placeholder,
         placeholderI18nKey: placeholderI18nKey, placeholderColor: theme.textMuted,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase, disabled: disabled,
         onEvent: onEvent, visible: true)

proc checkbox*(id: string; checked = false; label = ""; i18nKey = "";
               disabled = false; fixedW = -1.0'f32; fixedH = 32.0'f32;
               onEvent: proc (ev: UiEvent) {.closure.} = nil;
               theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "checkbox")
  let pad = EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 4.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  Widget(id: id, kind: wkCheckbox, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sh,
         hasExplicitStyle: true, cursor: ckPointer, text: label, i18nKey: i18nKey,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         checked: checked, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc virtualList*(id: string; itemCount: int32; rowHeight = 28.0'f32;
                  fixedW = -1.0'f32; fixedH = -1.0'f32;
                  theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "virtualList")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkVirtualList, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, listItemCount: max(0'i32, itemCount),
         listRowHeight: max(16.0'f32, rowHeight), accentColor: theme.accent, visible: true)

proc bakedView*(id, bakedScreenId: string; fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  requireWidgetId(id, "bakedView")
  Widget(id: id, kind: wkBakedView, bakedScreenId: bakedScreenId,
         fixedW: fixedW, fixedH: fixedH, visible: true)

proc customViewport*(id: string; fixedW = -1.0'f32; fixedH = -1.0'f32;
                     bg = Color(); border = Color(); radius = 6.0'f32;
                     theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "customViewport")
  let sty = baseVisualStyle(theme, bg, border, theme.textMain, 500'i32, 0.0'f32,
                            if border.a > 0'u8: 1.0'f32 else: 0.0'f32, radius)
  Widget(id: id, kind: wkCustomViewport, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc scene2dView*(id: string; scene: Scene2D; fixedW = -1.0'f32; fixedH = -1.0'f32;
                  border = Color(); radius = 6.0'f32; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "scene2dView")
  let bCol = if border.a > 0'u8: border else: theme.border
  let sty = baseVisualStyle(theme, scene.clearColor, bCol, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, radius)
  Widget(id: id, kind: wkScene2D, scene2d: scene, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc scene3dView*(id: string; scene: Scene3D; fixedW = -1.0'f32; fixedH = -1.0'f32;
                  border = Color(); radius = 6.0'f32; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "scene3dView")
  let bCol = if border.a > 0'u8: border else: theme.border
  let sty = baseVisualStyle(theme, scene.clearColor, bCol, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, radius)
  Widget(id: id, kind: wkScene3D, scene3d: scene, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc table*(id: string; columns: seq[TableColSpec]; rows: seq[seq[string]] = @[];
            headerHeight = 30.0'f32; rowHeight = 24.0'f32; cellPaddingX = 8.0'f32;
            fixedW = -1.0'f32; fixedH = -1.0'f32;
            theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "table")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  let spec = TableSpec(
    columns: columns, initialRows: rows,
    headerHeight: max(20.0'f32, headerHeight), rowHeight: max(16.0'f32, rowHeight),
    cellPaddingX: cellPaddingX,
    headerBgColor: theme.bgElevated, headerTextColor: theme.textMain,
    rowEvenBgColor: theme.bgSurface, rowOddBgColor: theme.bgApp,
    rowHoverColor: theme.bgElevated, rowSelectedColor: theme.selectionColor,
    gridLineColor: theme.border,
    scrollbarThumbColor: theme.accent, scrollbarTrackColor: theme.bgApp,
    scrollbarWidth: 8.0'f32, scrollbarRadius: 4.0'f32)
  Widget(id: id, kind: wkTable, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, tableSpec: spec, visible: true)

proc textArea*(id: string; text = ""; placeholder = ""; placeholderI18nKey = "";
               showLineNumbers = true; wordWrap = true;
               fixedW = -1.0'f32; fixedH = -1.0'f32; disabled = false;
               monospace = false;
               onEvent: proc (ev: UiEvent) {.closure.} = nil;
               theme = defaultDarkTheme(); currentLineHighlight = false): Widget =
  requireWidgetId(id, "textArea")
  let pad = EdgeInsets(top: 8.0'f32, right: 12.0'f32, bottom: 8.0'f32, left: 12.0'f32)
  ## `monospace` goes on all four styles (normal/hover/active/focus; active
  ## and focus share `sf` below) so hover/focus never flips the face.
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad, taLeft, monospace)
  let sh = baseVisualStyle(theme, theme.bgSurface, theme.textMuted, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad, taLeft, monospace)
  let sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 1.5'f32, theme.radiusMd, pad, taLeft, monospace)
  let spec = TextAreaSpec(showLineNumbers: showLineNumbers, wordWrap: wordWrap,
                          gutterWidth: if showLineNumbers: 36.0'f32 else: 0.0'f32,
                          lineNumberBgColor: theme.bgElevated, lineNumberColor: theme.textMuted,
                          currentLineHighlight: currentLineHighlight)
  Widget(id: id, kind: wkTextArea, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sf, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckText, text: text,
         placeholder: placeholder, placeholderI18nKey: placeholderI18nKey,
         placeholderColor: theme.textMuted, overflowPolicy: opClip,
         minFontSize: theme.fontSizeBase, disabled: disabled,
         textAreaSpec: spec, onEvent: onEvent, visible: true)

proc richText*(id = ""; spans: seq[RichSpan] = @[];
               fixedW = -1.0'f32; fixedH = -1.0'f32;
               theme = defaultDarkTheme()): Widget =
  let sty = baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkRichText, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, spans: spans, visible: true)

proc documentView*(id: string; blocks: seq[DocBlock]; styles = DocStyles();
                   blocksVersion = 1'i32; styleKey = 0'i32;
                   fixedW = -1.0'f32; fixedH = -1.0'f32; disabled = false;
                   onEvent: proc (ev: UiEvent) {.closure.} = nil;
                   theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "documentView")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkDocument, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, cursor: ckDefault,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase, disabled: disabled,
         docBlocks: blocks, docStyles: styles, docBlocksVersion: blocksVersion,
         docStyleKey: styleKey, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc radio*(id: string; checked = false; label = ""; i18nKey = ""; group = "";
            disabled = false; fixedW = -1.0'f32; fixedH = -1.0'f32;
            onEvent: proc (ev: UiEvent) {.closure.} = nil;
            theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "radio")
  let pad = EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 4.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  Widget(id: id, kind: wkRadio, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sh,
         hasExplicitStyle: true, cursor: ckPointer, text: label, i18nKey: i18nKey,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         checked: checked, radioGroup: group, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc select*(id: string; options: seq[string] = @[]; selectedIndex = 0'i32;
              disabled = false; fixedW = -1.0'f32; fixedH = -1.0'f32;
              onEvent: proc (ev: UiEvent) {.closure.} = nil;
              theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "select")
  let pad = EdgeInsets(top: 6.0'f32, right: 10.0'f32, bottom: 6.0'f32, left: 10.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sh = baseVisualStyle(theme, theme.bgSurface, theme.textMuted, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 1.5'f32, theme.radiusMd, pad)
  Widget(id: id, kind: wkSelect, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sf, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckPointer,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         options: options, selectedIndex: selectedIndex,
         accentColor: theme.accent, onEvent: onEvent, visible: true)

proc slider*(id: string; minValue = 0.0'f32; maxValue = 100.0'f32; step = 0.0'f32;
              value = 0.0'f32; disabled = false;
              fixedW = -1.0'f32; fixedH = -1.0'f32;
              onEvent: proc (ev: UiEvent) {.closure.} = nil;
              theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "slider")
  ## Hover/focus styles were missing (zero styles -> track vanished on hover
  ## once transitions animated to the zero style). Fixed with proper states.
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  var sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 2.0'f32, theme.radiusMd)
  sf.outlineColor = theme.focusRing
  sf.outlineWidth = 2.0'f32
  sf.outlineOffset = 2.0'f32
  Widget(id: id, kind: wkSlider, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckPointer,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase, disabled: disabled,
         sliderMin: minValue, sliderMax: maxValue, sliderStep: max(0.0'f32, step),
         sliderValue: value, accentColor: theme.accent, onEvent: onEvent, visible: true)

proc scaffold*(id = "__scaffold"; theme = defaultDarkTheme();
               topBar = Widget(visible: false); sidebar = Widget(visible: false);
               body = Widget(visible: false); statusBar = Widget(visible: false)): Widget =
  let sty = baseVisualStyle(theme, theme.bgApp, Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkScaffold, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, visible: true,
         children: @[topBar, sidebar, body, statusBar])
