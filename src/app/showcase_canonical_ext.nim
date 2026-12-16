## Canonical-kind & parity coverage sections for audit_showcase_main.nim
## (2026-12-16 widget consolidation). Layer 4 (app): pure widget tree
## builders over the native GL platform; no baked IR.

import contracts/nodes
import widgets/widgets
import ./[icon_setup, showcase_3d_ext]

proc buildCanonicalKindsSection*(th: ThemeData; animOn: bool): Widget =
  ## One row per consolidated host: canonical constructor next to its alias
  ## preset, plus all four wkTabBar styles and both animation hosts.
  let cap = proc (id, t: string): Widget = text(id = id, text = t, theme = th)
  let pvPagesA = @[
    container(id = "canonPvA0", bg = th.accent, radius = th.radiusMd, padding = padAll(8.0'f32),
              theme = th, child = text(id = "canonPvA0T", text = "pageView A", color = th.onAccent, theme = th)),
    container(id = "canonPvA1", bg = th.success, radius = th.radiusMd, padding = padAll(8.0'f32),
              theme = th, child = text(id = "canonPvA1T", text = "pageView B", color = th.onAccent, theme = th))]
  let pvPagesB = @[
    container(id = "canonPvB0", bg = th.accent, radius = th.radiusMd, padding = padAll(8.0'f32),
              theme = th, child = text(id = "canonPvB0T", text = "carousel A", color = th.onAccent, theme = th)),
    container(id = "canonPvB1", bg = th.success, radius = th.radiusMd, padding = padAll(8.0'f32),
              theme = th, child = text(id = "canonPvB1T", text = "carousel B", color = th.onAccent, theme = th))]
  showcaseSection("secCanonical", "Canonical kinds & presets (2026-12-16 consolidation)", th, @[
    cap("canonCapInput", "wkTextInput: textInput (canonical) · searchBar (preset)"),
    row(id = "canonInputRow", gap = 12.0'f32, children = @[
      sizedBox(w = 240.0'f32, h = 36.0'f32, child = textInput(id = "canonTi", placeholder = "textInput", theme = th)),
      sizedBox(w = 240.0'f32, h = 36.0'f32, child = searchBar(id = "canonSb", hint = "searchBar", theme = th))]),
    cap("canonCapSlider", "wkSlider: slider (canonical) · rangeSlider (isRange = true preset)"),
    row(id = "canonSliderRow", gap = 12.0'f32, children = @[
      slider(id = "canonSl", minValue = 0.0'f32, maxValue = 100.0'f32, value = 35.0'f32,
             fixedW = 240.0'f32, fixedH = 32.0'f32, theme = th),
      sizedBox(w = 240.0'f32, h = 32.0'f32, child = rangeSlider(id = "canonRng", minValue = 0.0'f32,
                  maxValue = 100.0'f32, lo = 20.0'f32, hi = 75.0'f32, theme = th))]),
    cap("canonCapList", "wkListView: listView (canonical) · virtualList (vertical/clamping preset)"),
    row(id = "canonListRow", gap = 12.0'f32, children = @[
      listView(id = "canonLv", itemCount = 30'i32, rowHeight = 24.0'f32,
               fixedW = 220.0'f32, fixedH = 110.0'f32, theme = th),
      virtualList(id = "canonVl", itemCount = 30'i32, rowHeight = 24.0'f32,
                  fixedW = 220.0'f32, fixedH = 110.0'f32, theme = th)]),
    cap("canonCapPage", "wkPageView: pageView (canonical) · carousel (horizontal/clamping preset)"),
    row(id = "canonPageRow", gap = 12.0'f32, children = @[
      pageView(id = "canonPv", pageIndex = 0'i32, pages = pvPagesA,
               fixedW = 240.0'f32, fixedH = 48.0'f32, theme = th),
      carousel(id = "canonCar", pageIndex = 0'i32, pages = pvPagesB,
               fixedW = 240.0'f32, fixedH = 48.0'f32)]),
    cap("canonCapBtn", "wkButton: buttonWithIcon · iconButton · fallbackIconButton (iconOnly)"),
    row(id = "canonBtnRow", gap = 8.0'f32, children = @[
      buttonWithIcon(id = "canonBwi", spec = resolveIcon(ikCheck), text = "buttonWithIcon",
                     variant = bvPrimary, theme = th),
      iconButton(id = "canonIb", spec = resolveIcon(ikSettings), semanticLabel = "iconButton",
                 tooltip = "wkButton + iconOnly", theme = th),
      fallbackIconButton(id = "canonFib", kind = ikStar, semanticLabel = "fallbackIconButton", theme = th)]),
    cap("canonCapAnim", "wkAnimatedContainer: animatedContainer (canonical) · animatedOpacity (preset)"),
    row(id = "canonAnimRow", gap = 16.0'f32, children = @[
      animatedContainer(id = "canonAc", opacity = (if animOn: 1.0'f32 else: 0.3'f32),
                        duration = 0.4'f32, child = cap("canonAcT", "animatedContainer")),
      animatedOpacity(id = "canonAop", opacity = (if animOn: 1.0'f32 else: 0.3'f32),
                      duration = 0.4'f32, child = cap("canonAopT", "animatedOpacity"))]),
    cap("canonCapTabs", "wkTabBar styles: tabBar tgTabs · navigationBar tgNavBar · segmented tgSegmented · navigationRail tgNavRail"),
    tabBar(id = "canonTabs", labels = @["Alpha", "Beta", "Gamma"], theme = th),
    navigationBar(id = "canonNav", labels = @["Home", "Data", "Text"], theme = th),
    segmented(id = "canonSeg", options = @["Day", "Week", "Month"], theme = th),
    row(id = "canonRailRow", gap = 12.0'f32, children = @[
      sizedBox(w = 150.0'f32, h = 108.0'f32, child = navigationRail(id = "canonRail",
                  labels = @["One", "Two"], fixedW = 150.0'f32, theme = th)),
      cap("canonRailNote", "navigationRail (left) shares the same tab buttons and retained selection")])
  ])

proc buildParityCoverageSection*(th: ThemeData; segIdx: int32): Widget =
  ## Kinds not exercised elsewhere in the showcase: layout parity boxes,
  ## tabView/navigator, pointer & semantics boundaries, image and snapshots.
  let cap = proc (id, t: string): Widget = text(id = id, text = t, theme = th)
  showcaseSection("secParity", "Parity coverage: layout, chrome, pointer, semantics & media", th, @[
    cap("parityCapLayout", "Layout parity kinds (each demo is bounded so it stays compact)"),
    wrap(id = "parityLayoutWrap", gap = 12.0'f32, children = @[
      sizedBox(w = 180.0'f32, h = 64.0'f32, child = constrainedBox(minW = 60.0'f32, maxW = 140.0'f32,
        minH = 32.0'f32, maxH = 48.0'f32, child = container(id = "parityCbChild", bg = th.bgElevated,
          border = th.border, borderWidth = 1.0'f32, radius = th.radiusSm, theme = th,
          child = cap("parityCbTxt", "constrainedBox")))),
      sizedBox(w = 96.0'f32, h = 72.0'f32, child = aspectRatio(ratio = 1.5'f32,
        child = container(id = "parityArChild", bg = th.accent, radius = th.radiusSm, theme = th,
          child = text(id = "parityArTxt", text = "aspectRatio", color = th.onAccent, theme = th)))),
      sizedBox(w = 160.0'f32, h = 40.0'f32, child = fittedBox(fit = bfContain,
        child = chip(id = "parityFitChip", label = "fittedBox (scaled)", theme = th))),
      sizedBox(w = 160.0'f32, h = 64.0'f32, child = fractionallySized(wFactor = 0.5'f32,
        hFactor = 0.5'f32, child = container(id = "parityFrChild", bg = th.success, theme = th))),
      sizedBox(w = 120.0'f32, h = 40.0'f32, child = overflowBox(maxW = 200.0'f32, maxH = 60.0'f32,
        child = chip(id = "parityOvChip", label = "overflowBox can exceed its parent", theme = th))),
      sizedBox(w = 160.0'f32, h = 40.0'f32, child = intrinsicWidthBox(
        child = container(id = "parityIwChild", bg = th.bgElevated, border = th.border,
          borderWidth = 1.0'f32, radius = th.radiusSm, theme = th,
          child = cap("parityIwTxt", "intrinsicWidthBox")))),
      sizedBox(w = 160.0'f32, h = 48.0'f32, child = intrinsicHeightBox(
        child = row(id = "parityIhRow", gap = 6.0'f32, children = @[
          chip(id = "parityIhChip1", label = "intrinsic", theme = th),
          chip(id = "parityIhChip2", label = "height", theme = th)])))
    ]),
    row(id = "parityOffRow", gap = 10.0'f32, children = @[
      offstage(offstage = true, child = button(id = "parityOffBtn", text = "hidden button", theme = th)),
      cap("parityOffNote", "offstage(true): laid out (gap kept), not painted or hit-tested")]),
    row(id = "parityFlexRow", gap = 8.0'f32, fixedW = 520.0'f32, children = @[
      expanded(flex = 1'i32, child = container(id = "parityFlexA", bg = th.accent,
        fixedH = 26.0'f32, radius = th.radiusSm, theme = th)),
      flexible(flex = 2'i32, child = container(id = "parityFlexB", bg = th.success,
        fixedH = 26.0'f32, radius = th.radiusSm, theme = th)),
      expanded(flex = 1'i32, child = container(id = "parityFlexC", bg = th.danger,
        fixedH = 26.0'f32, radius = th.radiusSm, theme = th))]),
    cap("parityCapChrome", "Chrome: tabView follows the segmented selection · navigator emits only its top route"),
    tabView(id = "parityTabView", selectedIndex = segIdx mod 2'i32, pages = @[
      container(id = "parityTv0", padding = padAll(8.0'f32), bg = th.bgElevated,
                radius = th.radiusSm, theme = th, child = cap("parityTv0T", "tabView page 0")),
      container(id = "parityTv1", padding = padAll(8.0'f32), bg = th.bgElevated,
                radius = th.radiusSm, theme = th, child = cap("parityTv1T", "tabView page 1"))]),
    navigator(id = "parityNav", initialRoute = "parityRouteA", pages = @[
      container(id = "parityRouteA", padding = padAll(8.0'f32), bg = th.bgElevated,
                radius = th.radiusSm, theme = th, child = cap("parityRouteAT", "navigator top route: parityRouteA")),
      container(id = "parityRouteB", padding = padAll(8.0'f32), bg = th.bgElevated,
                radius = th.radiusSm, theme = th, child = cap("parityRouteBT", "navigator route: parityRouteB"))]),
    cap("parityCapPtr", "Pointer & semantics boundaries"),
    row(id = "parityPtrRow", gap = 12.0'f32, children = @[
      absorbPointer(id = "parityAbsorb", child = button(id = "parityAbsorbBtn", text = "absorb (no clicks)", theme = th)),
      ignorePointer(id = "parityIgnore", child = button(id = "parityIgnoreBtn", text = "ignore (passes)", theme = th)),
      mergeSemantics(id = "parityMerge", label = "Merged group: two labels",
        children = @[cap("parityMergeA", "merged A"), cap("parityMergeB", "merged B")]),
      excludeSemantics(child = cap("parityExcl", "excluded from a11y"))]),
    cap("parityCapMedia", "Media, custom viewport & string snapshots"),
    row(id = "parityMediaRow", gap = 12.0'f32, children = @[
      imageBox(id = "parityImg", imageId = "pixel_knight_0", fit = bfContain,
               fixedW = 48.0'f32, fixedH = 48.0'f32, semanticLabel = "Pixel knight", theme = th),
      customViewport(id = "parityCv", fixedW = 160.0'f32, fixedH = 48.0'f32,
                     bg = th.bgElevated, border = th.border, theme = th),
      cap("parityCvNote", "customViewport = host rect for custom painters")]),
    row(id = "paritySnapRow", gap = 12.0'f32, children = @[
      snapshotString(id = "paritySnapData", snap = dataSnapshot("Snapshot data: ação ✓"), theme = th),
      snapshotString(id = "paritySnapErr", snap = errorSnapshot[string]("Snapshot error"), theme = th)])
  ])
