proc buildTree(app: ShowcaseApp): Widget =
  let th = app.themeOf()
  let stext = proc (id, t: string): Widget = text(id = id, text = t, theme = th)
  var page: seq[Widget] = @[]
  # --- Buttons & icons ---
  page.add(section(app, "secButtons", "Buttons & icons", @[
    row(id = "btnRow", gap = 8.0'f32, children = @[
      button(id = "btnDefault", text = "Default", theme = th,
             onPress = proc () {.closure.} = inc app.counter; app.statusText = "Default clicked x" & $app.counter),
      button(id = "btnPrimary", text = "Primary", variant = bvPrimary, theme = th),
      button(id = "btnDanger", text = "Danger", variant = bvDanger, theme = th),
      button(id = "btnGhost", text = "Ghost", variant = bvGhost, theme = th),
      button(id = "btnNav", text = "Nav", variant = bvNav, theme = th)]),
    row(id = "btnIconRow", gap = 8.0'f32, children = @[
      buttonWithIcon(id = "btnWithIcon1", spec = resolveIcon(ikCheck), text = "Checked", variant = bvPrimary, theme = th),
      buttonWithIcon(id = "btnWithIcon2", spec = resolveIcon(ikSearch), text = "Search", theme = th),
      buttonWithIcon(id = "btnIconOnly", spec = fallbackIconSpec(ikSettings), theme = th),
      iconButton(id = "btnTheme", spec = resolveIcon(ikSettings), semanticLabel = "Toggle theme",
                 tooltip = "Toggle light/dark", theme = th,
                 onPress = proc () {.closure.} = app.useLight = not app.useLight),
      badgeOn(id = "badgedMail", child = fallbackIconButton(id = "mailBtn", kind = ikMail,
                      semanticLabel = "Mail", theme = th), label = "3", theme = th)]),
    row(id = "iconRow", gap = 12.0'f32, children = @[
      fallbackIcon(id = "icFav", kind = ikFavorite, size = 28.0'f32, theme = th),
      fallbackIcon(id = "icPhone", kind = ikPhone, size = 28.0'f32, theme = th),
      fallbackIcon(id = "icRefresh", kind = ikRefresh, size = 28.0'f32, theme = th),
      fallbackIcon(id = "icGear", kind = ikSettings, size = 32.0'f32, theme = th),
      stext("iconNote", "embedded vectors (heart/phone/refresh fixed) · toolbar icons resolve OS-first")])
  ]))
  # --- Forms ---
  page.add(section(app, "secForms", "Forms & progress (indeterminate animates!)", @[
    row(id = "formRow", gap = 16.0'f32, children = @[
      checkbox(id = "chk1", checked = true, label = "Checked ação", theme = th),
      radio(id = "rad1", checked = true, label = "Radio A", group = "grp", theme = th),
      radio(id = "rad2", label = "Radio B", group = "grp", theme = th),
      switchCtl(id = "sw1", on = true, label = "Switch", theme = th)]),
    slider(id = "sld1", minValue = 0.0'f32, maxValue = 100.0'f32, value = 40.0'f32,
           fixedW = 300.0'f32, fixedH = 36.0'f32, theme = th),
    sizedBox(w = 300.0'f32, h = 36.0'f32, child = rangeSlider(id = "rng1", minValue = 0.0'f32,
                maxValue = 100.0'f32, lo = 20.0'f32, hi = 80.0'f32, theme = th)),
    row(id = "selRow", gap = 12.0'f32, children = @[
      select(id = "sel1", options = @["Alpha", "Beta €100", "Gamma", "Delta über"],
             selectedIndex = 1'i32, fixedW = 220.0'f32, fixedH = 36.0'f32, theme = th),
      stext("selNote", "open the dropdown: themed popup + shadow + checkmark")]),
    row(id = "progRow", gap = 16.0'f32, children = @[
      progressLinear(id = "pl1", value = 0.65'f32, fixedW = 220.0'f32, theme = th),
      progressLinear(id = "plInd", value = 0.0'f32, indeterminate = true, fixedW = 220.0'f32, theme = th)]),
    row(id = "progRow2", gap = 16.0'f32, children = @[
      progressCircular(id = "pc1", value = 0.5'f32, size = 44.0'f32, theme = th),
      progressCircular(id = "pcInd", value = 0.0'f32, indeterminate = true, size = 44.0'f32, theme = th),
      stext("progNote", "determinate (left) vs spinning indeterminate (right)")])
  ]))
  # --- Text ---
  page.add(section(app, "secText", "Text input, areas & rich text", @[
    textField(id = "tf1", label = "Name (ação)", placeholder = "Type here…",
              helper = "Helper text", fixedW = 420.0'f32, theme = th),
    textField(id = "tf2", label = "Email", placeholder = "name@example.com",
              errorText = "Bad value €100", fixedW = 420.0'f32, theme = th),
    sizedBox(w = 420.0'f32, h = 40.0'f32,
             child = searchBar(id = "sb1", hint = "Search widgets…", theme = th)),
    textArea(id = "ta1",
             text = "Linha um: ação, coração, über\nLinha dois: €100 日本語テスト\nLinha três: scroll me — there are enough lines in this editor to overflow the viewport and show the new slim scrollbars on the right edge.\nLinha quatro.",
             placeholder = "Multi-line…", fixedW = 560.0'f32, fixedH = 120.0'f32,
             currentLineHighlight = true, theme = th),
    selectableText(id = "selTxt", text = "Selectable (read-only): drag to select, Ctrl+C copies, typing does nothing.", theme = th),
    richText(id = "rich1", fixedW = 560.0'f32, theme = th, spans = @[
      RichSpan(text: "Plain ", color: th.textMain, hasColor: true),
      RichSpan(text: "bold ", bold: true, color: th.textMain, hasColor: true),
      RichSpan(text: "italic ", italic: true, color: th.textMain, hasColor: true),
      RichSpan(text: "code span here ", code: true, color: th.textMain, hasColor: true,
               hasBgColor: true, bgColor: th.bgElevated),
      RichSpan(text: "underlined link text runs on", underline: true, href: "https://example.com",
               color: th.accentFg, hasColor: true)])
  ]))
  # --- Data ---
  page.add(section(app, "secData", "Table, list, grid & paging (scroll/wheel)", @[
    table(id = "tbl1", fixedW = 560.0'f32, fixedH = 170.0'f32, theme = th,
          columns = @[
            TableColSpec(title: "Name", width: 200.0'f32, align: taLeft, sortable: true),
            TableColSpec(title: "Price", width: 140.0'f32, align: taRight, sortable: true),
            TableColSpec(title: "Change", width: 140.0'f32, align: taRight, sortable: true)],
          rows = @[@["Bitcoin", "97,400", "+2.1%"], @["Ação Corp", "1,250", "-0.4%"],
                   @["Solana", "210", "+5.2%"], @["€uro Fund", "88", "+0.1%"],
                   @["日本 ETF", "3,300", "-1.2%"]]),
    row(id = "dataRow", gap = 12.0'f32, children = @[
      listView(id = "lv1", itemCount = 40'i32, rowHeight = 28.0'f32,
               fixedW = 260.0'f32, fixedH = 168.0'f32, theme = th),
      gridView(id = "gv1", itemCount = 24'i32, crossCount = 4'i32,
               fixedW = 300.0'f32, fixedH = 168.0'f32, theme = th)]),
    stext("dataNote", "list (left, 40 rows) · grid 4 cols (right) — sort the table by clicking Price twice")
  ]))
  # --- Chrome ---
  page.add(section(app, "secChrome", "Chrome: chips, tabs, segmented, bars", @[
    row(id = "chipRow", gap = 10.0'f32, children = @[
      chip(id = "chip1", label = "Selected", selected = true, theme = th),
      chip(id = "chip2", label = "Unselected", theme = th,
           onEvent = proc (ev: UiEvent) {.closure.} =
             if ev.kind == evClick:
               inc app.counter; app.statusText = "Chip x" & $app.counter),
      badge(id = "bdg1", label = "9", theme = th),
      avatar(id = "av1", initials = "AB", theme = th)]),
    navigationBar(id = "nav", labels = @["Home", "Data", "Text"], selectedIndex = app.navIdx, theme = th),
    tabBar(id = "tabs", labels = @["Alpha", "Beta", "Gamma"], selectedIndex = 0'i32, theme = th),
    segmented(id = "seg", options = @["Day", "Week", "Month"], selectedIndex = app.segIdx, theme = th),
    row(id = "railRow", gap = 12.0'f32, children = @[
      sizedBox(w = 170.0'f32, h = 120.0'f32,
               child = navigationRail(id = "rail", labels = @["One", "Two"], selectedIndex = 0'i32,
                                      fixedW = 170.0'f32, theme = th)),
      stext("railNote", "navigation rail (left) — tabBar above has the animated underline")])
  ]))
  # --- Surfaces & pickers ---
  page.add(section(app, "secSurfaces", "Cards, tiles, stepper & pickers", @[
    card(id = "card1", theme = th,
         child = stext("cardTxt", "Elevated card with shadow (radiusLg)")),
    listTile(id = "lt1", title = "List tile title", subtitle = "Muted subtitle text",
             leading = fallbackIcon(id = "ltLead", kind = ikStar, size = 20.0'f32, theme = th),
             trailing = stext("ltTrail", "›"), theme = th,
             onPress = proc () {.closure.} = app.statusText = "ListTile tapped"),
    expansionTile(id = "exp1", theme = th, initiallyExpanded = app.expanded,
                  header = button(id = "expHdr", text = "Expansion header (click)", theme = th,
                                  onPress = proc () {.closure.} = app.expanded = not app.expanded),
                  body = stext("expBody", "Expansion body — toggles with the header button.")),
    stepper(id = "stp1", stepTitles = @["One", "Two", "Three"], currentStep = 1'i32, theme = th),
    row(id = "pickRow", gap = 16.0'f32, children = @[
      datePicker(id = "dp1", year = 2026, month = 12, day = 13, theme = th,
                 onEvent = proc (ev: UiEvent) {.closure.} = app.statusText = "Date picked: " & $ev.rowIndex),
      timePicker(id = "tp1", hour = 9, minute = 41, theme = th,
                 onEvent = proc (ev: UiEvent) {.closure.} = app.statusText = "Time picked: " & $ev.rowIndex)])
  ]))
  # --- Motion & overlays ---
  var acW = animatedContainer(id = "acont",
      child = stext("acontTxt", "Animated container"), opacity = 1.0'f32, duration = 0.4'f32)
  acW.fixedW = if app.animOn: 240.0'f32 else: 130.0'f32
  acW.fixedH = 44.0'f32
  acW.styleNormal = baseVisualStyle(th, if app.animOn: th.accent else: th.bgElevated,
                                    th.border, if app.animOn: th.onAccent else: th.textMain,
                                    500'i32, 0.0'f32, 1.0'f32, th.radiusMd)
  acW.hasExplicitStyle = true
  page.add(section(app, "secMotion", "Motion, gestures, snapshots & overlays", @[
    row(id = "motionBtnRow", gap = 8.0'f32, children = @[
      button(id = "btnAnim", text = "Toggle animation", theme = th,
             onPress = proc () {.closure.} = app.animOn = not app.animOn),
      button(id = "btnDialog", text = "Dialog", variant = bvPrimary, theme = th,
             onPress = proc () {.closure.} = app.showDialog = true),
      button(id = "btnSheet", text = "Bottom sheet", theme = th,
             onPress = proc () {.closure.} = app.showSheet = true),
      button(id = "btnPopup", text = "Popup menu", theme = th,
             onPress = proc () {.closure.} = app.showPopup = true),
      button(id = "btnNativePopup", text = "Native OS Popup", variant = bvPrimary, theme = th,
             onPress = proc () {.closure.} = app.wantNativePopup = true),
      button(id = "btnSnap", text = "Cycle snapshot", theme = th,
             onPress = proc () {.closure.} = app.snapKind = (app.snapKind + 1'i32) mod 3'i32),
      button(id = "btnInspect", text = "Dump inspector", theme = th)]),
    row(id = "animRow", gap = 16.0'f32, children = @[
      animatedOpacity(id = "aop1", opacity = (if app.animOn: 1.0'f32 else: 0.25'f32),
                      duration = 0.4'f32, child = stext("aopTxt", "Fading text")),
      acW,
      animatedSwitcher(id = "asw1", duration = 0.35'f32,
                       child = stext("aswTxt", if app.animOn: "Alpha" else: "Beta"))]),
    animatedBuilder(id = "ab1", controller = app.animCtrl,
                    builder = proc (v: float32): Widget =
                      text(id = "abTxt", text = "Builder: " & $int(v * 100.0'f32) & "%", theme = th)),
    snapshotHost(id = "snap1", kind = app.snapKind,
                 loading = progressCircular(id = "snapSpin", value = 0.0'f32, indeterminate = true,
                                            size = 20.0'f32, theme = th),
                 content = stext("snapData", "Loaded data ✓"),
                 error = stext("snapErr", "Something failed")),
    row(id = "gestureRow", gap = 12.0'f32, children = @[
      mouseRegion(id = "mr1", cursor = ckCrosshair,
                  child = container(id = "mrBox", bg = th.bgElevated, border = th.border,
                                    borderWidth = 1.0'f32, radius = th.radiusMd, theme = th,
                                    child = stext("mrTxt", "crosshair cursor"))),
      gestureDetector(id = "gd1", onTap = proc () {.closure.} = app.statusText = "Gesture tap!",
                      child = container(id = "gdBox", bg = th.bgElevated, border = th.border,
                                        borderWidth = 1.0'f32, radius = th.radiusMd, theme = th,
                                        child = stext("gdTxt", "tap me (gesture)"))),
      toolTip(id = "tip1", text = "Tooltip label below the chip",
              child = chip(id = "tipChip", label = "tooltip host", theme = th))]),
    focusScope(id = "fs1", group = "demo",
               child = row(id = "fsRow", gap = 8.0'f32, children = @[
                 button(id = "fsBtn1", text = "Tab stop 1", theme = th),
                 button(id = "fsBtn2", text = "Tab stop 2", theme = th)])),
    semantics(id = "sem1", label = "Save button", hint = "Saves the document",
              child = button(id = "semBtn", text = "Semantics button", theme = th))
  ]))
  page.add(buildCanonicalKindsSection(th, app.animOn)); page.add(buildParityCoverageSection(th, app.segIdx))
  page.add(buildLayoutSection(th)); page.add(buildTypographyShowcaseSection(th, app.tracker.arenaWinner))

  for s in buildAdvancedShowcaseSections(app.orbitYaw, app.pageIdx, app.carIdx, th,
      proc () {.closure.} = app.pageIdx = (app.pageIdx + 2'i32) mod 3'i32,
      proc () {.closure.} = app.pageIdx = (app.pageIdx + 1'i32) mod 3'i32,
      proc () {.closure.} = app.carIdx = (app.carIdx + 1'i32) mod 2'i32,
      proc () {.closure.} = app.carIdx = (app.carIdx + 1'i32) mod 2'i32):
    page.add(s)

  page.add(section(app, "secTerm", "Embedded Terminal (ADR-019)",
    @[button(id = "btnTerm", text = (if app.showTerminal: "Hide terminal" else: "Open terminal"), variant = bvPrimary, theme = th)] &
    (if app.showTerminal: @[terminalView(id = "showcaseTerm", fixedH = 220.0'f32, theme = th)] else: @[]))); page.add(section(app, "sec3d", "3D GPU Scene (" & app.backendName & ")", @[
    row(id = "r3dCtrls", gap = 8.0'f32, children = @[
      button(id = "btn3dAnim", text = (if app.anim3d: "Pause 3D" else: "Resume 3D"),
             variant = bvPrimary, theme = th,
             onPress = proc () {.closure.} = app.anim3d = not app.anim3d),
      stext("lbl3d", "3-level nested hierarchy + PBR metallic/roughness + wave terrain")]),
    scene3dView(id = "showcase3d", scene = buildShowcaseScene3D(app.orbitYaw, app.waveMesh, th, app.useLight),
                fixedH = 260.0'f32, theme = th)
  ]))
  let pageCol = column(id = "pageCol", gap = 12.0'f32, padding = padAll(12.0'f32), children = page)
  let scaffoldW = scaffold(id = "scaf", theme = th,
    topBar = appBar(id = "appbar", title = "Shapeshifter AUDIT Showcase", actions = @[
      button(id = "btnThemeTop", text = "Toggle theme", theme = th, onPress = proc () {.closure.} = app.useLight = not app.useLight),
      fallbackIconButton(id = "btnWinMin", kind = ikRemove, semanticLabel = "Minimize", theme = th, onPress = proc () {.closure.} = app.wantMin = true),
      iconButton(id = "btnWinMax", spec = maximizeIconSpec(app.isMaximized), semanticLabel = "Maximize", theme = th, onPress = proc () {.closure.} = app.wantMaxToggle = true),
      buttonWithIcon(id = "btnWinClose", spec = fallbackIconSpec(ikClose), variant = bvDanger, theme = th, onPress = proc () {.closure.} = app.wantClose = true)
    ], theme = th),
    body = singleChildScroll(id = "pageScrollF", child = pageCol, theme = th),
    statusBar = container(id = "statusBar", bg = th.bgElevated, theme = th,
      child = stext("statusTxt", "[" & app.backendName & " | " & $int32(app.fpsSmooth) & " FPS] " & app.statusText)))

  var rootCh: seq[Widget] = @[scaffoldW]
  rootCh.add(buildShowcaseOverlays(app.showDialog, app.showSheet, app.showPopup, th,
    proc () {.closure.} = app.showDialog = false,
    proc () {.closure.} = app.showSheet = false))
  result = stack(id = "rootStack", alignX = 0.5'f32, alignY = 0.5'f32, children = rootCh)

