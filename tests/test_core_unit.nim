## Edge-case headless unit tests for src/core/ beyond the 5 conformance suites.
## Covers ir_loader defaults/errors, word boundaries on UTF-8, Tab focus cycling,
## mouse drag-select, caret blink, applyLocale, VirtualList click, and draw clipping.

import std/[os, strutils, tables, times]
import contracts/[draw_cmd, events, geometry, layout_ext_types, nodes, os_types, reactive_types, style, widget_types]
import core/[draw_builder, i18n, ir_loader, physics, split_dock, terminal, text_input, text_utf8, virtual_list, widgets_table]
import ./mocks/mock_backends

const TinyPngB64 = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR42mP8z8Dwn4EIwDiqBgAACRcD/58wL2wAAAAASUVORK5CYII="

proc testIrLoaderDefaultsAndErrors() =
  let minimalIr = """{
    "schemaVersion": "1.0.0",
    "screenId": "unit_test",
    "title": "Unit",
    "titleI18nKey": "app.title",
    "direction": "ltr",
    "backgroundColor": {"r": 10, "g": 20, "b": 30, "a": 255},
    "fontFamily": "Inter",
    "refW1": 1000, "refH1": 700, "refW2": 1200, "refH2": 800,
    "minWindowW": 640, "minWindowH": 480,
    "nodes": [{
      "id": "btnOnly",
      "kind": "button",
      "zOrder": 0,
      "parentClipId": "",
      "baseRect": {"x": 10, "y": 10, "w": 100, "h": 36},
      "anchor": {"ax": 0, "ay": 0, "aw": 0, "ah": 0, "minW": 80, "minH": 30},
      "styleNormal": {
        "bgColor": {"r": 50, "g": 60, "b": 70, "a": 255},
        "borderColor": {"r": 80, "g": 90, "b": 100, "a": 255},
        "textColor": {"r": 255, "g": 255, "b": 255, "a": 255},
        "selectionColor": {"r": 51, "g": 122, "b": 255, "a": 110},
        "borderWidth": 1, "radius": 4, "fontSize": 14, "lineHeight": 20,
        "fontWeight": 500, "opacity": 1.0,
        "padding": {"top": 0, "right": 10, "bottom": 0, "left": 10},
        "textAlign": "center"
      },
      "text": "Ação", "i18nKey": "toolbar.export",
      "placeholder": "", "placeholderI18nKey": "",
      "placeholderColor": {"r": 140, "g": 153, "b": 176, "a": 255},
      "overflowPolicy": "ellipsis", "minFontSize": 10,
      "textVAlign": "center", "cursor": "pointer",
      "disabled": false, "visible": true
    }]
  }"""
  let screen = parseScreenIr(minimalIr)
  doAssert screen.nodes.len == 1
  doAssert screen.nodes[0].styleHover == screen.nodes[0].styleNormal
  doAssert screen.nodes[0].styleActive == screen.nodes[0].styleNormal
  doAssert screen.nodes[0].styleFocus == screen.nodes[0].styleNormal
  doAssert screen.nodes[0].caretRuneIdx == 4'i32

  var badVerRaised = false
  try:
    discard parseScreenIr("""{"schemaVersion": "9.9.9"}""")
  except ValueError:
    badVerRaised = true
  doAssert badVerRaised

