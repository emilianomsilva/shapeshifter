## Declarative Ergonomic Widget Constructors (Flutter-style API over Pure Contracts).
## Layer 2.5 (widgets): imports contracts/*, ./[constraints, theme, widget_types] ONLY.

import std/tables
import contracts/[geometry, scene_types, style]
import ./[constraints, theme, widget_types]

func padAll*(v: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: v, right: v, bottom: v, left: v)

func padXY*(hx, vy: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: vy, right: hx, bottom: vy, left: hx)

func padTRBL*(t, r, b, l: float32): EdgeInsets {.inline.} =
  EdgeInsets(top: t, right: r, bottom: b, left: l)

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

proc align*(alignX = 0.5'f32; alignY = 0.5'f32; child: Widget; id = "";
            fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  Widget(id: id, kind: wkAlign, alignX: alignX, alignY: alignY, fixedW: fixedW, fixedH: fixedH,
         visible: true, children: @[child])

proc center*(child: Widget; id = ""): Widget =
  align(0.5'f32, 0.5'f32, child, id = id)

proc sizedBox*(w = -1.0'f32; h = -1.0'f32; child: Widget = Widget(visible: false); id = ""): Widget =
  let ch = if child.visible or child.id.len > 0 or child.children.len > 0: @[child] else: @[]
  Widget(id: id, kind: wkSizedBox, fixedW: w, fixedH: h, visible: true, children: ch)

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
           align = taLeft; fixedW = -1.0'f32; fixedH = -1.0'f32;
           theme = defaultDarkTheme()): Widget =
  let fg = if color.a > 0'u8: color else: theme.textMain
  let sty = baseVisualStyle(theme, Color(), Color(), fg, fontWeight, fontSize, 0.0'f32, 0.0'f32, EdgeInsets(), align)
  Widget(id: id, kind: wkText, fixedW: fixedW, fixedH: fixedH, styleNormal: sty, hasExplicitStyle: true,
         text: text, i18nKey: i18nKey, i18nArgs: i18nArgs, overflowPolicy: overflow,
         minFontSize: minFontSize, visible: true)

proc button*(id: string; text = ""; i18nKey = ""; variant = bvDefault;
             disabled = false; fixedW = -1.0'f32; fixedH = -1.0'f32;
             theme = defaultDarkTheme()): Widget =
  let (sn, sh, sa) = buttonThemeStyles(theme, variant)
  Widget(id: id, kind: wkButton, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sa, styleFocus: sh,
         hasExplicitStyle: true, cursor: ckPointer, text: text, i18nKey: i18nKey,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         variant: variant, visible: true)

proc textInput*(id: string; text = ""; placeholder = ""; placeholderI18nKey = "";
                fixedW = -1.0'f32; fixedH = 34.0'f32; disabled = false;
                theme = defaultDarkTheme()): Widget =
  let pad = EdgeInsets(top: 6.0'f32, right: 10.0'f32, bottom: 6.0'f32, left: 10.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sh = baseVisualStyle(theme, theme.bgSurface, theme.textMuted, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad)
  let sf = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 400'i32, 0.0'f32, 1.5'f32, theme.radiusMd, pad)
  Widget(id: id, kind: wkTextInput, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sf, styleFocus: sf,
         hasExplicitStyle: true, cursor: ckText, text: text, placeholder: placeholder,
         placeholderI18nKey: placeholderI18nKey, placeholderColor: theme.textMuted,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase, disabled: disabled, visible: true)

proc checkbox*(id: string; checked = false; label = ""; i18nKey = "";
               disabled = false; fixedW = -1.0'f32; fixedH = 28.0'f32;
               theme = defaultDarkTheme()): Widget =
  let pad = EdgeInsets(top: 4.0'f32, right: 8.0'f32, bottom: 4.0'f32, left: 4.0'f32)
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  let sh = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, theme.radiusSm, pad)
  Widget(id: id, kind: wkCheckbox, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, styleHover: sh, styleActive: sh, styleFocus: sh,
         hasExplicitStyle: true, cursor: ckPointer, text: label, i18nKey: i18nKey,
         overflowPolicy: opEllipsis, minFontSize: 10.0'f32, disabled: disabled,
         checked: checked, accentColor: theme.accent, visible: true)

proc virtualList*(id: string; itemCount: int32; rowHeight = 28.0'f32;
                  fixedW = -1.0'f32; fixedH = -1.0'f32;
                  theme = defaultDarkTheme()): Widget =
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain, 400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkVirtualList, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, listItemCount: max(0'i32, itemCount),
         listRowHeight: max(16.0'f32, rowHeight), accentColor: theme.accent, visible: true)

proc bakedView*(id, bakedScreenId: string; fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  Widget(id: id, kind: wkBakedView, bakedScreenId: bakedScreenId,
         fixedW: fixedW, fixedH: fixedH, visible: true)

proc customViewport*(id: string; fixedW = -1.0'f32; fixedH = -1.0'f32;
                     bg = Color(); border = Color(); radius = 6.0'f32;
                     theme = defaultDarkTheme()): Widget =
  let sty = baseVisualStyle(theme, bg, border, theme.textMain, 500'i32, 0.0'f32,
                            if border.a > 0'u8: 1.0'f32 else: 0.0'f32, radius)
  Widget(id: id, kind: wkCustomViewport, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc scene2dView*(id: string; scene: Scene2D; fixedW = -1.0'f32; fixedH = -1.0'f32;
                  border = Color(); radius = 6.0'f32; theme = defaultDarkTheme()): Widget =
  let bCol = if border.a > 0'u8: border else: theme.border
  let sty = baseVisualStyle(theme, scene.clearColor, bCol, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, radius)
  Widget(id: id, kind: wkScene2D, scene2d: scene, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc scene3dView*(id: string; scene: Scene3D; fixedW = -1.0'f32; fixedH = -1.0'f32;
                  border = Color(); radius = 6.0'f32; theme = defaultDarkTheme()): Widget =
  let bCol = if border.a > 0'u8: border else: theme.border
  let sty = baseVisualStyle(theme, scene.clearColor, bCol, theme.textMain, 500'i32, 0.0'f32, 1.0'f32, radius)
  Widget(id: id, kind: wkScene3D, scene3d: scene, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sty, hasExplicitStyle: true, visible: true)

proc scaffold*(id = "__scaffold"; theme = defaultDarkTheme();
               topBar = Widget(visible: false); sidebar = Widget(visible: false);
               body = Widget(visible: false); statusBar = Widget(visible: false)): Widget =
  let sty = baseVisualStyle(theme, theme.bgApp, Color(), theme.textMain, 400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkScaffold, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, visible: true,
         children: @[topBar, sidebar, body, statusBar])
