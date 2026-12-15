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
  if obj.hasKey("danger"): result.danger = parseJsonColorObj(obj["danger"], result.danger)
  if obj.hasKey("dangerHover"): result.dangerHover = parseJsonColorObj(obj["dangerHover"], result.dangerHover)
  if obj.hasKey("dangerActive"): result.dangerActive = parseJsonColorObj(obj["dangerActive"], result.dangerActive)
  if obj.hasKey("onAccent"): result.onAccent = parseJsonColorObj(obj["onAccent"], result.onAccent)
  if obj.hasKey("onDanger"): result.onDanger = parseJsonColorObj(obj["onDanger"], result.onDanger)
  if obj.hasKey("onSuccess"): result.onSuccess = parseJsonColorObj(obj["onSuccess"], result.onSuccess)
  if obj.hasKey("onWarning"): result.onWarning = parseJsonColorObj(obj["onWarning"], result.onWarning)
  if obj.hasKey("onInfo"): result.onInfo = parseJsonColorObj(obj["onInfo"], result.onInfo)
  if obj.hasKey("focusRing"): result.focusRing = parseJsonColorObj(obj["focusRing"], result.focusRing)
  ## AUDIT §4.1: tonal elevation ramp tokens were dead (never parsed).
  if obj.hasKey("surfaceLow"): result.surfaceLow = parseJsonColorObj(obj["surfaceLow"], result.surfaceLow)
  if obj.hasKey("surfaceBase"): result.surfaceBase = parseJsonColorObj(obj["surfaceBase"], result.surfaceBase)
  if obj.hasKey("surfaceHigh"): result.surfaceHigh = parseJsonColorObj(obj["surfaceHigh"], result.surfaceHigh)
  if obj.hasKey("surfaceHighest"): result.surfaceHighest = parseJsonColorObj(obj["surfaceHighest"], result.surfaceHighest)
  if obj.hasKey("success"): result.success = parseJsonColorObj(obj["success"], result.success)
  if obj.hasKey("successHover"): result.successHover = parseJsonColorObj(obj["successHover"], result.successHover)
  if obj.hasKey("warning"): result.warning = parseJsonColorObj(obj["warning"], result.warning)
  if obj.hasKey("warningHover"): result.warningHover = parseJsonColorObj(obj["warningHover"], result.warningHover)
  if obj.hasKey("info"): result.info = parseJsonColorObj(obj["info"], result.info)
  if obj.hasKey("infoHover"): result.infoHover = parseJsonColorObj(obj["infoHover"], result.infoHover)
  if obj.hasKey("fontFamily"):
    let f = obj["fontFamily"].getStr("").strip()
    if f.len > 0: result.fontFamily = f
  if obj.hasKey("fontSizeBase") and obj["fontSizeBase"].kind in {JInt, JFloat}:
    result.fontSizeBase = clamp(float32(obj["fontSizeBase"].getFloat()), 10.0'f32, 32.0'f32)
  if obj.hasKey("fontSizeTitle") and obj["fontSizeTitle"].kind in {JInt, JFloat}:
    result.fontSizeTitle = clamp(float32(obj["fontSizeTitle"].getFloat()), 12.0'f32, 48.0'f32)
  if obj.hasKey("radiusSm") and obj["radiusSm"].kind in {JInt, JFloat}:
    result.radiusSm = clamp(float32(obj["radiusSm"].getFloat()), 0.0'f32, 24.0'f32)
  if obj.hasKey("spacingMd") and obj["spacingMd"].kind in {JInt, JFloat}:
    result.spacingMd = clamp(float32(obj["spacingMd"].getFloat()), 0.0'f32, 64.0'f32)
  if obj.hasKey("radiusMd") and obj["radiusMd"].kind in {JInt, JFloat}:
    result.radiusMd = clamp(float32(obj["radiusMd"].getFloat()), 0.0'f32, 24.0'f32)
  if obj.hasKey("radiusLg") and obj["radiusLg"].kind in {JInt, JFloat}:
    result.radiusLg = clamp(float32(obj["radiusLg"].getFloat()), 0.0'f32, 40.0'f32)
  if obj.hasKey("radiusXl") and obj["radiusXl"].kind in {JInt, JFloat}:
    result.radiusXl = clamp(float32(obj["radiusXl"].getFloat()), 0.0'f32, 40.0'f32)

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
                      pad = EdgeInsets(); align = taLeft;
                      monospace = false): VisualStyle =
  let fs = if fontSize > 0.0'f32: fontSize else: t.fontSizeBase
  let rad = if radius >= 0.0'f32: radius else: t.radiusMd
  VisualStyle(
    bgColor: bg, borderColor: brd, textColor: fg, selectionColor: t.selectionColor,
    borderWidth: borderW, radius: rad, fontSize: fs, lineHeight: fs * 1.25'f32,
    fontWeight: fontWeight, monospace: monospace, opacity: 1.0'f32, padding: pad, textAlign: align
  )