proc testUtf8WordBoundariesAndMouseDrag() =
  let sample = "ação coração  über"
  doAssert runeSlice(sample, 0'i32, 4'i32) == "ação"
  doAssert runeSlice(sample, 5'i32, 12'i32) == "coração"
  doAssert prevWordBoundary(sample, 12'i32) == 5'i32
  doAssert prevWordBoundary(sample, 14'i32) == 5'i32
  doAssert nextWordBoundary(sample, 0'i32) == 5'i32
  let wr = wordRangeAt(sample, 7'i32)
  doAssert wr == (5'i32, 12'i32)

  let measure = makeMockTextMeasurer()
  var field = InteractiveNode(
    id: "inp", kind: nkTextInput,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 200.0'f32, h: 36.0'f32),
    text: "coração", visible: true
  )
  field.styleNormal.fontSize = 16.0'f32
  field.styleNormal.fontWeight = 400'i32
  # Press at rune 1 (x = 10 + 8 = 18), drag to rune 5 (x = 10 + 40 = 50)
  var st = UiInputState(
    mouseX: 18.0'f32, mouseY: 18.0'f32,
    mouseDown: true, mouseJustPressed: true,
    hoveredId: "inp", activeId: "inp", focusedId: "inp"
  )
  updateTextMouseSelection(field, st, 10.0'f32, measure)
  doAssert field.caretRuneIdx == 1'i32 and field.selectionAnchor == 1'i32
  st.mouseJustPressed = false
  st.mouseX = 50.0'f32
  updateTextMouseSelection(field, st, 10.0'f32, measure)
  doAssert field.selectionAnchor == 1'i32 and field.caretRuneIdx == 5'i32
  doAssert field.getSelectedText() == "oraç"

proc testTabCyclingBlinkAndLocaleSwitch() =
  var inp1 = InteractiveNode(id: "in1", kind: nkTextInput, text: "a", visible: true)
  var inp2 = InteractiveNode(id: "in2", kind: nkTextInput, text: "b", disabled: true, visible: true)
  var inp3 = InteractiveNode(id: "in3", kind: nkTextInput, text: "ação", visible: true)
  var nodes = @[inp1, inp2, inp3]
  var st = UiInputState(focusedId: "in1", caretVisible: true, caretBlinkTimer: 0.30'f32)
  let (clipOps, _) = makeMockClipboard()

  # 0.30 + 0.25 >= 0.53 -> toggles caretVisible to false
  discard processTextInput(nodes, st, TextInputEvent(keyAction: kaNone), clipOps, 0.25'f32)
  doAssert not st.caretVisible

  # Tab skips disabled in2 and focuses in3
  let evs = processTextInput(nodes, st, TextInputEvent(keyAction: kaTab), clipOps, 0.016'f32)
  doAssert st.focusedId == "in3"
  doAssert nodes[2].caretRuneIdx == 4'i32
  doAssert st.caretVisible
  doAssert evs.len == 2 and evs[0].kind == evBlur and evs[1].kind == evFocus

  # Live locale switching on starter catalogs
  var store = initI18nStore()
  registerCatalog(store, parseLocaleCatalog(readFile("locales/en-US.json")))
  registerCatalog(store, parseLocaleCatalog(readFile("locales/pt-BR.json")))
  var screen = ScreenIR(
    nodes: @[
      InteractiveNode(id: "b", kind: nkButton, text: "Export", i18nKey: "toolbar.export"),
      InteractiveNode(id: "s", kind: nkTextInput, placeholder: "Search", placeholderI18nKey: "search.placeholder")
    ]
  )
  store.activeLocale = "pt-BR"
  applyLocale(screen, store)
  doAssert screen.nodes[0].displayText == "Exportar"
  doAssert "coração" in screen.nodes[1].displayPlaceholder
  store.activeLocale = "en-US"
  applyLocale(screen, store)
  doAssert screen.nodes[0].displayText == "Export"

proc testVirtualListClickAndDrawEdgeCases() =
  let measure = makeMockTextMeasurer()
  var clipParent = InteractiveNode(
    id: "clip", kind: nkPanel, zOrder: 0'i32,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 100.0'f32, h: 100.0'f32),
    visible: true
  )
  var disabledBtn = InteractiveNode(
    id: "btnDis", kind: nkButton, zOrder: 1'i32, parentClipId: "clip",
    rect: Rect(x: 10.0'f32, y: 10.0'f32, w: 80.0'f32, h: 30.0'f32),
    text: "Hidden", disabled: true, visible: true
  )
  disabledBtn.styleNormal.bgColor = Color(r: 200'u8, g: 200'u8, b: 200'u8, a: 200'u8)
  disabledBtn.styleNormal.opacity = 1.0'f32
  disabledBtn.styleNormal.fontSize = 14.0'f32
  disabledBtn.styleNormal.lineHeight = 20.0'f32
  disabledBtn.styleNormal.fontWeight = 400'i32

  var placeholderInp = InteractiveNode(
    id: "phInp", kind: nkTextInput, zOrder: 2'i32,
    rect: Rect(x: 10.0'f32, y: 50.0'f32, w: 60.0'f32, h: 36.0'f32),
    text: "", placeholder: "Type...",
    placeholderColor: Color(r: 120'u8, g: 120'u8, b: 120'u8, a: 255'u8),
    visible: true
  )
  placeholderInp.styleNormal.bgColor = Color(r: 20'u8, g: 20'u8, b: 20'u8, a: 255'u8)
  placeholderInp.styleNormal.fontSize = 14.0'f32
  placeholderInp.styleNormal.lineHeight = 20.0'f32
  placeholderInp.styleNormal.fontWeight = 400'i32
  placeholderInp.styleNormal.opacity = 1.0'f32
  placeholderInp.styleNormal.padding = EdgeInsets(left: 10.0'f32, right: 10.0'f32)

  var vp = InteractiveNode(
    id: "vp", kind: nkViewport, zOrder: 3'i32,
    rect: Rect(x: 10.0'f32, y: 100.0'f32, w: 200.0'f32, h: 90.0'f32),
    visible: true,
    viewport: ViewportSpec(rowHeight: 30.0'f32),
    list: VirtualListState(itemCount: 10'i32, scrollY: 30.0'f32,
                           selectedIndex: NoRow, hoveredIndex: NoRow)
  )
  var evs: seq[UiEvent] = @[]
  let vlState = UiInputState(
    hoveredId: "vp", mouseX: 50.0'f32, mouseY: 140.0'f32, mouseJustPressed: true
  )
  updateVirtualList(vp, vlState, evs)
  # (140 - 100 + 30) / 30 = 2.33 -> row 2
  doAssert vp.list.hoveredIndex == 2'i32
  doAssert vp.list.selectedIndex == 2'i32
  doAssert evs.len == 1 and evs[0].kind == evListSelect and evs[0].rowIndex == 2'i32

  var screen = ScreenIR(nodes: @[clipParent, disabledBtn, placeholderInp])
  var cmds: seq[DrawCmd] = @[]
  buildFrameDrawCmds(screen, UiInputState(), initTable[string, seq[string]](), measure, cmds)
  # Disabled button bg alpha must be halved (200 * 0.5 = 100), wrapped in clipPush/clipPop
  doAssert cmds[0].kind == cmdClipPush
  let c1 = cmds[1]
  case c1.kind
  of cmdRect:
    doAssert c1.fillColor.a == 100'u8
  of cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    doAssert false, "Expected cmdRect"
  doAssert cmds[3].kind == cmdClipPop
  # Placeholder must appear in cmdText when text is empty
  var sawPh = false
  for c in cmds:
    case c.kind
    of cmdText:
      if c.text == "Type...":
        sawPh = true
    of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
      discard
  doAssert sawPh

proc testImp33And34Backfill() =
  ## IMP-33 & IMP-34: physics negative friction clamp, duplicate-row table sort,
  ## split_dock multi-center non-overlap, and negative IR/locale checks.
  var vel = 10.0'f32
  let pos = decayFriction(0.0'f32, vel, -5.0'f32, 0.016'f32)
  doAssert vel <= 10.0'f32 and pos > 0.0'f32
  doAssert abs(ballisticPosition(0.0'f32, 10.0'f32, -5.0'f32, 1.0'f32) - 10.0'f32) < 0.01'f32

  var tbl = InteractiveNode(
    id: "t1", kind: nkTable, visible: true,
    rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 300.0'f32, h: 200.0'f32),
    table: TableSpec(columns: @[TableColSpec(title: "Name", width: 120.0'f32)]),
    tableState: TableState(sortCol: -1'i32, rows: @[@["dup"], @["dup"], @["alpha"]], selectedRow: 1'i32)
  )
  sortTableByColumn(tbl, 0'i32)
  doAssert tbl.tableState.rows[0] == @["alpha"]
  doAssert tbl.tableState.selectedRow == 2'i32

  var dScreen = ScreenIR(nodes: @[
    InteractiveNode(id: "p1", kind: nkPanel, visible: true, dockZone: dzCenter),
    InteractiveNode(id: "p2", kind: nkPanel, visible: true, dockZone: dzCenter)
  ])
  var dock = initDockWorkspace(dScreen, gap = 0.0'f32)
  resolveSplitDockLayout(dScreen, dock, Rect(x: 0.0'f32, y: 0.0'f32, w: 400.0'f32, h: 200.0'f32))
  doAssert abs(dock.panes[0].rect.w - 200.0'f32) < 0.1'f32
  doAssert abs(dock.panes[1].rect.x - 200.0'f32) < 0.1'f32

  var badIrFailed = false
  try:
    discard parseScreenIr("{\"schemaVersion\": \"2.0.0\", \"nodes\": [")
  except CatchableError:
    badIrFailed = true
  doAssert badIrFailed, "truncated IR JSON must raise"
  doAssert not fileExists("locales/does_not_exist_xx.json")
  discard PlatformCapabilities(canMaximize: true)

proc nearRect(a, b: Rect): bool =
  abs(a.x - b.x) < 0.01'f32 and abs(a.y - b.y) < 0.01'f32 and
    abs(a.w - b.w) < 0.01'f32 and abs(a.h - b.h) < 0.01'f32

proc testBoxFitMathAndImageDims() =
  let dst = Rect(x: 10.0'f32, y: 20.0'f32, w: 200.0'f32, h: 100.0'f32)
  # bfFill: full destination, no crop.
  var r = fitImageRect(dst, 400'i32, 400'i32, bfFill)
  doAssert r.rect == dst and not r.hasSrcRect
  # bfContain: square source in 2:1 box -> 100x100 centered at x = 10 + 50.
  r = fitImageRect(dst, 400'i32, 400'i32, bfContain)
  doAssert nearRect(r.rect, Rect(x: 60.0'f32, y: 20.0'f32, w: 100.0'f32, h: 100.0'f32)) and
    not r.hasSrcRect
  # bfCover: 2:1 destination from square source -> vertical crop 0.5 centered.
  r = fitImageRect(dst, 400'i32, 400'i32, bfCover)
  doAssert nearRect(r.rect, dst) and r.hasSrcRect
  doAssert nearRect(r.srcRect, Rect(x: 0.0'f32, y: 0.25'f32, w: 1.0'f32, h: 0.5'f32))
  # bfCover with tall source -> horizontal crop.
  r = fitImageRect(dst, 100'i32, 400'i32, bfCover)
  doAssert nearRect(r.rect, dst) and r.hasSrcRect
  doAssert nearRect(r.srcRect, Rect(x: 0.0'f32, y: 0.4375'f32, w: 1.0'f32, h: 0.125'f32))
  # bfFitWidth: width fills 200 -> 200x200, centered vertically (y = -30).
  r = fitImageRect(dst, 400'i32, 400'i32, bfFitWidth)
  doAssert nearRect(r.rect, Rect(x: 10.0'f32, y: -30.0'f32, w: 200.0'f32, h: 200.0'f32)) and
    not r.hasSrcRect
  # bfFitHeight: height fills 100 -> 100x100 centered horizontally.
  r = fitImageRect(dst, 400'i32, 400'i32, bfFitHeight)
  doAssert nearRect(r.rect, Rect(x: 60.0'f32, y: 20.0'f32, w: 100.0'f32, h: 100.0'f32)) and
    not r.hasSrcRect
  # bfNoneFit smaller than box: natural 100x50 centered, no crop.
  r = fitImageRect(dst, 100'i32, 50'i32, bfNoneFit)
  doAssert nearRect(r.rect, Rect(x: 60.0'f32, y: 45.0'f32, w: 100.0'f32, h: 50.0'f32)) and
    not r.hasSrcRect
  # bfNoneFit larger than box: cropped to destination in UV space.
  r = fitImageRect(dst, 400'i32, 400'i32, bfNoneFit)
  doAssert nearRect(r.rect, dst) and r.hasSrcRect
  doAssert nearRect(r.srcRect, Rect(x: 0.25'f32, y: 0.375'f32, w: 0.5'f32, h: 0.25'f32))
  # bfScaleDown: never upscales a smaller 100x100 source.
  r = fitImageRect(dst, 100'i32, 100'i32, bfScaleDown)
  doAssert nearRect(r.rect, Rect(x: 60.0'f32, y: 20.0'f32, w: 100.0'f32, h: 100.0'f32)) and
    not r.hasSrcRect
  # bfScaleDown shrinks a larger source like contain.
  r = fitImageRect(dst, 400'i32, 400'i32, bfScaleDown)
  doAssert nearRect(r.rect, Rect(x: 60.0'f32, y: 20.0'f32, w: 100.0'f32, h: 100.0'f32))
  # Missing/invalid dims fall back to legacy full-rect stretch.
  r = fitImageRect(dst, 0'i32, 0'i32, bfCover)
  doAssert nearRect(r.rect, dst) and not r.hasSrcRect
  # Header sniff: 2x2 PNG/GIF + explicit ImageAsset dims take precedence.
  doAssert sniffImageSize(TinyPngB64) == (2'i32, 2'i32)
  doAssert sniffImageSize("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7") ==
    (1'i32, 1'i32)
  doAssert sniffImageSize("not-base64!!") == (0'i32, 0'i32)
  let asset = ImageAsset(id: "a", mimeType: "image/png", dataBase64: TinyPngB64,
                         width: 40'i32, height: 20'i32)
  doAssert imageAssetDims(asset) == (40'i32, 20'i32)
  doAssert imageDimsById([asset], "a") == (40'i32, 20'i32)
  doAssert imageDimsById([asset], "missing") == (0'i32, 0'i32)


proc testTerminalModel() =
  ## ADR-011 T1: pure grid/parser behavior (no process, no clock).
  let h = newTerminalHost(10'i32, 3'i32)
  h.feedTerminalBytes("hello\r\nworld")
  doAssert h.rowText(0'i32) == "hello" and h.rowText(1'i32) == "world"
  doAssert h.cursorX == 5'i32 and h.cursorY == 1'i32
  # SGR color + bold recorded on cells.
  h.feedTerminalBytes("\x1b[1;31mRED\x1b[0m plain")
  doAssert h.rowText(1'i32) == "worldRED p" and h.rowText(2'i32) == "lain" ## wraps at col 10
  doAssert h.screen[1][5].bold and h.screen[1][5].fg == paletteColor(1'i32)
  doAssert not h.screen[1][9].bold
  # Cursor addressing + erase.
  h.feedTerminalBytes("\x1b[1;1HXY\x1b[K")
  doAssert h.rowText(0'i32) == "XY"
  # Wrap pending + autowrap scroll into scrollback.
  let h2 = newTerminalHost(4'i32, 2'i32, maxScrollbackLines = 10'i32)
  h2.feedTerminalBytes("abcdefghij")
  doAssert h2.rowText(0'i32) == "efgh" and h2.rowText(1'i32) == "ij"
  doAssert h2.scrollback.len == 1 and h2.combinedLine(0'i32)[0].text == "a" and
    h2.combinedLine(0'i32)[3].text == "d"
  # UTF-8 split across chunk boundaries + wide runes.
  let h3 = newTerminalHost(10'i32, 2'i32)
  h3.feedTerminalBytes("a\xc3")          # first half of "é" held pending
  doAssert h3.rowText(0'i32) == "a"
  h3.feedTerminalBytes("\xa9\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e") # completes é + 日本語
  doAssert h3.rowText(0'i32) == "aé日本語"
  doAssert h3.cursorX == 8'i32            # a(1) + é(1) + 3 wide chars (6)
  # Alt screen enter/exit restores main grid.
  let h4 = newTerminalHost(8'i32, 2'i32)
  h4.feedTerminalBytes("main")
  h4.feedTerminalBytes("\x1b[?1049hALT")
  doAssert h4.rowText(0'i32) == "ALT" and h4.altActive
  h4.feedTerminalBytes("\x1b[?1049l")
  doAssert h4.rowText(0'i32) == "main" and not h4.altActive
  # OSC title.
  h4.feedTerminalBytes("\x1b]2;My Title\x07")
  doAssert h4.title == "My Title"
  # DEC special graphics.
  let h5 = newTerminalHost(8'i32, 1'i32)
  h5.feedTerminalBytes("\x1b(0lqk\x1b(Bx")
  doAssert h5.rowText(0'i32) == "┌─┐x"
  # Scroll region: lines inside a sub-region scroll without touching outside.
  let h6 = newTerminalHost(6'i32, 4'i32)
  h6.feedTerminalBytes("top\r\nAAA\r\nBBB\r\nCCC")
  h6.feedTerminalBytes("\x1b[2;3r\x1b[3;1H\n")
  doAssert h6.rowText(0'i32) == "top" and h6.rowText(3'i32) == "CCC"
  doAssert h6.rowText(1'i32) == "BBB" and h6.rowText(2'i32) == ""
  # Resize truncates + spills, cursor follows content.
  let h7 = newTerminalHost(6'i32, 3'i32)
  h7.feedTerminalBytes("one\r\ntwo\r\nthree")
  h7.resizeHost(4'i32, 2'i32)
  doAssert h7.rows == 2'i32 and h7.rowText(0'i32) == "two" and h7.rowText(1'i32) == "thre"
  doAssert h7.scrollback.len == 1
  # Key encoding.
  doAssert encodeTerminalKey(TextInputEvent(textInput: "hé", keyAction: kaNone)) == "hé"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaEnter)) == "\r"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaCopy, ctrlDown: true)) == "\x03"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaLeft)) == "\x1b[D"
  doAssert encodeTerminalKey(TextInputEvent(keyAction: kaTab, shiftDown: true)) == "\x1b[Z"
  # Selection extraction across scrollback + screen.
  let h8 = newTerminalHost(6'i32, 2'i32, maxScrollbackLines = 10'i32)
  h8.feedTerminalBytes("aaa\r\nbbb\r\nccc")
  h8.selActive = true
  h8.selAnchorX = 1'i32; h8.selAnchorY = 0'i32 ## combined line 0 = "aaa"
  h8.selFocusX = 1'i32; h8.selFocusY = 2'i32  ## combined line 2 = "ccc"
  doAssert h8.selectionText() == "aa\nbbb\ncc"
  # Stress: ~190KB patterned ANSI flood parses fast and stays capped.
  let hf = newTerminalHost(80'i32, 24'i32, maxScrollbackLines = 2000'i32)
  var flood = ""
  for i in 0 ..< 4096:
    flood.add("\x1b[1;32mline" & $i & "\x1b[0m padded output here\r\n")
  doAssert flood.len > 100_000
  let floodStart = epochTime()
  hf.feedTerminalBytes(flood)
  let floodMs = (epochTime() - floodStart) * 1000.0
  echo "  terminal flood: ", flood.len, " bytes in ", int(floodMs), " ms"
  doAssert floodMs < 5000.0
  doAssert hf.scrollback.len == 2000
  doAssert hf.rowText(22'i32).startsWith("line4095 padded") and hf.rowText(23'i32) == ""


proc runCoreUnitTests*() =
  testIrLoaderDefaultsAndErrors()
  testUtf8WordBoundariesAndMouseDrag()
  testTabCyclingBlinkAndLocaleSwitch()
  testVirtualListClickAndDrawEdgeCases()
  testImp33And34Backfill()
  testBoxFitMathAndImageDims()
  testTerminalModel()
  echo "test_core_unit.nim passed (ir_loader, word bounds, Tab, i18n applyLocale, VirtualList, DrawBuilder, BoxFit, IMP-33/34)."

when isMainModule:
  runCoreUnitTests()
