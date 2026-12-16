## Icon widget constructors (ADR-013): wkIcon / wkButton (iconButton + icon slot).
## Layer 2.5 (widgets): imports contracts/*, core/icon_fallback, and sibling
## ./[catalog, theme, widget_types] ONLY.

import contracts/[events, geometry, nodes, style]
import core/icon_fallback
import ./[catalog, theme, widget_types]

proc resolvedIconSpec*(w: Widget; textColor: Color): IconSpec =
  ## Icon spec with currentColor paths baked to `textColor` (vector only;
  ## glyph/image specs pass through unchanged). Used by the reconciler so
  ## nkIcon nodes carry resolved colors at emission time.
  var s = w.iconSpec
  if s.source == iksVector and s.useCurrentColor:
    for i in 0 ..< s.paths.len:
      if s.paths[i].fillColor.a > 0'u8:
        s.paths[i].fillColor = textColor
      if s.paths[i].strokeColor.a > 0'u8:
        s.paths[i].strokeColor = textColor
  s

proc icon*(id: string; spec: IconSpec; size = 0.0'f32; semanticLabel = "";
           theme = defaultDarkTheme()): Widget =
  ## Standalone icon leaf (wkIcon). size 0 = 24 logical px default.
  let sty = baseVisualStyle(theme, Color(), Color(), theme.textMain, 400'i32,
                            0.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkIcon, fixedW: -1.0'f32, fixedH: -1.0'f32,
         iconSpec: spec, iconSize: size,
         semLabel: semanticLabel, styleNormal: sty, hasExplicitStyle: true,
         cursor: ckDefault, visible: true)

proc fallbackIcon*(id: string; kind: IconKind; size = 0.0'f32;
                   semanticLabel = ""; theme = defaultDarkTheme()): Widget =
  ## Standalone icon using the embedded-vector fallback for `kind`.
  icon(id, fallbackIconSpec(kind), size, semanticLabel, theme)

proc iconButton*(id: string; spec: IconSpec; semanticLabel: string;
                 tooltip = ""; onPress: proc () {.closure.} = nil;
                 onEvent: proc (ev: UiEvent) {.closure.} = nil;
                 disabled = false; iconSize = 24.0'f32;
                 theme = defaultDarkTheme()): Widget =
  ## Icon-only button (wkButton + iconOnly): intrinsic size max(48, iconSize).
  ## Vector specs also fill iconPaths (recolored) so the ADR-014 button
  ## icon-box rule draws them centered inside the 48px button.
  requireWidgetId(id, "iconButton")
  doAssert semanticLabel.len > 0,
    "iconButton requires semanticLabel (icon-only buttons need an accessible name)"
  let pad0 = padAll(0.0'f32)
  let sn = baseVisualStyle(theme, Color(), Color(), theme.textMain, 500'i32,
                           0.0'f32, 0.0'f32, theme.radiusMd, pad0)
  let hovBg = stateLayer(theme.bgApp, theme.textMain, 0.08'f32)
  let actBg = stateLayer(theme.bgApp, theme.textMain, 0.16'f32)
  let sh = baseVisualStyle(theme, hovBg, Color(), theme.textMain,
                           500'i32, 0.0'f32, 0.0'f32, theme.radiusMd, pad0)
  let sa = baseVisualStyle(theme, actBg, theme.accent, theme.textMain,
                           500'i32, 0.0'f32, 1.0'f32, theme.radiusMd, pad0)
  var sf = sh
  sf.borderWidth = 2.0'f32
  sf.borderColor = theme.accent
  ## ADR-015 exterior focus outline (non-layout-shifting :focus-visible ring).
  sf.outlineColor = theme.focusRing
  sf.outlineWidth = 2.0'f32
  sf.outlineOffset = 2.0'f32
  result = Widget(id: id, kind: wkButton, fixedW: -1.0'f32, fixedH: -1.0'f32,
    iconSpec: spec, iconSize: iconSize, iconOnly: true,
    styleNormal: sn, styleHover: sh, styleActive: sa, styleFocus: sf,
    hasExplicitStyle: true, cursor: ckPointer, disabled: disabled,
    semLabel: semanticLabel, semHint: tooltip,
    onPress: onPress, onEvent: onEvent, visible: true)
  if spec.source == iksVector:
    result.iconPaths = resolvedIconSpec(result, theme.textMain).paths

proc fallbackIconButton*(id: string; kind: IconKind; semanticLabel: string;
                         tooltip = ""; onPress: proc () {.closure.} = nil;
                         onEvent: proc (ev: UiEvent) {.closure.} = nil;
                         disabled = false; iconSize = 24.0'f32;
                         theme = defaultDarkTheme()): Widget =
  ## Icon-only button with the embedded-vector fallback for `kind`.
  iconButton(id, fallbackIconSpec(kind), semanticLabel, tooltip = tooltip,
             onPress = onPress, onEvent = onEvent, disabled = disabled,
             iconSize = iconSize, theme = theme)

proc buttonWithIcon*(id: string; spec: IconSpec; text = ""; i18nKey = "";
                     variant = bvDefault; disabled = false;
                     onPress: proc () {.closure.} = nil;
                     onEvent: proc (ev: UiEvent) {.closure.} = nil;
                     theme = defaultDarkTheme()): Widget =
  ## catalog.button with a leading icon. Vector specs fill the ADR-014
  ## icon slot, recolored to the variant's foreground (AUDIT #12: primary/
  ## danger icons use onAccent/onDanger, not theme.textMain at 2.66:1).
  ## Glyph/image specs leave iconPaths empty: the button() icon slot is
  ## vector-only, so use row[icon(...), text(...)] for glyph/image icons.
  result = button(id = id, text = text, i18nKey = i18nKey, variant = variant,
                  disabled = disabled, onPress = onPress, onEvent = onEvent,
                  theme = theme)
  if spec.source == iksVector:
    result.iconSpec = spec
    let fg = case variant
             of bvPrimary: theme.onAccent
             of bvDanger: theme.onDanger
             of bvDefault, bvNav, bvGhost: theme.textMain
    result.iconPaths = resolvedIconSpec(result, fg).paths
