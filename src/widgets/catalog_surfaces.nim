## Surface constructors: list tile, card, expansion tile, stepper, carousel, pickers.
## Layer 2.5 (widgets): imports contracts/*, ./[theme, widget_types, catalog] ONLY.

import contracts/[events, geometry, style]
import ./[catalog, theme, widget_types]

const MonthNames* = ["January", "February", "March", "April", "May", "June",
                     "July", "August", "September", "October", "November", "December"]

func visW(w: Widget): bool {.inline.} =
  w.visible or w.id.len > 0 or w.children.len > 0

func selVariant(sel: bool): ButtonVariant {.inline.} =
  if sel: bvPrimary else: bvDefault

proc listTile*(id: string; title: string; subtitle = "";
               leading: Widget = Widget(visible: false);
               trailing: Widget = Widget(visible: false);
               theme = defaultDarkTheme();
               onPress: proc () {.closure.} = nil;
               onEvent: proc (ev: events.UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "listTile")
  ## AUDIT §5.2: title/subtitle hierarchy (600-weight title, smaller muted
  ## subtitle) and an interactive button node (hover/press/click).
  var titleW = text(id = id & ":title", text = title, theme = theme)
  titleW.styleNormal.fontWeight = 600'i32
  var inner: seq[Widget] = @[titleW]
  if subtitle.len > 0:
    var subW = text(id = id & ":subtitle", text = subtitle, theme = theme)
    subW.styleNormal = baseVisualStyle(theme, Color(), Color(), theme.textMuted,
                                       400'i32, max(10.0'f32, theme.fontSizeBase - 2.0'f32),
                                       0.0'f32, 0.0'f32)
    subW.hasExplicitStyle = true
    inner.add(subW)
  var rowCh: seq[Widget] = @[]
  if visW(leading): rowCh.add(leading)
  rowCh.add(column(id = id & ":texts", gap = 2.0'f32, children = inner))
  rowCh.add(expanded(child = sizedBox()))
  if visW(trailing): rowCh.add(trailing)
  let sty = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  let styHov = baseVisualStyle(theme, theme.bgElevated, theme.accent, theme.textMain,
                               400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  var styAct = styHov
  styAct.bgColor = theme.bgApp
  var styFoc = styHov
  styFoc.borderWidth = 2.0'f32
  styFoc.outlineColor = theme.focusRing
  styFoc.outlineWidth = 2.0'f32
  styFoc.outlineOffset = 2.0'f32
  Widget(id: id, kind: wkListTile, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, styleHover: styHov, styleActive: styAct, styleFocus: styFoc,
         hasExplicitStyle: true, text: title, cursor: ckPointer,
         onPress: onPress, onEvent: onEvent, visible: true,
         children: @[row(id = id & ":row", gap = 12.0'f32, padding = padAll(16.0'f32), children = rowCh)])

proc card*(id: string; child: Widget; theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "card")
  let sty = withElevation(baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusLg), 1'i32)
  Widget(id: id, kind: wkCard, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, visible: true,
         children: @[padding(padAll(16.0'f32), child)])

proc expansionTile*(id: string; header: Widget; body: Widget; initiallyExpanded = false;
                    theme = defaultDarkTheme();
                    onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "expansionTile")
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkExpansionTile, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, onEvent: onEvent,
         expandedInit: initiallyExpanded, hasExpandedInit: true, visible: true,
         children: @[header, body])

proc stepper*(id: string; stepTitles: seq[string]; currentStep = 0'i32;
              theme = defaultDarkTheme()): Widget =
  requireWidgetId(id, "stepper")
  var rows: seq[Widget] = @[]
  for i, t in stepTitles:
    ## AUDIT §5.2: status glyphs + step numbers (was ASCII "done:/now:/todo:").
    let (glyph, wgt, colr) = if int32(i) < currentStep: ("✓", 400'i32, theme.success)
                             elif int32(i) == currentStep: ("●", 700'i32, theme.accentFg)
                             else: ("○", 400'i32, theme.textMuted)
    var stepW = text(id = id & ":step:" & $i, text = glyph & " " & $(i + 1) & ". " & t, theme = theme)
    stepW.styleNormal.fontWeight = wgt
    stepW.styleNormal.textColor = colr
    rows.add(row(id = id & ":steprow:" & $i, gap = 4.0'f32, children = @[stepW]))
  let sty = baseVisualStyle(theme, theme.bgSurface, Color(), theme.textMain,
                            400'i32, 0.0'f32, 0.0'f32, 0.0'f32)
  Widget(id: id, kind: wkStepper, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true, visible: true, children: rows)

proc carousel*(id: string; pageIndex: int32; pages: seq[Widget];
               fixedW = -1.0'f32; fixedH = -1.0'f32): Widget =
  requireWidgetId(id, "carousel")
  var ch: seq[Widget] = @[]
  if pageIndex >= 0'i32 and int(pageIndex) < pages.len:
    ch = @[pages[int(pageIndex)]]
  Widget(id: id, kind: wkCarousel, fixedW: fixedW, fixedH: fixedH,
         listItemCount: int32(pages.len), pages: pages,
         pageIndex: pageIndex, axis: axHorizontal, scrollPhys: spClamping,
         visible: true, children: ch)

func isLeapYear(y: int32): bool {.inline.} =
  (y mod 4'i32 == 0'i32) and ((y mod 100'i32 != 0'i32) or (y mod 400'i32 == 0'i32))

func daysInMonth*(year: int32; month: int32): int32 =
  let m = clamp(month, 1'i32, 12'i32)
  if m == 2'i32: (if isLeapYear(year): 29'i32 else: 28'i32)
  elif m == 4'i32 or m == 6'i32 or m == 9'i32 or m == 11'i32: 30'i32
  else: 31'i32


func firstWeekday*(year: int32; month: int32): int32 =
  ## Gregorian weekday of day 1 (0 = Sunday) via Zeller congruence.
  ## h: 0=Saturday .. 6=Friday; wd = (h + 6) mod 7 converts to 0=Sunday.
  var y = year
  var m = clamp(month, 1'i32, 12'i32)
  if m <= 2'i32:
    m += 12'i32; y -= 1'i32
  let k = y mod 100'i32
  let j = y div 100'i32
  let h = (1'i32 + (13'i32 * (m + 1'i32)) div 5'i32 + k + k div 4'i32 +
           j div 4'i32 + 5'i32 * j) mod 7'i32
  (h + 6'i32) mod 7'i32

proc makeDateDayCallback(pickerId: string; dayVal: int32;
                         cb: proc (ev: UiEvent) {.closure.}): proc () {.closure.} =
  ## Per-day closure factory: captures fresh values per button so each day
  ## reports its own day (not the loop's final value).
  if cb == nil: return nil
  let pid = pickerId
  let day = dayVal
  let cbRef = cb
  result = proc () {.closure.} =
    cbRef(UiEvent(kind: evChange, targetId: pid, rowIndex: day))

proc datePicker*(id: string; year: int32; month: int32; day: int32;
                 theme = defaultDarkTheme();
                 onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "datePicker")
  let y = max(1'i32, year)
  let mo = clamp(month, 1'i32, 12'i32)
  let dim = daysInMonth(y, mo)
  let dSel = clamp(day, 1'i32, dim)
  let lead = int(firstWeekday(y, mo))
  var weekRows: seq[Widget] = @[]
  var cur: seq[Widget] = @[]
  var wi = 0
  proc flushRow(rows: var seq[Widget]; cur: var seq[Widget]; idx: var int) =
    if cur.len > 0:
      rows.add(row(id = id & ":week:" & $idx, gap = 4.0'f32, children = cur))
      cur = @[]
      inc idx
  for _ in 0 ..< lead:
    cur.add(sizedBox(36.0'f32, 28.0'f32))
  for d in 1'i32 .. dim:
    ## AUDIT bug #13: tight cell padding (button defaults left 4px of text).
    var dayBtn = button(id & ":day:" & $d, $d, "", selVariant(d == dSel),
                        fixedW = 36.0'f32, fixedH = 28.0'f32,
                        onPress = makeDateDayCallback(id, d, onEvent),
                        theme = theme)
    let cellPad = padAll(2.0'f32)
    dayBtn.styleNormal.padding = cellPad
    dayBtn.styleHover.padding = cellPad
    dayBtn.styleActive.padding = cellPad
    dayBtn.styleFocus.padding = cellPad
    cur.add(dayBtn)
    if cur.len == 7:
      flushRow(weekRows, cur, wi)
  flushRow(weekRows, cur, wi)
  var colCh: seq[Widget] = @[text(id = id & ":hdr", text = MonthNames[int(mo - 1'i32)] & " " & $y,
                                 theme = theme)]
  ## AUDIT §5.2: weekday header row (Su..Sa) above the day grid.
  var wdBtns: seq[Widget] = @[]
  for wdName in ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]:
    var wdW = text(id = id & ":wd:" & wdName, text = wdName, theme = theme)
    wdW.styleNormal.textColor = theme.textMuted
    wdW.styleNormal.fontWeight = 600'i32
    wdW.styleNormal.textAlign = taCenter
    wdW.fixedW = 36.0'f32
    wdBtns.add(wdW)
  colCh.add(row(id = id & ":weekdayhdr", gap = 4.0'f32, children = wdBtns))
  for r in weekRows: colCh.add(r)
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkDatePicker, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true,
         accentColor: theme.accent, visible: true,
         children: @[column(id = id & ":col", gap = 4.0'f32, padding = padAll(8.0'f32), children = colCh)])

func twoDigit(v: int32): string {.inline.} =
  if v < 10'i32: "0" & $v else: $v

proc timePicker*(id: string; hour: int32; minute: int32;
                 theme = defaultDarkTheme();
                 onEvent: proc (ev: UiEvent) {.closure.} = nil): Widget =
  requireWidgetId(id, "timePicker")
  let hSel = clamp(hour, 0'i32, 23'i32)
  let mSel = clamp(minute, 0'i32, 59'i32)
  let tpCb = onEvent
  let tpId = id
  ## AUDIT §5.2: full hour/minute grids (was 4 hardcoded hours/minutes).
  proc cellBtn(cid, label: string; sel: bool; packedVal: int32): Widget =
    let cb = tpCb
    let pid = tpId
    result = button(cid, label, "", selVariant(sel), fixedW = 40.0'f32, fixedH = 28.0'f32,
                    onPress = (if cb != nil:
                                 proc () {.closure.} = cb(UiEvent(kind: evChange, targetId: pid, rowIndex: packedVal))
                               else: nil),
                    theme = theme)
    let cellPad = padAll(2.0'f32)
    result.styleNormal.padding = cellPad
    result.styleHover.padding = cellPad
    result.styleActive.padding = cellPad
    result.styleFocus.padding = cellPad
  var hourRows: seq[Widget] = @[]
  var hRow: seq[Widget] = @[]
  for h in 0'i32 .. 23'i32:
    hRow.add(cellBtn(id & ":hour:" & $h, twoDigit(h), h == hSel, h * 60'i32 + mSel))
    if hRow.len == 8:
      hourRows.add(row(id = id & ":hours:" & $hourRows.len, gap = 4.0'f32, children = hRow))
      hRow = @[]
  if hRow.len > 0:
    hourRows.add(row(id = id & ":hours:" & $hourRows.len, gap = 4.0'f32, children = hRow))
  var minRows: seq[Widget] = @[]
  var mRow: seq[Widget] = @[]
  for m in 0'i32 .. 55'i32:
    if m mod 5'i32 != 0'i32: continue
    mRow.add(cellBtn(id & ":min:" & $m, twoDigit(m), m == mSel, hSel * 60'i32 + m))
    if mRow.len == 6:
      minRows.add(row(id = id & ":mins:" & $minRows.len, gap = 4.0'f32, children = mRow))
      mRow = @[]
  if mRow.len > 0:
    minRows.add(row(id = id & ":mins:" & $minRows.len, gap = 4.0'f32, children = mRow))
  var colCh: seq[Widget] = @[
    text(id = id & ":val", text = twoDigit(hSel) & ":" & twoDigit(mSel), theme = theme)]
  for r in hourRows: colCh.add(r)
  for r in minRows: colCh.add(r)
  let sty = baseVisualStyle(theme, theme.bgElevated, theme.border, theme.textMain,
                            400'i32, 0.0'f32, 1.0'f32, theme.radiusMd)
  Widget(id: id, kind: wkTimePicker, fixedW: -1.0'f32, fixedH: -1.0'f32,
         styleNormal: sty, hasExplicitStyle: true,
         accentColor: theme.accent, visible: true,
         children: @[column(id = id & ":col", gap = 6.0'f32, padding = padAll(8.0'f32), children = colCh)])
