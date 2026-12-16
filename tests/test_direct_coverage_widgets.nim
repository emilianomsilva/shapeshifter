## Direct behavioral coverage for widget-layer modules previously exercised
## only through the widgets barrel (part A: catalog/theme/scope/animation/notifier).

import std/[strutils, tables, times]
import contracts/[draw_cmd, events, geometry, i18n_types, layout_ext_types, nodes, style, terminal_types]
import core/[draw_builder, draw_terminal, icon_fallback, interaction, terminal]
import widgets/[catalog_chrome, catalog_icons, catalog_media, catalog_surfaces, catalog_term, terminal_widget,
                scope, scroll_widgets, semantics_widgets, theme_ext, widgets_core]
import ./direct_coverage_widgets_helpers
import ./mocks/mock_backends

proc childById(w: Widget; id: string): Widget =
  if w.id == id: return w
  for c in w.children:
    let found = childById(c, id)
    if found.id.len > 0: return found
  Widget(visible: false)

proc nodeIndex(nodes: openArray[InteractiveNode]; id: string): int =
  result = -1
  for i, n in nodes:
    if n.id == id: return i

proc testCatalogChrome() =
  let th = defaultDarkTheme()
  let bar = appBar("ab", title = "Ação", leading = button(id = "lead", text = "L"),
    actions = @[button(id = "act", text = "A")], bottom = text(id = "bot", text = "B"), theme = th)
  doAssert bar.kind == wkAppBar and bar.text == "Ação" and bar.children.len == 1
  doAssert bar.children[0].kind == wkColumn and bar.children[0].children.len == 2
  let barRow = bar.children[0].children[0]
  doAssert barRow.id == "ab:bar" and barRow.children.len == 4
  let titleW = barRow.children[1]
  doAssert titleW.id == "ab:title" and titleW.styleNormal.fontSize == th.fontSizeTitle and
           titleW.styleNormal.fontWeight == 600'i32
  doAssert bar.styleNormal.hasEdgeBorders and bar.styleNormal.edgeWidths.bottom == 1.0'f32
  let noBottom = appBar("ab2", title = "T", theme = th)
  doAssert noBottom.children.len == 1 and noBottom.children[0].kind == wkRow
  let nav = navigationBar("nav", @["A", "B"], selectedIndex = 1'i32, theme = th)
  doAssert nav.kind == wkTabBar and nav.tabStyle == tgNavBar and nav.hasTabSel and nav.tabSel == 1'i32
  doAssert nav.children[0].children.len == 2 and
           nav.children[0].children[0].variant == bvDefault and
           nav.children[0].children[1].variant == bvPrimary and
           nav.children[0].children[0].semRole == "tab"
  let rail = navigationRail("rail", @["X"], selectedIndex = 0'i32, fixedW = 72.0'f32, theme = th)
  doAssert rail.kind == wkTabBar and rail.tabStyle == tgNavRail and rail.fixedW == 72.0'f32 and
           rail.children[0].kind == wkColumn
  let tb = tabBar("tb", @["A", "B"], selectedIndex = 0'i32, theme = th)
  doAssert tb.kind == wkTabBar and tb.tabStyle == tgTabs and tb.children[0].children.len == 2
  let tv = tabView("tv", 1'i32, @[text(id = "p0", text = "0"), text(id = "p1", text = "1")])
  doAssert tv.kind == wkTabView and tv.children.len == 1 and tv.children[0].id == "p1"
  doAssert tabView("tv2", 9'i32, @[text(id = "p0", text = "0")]).children.len == 0
  let sw = switchCtl("sw", true, label = "Ação", disabled = true, theme = th)
  doAssert sw.kind == wkSwitch and sw.checked and sw.disabled and sw.text == "Ação" and
           sw.fixedH == 28.0'f32
  let ch = chip("ch", "€100", selected = true, theme = th)
  doAssert ch.kind == wkChip and ch.checked and ch.styleNormal.bgColor == th.accent and
           ch.styleNormal.textColor == th.onAccent and ch.styleHover.bgColor == th.accentHover and
           ch.styleFocus.outlineWidth == 2.0'f32
  let pg = progressLinear("pg", 1.5'f32, indeterminate = true, theme = th)
  doAssert pg.kind == wkProgress and pg.progValue == 1.0'f32 and pg.progIndeterminate and
           not pg.circular
  let pc = progressCircular("pc", -1.0'f32, size = 2.0'f32, theme = th)
  doAssert pc.circular and pc.fixedW == 8.0'f32 and pc.progValue == 0.0'f32
  let bd = badge("bd", "3", theme = th)
  doAssert bd.fixedH == 20.0'f32 and bd.text == "3"
  let bon = badgeOn("bon", text(id = "child", text = "C"), "9", theme = th)
  doAssert bon.kind == wkStack and bon.children.len == 2 and
           bon.children[1].kind == wkPositioned and bon.children[1].children[0].kind == wkBadge
  let av = avatar("av", imgId = "pic", initials = "AB", radius = 10.0'f32, theme = th)
  doAssert av.fixedW == 20.0'f32 and av.fixedH == 20.0'f32 and av.imgId == "pic" and av.text == "AB"
  let sb = searchBar("sb", hint = "Buscar", theme = th)
  doAssert sb.kind == wkTextInput and sb.placeholder == "Buscar" and
           sb.placeholderColor == th.textMuted
  let seg = segmented("seg", @["A", "B", "C"], selectedIndex = 1'i32, theme = th)
  doAssert seg.kind == wkTabBar and seg.tabStyle == tgSegmented and
           seg.children.len == 3 and seg.tabSel == 1'i32
  let s0 = seg.children[0].styleNormal
  let s1 = seg.children[1].styleNormal
  let s2 = seg.children[2].styleNormal
  doAssert s0.hasRadii and s0.radii.topLeft == th.radiusMd and s0.radii.topRight == 0.0'f32
  doAssert s2.radii.topRight == th.radiusMd and s2.radii.topLeft == 0.0'f32
  doAssert not s0.hasEdgeBorders and s1.hasEdgeBorders and s1.edgeWidths.left == 0.0'f32
  let rs = rangeSlider("rs", 10.0'f32, 0.0'f32, 99.0'f32, -5.0'f32, step = -2.0'f32,
                       disabled = true, theme = th)
  doAssert rs.kind == wkSlider and rs.isRange and rs.disabled and rs.sliderMin == 10.0'f32 and
           near(rs.sliderMax, 10.0001'f32) and near(rs.rangeLo, 10.0'f32) and
           near(rs.rangeHi, 10.0001'f32) and rs.sliderStep == 0.0'f32
  let rs2 = rangeSlider("rs2", 0.0'f32, 100.0'f32, 80.0'f32, 20.0'f32, theme = th)
  doAssert near(rs2.rangeLo, 20.0'f32) and near(rs2.rangeHi, 80.0'f32) and
           near(rs2.sliderValue, 80.0'f32)

proc testCatalogIconsAndMedia() =
  let th = defaultDarkTheme()
  let searchSpec = fallbackIconSpec(ikSearch)
  doAssert searchSpec.source == iksVector and searchSpec.useCurrentColor and
           searchSpec.paths.len == 2
  doAssert fallbackIconSpec(ikArrowLeft).mirrorRtl and not fallbackIconSpec(ikHome).mirrorRtl
  let w = fallbackIcon("ic", ikSearch, size = 32.0'f32, semanticLabel = "Buscar", theme = th)
  doAssert w.kind == wkIcon and w.iconSize == 32.0'f32 and w.semLabel == "Buscar" and
           w.iconSpec.paths.len == 2
  let red = Color(r: 200'u8, g: 10'u8, b: 20'u8, a: 255'u8)
  let resolved = resolvedIconSpec(w, red)
  doAssert resolved.paths[1].strokeColor == red and w.iconSpec.paths[1].strokeColor != red
  let ib = fallbackIconButton("ib", ikSearch, "Buscar", tooltip = "dica", disabled = true,
    iconSize = 20.0'f32, theme = th)
  doAssert ib.kind == wkButton and ib.iconOnly and ib.semLabel == "Buscar" and ib.semHint == "dica" and
           ib.disabled and ib.iconSize == 20.0'f32 and ib.iconPaths.len == 2 and
           ib.iconPaths[1].strokeColor == th.textMain and ib.styleNormal.bgColor.a == 0'u8
  let glyphSpec = IconSpec(kind: ikSearch, source: iksGlyph, codepoint: int32(ord('A')),
    fontRole: 1, useCurrentColor: true)
  let bwGlyph = buttonWithIcon("bg", glyphSpec, text = "Glyph", theme = th)
  doAssert bwGlyph.kind == wkButton and bwGlyph.iconPaths.len == 0
  let bw = buttonWithIcon("bd", searchSpec, text = "Ação", variant = bvDanger, theme = th)
  doAssert bw.kind == wkButton and bw.iconPaths.len == 2 and
           bw.iconPaths[1].strokeColor == th.onDanger and bw.text == "Ação"
  let sel = selectableText("sel", "Ação €100", i18nKey = "k", theme = th)
  doAssert sel.kind == wkSelectableText and sel.text == "Ação €100" and sel.i18nKey == "k" and
           sel.cursor == ckText and sel.overflowPolicy == opEllipsis
  let tf = textField("tf", label = "Nome", placeholder = "Digite", errorText = "Erro",
    leading = text(id = "lead", text = "L"), trailing = text(id = "trail", text = "T"),
    fixedW = 300.0'f32, disabled = true, theme = th)
  doAssert tf.kind == wkTextField and tf.fixedW == 300.0'f32 and tf.disabled
  let col = tf.children[0]
  doAssert col.kind == wkColumn and col.children.len == 3 and col.children[0].text == "Nome"
  let rowW = col.children[1]
  doAssert rowW.id == "tf:row" and rowW.children.len == 3 and rowW.children[1].kind == wkExpanded
  let inputW = rowW.children[1].children[0]
  doAssert inputW.id == "tf:input" and inputW.styleNormal.borderColor == th.danger
  let helper = col.children[2]
  doAssert helper.id == "tf:helper" and helper.text == "Erro" and
           helper.styleNormal.textColor == th.danger
  let tf2 = textField("tf2", helper = "Ajuda", theme = th)
  doAssert tf2.children[0].children.len == 2 and
           tf2.children[0].children[1].styleNormal.textColor == th.textMuted
  let img = imageWidget("img", "pic", w = 40.0'f32, h = 30.0'f32, fit = bfCover,
    semanticLabel = "Foto", theme = th)
  doAssert img.kind == wkImage and img.imgId == "pic" and img.fixedW == 40.0'f32 and
           img.fixedH == 30.0'f32 and img.fit == bfCover and img.semLabel == "Foto"
  let box = imageBox("box", "pic2", fit = bfContain, fixedW = 10.0'f32, fixedH = 20.0'f32,
    semanticLabel = "B", theme = th)
  doAssert box.kind == wkImage and box.imgId == "pic2" and box.fit == bfContain and
           box.fixedW == 10.0'f32 and box.fixedH == 20.0'f32

proc testCatalogSurfaces() =
  let th = defaultDarkTheme()
  var clicked = 0
  proc onLt() {.closure.} = inc clicked
  let lt = listTile("lt", "Título", subtitle = "Sub", onPress = onLt, theme = th)
  doAssert lt.kind == wkListTile and lt.text == "Título" and lt.cursor == ckPointer
  lt.onPress()
  doAssert clicked == 1
  let ltRow = lt.children[0]
  doAssert ltRow.children.len == 2 and ltRow.children[0].children.len == 2 and
           ltRow.children[0].children[0].styleNormal.fontWeight == 600'i32 and
           ltRow.children[0].children[1].styleNormal.textColor == th.textMuted
  let cardW = card("card", text(id = "body", text = "B"), theme = th)
  doAssert cardW.kind == wkCard and cardW.children.len == 1 and
           cardW.children[0].kind == wkPadding and cardW.children[0].padding.left == 16.0'f32 and
           cardW.styleNormal.shadow.blurRadius > 0.0'f32
  let et = expansionTile("et", text(id = "hdr", text = "H"), text(id = "body", text = "B"),
    initiallyExpanded = true, theme = th)
  doAssert et.kind == wkExpansionTile and et.expandedInit and et.hasExpandedInit and
           et.children.len == 2
  let stp = stepper("stp", @["Ação", "B", "C"], currentStep = 1'i32, theme = th)
  doAssert stp.kind == wkStepper and stp.children.len == 3
  doAssert stp.children[0].children[0].text == "✓ 1. Ação"
  doAssert stp.children[1].children[0].text == "● 2. B" and
           stp.children[1].children[0].styleNormal.fontWeight == 700'i32
  doAssert stp.children[2].children[0].text == "○ 3. C" and
           stp.children[2].children[0].styleNormal.textColor == th.textMuted
  let car = carousel("car", 1'i32, @[text(id = "c0", text = "0"), text(id = "c1", text = "1")])
  doAssert car.kind == wkPageView and car.listItemCount == 2'i32 and car.children.len == 1 and
           car.children[0].id == "c1"
  doAssert carousel("car2", 5'i32, @[text(id = "c0", text = "0")]).children.len == 0
  doAssert daysInMonth(2024'i32, 2'i32) == 29'i32 and daysInMonth(2000'i32, 2'i32) == 29'i32 and
           daysInMonth(1900'i32, 2'i32) == 28'i32 and daysInMonth(2023'i32, 4'i32) == 30'i32 and
           daysInMonth(2023'i32, 13'i32) == 31'i32 and daysInMonth(2023'i32, 0'i32) == 31'i32
  doAssert firstWeekday(2024'i32, 1'i32) == 1'i32 and firstWeekday(2000'i32, 1'i32) == 6'i32
  let dp = datePicker("dp", 2024'i32, 2'i32, 30'i32, theme = th)
  doAssert dp.kind == wkDatePicker
  doAssert childById(dp, "dp:hdr").text == "February 2024"
  doAssert childById(dp, "dp:wd:Su").text == "Su"
  doAssert childById(dp, "dp:day:29").variant == bvPrimary and
           childById(dp, "dp:day:28").variant == bvDefault
  let tp = timePicker("tp", 99'i32, 59'i32, theme = th)
  doAssert tp.kind == wkTimePicker
  doAssert childById(tp, "tp:val").text == "23:59"
  doAssert childById(tp, "tp:hour:23").variant == bvPrimary and
           childById(tp, "tp:min:55").kind == wkButton and
           childById(tp, "tp:min:50").variant == bvDefault
  doAssert childById(timePicker("tp2", -5'i32, -5'i32, theme = th), "tp2:val").text == "00:00"

proc testWidgetsCoreScrollSemantics() =
  let th = defaultDarkTheme()
  let lv = listView("lv", -5'i32, rowHeight = 2.0'f32, axis = axHorizontal,
    physics = spBouncing, fixedW = 100.0'f32, theme = th)
  doAssert lv.kind == wkListView and lv.listItemCount == 0'i32 and
           lv.listRowHeight == 16.0'f32 and lv.axis == axHorizontal and
           lv.scrollPhys == spBouncing and lv.fixedW == 100.0'f32
  let gv = gridView("gv", 30'i32, 0'i32, childAspect = 0.0'f32, spacing = -4.0'f32, theme = th)
  doAssert gv.kind == wkGridView and gv.listItemCount == 30'i32 and gv.crossCount == 1'i32 and
           gv.childAspect >= 0.05'f32 and gv.crossSpacing == 0.0'f32 and gv.gap == 0.0'f32
  let pv = pageView("pv", 1'i32, @[text(id = "a", text = "A"), text(id = "b", text = "B")],
    theme = th)
  doAssert pv.kind == wkPageView and pv.listItemCount == 2'i32 and pv.children.len == 1 and
           pv.children[0].id == "b"
  doAssert pageView("pv2", -1'i32, @[text(id = "a", text = "A")], theme = th).children.len == 0
  let sc = singleChildScroll("sc", text(id = "c", text = "C"), axis = axHorizontal,
    physics = spNeverScroll, fixedH = 120.0'f32, theme = th)
  doAssert sc.kind == wkSingleChildScroll and sc.children.len == 1 and
           sc.children[0].id == "c" and sc.axis == axHorizontal and
           sc.scrollPhys == spNeverScroll and sc.fixedH == 120.0'f32
  let child = text(id = "txt", text = "Olá")
  let sem = semantics("sem", child, label = "Rótulo", hint = "Dica", value = "Valor")
  doAssert sem.kind == wkSemantics and sem.children.len == 1 and sem.children[0].id == "txt"
  doAssert sem.children[0].semLabel == "Rótulo" and sem.children[0].semHint == "Dica" and
           sem.children[0].semValue == "Valor"
  let semKeep = semantics("sem2", child)
  doAssert semKeep.children[0].semLabel == "" and semKeep.children[0].semHint == ""
  let merged = mergeSemantics("m", "Grupo", @[text(id = "a", text = "A"),
                                               text(id = "b", text = "B")])
  doAssert merged.kind == wkColumn and merged.semLabel == "Grupo" and merged.children.len == 2
  let ex = excludeSemantics(child)
  doAssert ex.id == "txt" and ex.semExcluded
  let meas = makeMockTextMeasurer()
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(row(id = "barrel", gap = 4.0'f32, children = @[
    text(id = "bt", text = "Ação"), button(id = "bb", text = "OK")]),
    200.0'f32, 60.0'f32, retained, nodes, input, evs, meas)
  doAssert nodeIndex(nodes, "bt") >= 0 and nodeIndex(nodes, "bb") >= 0
  var router = initWidgetEventRouter()
  var hits = 0
  router.registerEvent("bb", evClick, proc (ev: UiEvent) {.closure.} = inc hits)
  doAssert router.dispatchEvent(UiEvent(kind: evClick, targetId: "bb")) and hits == 1
  proc onTapGd() {.closure.} = inc hits
  let gd = gestureDetector("gd", child = text(id = "gchild", text = "G"), onTap = onTapGd)
  doAssert gd.kind == wkGestureDetector and gd.children.len == 1

proc testThemeExtAndScope() =
  let th = defaultDarkTheme()
  var vals = initTable[string, Color]()
  let v1 = withExtColor(vals, "brand", Ink)
  doAssert vals.len == 0 and extColor(v1, "brand", Paper) == Ink and
           extColor(v1, "missing", Paper) == Paper and v1.len == 1
  let csDark = colorSchemeFromSeed(defaultSeedColor(), true)
  let csDark2 = colorSchemeFromSeed(defaultSeedColor(), true)
  let csLight = colorSchemeFromSeed(defaultSeedColor(), false)
  doAssert csDark == csDark2 and csDark.surface != csLight.surface and
           csDark.onPrimary.a == 255'u8 and defaultSeedColor().a == 255'u8
  let applied = applyColorScheme(csLight, th)
  doAssert applied.bgApp == csLight.background and applied.accent == csLight.primary and
           applied.danger == csLight.error and applied.textMain == csLight.onSurface and
           applied.selectionColor.a == 90'u8 and applied.surfaceLow != th.surfaceLow
  let zeroApplied = applyColorScheme(csDark, ThemeData())
  doAssert zeroApplied.radiusLg == 16.0'f32 and zeroApplied.radiusXl == 28.0'f32
  let tt = defaultTextTheme(th)
  doAssert "displayLarge" in tt and "bodyLarge" in tt and "labelSmall" in tt and
           tt["displayLarge"].fontWeight == 700'i32 and tt["bodyLarge"].fontSize == 16.0'f32 and
           near(tt["bodyLarge"].lineHeight, 20.0'f32)
  var sc = defaultScope()
  doAssert not sc.hasTheme and not sc.hasDirection and sc.direction == ldLtr and
           sc.textScale == 1.0'f32 and sc.generation == 0'i32
  let light = defaultLightTheme()
  let sc2 = scopeWithTheme(sc, light)
  doAssert sc2.hasTheme and sc2.generation == 1'i32 and sc.generation == 0'i32
  doAssert themeOf(sc, th) == th and themeOf(sc2, th) == light
  let sc3 = scopeWithWindow(sc2, -5.0'f32, 300.0'f32)
  doAssert sc3.winW == 0.0'f32 and sc3.winH == 300.0'f32 and sc3.generation == sc2.generation
  let sc4 = scopeWithDirection(sc3, ldRtl)
  doAssert sc4.hasDirection and sc4.direction == ldRtl and sc4.generation == sc2.generation
  doAssert effectiveFontSize(sc, 10.0'f32) == 10.0'f32 and
           effectiveFontSize(InheritedScope(textScale: 0.0'f32), 10.0'f32) == 1.0'f32
  doAssert stateKey("page", "home") == "page/home"
  var retained = initRetainedStore()
  tagFocusGroup("g1", "grp", retained, ownerScope = "scopeA")
  doAssert "g1" in retained and retained["g1"].focusGroupR == "grp" and
           retained["g1"].ownerScope == "scopeA" and retained["g1"].seenInFrame
  tagFocusGroup("g1", "", retained)
  doAssert retained["g1"].focusGroupR == "grp"
  var fired = 0
  var st = retained["g1"]
  st.unmountHook = proc () {.closure.} = inc fired
  retained["g1"] = st
  fireUnmountFor(retained, "g1")
  fireUnmountFor(retained, "missing")
  doAssert fired == 1 and "g1" in retained


proc testTerminalWidgetFakePty() =
  ## ADR-019 T3: wkTerminal with a scripted fake PTY (no real process):
  ## lazy spawn on visible mount, chunk feed, key encoding to writes.
  var live = false
  var polls = 0
  var spawnedArgv: seq[string] = @["unset"]
  var spawnedCols = 0'i32
  var writes: seq[string] = @[]
  let ops = TerminalPtyOps(
    spawn: proc (argv: openArray[string]; cwd: string;
                 cols, rows: int32): int32 {.gcsafe, raises: [].} =
      live = true
      spawnedArgv = @argv
      spawnedCols = cols
      7'i32,
    write: proc (id: int32; data: string) {.gcsafe, raises: [].} =
      writes.add(data),
    resize: proc (id: int32; cols, rows: int32) {.gcsafe, raises: [].} =
      discard cols; discard rows,
    kill: proc (id: int32) {.gcsafe, raises: [].} =
      live = false,
    poll: proc (): seq[PtyDataChunk] {.gcsafe, raises: [].} =
      if live:
        inc polls
        @[(7'i32, (if polls == 1: "héllo-pty\r\n$ " else: "stress-line\r\n"))]
      else:
        @[]
  )
  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()
  let tree = terminalView(id = "term1", fixedW = 400.0'f32, fixedH = 200.0'f32, theme = th)
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState(focusedId: "term1")
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 800.0'f32, 600.0'f32, retained, nodes, input, evs, meas, theme = th)
  let nIdx = findNodeIndex(nodes, "term1")
  doAssert nIdx >= 0 and nodes[nIdx].kind == nkTerminal
  var termEvents: seq[UiEvent] = @[]
  var hosts = stepTerminalWidgets(nodes, retained, input,
    [TextInputEvent(textInput: "ls\n")], ops, ClipboardOps(), 0.016'f32, meas, termEvents)
  doAssert "term1" in hosts and hosts["term1"].spawned and hosts["term1"].alive
  doAssert spawnedArgv.len == 0 and spawnedCols > 10'i32
  doAssert writes == @["ls\n"]
  # Second frame: PTY chunk (shell output) is polled and fed into the grid.
  hosts = stepTerminalWidgets(nodes, retained, input,
    [TextInputEvent()], ops, ClipboardOps(), 0.016'f32, meas, termEvents)
  doAssert hosts["term1"].rowText(0'i32) == "héllo-pty"
  # Third frame: Enter key encodes to CR.
  discard stepTerminalWidgets(nodes, retained, input,
    [TextInputEvent(keyAction: kaEnter)], ops, ClipboardOps(), 0.016'f32, meas, termEvents)
  doAssert writes == @["ls\n", "\r"]
  # Frame stress: 200 step+draw cycles with continuous PTY output.
  var screen = ScreenIR(schemaVersion: "1.0.0", screenId: "stress",
                        refW1: 800.0'f32, refH1: 600.0'f32, nodes: nodes)
  var frameCmds: seq[DrawCmd] = @[]
  let stressStart = epochTime()
  for _ in 0 ..< 200:
    hosts = stepTerminalWidgets(nodes, retained, input,
      [TextInputEvent()], ops, ClipboardOps(), 0.016'f32, meas, termEvents)
    screen.nodes = nodes
    buildFrameDrawCmds(screen, input, initTable[string, seq[string]](), meas, frameCmds,
                       800.0'f32, 600.0'f32, initTable[string, DocViewHost](), hosts)
  let stressMs = (epochTime() - stressStart) * 1000.0
  echo "  terminal frame stress: 200 frames in ", int(stressMs), " ms, last frame cmds=", frameCmds.len
  doAssert stressMs < 5000.0 and frameCmds.len > 0
  var sawStressText = false
  for c in frameCmds:
    case c.kind
    of cmdText:
      if "stress-line" in c.text:
        sawStressText = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawStressText

proc testTerminalMonoCellWidth() =
  ## Regression: terminal cell geometry must use the monospace face advance
  ## (measure mono=true), not the proportional UI width, so glyphs sit flush.
  let dualMeas: TextMeasurer = proc (text: string; fontSize: float32;
                                     fontWeight: int32; mono: bool): float32 =
    discard fontSize; discard fontWeight
    float32(text.len) * (if mono: 8.0'f32 else: 20.0'f32)
  let th = defaultDarkTheme()
  let ops = TerminalPtyOps(
    spawn: proc (argv: openArray[string]; cwd: string;
                 cols, rows: int32): int32 {.gcsafe, raises: [].} =
      discard argv; discard cwd; discard cols; discard rows
      9'i32)
  let tree = terminalView(id = "termMono", fixedW = 400.0'f32,
                          fixedH = 120.0'f32, fontSize = 14.0'f32, theme = th)
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  var input = UiInputState(focusedId: "termMono")
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(tree, 800.0'f32, 600.0'f32, retained, nodes, input, evs, dualMeas, theme = th)
  let nIdx = findNodeIndex(nodes, "termMono")
  doAssert nIdx >= 0 and nodes[nIdx].kind == nkTerminal
  var termEvents: seq[UiEvent] = @[]
  let hosts = stepTerminalWidgets(nodes, retained, input, [TextInputEvent()],
    ops, ClipboardOps(), 0.016'f32, dualMeas, termEvents)
  doAssert "termMono" in hosts and hosts["termMono"].spawned
  let host = hosts["termMono"]
  let pad = nodes[nIdx].styleNormal.padding
  let availW = nodes[nIdx].rect.w - pad.left - pad.right
  doAssert host.cols == max(1'i32, int32(availW / 8.0'f32))
  host.feedTerminalBytes("AB")
  host.cursorX = 3'i32
  var cmds: seq[DrawCmd] = @[]
  emitTerminalDrawCmds(host, nodes[nIdx], nodes[nIdx].styleNormal, 1.0'f32,
                       true, dualMeas, cmds)
  var sawCursor = false
  for c in cmds:
    case c.kind
    of cmdRect:
      if c.borderWidth == 1.0'f32:
        sawCursor = true
        let baseX = nodes[nIdx].rect.x + pad.left
        doAssert abs(c.rect.x - (baseX + 3.0'f32 * 8.0'f32)) < 0.01'f32
        doAssert abs(c.rect.w - 8.0'f32) < 0.01'f32
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage,
       cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawCursor

proc runDirectCoverageWidgetsTests*() =
  testCatalogChrome()
  testCatalogIconsAndMedia()
  testCatalogSurfaces()
  testWidgetsCoreScrollSemantics()
  testThemeExtAndScope()
  runDirectCoverageWidgetsTail()
  testTerminalWidgetFakePty()
  testTerminalMonoCellWidth()
  echo "test_direct_coverage_widgets.nim passed (direct widgets coverage A)."

when isMainModule:
  runDirectCoverageWidgetsTests()
