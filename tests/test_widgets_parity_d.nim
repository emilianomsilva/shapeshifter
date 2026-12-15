## Wave D (Phases 7-8-10) headless tests: chrome/surface/media catalog
## constructors, range-slider + circular-progress core behavior, image tint,
## and theme extension derivations. Mock measurer per tests/mocks/mock_backends.

import std/[math, strutils, tables]
import contracts/[draw_cmd, events, geometry, layout_ext_types, nodes]
import core/[draw_builder, interaction, widgets_forms]
import widgets/widgets
import ./mocks/mock_backends

proc recTree(root: Widget; retained: var RetainedStateStore; nodes: var seq[InteractiveNode]) =
  let meas = makeMockTextMeasurer()
  var input = UiInputState()
  var evs: seq[UiEvent] = @[]
  reconcileAndLayout(root, 800.0'f32, 600.0'f32, retained, nodes, input, evs, meas)

proc nodeById(nodes: seq[InteractiveNode]; id: string): InteractiveNode =
  let idx = findNodeIndex(nodes, id)
  doAssert idx >= 0, "missing node " & id
  nodes[idx]

proc hasText(nodes: seq[InteractiveNode]; txt: string): bool =
  for n in nodes:
    if n.displayText == txt or n.text == txt:
      return true

proc hasTextContaining(nodes: seq[InteractiveNode]; sub: string): bool =
  for n in nodes:
    if sub in n.displayText or sub in n.text:
      return true

