## Shared Layer-4 application bootstrap: font engine, embedded Inter + system
## fonts, icon font, HarfBuzz opt-in/kill-switch, text measurer/metrics, and
## live OS appearance wiring (dark/accent/reduced-motion/high-contrast).

import std/os
import contracts/[geometry, i18n_types, nodes, os_types]
import core/animator
import backends/[font_stb, font_system, icon_system, os_services]
import widgets/theme
import ./icon_setup

const
  EmbedExtraFonts = not defined(shapeshifterTiny) and not defined(shapeshifterMinimalFonts)
  BootstrapInterRegular = staticRead("../vendor/fonts/Inter-Regular.ttf")
when EmbedExtraFonts:
  const BootstrapInterBold = staticRead("../vendor/fonts/Inter-Bold.otf")

type
  AppBootstrap* = object
    font*: FontEngine
    measure*: TextMeasurer
    metrics*: TextMetricsMeasurer
    appearance*: OsAppearance

proc initAppBootstrap*(enableHb = true): AppBootstrap =
  ## Initializes the shared FontEngine (embedded Inter weights + system UI
  ## families + system icon font), enables HarfBuzz unless opted out via
  ## SHAPESHIFTER_HARFBUZZ=0, and queries live OS appearance.
  when EmbedExtraFonts:
    let font = initFontEngine(BootstrapInterRegular, BootstrapInterBold)
    discard registerEmbeddedInterWeights(font)
  else:
    let font = initFontEngine(BootstrapInterRegular)
  discard registerSystemFonts(font, preferredUiFamilies())
  discard registerSystemIconFont(font)
  if enableHb and getEnv("SHAPESHIFTER_HARFBUZZ") != "0":
    discard enableHarfBuzz(font)
  let appearance = queryOsAppearance()
  result = AppBootstrap(
    font: font,
    measure: font.makeTextMeasurer(),
    metrics: font.makeTextMetricsMeasurer(),
    appearance: appearance
  )

proc applyOsAppearance*(theme: var ThemeData; animator: var AnimatorState;
                        app: OsAppearance) =
  ## Applies OS accent, high-contrast, and reduced-motion preferences.
  if app.hasAccent and app.accentColor.a > 0'u8:
    theme.accent = app.accentColor
  if app.highContrast:
    theme.border = Color(r: 230'u8, g: 236'u8, b: 245'u8, a: 255'u8)
    theme.textMuted = theme.textMain
  if app.reducedMotion:
    animator.reducedMotion = true

proc registerAppIcons*(screen: var ScreenIR;
                       kinds: openArray[IconKind] = [ikSettings, ikHome, ikCheck, ikSearch, ikMail]) =
  ## Pre-registers standard resolved icon assets on a ScreenIR.
  for k in kinds:
    discard ensureIconAsset(screen, resolveIcon(k))
