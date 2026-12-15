proc layoutFlex(w: Widget; path: string; outerC: BoxConstraints; isRow: bool;
                measure: TextMeasurer; store: I18nStore;
                bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let c = clampExplicitConstraints(w, outerC)
  let innerC = deflate(c, w.padding)
  let padH = w.padding.left + w.padding.right
  let padV = w.padding.top + w.padding.bottom
  let maxMain = if isRow: innerC.maxW else: innerC.maxH
  let maxCross = if isRow: innerC.maxH else: innerC.maxW
  let mainBounded = maxMain < Unbounded * 0.5'f32
  let crossBounded = maxCross < Unbounded * 0.5'f32

  var laid = newSeq[LaidOutNode](w.children.len)
  var visIndices: seq[int] = @[]
  for i, ch in w.children:
    if ch.visible: visIndices.add(i)

  var usedMain = 0.0'f32
  var maxChildCross = 0.0'f32
  var totalFlex = 0'i32
  for i in visIndices:
    let ch = w.children[i]
    let fw = childFlexWeight(ch)
    if fw > 0'i32:
      totalFlex += fw
    else:
      let cc =
        if w.crossAlign == caaStretch and crossBounded:
          (if isRow: tightHeight(Unbounded, maxCross) else: tightWidth(maxCross, Unbounded))
        else:
          (if isRow: loose(Unbounded, maxCross) else: loose(maxCross, Unbounded))
      let res = layoutRel(ch, path & "_" & $i, cc, measure, store, bakedScreens)
      laid[i] = res
      let mSz = if isRow: res.rect.w else: res.rect.h
      let xSz = if isRow: res.rect.h else: res.rect.w
      usedMain += mSz
      maxChildCross = max(maxChildCross, xSz)

  let n = visIndices.len
  let totalGaps = if n > 1: w.gap * float32(n - 1) else: 0.0'f32
  let availMain = if mainBounded: max(0.0'f32, maxMain - usedMain - totalGaps) else: 0.0'f32

  if totalFlex > 0'i32:
    for i in visIndices:
      let ch = w.children[i]
      let fw = childFlexWeight(ch)
      if fw > 0'i32:
        let share = if mainBounded: availMain * (float32(fw) / float32(totalFlex)) else: Unbounded
        let minMain = if mainBounded and isTightFlex(ch): share else: 0.0'f32
        let stretchC = w.crossAlign == caaStretch and crossBounded
        let minCross = if stretchC: maxCross else: 0.0'f32
        let cc = if isRow: BoxConstraints(minW: minMain, maxW: share, minH: minCross, maxH: maxCross)
                 else: BoxConstraints(minW: minCross, maxW: maxCross, minH: minMain, maxH: share)
        let res = layoutRel(ch, path & "_" & $i, cc, measure, store, bakedScreens)
        laid[i] = res
        let mSz = if isRow: res.rect.w else: res.rect.h
        let xSz = if isRow: res.rect.h else: res.rect.w
        usedMain += mSz
        maxChildCross = max(maxChildCross, xSz)

  let minContCross = if isRow: innerC.minH else: innerC.minW
  if w.crossAlign == caaStretch and not crossBounded and n > 0:
    let targetCross = max(minContCross, maxChildCross)
    for i in visIndices:
      let mSz = if isRow: laid[i].rect.w else: laid[i].rect.h
      let cc = if isRow: tight(mSz, targetCross) else: tight(targetCross, mSz)
      laid[i] = layoutRel(w.children[i], path & "_" & $i, cc, measure, store, bakedScreens)
    maxChildCross = targetCross

  let rawMain = usedMain + totalGaps
  let contSize = constrain(c, Size(
    w: (if isRow: rawMain else: max(minContCross, maxChildCross)) + padH,
    h: (if isRow: max(minContCross, maxChildCross) else: rawMain) + padV
  ))
  let innerMain = max(0.0'f32, (if isRow: contSize.w - padH else: contSize.h - padV))
  let innerCross = max(0.0'f32, (if isRow: contSize.h - padV else: contSize.w - padH))
  let leftover = max(0.0'f32, innerMain - rawMain)

  var cursor = 0.0'f32
  var extraGap = 0.0'f32
  case w.mainAlign
  of maaStart: cursor = 0.0'f32
  of maaCenter: cursor = leftover * 0.5'f32
  of maaEnd: cursor = leftover
  of maaSpaceBetween:
    if n > 1: extraGap = leftover / float32(n - 1)
  of maaSpaceAround:
    if n > 0:
      let step = leftover / float32(n)
      cursor = step * 0.5'f32; extraGap = step
  of maaSpaceEvenly:
    if n > 0:
      let step = leftover / float32(n + 1)
      cursor = step; extraGap = step

  ## AUDIT §7: baseline alignment (rows only) via flex_leaf.baselineOf.
  var rowBaselines: seq[float32] = @[]
  var maxBase = 0.0'f32
  if isRow and w.crossAlign == caaBaseline:
    rowBaselines.setLen(laid.len)
    for i in visIndices:
      rowBaselines[i] = baselineOf(laid[i].widget, laid[i].rect.h, store)
      maxBase = max(maxBase, rowBaselines[i])

  var outChildren = newSeqOfCap[LaidOutNode](n)
  for idxPos, i in visIndices:
    var ch = laid[i]
    let mSz = if isRow: ch.rect.w else: ch.rect.h
    let xSz = if isRow: ch.rect.h else: ch.rect.w
    let crossOff =
      case w.crossAlign
      of caaStart, caaStretch: 0.0'f32
      of caaBaseline: (if rowBaselines.len > 0: maxBase - rowBaselines[i] else: 0.0'f32)
      of caaCenter: (innerCross - xSz) * 0.5'f32
      of caaEnd: innerCross - xSz
    ch.rect.x = w.padding.left + (if isRow: cursor else: crossOff)
    ch.rect.y = w.padding.top + (if isRow: crossOff else: cursor)
    cursor += mSz + (if idxPos + 1 < n: w.gap + extraGap else: 0.0'f32)
    outChildren.add(ch)

  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: contSize.w, h: contSize.h),
              children: outChildren)

proc layoutScaffold(w: Widget; path: string; outerC: BoxConstraints; measure: TextMeasurer;
                    store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let c = clampExplicitConstraints(w, outerC)
  let totalW = if c.isBoundedW(): c.maxW else: max(c.minW, 1000.0'f32)
  let totalH = if c.isBoundedH(): c.maxH else: max(c.minH, 700.0'f32)
  let innerW = max(0.0'f32, totalW - w.padding.left - w.padding.right)
  let innerH = max(0.0'f32, totalH - w.padding.top - w.padding.bottom)
  let padL = w.padding.left; let padT = w.padding.top
  var slots = w.children
  while slots.len < 4: slots.add(Widget(visible: false))
  var outChildren: seq[LaidOutNode] = @[]
  var topH = 0.0'f32; var botH = 0.0'f32
  if slots[0].visible:
    var topN = layoutRel(slots[0], path & "_top", tightWidth(innerW, innerH), measure, store, bakedScreens)
    topN.rect.x = padL; topN.rect.y = padT
    topH = topN.rect.h; outChildren.add(topN)
  var statusN: LaidOutNode; var hasStatus = false
  if slots[3].visible:
    statusN = layoutRel(slots[3], path & "_status", tightWidth(innerW, max(0.0'f32, innerH - topH)),
                        measure, store, bakedScreens)
    botH = min(statusN.rect.h, max(0.0'f32, innerH - topH)); hasStatus = true
  let midH = max(0.0'f32, innerH - topH - botH)
  var sideW = 0.0'f32
  if slots[1].visible:
    var sideN = layoutRel(slots[1], path & "_side", tightHeight(innerW, midH), measure, store, bakedScreens)
    sideN.rect.x = padL; sideN.rect.y = padT + topH
    sideW = min(sideN.rect.w, innerW); outChildren.add(sideN)
  if slots[2].visible:
    let bodyW = max(0.0'f32, innerW - sideW)
    var bodyN = layoutRel(slots[2], path & "_body", tight(bodyW, midH), measure, store, bakedScreens)
    bodyN.rect.x = padL + sideW; bodyN.rect.y = padT + topH
    outChildren.add(bodyN)
  if hasStatus:
    statusN.rect.x = padL; statusN.rect.y = padT + max(topH, innerH - botH)
    outChildren.add(statusN)
  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: totalW, h: totalH),
              children: outChildren)

proc layoutWrap(w: Widget; path: string; outerC: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  ## Greedy flow layout (Phase 17, docs/13 §5.2): children fill lines along the
  ## main (horizontal) axis, wrapping when the next child would exceed the
  ## bounded inner width. Unbounded width never wraps (single line).
  let c = clampExplicitConstraints(w, outerC)
  let innerC = deflate(c, w.padding)
  let padH = w.padding.left + w.padding.right
  let padV = w.padding.top + w.padding.bottom
  let boundedW = innerC.isBoundedW()
  let maxMain = innerC.maxW
  let childC = loose(innerC.maxW, innerC.maxH)
  var laid: seq[LaidOutNode] = @[]
  for i, ch in w.children:
    if ch.visible:
      laid.add(layoutRel(ch, path & "_" & $i, childC, measure, store, bakedScreens))
  var lines: seq[seq[int]] = @[]
  var lineMains: seq[float32] = @[]
  var lineCrosses: seq[float32] = @[]
  for idx in 0 ..< laid.len:
    let cw = laid[idx].rect.w
    if lines.len == 0 or lines[^1].len == 0:
      if lines.len == 0:
        lines.add(@[]); lineMains.add(0.0'f32); lineCrosses.add(0.0'f32)
    elif boundedW and lineMains[^1] + w.gap + cw > maxMain + 0.01'f32:
      lines.add(@[]); lineMains.add(0.0'f32); lineCrosses.add(0.0'f32)
    if lines[^1].len > 0:
      lineMains[^1] += w.gap
    lineMains[^1] += cw
    lineCrosses[^1] = max(lineCrosses[^1], laid[idx].rect.h)
    lines[^1].add(idx)
  var maxLineMain = 0.0'f32
  var totalCross = 0.0'f32
  for li in 0 ..< lines.len:
    maxLineMain = max(maxLineMain, lineMains[li])
    totalCross += lineCrosses[li] + (if li > 0: w.gap else: 0.0'f32)
  let natW = if boundedW: min(maxMain, maxLineMain) else: maxLineMain
  let contSize = constrain(c, Size(w: natW + padH, h: totalCross + padV))
  let innerMain = max(0.0'f32, contSize.w - padH)
  var lineY = w.padding.top
  for li in 0 ..< lines.len:
    let n = lines[li].len
    let leftover = max(0.0'f32, innerMain - lineMains[li])
    var cursor = 0.0'f32
    var extraGap = 0.0'f32
    case w.mainAlign
    of maaStart: cursor = 0.0'f32
    of maaCenter: cursor = leftover * 0.5'f32
    of maaEnd: cursor = leftover
    of maaSpaceBetween:
      if n > 1: extraGap = leftover / float32(n - 1)
    of maaSpaceAround:
      if n > 0:
        let step = leftover / float32(n)
        cursor = step * 0.5'f32; extraGap = step
    of maaSpaceEvenly:
      if n > 0:
        let step = leftover / float32(n + 1)
        cursor = step; extraGap = step
    var lineMaxBase = 0.0'f32
    if w.crossAlign == caaBaseline:
      for idx in lines[li]:
        lineMaxBase = max(lineMaxBase, baselineOf(laid[idx].widget, laid[idx].rect.h, store))
    for pos, idx in lines[li]:
      let crossOff =
        case w.crossAlign
        of caaStart, caaStretch: 0.0'f32
        of caaBaseline: lineMaxBase - baselineOf(laid[idx].widget, laid[idx].rect.h, store)
        of caaCenter: (lineCrosses[li] - laid[idx].rect.h) * 0.5'f32
        of caaEnd: lineCrosses[li] - laid[idx].rect.h
      laid[idx].rect.x = w.padding.left + cursor
      laid[idx].rect.y = lineY + crossOff
      cursor += laid[idx].rect.w + (if pos + 1 < n: w.gap + extraGap else: 0.0'f32)
    lineY += lineCrosses[li] + w.gap
  let aid = if w.id.len > 0: w.id else: path
  LaidOutNode(autoId: aid, widget: w, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: contSize.w, h: contSize.h),
              children: laid)