proc testChromeConstructors() =
  let th = defaultDarkTheme()
  let tree = column(id = "dRoot", crossAlign = caaStart, children = @[
    appBar(id = "ab1", title = "MyApp",
           leading = button("abLead", "L", "", bvGhost, theme = th),
           actions = @[button("abAct", "Act", "", bvGhost, theme = th)],
           bottom = text(id = "abBot", text = "BottomRow"), theme = th),
    navigationBar(id = "nb1", labels = @["Home", "Search"], selectedIndex = 1'i32, theme = th),
    navigationRail(id = "nr1", labels = @["One", "Two"], selectedIndex = 0'i32, theme = th),
    tabBar(id = "tabs1", labels = @["A", "B", "C"], selectedIndex = 2'i32, theme = th),
    tabView(id = "tv1", selectedIndex = 1'i32,
            pages = @[text(id = "page0", text = "PageZero"), text(id = "page1", text = "PageOne")]),
    badge(id = "bd1", label = "3", theme = th),
    avatar(id = "av1", initials = "AB", theme = th),
    searchBar(id = "sb1", hint = "Search...", theme = th),
    segmented(id = "sg1", options = @["Day", "Week"], selectedIndex = 1'i32, theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  doAssert hasTextContaining(nodes, "MyApp")
  doAssert findNodeIndex(nodes, "ab1:title") >= 0
  doAssert findNodeIndex(nodes, "abLead") >= 0
  doAssert findNodeIndex(nodes, "abAct") >= 0
  doAssert findNodeIndex(nodes, "abBot") >= 0
  let navSel = nodeById(nodes, "nb1:tab:1")
  doAssert navSel.styleNormal.bgColor == th.accent
  let navUns = nodeById(nodes, "nb1:tab:0")
  doAssert navUns.styleNormal.bgColor == th.bgElevated
  doAssert findNodeIndex(nodes, "nr1:tab:0") >= 0 and findNodeIndex(nodes, "nr1:tab:1") >= 0
  doAssert findNodeIndex(nodes, "page1") >= 0 and findNodeIndex(nodes, "page0") < 0
  doAssert hasText(nodes, "3")
  doAssert nodeById(nodes, "bd1").styleNormal.bgColor == th.danger
  doAssert hasText(nodes, "AB")
  doAssert nodeById(nodes, "sb1").kind == nkTextInput
  doAssert nodeById(nodes, "sb1").displayPlaceholder == "Search..."
  doAssert nodeById(nodes, "sg1:opt:1").styleNormal.bgColor == th.accent
  # TabBar retained selection: init from prop, later prop change ignored.
  doAssert "tabs1" in retained and retained["tabs1"].tabIndex == 2'i32
  let tree2 = column(id = "dRoot2", crossAlign = caaStart, children = @[
    tabBar(id = "tabs1", labels = @["A", "B", "C"], selectedIndex = 0'i32, theme = th)])
  recTree(tree2, retained, nodes)
  doAssert retained["tabs1"].tabIndex == 2'i32

proc testSwitchAndChip() =
  let th = defaultDarkTheme()
  let tree = column(id = "swRoot", crossAlign = caaStart, children = @[
    switchCtl(id = "sw1", on = false, label = "WiFi", theme = th),
    chip(id = "chip1", label = "Tag", selected = true, theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  doAssert nodeById(nodes, "sw1").kind == nkSwitch
  doAssert not nodeById(nodes, "sw1").form.checked
  doAssert nodeById(nodes, "chip1").kind == nkButton
  doAssert nodeById(nodes, "chip1").styleNormal.bgColor == th.accent
  # Click toggles the switch in core, sync retains it across a rebuild.
  var evs: seq[UiEvent] = @[UiEvent(kind: evClick, targetId: "sw1", rowIndex: -1'i32)]
  let st0 = UiInputState()
  discard updateFormWidgets(nodes, st0, TextInputEvent(), evs)
  doAssert nodeById(nodes, "sw1").form.checked
  syncRetainedState(nodes, retained)
  recTree(tree, retained, nodes)
  doAssert nodeById(nodes, "sw1").form.checked
  # Chip is a clickable button target (core form update is a no-op for buttons).
  var evs2: seq[UiEvent] = @[UiEvent(kind: evClick, targetId: "chip1", rowIndex: -1'i32)]
  discard updateFormWidgets(nodes, st0, TextInputEvent(), evs2)
  doAssert findNodeIndex(nodes, "chip1") >= 0

proc testProgressAndRange() =
  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()
  let tree = column(id = "prRoot", crossAlign = caaStart, children = @[
    progressLinear(id = "pl1", value = 0.25'f32, theme = th),
    progressCircular(id = "pc1", value = 0.5'f32, theme = th),
    rangeSlider(id = "rs1", minValue = 0.0'f32, maxValue = 100.0'f32,
                lo = 20.0'f32, hi = 80.0'f32, theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  let pl = nodeById(nodes, "pl1")
  doAssert pl.kind == nkProgress and not pl.form.indeterminate and not pl.form.circular
  doAssert abs(pl.form.progressValue - 0.25'f32) < 0.001'f32
  let pc = nodeById(nodes, "pc1")
  doAssert pc.kind == nkProgress and pc.form.circular
  doAssert abs(pc.form.progressValue - 0.5'f32) < 0.001'f32
  let st0 = UiInputState()
  var cmds: seq[DrawCmd] = @[]
  emitFormWidgetDrawCmds(pc, pc.styleNormal, st0, 1.0'f32, meas, cmds)
  var pathCmds = 0
  for c in cmds:
    case c.kind
    of cmdPath:
      inc pathCmds
      doAssert c.points.len >= 16 # >= 8 arc points (x,y pairs)
      doAssert abs(c.strokeWidth - 4.0'f32) < 0.001'f32
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
      discard
  doAssert pathCmds >= 1
  cmds.setLen(0)
  emitFormWidgetDrawCmds(pl, pl.styleNormal, st0, 1.0'f32, meas, cmds)
  var sawFill = false
  for c in cmds:
    case c.kind
    of cmdRect:
      if c.rect.w > 0.0'f32 and c.rect.w < pl.rect.w:
        sawFill = true
        doAssert abs(c.rect.w - pl.rect.w * 0.25'f32) < 1.0'f32
    of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawFill
  # Range slider node, draw (track + segment + 2 knobs), and thumb drags.
  let rs = nodeById(nodes, "rs1")
  doAssert rs.kind == nkSlider and rs.form.isRange
  doAssert abs(rs.form.rangeMin - 20.0'f32) < 0.001'f32
  doAssert abs(rs.form.rangeMax - 80.0'f32) < 0.001'f32
  cmds.setLen(0)
  emitFormWidgetDrawCmds(rs, rs.styleNormal, st0, 1.0'f32, meas, cmds)
  var rectCount = 0
  for c in cmds:
    if c.kind == cmdRect: inc rectCount
  doAssert rectCount >= 3
  var rnodes: seq[InteractiveNode] = @[rs]
  rnodes[0].rect = Rect(x: 10.0'f32, y: 10.0'f32, w: 200.0'f32, h: 28.0'f32)
  rnodes[0].form.draggingSlider = false
  # Track spans x=20..200 (padX 10). Press at ratio 0.9 -> high thumb to 90.
  var evs: seq[UiEvent] = @[]
  let pressHi = UiInputState(mouseX: 182.0'f32, mouseY: 24.0'f32,
                             mouseJustPressed: true, mouseDown: true)
  discard updateFormWidgets(rnodes, pressHi, TextInputEvent(), evs)
  doAssert abs(rnodes[0].form.rangeMax - 90.0'f32) < 0.01'f32
  doAssert abs(rnodes[0].form.rangeMin - 20.0'f32) < 0.001'f32
  doAssert evs.len >= 1 and evs[0].kind == evChange
  # Fresh copy: press at ratio 0.1 -> low thumb to 10, high thumb unchanged.
  rnodes = @[rs]
  rnodes[0].rect = Rect(x: 10.0'f32, y: 10.0'f32, w: 200.0'f32, h: 28.0'f32)
  rnodes[0].form.draggingSlider = false
  evs.setLen(0)
  let pressLo = UiInputState(mouseX: 38.0'f32, mouseY: 24.0'f32,
                             mouseJustPressed: true, mouseDown: true)
  discard updateFormWidgets(rnodes, pressLo, TextInputEvent(), evs)
  doAssert abs(rnodes[0].form.rangeMin - 10.0'f32) < 0.01'f32
  doAssert abs(rnodes[0].form.rangeMax - 80.0'f32) < 0.001'f32
  doAssert rnodes[0].rangeLowActive
  # Active low thumb: keyboard Right moves low (10 -> 15 with 5% default step).
  rnodes[0].form.draggingSlider = false
  evs.setLen(0)
  let lowFocus = UiInputState(focusedId: "rs1")
  discard updateFormWidgets(rnodes, lowFocus, TextInputEvent(keyAction: kaRight), evs)
  doAssert abs(rnodes[0].form.rangeMin - 15.0'f32) < 0.01'f32
  doAssert abs(rnodes[0].form.rangeMax - 80.0'f32) < 0.001'f32
  # Keyboard on a focused range slider adjusts the high thumb (fresh node).
  rnodes = @[rs]
  rnodes[0].form.draggingSlider = false
  evs.setLen(0)
  var focused = UiInputState()
  focused.focusedId = "rs1"
  discard updateFormWidgets(rnodes, focused, TextInputEvent(keyAction: kaRight), evs)
  doAssert abs(rnodes[0].form.rangeMax - 85.0'f32) < 0.01'f32
  doAssert abs(rnodes[0].form.rangeMin - 20.0'f32) < 0.001'f32

proc testSurfaces() =
  let th = defaultDarkTheme()
  doAssert daysInMonth(2024'i32, 2'i32) == 29'i32
  doAssert daysInMonth(2023'i32, 2'i32) == 28'i32
  doAssert daysInMonth(2000'i32, 2'i32) == 29'i32
  doAssert daysInMonth(1900'i32, 2'i32) == 28'i32
  doAssert daysInMonth(2024'i32, 4'i32) == 30'i32
  doAssert firstWeekday(2024'i32, 1'i32) == 1'i32 # 2024-01-01 was a Monday
  doAssert firstWeekday(2023'i32, 1'i32) == 0'i32 # 2023-01-01 was a Sunday
  let tree = column(id = "sfRoot", crossAlign = caaStart, children = @[
    listTile(id = "lt1", title = "Title1", subtitle = "Sub1",
             leading = button("ltLead", "L", "", bvGhost, theme = th),
             trailing = button("ltTrail", "T", "", bvGhost, theme = th), theme = th),
    card(id = "card1", child = text(id = "cardTxt", text = "CardBody"), theme = th),
    expansionTile(id = "ex1", header = text(id = "exHead", text = "Head"),
                  body = text(id = "exBody", text = "BodyText"), theme = th),
    stepper(id = "stp1", stepTitles = @["One", "Two", "Three"], currentStep = 1'i32, theme = th),
    carousel(id = "car1", pageIndex = 1'i32,
             pages = @[text(id = "car0", text = "C0"), text(id = "car1p", text = "C1")])])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  doAssert hasText(nodes, "Title1") and hasText(nodes, "Sub1")
  doAssert findNodeIndex(nodes, "ltLead") >= 0 and findNodeIndex(nodes, "ltTrail") >= 0
  doAssert findNodeIndex(nodes, "cardTxt") >= 0
  doAssert nodeById(nodes, "card1").styleNormal.bgColor == th.bgElevated
  doAssert findNodeIndex(nodes, "exHead") >= 0 and findNodeIndex(nodes, "exBody") < 0
  doAssert hasText(nodes, "✓ 1. One") and hasText(nodes, "● 2. Two") and hasText(nodes, "○ 3. Three")
  doAssert findNodeIndex(nodes, "car1p") >= 0 and findNodeIndex(nodes, "car0") < 0
  doAssert nodeById(nodes, "car1").list.itemCount == 2'i32
  # Expanded expansion tile lays out its body below the header.
  let treeOpen = column(id = "sfRoot2", crossAlign = caaStart, children = @[
    expansionTile(id = "ex1", header = text(id = "exHead", text = "Head"),
                  body = text(id = "exBody", text = "BodyText"),
                  initiallyExpanded = true, theme = th)])
  var retained2 = initRetainedStore()
  recTree(treeOpen, retained2, nodes)
  doAssert findNodeIndex(nodes, "exBody") >= 0
  doAssert nodeById(nodes, "exBody").rect.y > nodeById(nodes, "exHead").rect.y

proc testPickers() =
  let th = defaultDarkTheme()
  let tree = column(id = "pkRoot", crossAlign = caaStart, children = @[
    datePicker(id = "dp", year = 2024'i32, month = 1'i32, day = 15'i32, theme = th),
    timePicker(id = "tp", hour = 9'i32, minute = 5'i32, theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  doAssert findNodeIndex(nodes, "dp:day:15") >= 0
  doAssert findNodeIndex(nodes, "dp:day:1") >= 0 and findNodeIndex(nodes, "dp:day:31") >= 0
  let hdr = nodeById(nodes, "dp:hdr")
  doAssert "January" in hdr.displayText and "2024" in hdr.displayText
  doAssert findNodeIndex(nodes, "tp:hour:6") >= 0 and findNodeIndex(nodes, "tp:hour:18") >= 0
  doAssert findNodeIndex(nodes, "tp:min:15") >= 0 and findNodeIndex(nodes, "tp:min:45") >= 0
  doAssert nodeById(nodes, "tp:val").displayText == "09:05"

proc testMedia() =
  let th = defaultDarkTheme()
  let tree = column(id = "mdRoot", crossAlign = caaStart, children = @[
    selectableText(id = "sel1", text = "ação", theme = th),
    textField(id = "tf1", label = "Name", placeholder = "Enter", helper = "Helpful", theme = th),
    textField(id = "tf2", helper = "Helpful", errorText = "Bad value", theme = th),
    imageWidget(id = "img1", imgId = "hero.png", w = 120.0'f32, h = 80.0'f32,
                semanticLabel = "Hero", theme = th)])
  var retained = initRetainedStore()
  var nodes: seq[InteractiveNode] = @[]
  recTree(tree, retained, nodes)
  doAssert nodeById(nodes, "sel1").kind == nkTextInput
  doAssert retained["sel1"].caretRuneIdx == 4'i32 # "ação" has 4 runes
  doAssert findNodeIndex(nodes, "tf1:input") >= 0
  doAssert nodeById(nodes, "tf1:input").kind == nkTextInput
  doAssert nodeById(nodes, "tf1:input").displayPlaceholder == "Enter"
  doAssert hasText(nodes, "Name") and hasText(nodes, "Helpful")
  doAssert nodeById(nodes, "tf2:helper").displayText == "Bad value"
  doAssert nodeById(nodes, "tf2:helper").text == "Bad value"
  var img = nodeById(nodes, "img1")
  doAssert img.imageId == "hero.png" and img.a11yRole == "image" and img.a11yLabel == "Hero"
  img.parentId = ""
  img.parentClipId = ""
  # Image tint (AUDIT bug #6): photos keep true colors — white × opacity tint,
  # never the dark textColor keyed off a11yRole="image".
  var scr = ScreenIR(schemaVersion: "1.0.0", screenId: "tintTest",
                     refW1: 400.0'f32, refH1: 300.0'f32, nodes: @[img])
  var cmds: seq[DrawCmd] = @[]
  let rows = initTable[string, seq[string]]()
  buildFrameDrawCmds(scr, UiInputState(), rows, makeMockTextMeasurer(), cmds)
  var sawTint = false
  for c in cmds:
    case c.kind
    of cmdImage:
      sawTint = true
      doAssert c.tint == Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)
    of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawTint

proc testImageFitWiring() =
  let th = defaultDarkTheme()
  let meas = makeMockTextMeasurer()
  let pic = ImageAsset(id: "pic", mimeType: "image/png", dataBase64: "",
                       width: 400'i32, height: 200'i32)
  let modes = [bfFill, bfContain, bfCover, bfFitWidth, bfFitHeight, bfNoneFit, bfScaleDown]
  for mode in modes:
    let tree = column(id = "fitRoot", crossAlign = caaStart, children = @[
      imageWidget(id = "imgFit", imgId = "pic", w = 100.0'f32, h = 100.0'f32,
                  fit = mode, theme = th)])
    var retained = initRetainedStore()
    var nodes: seq[InteractiveNode] = @[]
    var input = UiInputState()
    var evs: seq[UiEvent] = @[]
    reconcileAndLayout(tree, 400.0'f32, 300.0'f32, retained, nodes, input, evs, meas)
    let idx = findNodeIndex(nodes, "imgFit")
    doAssert idx >= 0 and nodes[idx].fit == mode
    var n = nodes[idx]
    let dst = n.rect
    doAssert abs(dst.w - 100.0'f32) < 0.01'f32 and abs(dst.h - 100.0'f32) < 0.01'f32
    n.parentId = ""; n.parentClipId = ""
    var scr = ScreenIR(schemaVersion: "2.0.0", screenId: "fitDraw",
                       refW1: 400.0'f32, refH1: 300.0'f32, images: @[pic], nodes: @[n])
    var cmds: seq[DrawCmd] = @[]
    buildFrameDrawCmds(scr, UiInputState(), initTable[string, seq[string]](), meas, cmds)
    var seen = false
    for c in cmds:
      case c.kind
      of cmdImage:
        seen = true
        case mode
        of bfFill:
          doAssert c.imageRect == dst and not c.hasSrcRect
        of bfContain, bfScaleDown:
          doAssert abs(c.imageRect.x - dst.x) < 0.01'f32 and
            abs(c.imageRect.y - (dst.y + 25.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 100.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 50.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfCover:
          doAssert c.imageRect == dst and c.hasSrcRect
          doAssert abs(c.srcRect.x - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.y) < 0.001'f32 and abs(c.srcRect.w - 0.5'f32) < 0.001'f32 and
            abs(c.srcRect.h - 1.0'f32) < 0.001'f32
        of bfFitWidth:
          doAssert abs(c.imageRect.y - (dst.y + 25.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 100.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 50.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfFitHeight:
          doAssert abs(c.imageRect.x - (dst.x - 50.0'f32)) < 0.01'f32 and
            abs(c.imageRect.w - 200.0'f32) < 0.01'f32 and
            abs(c.imageRect.h - 100.0'f32) < 0.01'f32 and not c.hasSrcRect
        of bfNoneFit:
          doAssert c.imageRect == dst and c.hasSrcRect
          doAssert abs(c.srcRect.x - 0.375'f32) < 0.001'f32 and
            abs(c.srcRect.y - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.w - 0.25'f32) < 0.001'f32 and
            abs(c.srcRect.h - 0.5'f32) < 0.001'f32
      of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient,
         cmdPath, cmdLayerPush, cmdLayerPop:
        discard
    doAssert seen
  # wkFittedBox with a direct image child applies the parent box + BoxFit to the child node.
  let fbTree = column(id = "fbRoot", crossAlign = caaStart, children = @[
    sizedBox(w = 120.0'f32, h = 80.0'f32, id = "fbSized",
      child = fittedBox(fit = bfCover, id = "fbWrap",
        child = imageWidget(id = "fbImg", imgId = "pic", w = 300.0'f32, h = 50.0'f32,
                            theme = th)))])
  var fbRetained = initRetainedStore()
  var fbNodes: seq[InteractiveNode] = @[]
  var fbInput = UiInputState()
  var fbEvs: seq[UiEvent] = @[]
  reconcileAndLayout(fbTree, 400.0'f32, 300.0'f32, fbRetained, fbNodes, fbInput, fbEvs, meas)
  let fi = findNodeIndex(fbNodes, "fbImg")
  doAssert fi >= 0 and fbNodes[fi].fit == bfCover
  doAssert abs(fbNodes[fi].rect.w - 120.0'f32) < 0.01'f32 and
    abs(fbNodes[fi].rect.h - 80.0'f32) < 0.01'f32

proc testThemeExt() =
  let seed = Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 255'u8)
  let cs1 = colorSchemeFromSeed(seed, false)
  let cs2 = colorSchemeFromSeed(seed, false)
  doAssert cs1.primary == cs2.primary and cs1.surface == cs2.surface
  doAssert cs1.secondary == cs2.secondary and cs1.tertiary == cs2.tertiary
  doAssert cs1.error == cs2.error and cs1.outline == cs2.outline
  let dark = colorSchemeFromSeed(seed, true)
  doAssert dark.surface != cs1.surface and dark.background == dark.surface
  doAssert cs1.background == cs1.surface and cs1.onBackground == cs1.onSurface
  let th2 = applyColorScheme(cs1, defaultDarkTheme())
  doAssert th2.accent == cs1.primary and th2.bgApp == cs1.background
  doAssert th2.bgSurface == cs1.surface and th2.bgElevated == cs1.primaryContainer
  doAssert th2.textMain == cs1.onSurface and th2.border == cs1.outline
  doAssert th2.danger == cs1.error and th2.selectionColor.a == 90'u8
  let tt = defaultTextTheme(defaultDarkTheme())
  doAssert tt.len == 8
  doAssert abs(tt["bodyMedium"].fontSize - 14.0'f32) < 0.001'f32
  doAssert abs(tt["displayLarge"].fontSize - 57.0'f32) < 0.001'f32
  doAssert tt["displayLarge"].fontWeight == 700'i32
  doAssert abs(tt["labelSmall"].fontSize - 11.0'f32) < 0.001'f32
  let fb = Color(r: 1'u8, g: 2'u8, b: 3'u8, a: 255'u8)
  var vals = initTable[string, Color]()
  doAssert extColor(vals, "missing", fb) == fb
  let vals2 = withExtColor(vals, "brand", seed)
  doAssert extColor(vals2, "brand", fb) == seed
  doAssert extColor(vals, "brand", fb) == fb # original table untouched
  let vals3 = withExtColor(vals2, "other", fb)
  doAssert vals3.len == 2 and extColor(vals3, "brand", fb) == seed

proc runWidgetsParityDTests*() =
  testChromeConstructors()
  testSwitchAndChip()
  testProgressAndRange()
  testSurfaces()
  testPickers()
  testMedia()
  testImageFitWiring()
  testThemeExt()
  echo "test_widgets_parity_d.nim passed (chrome constructors + retained tab selection, switch/chip, linear+circular progress, range slider drag/keys/draw, listTile/card/expansionTile/stepper/carousel, date+time pickers, selectableText/textField/image tint, color scheme/text theme/extension colors)."

when isMainModule:
  runWidgetsParityDTests()
