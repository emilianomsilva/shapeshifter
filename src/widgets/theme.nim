## Shared Design Tokens (ThemeData), CSS :root Light/Dark Loading & Baked Screen Re-Skinning.
## Layer 2.5 (widgets): imports contracts/*, ./widget_types, std/[json, strutils] ONLY.

import std/[json, strutils]
import contracts/[geometry, nodes, style]
import ./widget_types

type
  ThemeData* = object
    bgApp*: Color
    bgSurface*: Color
    bgElevated*: Color
    border*: Color
    textMain*: Color
    textMuted*: Color
    accent*: Color
    accentHover*: Color
    accentActive*: Color
    accentFg*: Color         ## High-contrast accent text against bgApp/bgSurface/bgElevated
    selectionColor*: Color
    danger*: Color
    dangerHover*: Color
    fontFamily*: string
    fontSizeBase*: float32
    fontSizeTitle*: float32
    radiusMd*: float32
    radiusSm*: float32
    spacingMd*: float32

func rgbC(r, g, b: uint8; a = 255'u8): Color {.inline.} =
  Color(r: r, g: g, b: b, a: a)

func isLightColor*(c: Color): bool {.inline.} =
  (int(c.r) * 299 + int(c.g) * 587 + int(c.b) * 114) > 128000

proc defaultDarkTheme*(): ThemeData =
  ThemeData(
    bgApp: rgbC(7, 11, 18), bgSurface: rgbC(15, 23, 42), bgElevated: rgbC(23, 34, 56),
    border: rgbC(38, 53, 77), textMain: rgbC(241, 245, 249), textMuted: rgbC(148, 163, 184),
    accent: rgbC(16, 185, 129), accentHover: rgbC(52, 211, 153), accentActive: rgbC(5, 150, 105),
    accentFg: rgbC(52, 211, 153), selectionColor: rgbC(16, 185, 129, 90),
    danger: rgbC(220, 38, 38), dangerHover: rgbC(239, 68, 68),
    fontFamily: "Inter", fontSizeBase: 13.0'f32, fontSizeTitle: 16.0'f32,
    radiusMd: 6.0'f32, radiusSm: 4.0'f32, spacingMd: 12.0'f32
  )

proc defaultLightTheme*(): ThemeData =
  ThemeData(
    bgApp: rgbC(248, 250, 252), bgSurface: rgbC(255, 255, 255), bgElevated: rgbC(241, 245, 249),
    border: rgbC(203, 213, 225), textMain: rgbC(15, 23, 42), textMuted: rgbC(71, 85, 105),
    accent: rgbC(5, 150, 105), accentHover: rgbC(4, 120, 87), accentActive: rgbC(6, 95, 70),
    accentFg: rgbC(4, 120, 87), selectionColor: rgbC(5, 150, 105, 65),
    danger: rgbC(220, 38, 38), dangerHover: rgbC(185, 28, 28),
    fontFamily: "Inter", fontSizeBase: 13.0'f32, fontSizeTitle: 16.0'f32,
    radiusMd: 6.0'f32, radiusSm: 4.0'f32, spacingMd: 12.0'f32
  )

proc parseJsonColorObj(j: JsonNode; fallback: Color): Color =
  if j == nil or j.kind != JObject: return fallback
  Color(
    r: uint8(clamp(j.getOrDefault("r").getInt(int(fallback.r)), 0, 255)),
    g: uint8(clamp(j.getOrDefault("g").getInt(int(fallback.g)), 0, 255)),
    b: uint8(clamp(j.getOrDefault("b").getInt(int(fallback.b)), 0, 255)),
    a: uint8(clamp(j.getOrDefault("a").getInt(int(fallback.a)), 0, 255))
  )

proc parseThemeTokensNode*(obj: JsonNode; base = defaultDarkTheme()): ThemeData =
  result = base
  if obj == nil or obj.kind != JObject: return
  if obj.hasKey("bgApp"): result.bgApp = parseJsonColorObj(obj["bgApp"], result.bgApp)
  if obj.hasKey("bgSurface"): result.bgSurface = parseJsonColorObj(obj["bgSurface"], result.bgSurface)
  if obj.hasKey("bgElevated"): result.bgElevated = parseJsonColorObj(obj["bgElevated"], result.bgElevated)
  if obj.hasKey("border"): result.border = parseJsonColorObj(obj["border"], result.border)
  if obj.hasKey("textMain"): result.textMain = parseJsonColorObj(obj["textMain"], result.textMain)
  if obj.hasKey("textMuted"): result.textMuted = parseJsonColorObj(obj["textMuted"], result.textMuted)
  if obj.hasKey("accent"): result.accent = parseJsonColorObj(obj["accent"], result.accent)
  if obj.hasKey("accentHover"): result.accentHover = parseJsonColorObj(obj["accentHover"], result.accentHover)
  if obj.hasKey("accentActive"): result.accentActive = parseJsonColorObj(obj["accentActive"], result.accentActive)
  if obj.hasKey("accentFg"): result.accentFg = parseJsonColorObj(obj["accentFg"], result.accentFg)
  elif obj.hasKey("accent"):
    result.accentFg = if isLightColor(result.bgApp): result.accentActive else: result.accentHover
  if obj.hasKey("selectionColor"): result.selectionColor = parseJsonColorObj(obj["selectionColor"], result.selectionColor)
  if obj.hasKey("fontFamily"):
    let f = obj["fontFamily"].getStr("").strip()
    if f.len > 0: result.fontFamily = f
  if obj.hasKey("fontSizeBase") and obj["fontSizeBase"].kind in {JInt, JFloat}:
    result.fontSizeBase = clamp(float32(obj["fontSizeBase"].getFloat()), 10.0'f32, 32.0'f32)
  if obj.hasKey("radiusMd") and obj["radiusMd"].kind in {JInt, JFloat}:
    result.radiusMd = clamp(float32(obj["radiusMd"].getFloat()), 0.0'f32, 24.0'f32)

proc parseThemeFromJson*(jsonText: string; base = defaultDarkTheme(); useLightKey = false): ThemeData =
  let effBase = if useLightKey and base == defaultDarkTheme(): defaultLightTheme() else: base
  result = effBase
  try:
    let doc = parseJson(jsonText)
    if doc.kind != JObject: return
    if useLightKey and doc.hasKey("lightThemeTokens"):
      return parseThemeTokensNode(doc["lightThemeTokens"], effBase)
    if doc.hasKey("themeTokens"): return parseThemeTokensNode(doc["themeTokens"], effBase)
    return parseThemeTokensNode(doc, effBase)
  except CatchableError:
    result = effBase

proc baseVisualStyle*(t: ThemeData; bg, brd, fg: Color; fontWeight = 500'i32;
                      fontSize = 0.0'f32; borderW = 1.0'f32; radius = -1.0'f32;
                      pad = EdgeInsets(); align = taLeft): VisualStyle =
  let fs = if fontSize > 0.0'f32: fontSize else: t.fontSizeBase
  let rad = if radius >= 0.0'f32: radius else: t.radiusMd
  VisualStyle(
    bgColor: bg, borderColor: brd, textColor: fg, selectionColor: t.selectionColor,
    borderWidth: borderW, radius: rad, fontSize: fs, lineHeight: fs * 1.25'f32,
    fontWeight: fontWeight, opacity: 1.0'f32, padding: pad, textAlign: align
  )

proc defaultFallbackVisualStyle*(): VisualStyle =
  baseVisualStyle(defaultDarkTheme(), Color(), Color(), rgbC(241, 245, 249),
                  500'i32, 13.0'f32, 0.0'f32, 0.0'f32)

proc buttonThemeStyles*(t: ThemeData; variant: ButtonVariant): tuple[norm, hov, act: VisualStyle] =
  let pad = EdgeInsets(top: 7.0'f32, right: 12.0'f32, bottom: 7.0'f32, left: 12.0'f32)
  case variant
  of bvDefault:
    (baseVisualStyle(t, t.bgElevated, t.border, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.border, t.accent, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.bgSurface, t.accentActive, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvPrimary:
    let fg = rgbC(255, 255, 255)
    (baseVisualStyle(t, t.accentActive, t.accent, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.accentHover, t.accent, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.accentActive, t.accentActive, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvNav:
    (baseVisualStyle(t, rgbC(0, 0, 0, 0), rgbC(0, 0, 0, 0), t.textMuted, 600'i32, 0.0'f32, 0.0'f32, t.radiusSm, pad, taLeft),
     baseVisualStyle(t, t.bgElevated, t.border, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusSm, pad, taLeft),
     baseVisualStyle(t, t.bgSurface, t.accent, t.accentFg, 600'i32, 0.0'f32, 1.0'f32, t.radiusSm, pad, taLeft))
  of bvGhost:
    (baseVisualStyle(t, rgbC(0, 0, 0, 0), t.border, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.bgElevated, t.accent, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.bgSurface, t.accentActive, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvDanger:
    let fg = rgbC(255, 255, 255)
    (baseVisualStyle(t, t.danger, t.dangerHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.dangerHover, fg, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.danger, t.danger, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))

proc isDangerRedFill(c: Color): bool {.inline.} =
  c.a > 128'u8 and int(c.r) > int(c.g) + 55 and int(c.r) > int(c.b) + 55

proc isSaturatedBrandFill(c: Color): bool {.inline.} =
  c.a > 128'u8 and not isDangerRedFill(c) and (abs(int(c.g) - int(c.r)) > 36 or abs(int(c.b) - int(c.r)) > 48)

proc remapStyleForTheme(st: var VisualStyle; th: ThemeData; hoverShift, activeShift: bool) =
  st.selectionColor = th.selectionColor
  if isDangerRedFill(st.bgColor):
    st.bgColor = if hoverShift: th.dangerHover else: th.danger
    if st.borderWidth > 0.0'f32: st.borderColor = th.dangerHover
    st.textColor = rgbC(255, 255, 255)
  elif isSaturatedBrandFill(st.bgColor):
    st.bgColor = if activeShift: th.accentActive elif hoverShift: th.accentHover else: th.accent
    if st.borderWidth > 0.0'f32: st.borderColor = th.accent
    st.textColor = rgbC(255, 255, 255)
  elif st.bgColor.a > 10'u8:
    st.bgColor = if activeShift: th.bgApp elif hoverShift: th.bgElevated else: th.bgSurface
    if st.borderColor.a > 10'u8:
      st.borderColor = if hoverShift or activeShift: th.accent else: th.border
    st.textColor = th.textMain
  elif st.borderColor.a > 10'u8:
    st.borderColor = if hoverShift or activeShift: th.accent else: th.border
    st.textColor = th.textMain
  else:
    st.textColor = if hoverShift: th.accentFg else: th.textMain
  if st.hasEdgeBorders:
    let brd = if hoverShift or activeShift: th.accent else: th.border
    if st.edgeColors.top.a > 0'u8: st.edgeColors.top = brd
    if st.edgeColors.right.a > 0'u8: st.edgeColors.right = brd
    if st.edgeColors.bottom.a > 0'u8: st.edgeColors.bottom = brd
    if st.edgeColors.left.a > 0'u8: st.edgeColors.left = brd
  if st.gradient.kind != gkNone and st.gradient.stops.len >= 2:
    st.gradient.stops[0].color = th.bgSurface
    st.gradient.stops[^1].color = th.bgElevated

proc applyThemeToScreen*(screen: var ScreenIR; theme: ThemeData) =
  ## Re-skins baked HTML/CSS ScreenIR nodes consistently with Light or Dark ThemeData.
  screen.backgroundColor = theme.bgApp
  for i in 0 .. screen.nodes.high:
    remapStyleForTheme(screen.nodes[i].styleNormal, theme, false, false)
    remapStyleForTheme(screen.nodes[i].styleHover, theme, true, false)
    remapStyleForTheme(screen.nodes[i].styleActive, theme, false, true)
    remapStyleForTheme(screen.nodes[i].styleFocus, theme, true, false)
    remapStyleForTheme(screen.nodes[i].baseStyleNormal, theme, false, false)
    screen.nodes[i].placeholderColor = theme.textMuted
    if screen.nodes[i].kind == nkViewport:
      screen.nodes[i].viewport.rowHoverColor = theme.bgElevated
      screen.nodes[i].viewport.rowSelectedColor = theme.selectionColor
      screen.nodes[i].viewport.scrollbarThumbColor = theme.accent
      screen.nodes[i].viewport.scrollbarTrackColor = theme.bgApp
    elif screen.nodes[i].kind == nkTextArea:
      screen.nodes[i].textArea.lineNumberBgColor = theme.bgElevated
      screen.nodes[i].textArea.lineNumberColor = theme.textMuted
    elif screen.nodes[i].kind in {nkCheckbox, nkRadio, nkSelect, nkSlider}:
      screen.nodes[i].form.accentColor = theme.accent
    elif screen.nodes[i].kind == nkTable:
      screen.nodes[i].table.headerBgColor = theme.bgElevated
      screen.nodes[i].table.headerTextColor = theme.textMain
      screen.nodes[i].table.rowEvenBgColor = theme.bgSurface
      screen.nodes[i].table.rowOddBgColor = theme.bgApp
      screen.nodes[i].table.rowHoverColor = theme.bgElevated
      screen.nodes[i].table.rowSelectedColor = theme.selectionColor
      screen.nodes[i].table.gridLineColor = theme.border
      screen.nodes[i].table.scrollbarThumbColor = theme.accent
      screen.nodes[i].table.scrollbarTrackColor = theme.bgApp
    if screen.nodes[i].hasScene3d:
      screen.nodes[i].scene3d.clearColor = theme.bgApp
      screen.nodes[i].scene3d.ambientColor = theme.bgElevated
