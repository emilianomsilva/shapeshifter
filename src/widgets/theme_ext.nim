## Material-style color scheme derivation, text themes, and extension colors.
## Layer 2.5 (widgets): imports contracts/[geometry, style], ./theme, std/[math, tables] ONLY.
## Note: `colorSchemeFromSeed` is a simplified deterministic tonal derivation, not HCT.

import std/[math, tables]
import contracts/[geometry, style]
import ./theme

type
  ColorScheme* = object
    primary*: Color
    onPrimary*: Color
    primaryContainer*: Color
    secondary*: Color
    tertiary*: Color
    error*: Color
    surface*: Color
    onSurface*: Color
    background*: Color
    onBackground*: Color
    outline*: Color

func mixChannel(a, b: uint8; t: float32): uint8 {.inline.} =
  uint8(clamp(round(float32(a) + (float32(b) - float32(a)) * t), 0.0'f32, 255.0'f32))

func mixToward(c: Color; other: Color; t: float32): Color =
  let tt = clamp(t, 0.0'f32, 1.0'f32)
  Color(r: mixChannel(c.r, other.r, tt), g: mixChannel(c.g, other.g, tt),
        b: mixChannel(c.b, other.b, tt), a: mixChannel(c.a, other.a, tt))

func luminance255(c: Color): int32 {.inline.} =
  (int32(c.r) * 299'i32 + int32(c.g) * 587'i32 + int32(c.b) * 114'i32) div 1000'i32

proc colorSchemeFromSeed*(seed: Color; dark: bool): ColorScheme =
  ## Simplified deterministic tonal derivation from a seed color (not HCT):
  ## light variant toward white, dark-on-light variant toward black, neutral
  ## surfaces, and a role-swapped tertiary. Same inputs always give same roles.
  let white = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  let black = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  let gray128 = Color(r: 128'u8, g: 128'u8, b: 128'u8, a: 255'u8)
  let surface = if dark: Color(r: 18'u8, g: 18'u8, b: 18'u8, a: 255'u8) else: Color(r: 250'u8, g: 250'u8, b: 250'u8, a: 255'u8)
  let onSurface = if dark: Color(r: 241'u8, g: 245'u8, b: 249'u8, a: 255'u8) else: Color(r: 15'u8, g: 23'u8, b: 42'u8, a: 255'u8)
  let lightSeed = mixToward(seed, white, 0.55'f32)
  let primary = if dark: lightSeed else: mixToward(seed, black, 0.15'f32) # seed darkened 0.15
  let onPrimary = if luminance255(primary) < 140'i32: white else: black
  let swapped = Color(r: seed.b, g: seed.g, b: seed.r, a: (if seed.a == 0'u8: 255'u8 else: seed.a))
  ColorScheme(
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: mixToward(primary, surface, 0.75'f32),
    secondary: mixToward(seed, gray128, 0.5'f32),
    tertiary: mixToward(swapped, seed, 0.5'f32),
    error: (if dark: Color(r: 242'u8, g: 184'u8, b: 181'u8, a: 255'u8) else: Color(r: 186'u8, g: 26'u8, b: 26'u8, a: 255'u8)),
    surface: surface,
    onSurface: onSurface,
    background: surface,
    onBackground: onSurface,
    outline: mixToward(onSurface, surface, 0.6'f32))

proc defaultSeedColor*(): Color {.inline.} =
  Color(r: 59'u8, g: 130'u8, b: 246'u8, a: 255'u8)

proc applyColorScheme*(cs: ColorScheme; base: ThemeData): ThemeData =
  result = base
  let white = Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
  let black = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
  result.bgApp = cs.background
  result.bgSurface = cs.surface
  result.bgElevated = cs.primaryContainer
  result.textMain = cs.onSurface
  result.textMuted = mixToward(cs.onSurface, cs.surface, 0.4'f32)
  result.accent = cs.primary
  result.accentHover = mixToward(cs.primary, white, 0.15'f32)
  result.accentActive = mixToward(cs.primary, black, 0.15'f32)
  result.accentFg = cs.onPrimary
  result.selectionColor = Color(r: cs.primary.r, g: cs.primary.g, b: cs.primary.b, a: 90'u8)
  result.danger = cs.error
  result.dangerHover = mixToward(cs.error, white, 0.15'f32)
  result.border = cs.outline
  # Tonal surface ramp derived from the scheme surface; status colors
  # (success/warning/info) keep the base theme values (no scheme roles).
  let awayFromText = if luminance255(cs.surface) < 140'i32: black else: white
  result.surfaceLow = mixToward(cs.surface, awayFromText, 0.04'f32)
  result.surfaceBase = cs.surface
  result.surfaceHigh = mixToward(cs.surface, cs.onSurface, 0.08'f32)
  result.surfaceHighest = mixToward(cs.surface, cs.onSurface, 0.16'f32)
  if result.radiusLg == 0.0'f32: result.radiusLg = 16.0'f32
  if result.radiusXl == 0.0'f32: result.radiusXl = 28.0'f32

type
  TextTheme* = Table[string, VisualStyle]
  ThemeValues* = Table[string, Color]

proc defaultTextTheme*(base: ThemeData): TextTheme =
  result = initTable[string, VisualStyle]()
  let entries = [
    ("displayLarge", 57.0'f32, 700'i32),
    ("headlineMedium", 28.0'f32, 600'i32),
    ("titleLarge", 22.0'f32, 600'i32),
    ("titleMedium", 16.0'f32, 500'i32),
    ("bodyLarge", 16.0'f32, 400'i32),
    ("bodyMedium", 14.0'f32, 400'i32),
    ("labelLarge", 14.0'f32, 500'i32),
    ("labelSmall", 11.0'f32, 500'i32)]
  for (key, size, weight) in entries:
    var sty = baseVisualStyle(base, Color(), Color(), base.textMain, weight, size, 0.0'f32, 0.0'f32)
    sty.lineHeight = size * 1.25'f32
    result[key] = sty

func extColor*(vals: ThemeValues; key: string; fallback: Color): Color {.inline.} =
  vals.getOrDefault(key, fallback)

proc withExtColor*(vals: ThemeValues; key: string; c: Color): ThemeValues =
  result = initTable[string, Color]()
  for k, v in vals.pairs:
    result[k] = v
  result[key] = c
