## Shared Design Tokens (ThemeData), CSS :root Light/Dark Loading & Baked Screen Re-Skinning.
## Layer 2.5 (widgets): imports contracts/*, ./widget_types, std/[json, strutils] ONLY.

import std/[json, math, strutils]
import contracts/[geometry, nodes, style, typography_types]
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
    dangerActive*: Color ## AUDIT §4.2: distinct press fill (was identical to normal)
    onAccent*: Color ## text/icons ON accent fills (AA vs accent/accentHover/Active)
    onDanger*: Color ## text/icons ON danger fills
    onSuccess*: Color
    onWarning*: Color
    onInfo*: Color
    focusRing*: Color ## :focus-visible exterior ring color (AUDIT §4.1/§5.1)
    fontFamily*: string
    fontSizeBase*: float32
    fontSizeTitle*: float32
    radiusMd*: float32
    radiusSm*: float32
    spacingMd*: float32
    surfaceLow*: Color
    surfaceBase*: Color
    surfaceHigh*: Color
    surfaceHighest*: Color
    success*: Color
    successHover*: Color
    warning*: Color
    warningHover*: Color
    info*: Color
    infoHover*: Color
    radiusLg*: float32
    radiusXl*: float32

func rgbC(r, g, b: uint8; a = 255'u8): Color {.inline.} =
  Color(r: r, g: g, b: b, a: a)

func isLightColor*(c: Color): bool {.inline.} =
  (int(c.r) * 299 + int(c.g) * 587 + int(c.b) * 114) > 128000

proc defaultDarkTheme*(): ThemeData =
  ## AUDIT §4.2/§4.3 values: white-on-accent/danger >= 4.5:1 in every state,
  ## accentFg is accent-colored text ON dark surfaces (not white), border
  ## >= 3:1 vs surfaces (WCAG 1.4.11), desktop radii 6px controls.
  ThemeData(
    bgApp: rgbC(9, 12, 18), bgSurface: rgbC(17, 23, 33), bgElevated: rgbC(27, 36, 51),
    border: rgbC(100, 116, 139), textMain: rgbC(237, 242, 247), textMuted: rgbC(159, 176, 195),
    accent: rgbC(37, 99, 235), accentHover: rgbC(29, 78, 216), accentActive: rgbC(30, 64, 175),
    accentFg: rgbC(147, 197, 253), selectionColor: rgbC(59, 130, 246, 90),
    danger: rgbC(220, 38, 38), dangerHover: rgbC(185, 28, 28), dangerActive: rgbC(153, 27, 27),
    onAccent: rgbC(255, 255, 255), onDanger: rgbC(255, 255, 255),
    onSuccess: rgbC(5, 46, 34), onWarning: rgbC(69, 26, 3), onInfo: rgbC(8, 47, 73),
    focusRing: rgbC(147, 197, 253),
    fontFamily: "Inter", fontSizeBase: 14.0'f32, fontSizeTitle: 20.0'f32,
    radiusMd: 6.0'f32, radiusSm: 4.0'f32, spacingMd: 16.0'f32,
    surfaceLow: rgbC(13, 18, 26), surfaceBase: rgbC(20, 27, 39),
    surfaceHigh: rgbC(30, 40, 56), surfaceHighest: rgbC(40, 52, 71),
    success: rgbC(52, 211, 153), successHover: rgbC(110, 231, 183),
    warning: rgbC(251, 191, 36), warningHover: rgbC(252, 211, 77),
    info: rgbC(56, 189, 248), infoHover: rgbC(125, 211, 252),
    radiusLg: 10.0'f32, radiusXl: 16.0'f32
  )

proc defaultLightTheme*(): ThemeData =
  ## AUDIT §4.2: accentFg is dark blue text ON light surfaces (>= 4.5:1; the
  ## old white accentFg was 1.00:1 on bgSurface — invisible nav text).
  ThemeData(
    bgApp: rgbC(241, 245, 249), bgSurface: rgbC(255, 255, 255), bgElevated: rgbC(248, 250, 252),
    border: rgbC(113, 132, 158), textMain: rgbC(15, 23, 42), textMuted: rgbC(82, 97, 121),
    accent: rgbC(29, 78, 216), accentHover: rgbC(37, 99, 235), accentActive: rgbC(30, 64, 175),
    accentFg: rgbC(29, 78, 216), selectionColor: rgbC(37, 99, 235, 65),
    danger: rgbC(220, 38, 38), dangerHover: rgbC(185, 28, 28), dangerActive: rgbC(153, 27, 27),
    onAccent: rgbC(255, 255, 255), onDanger: rgbC(255, 255, 255),
    onSuccess: rgbC(255, 255, 255), onWarning: rgbC(69, 26, 3), onInfo: rgbC(255, 255, 255),
    focusRing: rgbC(37, 99, 235),
    fontFamily: "Inter", fontSizeBase: 14.0'f32, fontSizeTitle: 20.0'f32,
    radiusMd: 6.0'f32, radiusSm: 4.0'f32, spacingMd: 16.0'f32,
    surfaceLow: rgbC(248, 250, 252), surfaceBase: rgbC(237, 242, 247),
    surfaceHigh: rgbC(226, 232, 240), surfaceHighest: rgbC(203, 213, 225),
    success: rgbC(4, 120, 87), successHover: rgbC(6, 95, 70),
    warning: rgbC(217, 119, 6), warningHover: rgbC(180, 83, 9),
    info: rgbC(3, 105, 161), infoHover: rgbC(7, 89, 133),
    radiusLg: 10.0'f32, radiusXl: 16.0'f32
  )

include ./theme_reskin_inc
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
    elif screen.nodes[i].kind in {nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch, nkProgress}:
      screen.nodes[i].form.accentColor = theme.accent
    elif screen.nodes[i].kind in {nkRichText, nkDocument}:
      reskinSpans(screen.nodes[i].spans, theme)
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

type
  BakedThemeEntry = object
    sourcePtr: uint
    sourceCount: int
    theme: ThemeData
    sourceNodes: seq[InteractiveNode]
    themed: ScreenIR

var bakedThemeCache: seq[BakedThemeEntry] = @[]

func sameVal[T](a, b: T): bool =
  when T is seq:
    if a.len != b.len: return false
    for i in 0 ..< a.len:
      if not sameVal(a[i], b[i]): return false
    return true
  elif T is array:
    for i in low(a) .. high(a):
      if not sameVal(a[i], b[i]): return false
    return true
  elif T is object or T is tuple:
    for x, y in fields(a, b):
      if not sameVal(x, y): return false
    return true
  else:
    return a == b

func sameSourceNodes(a, b: seq[InteractiveNode]): bool =
  sameVal(a, b)

proc themedBakedScreen*(source: ScreenIR; theme: ThemeData): ScreenIR =
  ## Themed copy of a baked ScreenIR template, memoized by source node-buffer
  ## identity + ThemeData (reconciler BakedViews avoid re-skinning every frame).
  let n = source.nodes.len
  if n > 0:
    let srcPtr = cast[uint](source.nodes[0].unsafeAddr)
    for e in bakedThemeCache:
      # Verify content too: a freed source buffer can be reused at the same address.
      if e.sourcePtr == srcPtr and e.sourceCount == n and e.theme == theme and
         sameSourceNodes(e.sourceNodes, source.nodes):
        return e.themed
    result = source
    applyThemeToScreen(result, theme)
    if bakedThemeCache.len >= 32: bakedThemeCache.setLen(0)
    bakedThemeCache.add(BakedThemeEntry(sourcePtr: srcPtr, sourceCount: n,
      theme: theme, sourceNodes: source.nodes, themed: result))
  else:
    result = source
    applyThemeToScreen(result, theme)