proc shadowForElevation*(level: int32): BoxShadow =
  ## Deterministic elevation shadows (levels 0..3, higher clamps to 3).
  if level <= 0'i32:
    BoxShadow(color: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8), offsetX: 0.0'f32,
              offsetY: 0.0'f32, blurRadius: 0.0'f32, spreadRadius: 0.0'f32, inset: false)
  elif level == 1'i32:
    BoxShadow(color: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 70'u8), offsetX: 0.0'f32,
              offsetY: 2.0'f32, blurRadius: 8.0'f32, spreadRadius: 0.0'f32, inset: false)
  elif level == 2'i32:
    BoxShadow(color: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 90'u8), offsetX: 0.0'f32,
              offsetY: 4.0'f32, blurRadius: 16.0'f32, spreadRadius: 0.0'f32, inset: false)
  else:
    BoxShadow(color: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 110'u8), offsetX: 0.0'f32,
              offsetY: 8.0'f32, blurRadius: 24.0'f32, spreadRadius: 0.0'f32, inset: false)

proc withElevation*(st: VisualStyle; level: int32): VisualStyle {.inline.} =
  var r = st
  r.shadow = shadowForElevation(level)
  r

func linearChannel(chan: uint8): float32 {.inline.} =
  let c01 = float32(chan) / 255.0'f32
  if c01 <= 0.03928'f32: c01 / 12.92'f32
  else: float32(pow(float64((c01 + 0.055'f32) / 1.055'f32), 2.4))

func relativeLuminance(c: Color): float32 {.inline.} =
  0.2126'f32 * linearChannel(c.r) + 0.7152'f32 * linearChannel(c.g) +
    0.0722'f32 * linearChannel(c.b)

proc contrastRatio*(a: Color; b: Color): float32 =
  ## WCAG 2.x contrast ratio (1.0 .. 21.0); alpha ignored.
  let la = relativeLuminance(a)
  let lb = relativeLuminance(b)
  let hi = max(la, lb)
  let lo = min(la, lb)
  (hi + 0.05'f32) / (lo + 0.05'f32)

proc stateLayer*(base: Color; overlay: Color; alpha01: float32): Color =
  ## Alpha-blend `overlay` over `base` by `alpha01` (0..1, clamped);
  ## result keeps `base.a` so the blended color is opaque over `base`.
  let t = clamp(alpha01, 0.0'f32, 1.0'f32)
  let inv = 1.0'f32 - t
  Color(
    r: uint8(clamp(round(float32(base.r) * inv + float32(overlay.r) * t), 0.0'f32, 255.0'f32)),
    g: uint8(clamp(round(float32(base.g) * inv + float32(overlay.g) * t), 0.0'f32, 255.0'f32)),
    b: uint8(clamp(round(float32(base.b) * inv + float32(overlay.b) * t), 0.0'f32, 255.0'f32)),
    a: base.a)

proc defaultFallbackVisualStyle*(): VisualStyle =
  baseVisualStyle(defaultDarkTheme(), Color(), Color(), rgbC(237, 242, 247),
                  500'i32, 14.0'f32, 0.0'f32, 0.0'f32)

proc buttonThemeStyles*(t: ThemeData; variant: ButtonVariant): tuple[norm, hov, act: VisualStyle] =
  let pad = EdgeInsets(top: 8.0'f32, right: 16.0'f32, bottom: 8.0'f32, left: 16.0'f32)
  case variant
  of bvDefault:
    ## AUDIT §4.2: hover is an alpha state layer over the normal fill (the old
    ## code used the border color as a solid hover fill).
    (baseVisualStyle(t, t.bgElevated, t.border, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, stateLayer(t.bgElevated, t.textMain, 0.08'f32), t.accent, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, stateLayer(t.bgElevated, t.textMain, 0.16'f32), t.accentActive, t.textMain, 600'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))
  of bvPrimary:
    ## AUDIT §4.2: normal/hover/active are three distinct AA fills.
    let fg = t.onAccent
    (baseVisualStyle(t, t.accent, t.accent, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.accentHover, t.accentHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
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
    let fg = t.onDanger
    (baseVisualStyle(t, t.danger, t.dangerHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.dangerHover, t.dangerHover, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter),
     baseVisualStyle(t, t.dangerActive, t.dangerActive, fg, 700'i32, 0.0'f32, 1.0'f32, t.radiusMd, pad, taCenter))

proc isDangerRedFill(c: Color): bool {.inline.} =
  c.a > 128'u8 and int(c.r) > int(c.g) + 55 and int(c.r) > int(c.b) + 55

proc isSaturatedBrandFill(c: Color): bool {.inline.} =
  c.a > 128'u8 and not isDangerRedFill(c) and (abs(int(c.g) - int(c.r)) > 36 or abs(int(c.b) - int(c.r)) > 48)

proc remapStyleForTheme(st: var VisualStyle; th: ThemeData; hoverShift, activeShift: bool) =
  st.selectionColor = th.selectionColor
  if isDangerRedFill(st.bgColor):
    st.bgColor = if activeShift: th.dangerActive elif hoverShift: th.dangerHover else: th.danger
    if st.borderWidth > 0.0'f32: st.borderColor = th.dangerHover
    st.textColor = th.onDanger
  elif isSaturatedBrandFill(st.bgColor):
    st.bgColor = if activeShift: th.accentActive elif hoverShift: th.accentHover else: th.accent
    if st.borderWidth > 0.0'f32: st.borderColor = th.accent
    st.textColor = th.onAccent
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

proc remapThemeForeground(c: Color; th: ThemeData): Color =
  ## Maps baked/theme-colored span text toward the active ThemeData palette.
  if c.a < 16'u8: return th.textMain
  if isDangerRedFill(c): return th.danger
  if isSaturatedBrandFill(c):
    if int(c.g) > int(c.r) + 24 and int(c.g) > int(c.b) + 8: return th.success
    return th.accent
  if int(c.r) > int(c.b) + 48 and int(c.g) > int(c.b) + 24: return th.warning
  result = th.textMain

proc reskinSpans*(spans: var seq[RichSpan]; th: ThemeData) =
  ## Reskins rich-text span colors and code/explicit pills to theme tokens.
  for i in 0 ..< spans.len:
    if spans[i].hasColor:
      spans[i].color = remapThemeForeground(spans[i].color, th)
    if spans[i].code:
      spans[i].hasBgColor = true
      spans[i].bgColor = th.bgElevated
    elif spans[i].hasBgColor:
      if isDangerRedFill(spans[i].bgColor): spans[i].bgColor = th.danger
      elif isSaturatedBrandFill(spans[i].bgColor): spans[i].bgColor = th.accent
      else: spans[i].bgColor = th.bgElevated

proc reskinDocStyle(st: VisualStyle; th: ThemeData; bg: Color): VisualStyle =
  result = st
  result.selectionColor = th.selectionColor
  result.textColor = if st.textColor.a > 0'u8: remapThemeForeground(st.textColor, th)
                     else: th.textMain
  if st.bgColor.a > 0'u8: result.bgColor = bg
  if st.borderColor.a > 0'u8: result.borderColor = th.border
  if st.hasEdgeBorders:
    if st.edgeColors.top.a > 0'u8: result.edgeColors.top = th.border
    if st.edgeColors.right.a > 0'u8: result.edgeColors.right = th.border
    if st.edgeColors.bottom.a > 0'u8: result.edgeColors.bottom = th.border
    if st.edgeColors.left.a > 0'u8: result.edgeColors.left = th.border

proc reskinDocStyles*(styles: DocStyles; th: ThemeData): DocStyles =
  ## Reskins a document style policy (body/heading/code/quote + table/rule).
  result = styles
  result.body = reskinDocStyle(styles.body, th, th.bgSurface)
  result.heading = reskinDocStyle(styles.heading, th, th.bgSurface)
  result.code = reskinDocStyle(styles.code, th, th.bgElevated)
  result.quote = reskinDocStyle(styles.quote, th, th.bgSurface)
  if styles.hasBorderColor: result.borderColor = th.border
  if styles.hasTableHeaderBg: result.tableHeaderBg = th.bgElevated
  if styles.hasRuleColor: result.ruleColor = th.border

proc reskinDocBlocks*(blocks: seq[DocBlock]; th: ThemeData): seq[DocBlock] =
  ## Reskins inline span colors across document blocks and table cells.
  result = @[]
  for blk in blocks:
    var b = blk
    reskinSpans(b.spans, th)
    for ri in 0 ..< b.rows.len:
      for ci in 0 ..< b.rows[ri].cells.len:
        reskinSpans(b.rows[ri].cells[ci], th)
    result.add(b)

