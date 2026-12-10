## Shared Design Tokens (ThemeData) extracted from CSS :root or built-in defaults.
## Layer 2.5 (widgets): imports contracts/*, ./widget_types, std/[json, strutils] ONLY.

import std/[json, strutils]
import contracts/[geometry, style]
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

proc defaultDarkTheme*(): ThemeData =
  ThemeData(
    bgApp: rgbC(7, 11, 18), bgSurface: rgbC(15, 23, 42), bgElevated: rgbC(23, 34, 56),
    border: rgbC(38, 53, 77), textMain: rgbC(241, 245, 249), textMuted: rgbC(148, 163, 184),
    accent: rgbC(16, 185, 129), accentHover: rgbC(52, 211, 153), accentActive: rgbC(5, 150, 105),
    selectionColor: rgbC(16, 185, 129, 90), danger: rgbC(220, 38, 38), dangerHover: rgbC(239, 68, 68),
    fontFamily: "Inter", fontSizeBase: 13.0'f32, fontSizeTitle: 16.0'f32,
    radiusMd: 6.0'f32, radiusSm: 4.0'f32, spacingMd: 12.0'f32
  )

proc defaultLightTheme*(): ThemeData =
  ThemeData(
    bgApp: rgbC(248, 250, 252), bgSurface: rgbC(255, 255, 255), bgElevated: rgbC(241, 245, 249),
    border: rgbC(203, 213, 225), textMain: rgbC(15, 23, 42), textMuted: rgbC(100, 116, 139),
    accent: rgbC(5, 150, 105), accentHover: rgbC(16, 185, 129), accentActive: rgbC(4, 120, 87),
    selectionColor: rgbC(16, 185, 129, 75), danger: rgbC(220, 38, 38), dangerHover: rgbC(185, 28, 28),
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
  ## Populates ThemeData from extracted CSS :root `themeTokens` JSON object.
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
  if obj.hasKey("selectionColor"): result.selectionColor = parseJsonColorObj(obj["selectionColor"], result.selectionColor)
  if obj.hasKey("fontFamily"):
    let f = obj["fontFamily"].getStr("").strip()
    if f.len > 0: result.fontFamily = f
  if obj.hasKey("fontSizeBase") and obj["fontSizeBase"].kind in {JInt, JFloat}:
    result.fontSizeBase = clamp(float32(obj["fontSizeBase"].getFloat()), 10.0'f32, 32.0'f32)
  if obj.hasKey("radiusMd") and obj["radiusMd"].kind in {JInt, JFloat}:
    result.radiusMd = clamp(float32(obj["radiusMd"].getFloat()), 0.0'f32, 24.0'f32)

proc parseThemeFromJson*(jsonText: string; base = defaultDarkTheme()): ThemeData =
  ## Loads ThemeData from either a standalone *.sstheme.json or top-level `themeTokens` in *.ssir.json.
  result = base
  try:
    let doc = parseJson(jsonText)
    if doc.kind != JObject: return
    if doc.hasKey("themeTokens"): return parseThemeTokensNode(doc["themeTokens"], base)
    return parseThemeTokensNode(doc, base)
  except CatchableError:
    result = base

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
  ## Shared fallback style for raw Widget objects without explicit style fields.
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
     baseVisualStyle(t, t.accent, t.accentHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.accentActive, t.accentActive, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvNav:
    (baseVisualStyle(t, rgbC(0, 0, 0, 0), rgbC(0, 0, 0, 0), t.textMuted, 600'i32, 0.0'f32, 0.0'f32, t.radiusSm, pad, taLeft),
     baseVisualStyle(t, t.bgElevated, t.border, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusSm, pad, taLeft),
     baseVisualStyle(t, t.bgSurface, t.accent, t.accentHover, 600'i32, 0.0'f32, 1.0'f32, t.radiusSm, pad, taLeft))
  of bvGhost:
    (baseVisualStyle(t, rgbC(0, 0, 0, 0), t.border, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.bgElevated, t.accent, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.bgSurface, t.accentActive, t.textMain, 500'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvDanger:
    let fg = rgbC(255, 255, 255)
    (baseVisualStyle(t, t.danger, t.dangerHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.dangerHover, fg, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.danger, t.danger, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
