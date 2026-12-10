## Pure Flutter Single-Pass BoxConstraints Layout Solver (Constraints-Down / Sizes-Up / Position).
## Layer 2.5 (widgets): imports contracts/*, core/[i18n], ./[constraints, theme, widget_types], std/* ONLY.

import std/[math, tables]
import contracts/[geometry, i18n_types, nodes, style]
import core/i18n
import ./[constraints, theme, widget_types]

type
  LaidOutNode* = object
    autoId*: string
    widget*: Widget
    rect*: Rect
    resolvedText*: string
    resolvedPlaceholder*: string
    children*: seq[LaidOutNode]

func mapArgs(t: Table[string, string]): seq[(string, string)] =
  for k, v in t.pairs: result.add((k, v))

proc resolveWidgetLabel(w: Widget; store: I18nStore): string =
  if w.i18nKey.len > 0 and store.catalogs.len > 0:
    return store.resolveText(w.i18nKey, mapArgs(w.i18nArgs), w.text)
  w.text

proc resolveWidgetPlaceholder(w: Widget; store: I18nStore): string =
  if w.placeholderI18nKey.len > 0 and store.catalogs.len > 0:
    return store.resolveText(w.placeholderI18nKey, mapArgs(w.i18nArgs), w.placeholder)
  w.placeholder

func childFlexWeight(w: Widget): int32 {.inline.} =
  if w.flex > 0'i32: w.flex
  elif w.kind in {wkExpanded, wkFlexible}: 1'i32
  else: 0'i32

func isTightFlex(w: Widget): bool {.inline.} =
  if w.kind == wkFlexible: false
  else: w.kind == wkExpanded or w.flex > 0'i32

func clampExplicitConstraints(w: Widget; c: BoxConstraints): BoxConstraints =
  result = c
  if w.hasExplicitWidth():
    let fw = clamp(w.fixedW, c.minW, max(c.minW, c.maxW))
    result.minW = fw; result.maxW = fw
  if w.hasExplicitHeight():
    let fh = clamp(w.fixedH, c.minH, max(c.minH, c.maxH))
    result.minH = fh; result.maxH = fh

proc layoutRel*(w: Widget; path: string; c: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode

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

  var outChildren = newSeqOfCap[LaidOutNode](n)
  for idxPos, i in visIndices:
    var ch = laid[i]
    let mSz = if isRow: ch.rect.w else: ch.rect.h
    let xSz = if isRow: ch.rect.h else: ch.rect.w
    let crossOff =
      case w.crossAlign
      of caaStart, caaStretch: 0.0'f32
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

proc layoutRel*(w: Widget; path: string; c: BoxConstraints; measure: TextMeasurer;
                store: I18nStore; bakedScreens: Table[string, ScreenIR]): LaidOutNode =
  let ec = clampExplicitConstraints(w, c)
  let aid = if w.id.len > 0: w.id else: path
  if not w.visible:
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: ec.minW, h: ec.minH))

  case w.kind
  of wkRow: return layoutFlex(w, path, ec, true, measure, store, bakedScreens)
  of wkColumn: return layoutFlex(w, path, ec, false, measure, store, bakedScreens)
  of wkScaffold: return layoutScaffold(w, path, ec, measure, store, bakedScreens)
  of wkExpanded, wkFlexible:
    if w.children.len > 0:
      var ch = layoutRel(w.children[0], path & "_0", ec, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size())
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkPadding, wkContainer:
    let pad = w.padding
    let innerC = deflate(ec, pad)
    let padH = pad.left + pad.right; let padV = pad.top + pad.bottom
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", innerC, measure, store, bakedScreens)
      ch.rect.x = pad.left; ch.rect.y = pad.top
      let sz = constrain(ec, Size(w: ch.rect.w + padH, h: ch.rect.h + padV))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let defW = if w.hasExplicitWidth(): w.fixedW else: padH
    let defH = if w.hasExplicitHeight(): w.fixedH else: padV
    let sz = constrain(ec, Size(w: defW, h: defH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkAlign:
    let innerC = deflate(ec, w.padding)
    let padH = w.padding.left + w.padding.right; let padV = w.padding.top + w.padding.bottom
    let outerW = if innerC.isBoundedW(): innerC.maxW else: innerC.minW
    let outerH = if innerC.isBoundedH(): innerC.maxH else: innerC.minH
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", loose(innerC.maxW, innerC.maxH), measure, store, bakedScreens)
      let cw = if innerC.isBoundedW(): max(outerW, ch.rect.w) else: max(innerC.minW, ch.rect.w)
      let chH = if innerC.isBoundedH(): max(outerH, ch.rect.h) else: max(innerC.minH, ch.rect.h)
      let sz = constrain(ec, Size(w: cw + padH, h: chH + padV))
      let avW = max(0.0'f32, sz.w - padH); let avH = max(0.0'f32, sz.h - padV)
      ch.rect.x = w.padding.left + clamp(w.alignX, 0.0'f32, 1.0'f32) * max(0.0'f32, avW - ch.rect.w)
      ch.rect.y = w.padding.top + clamp(w.alignY, 0.0'f32, 1.0'f32) * max(0.0'f32, avH - ch.rect.h)
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size(w: outerW + padH, h: outerH + padV))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkSizedBox:
    if w.children.len > 0 and w.children[0].visible:
      var ch = layoutRel(w.children[0], path & "_0", ec, measure, store, bakedScreens)
      ch.rect.x = 0.0'f32; ch.rect.y = 0.0'f32
      let sz = constrain(ec, Size(w: ch.rect.w, h: ch.rect.h))
      return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: @[ch])
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 0.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 0.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkStack:
    let innerC = deflate(ec, w.padding)
    let looseC = loose(innerC.maxW, innerC.maxH)
    var outCh: seq[LaidOutNode] = @[]
    var maxW = 0.0'f32; var maxH = 0.0'f32
    for i, ch in w.children:
      if not ch.visible: continue
      let lc = layoutRel(ch, path & "_" & $i, looseC, measure, store, bakedScreens)
      maxW = max(maxW, lc.rect.w); maxH = max(maxH, lc.rect.h)
      outCh.add(lc)
    let sz = constrain(ec, Size(w: maxW + w.padding.left + w.padding.right,
                                h: maxH + w.padding.top + w.padding.bottom))
    let availW = max(0.0'f32, sz.w - w.padding.left - w.padding.right)
    let availH = max(0.0'f32, sz.h - w.padding.top - w.padding.bottom)
    for j in 0 .. outCh.high:
      outCh[j].rect.x = w.padding.left + clamp(w.alignX, 0.0'f32, 1.0'f32) * max(0.0'f32, availW - outCh[j].rect.w)
      outCh[j].rect.y = w.padding.top + clamp(w.alignY, 0.0'f32, 1.0'f32) * max(0.0'f32, availH - outCh[j].rect.h)
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), children: outCh)
  of wkDivider:
    let dw = if ec.isBoundedW(): ec.maxW else: 120.0'f32
    let sz = constrain(ec, Size(w: dw, h: max(1.0'f32, w.fixedH)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkText, wkButton:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let lh = if st.lineHeight > 0.0'f32: st.lineHeight else: fs * 1.25'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let sz = constrain(ec, Size(w: tw + st.padding.left + st.padding.right, h: lh + st.padding.top + st.padding.bottom))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkTextInput:
    let ph = resolveWidgetPlaceholder(w, store)
    let sz = constrain(ec, Size(w: if w.hasExplicitWidth(): w.fixedW else: 180.0'f32,
                                h: if w.hasExplicitHeight(): w.fixedH else: 34.0'f32))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: w.text, resolvedPlaceholder: ph)
  of wkCheckbox:
    let txt = resolveWidgetLabel(w, store)
    let st = if w.hasExplicitStyle: w.styleNormal else: defaultFallbackVisualStyle()
    let fs = if st.fontSize > 0.0'f32: st.fontSize else: 13.0'f32
    let tw = if txt.len > 0: measure(txt, fs, st.fontWeight) else: 0.0'f32
    let sz = constrain(ec, Size(w: 28.0'f32 + tw + st.padding.left + st.padding.right,
                                h: max(24.0'f32, st.lineHeight + st.padding.top + st.padding.bottom)))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h), resolvedText: txt)
  of wkVirtualList:
    let rh = max(16.0'f32, w.listRowHeight)
    let natW = if ec.isBoundedW(): ec.maxW else: 280.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: float32(max(1'i32, w.listItemCount)) * rh
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkBakedView:
    var natW = 300.0'f32; var natH = 200.0'f32
    if w.bakedScreenId in bakedScreens:
      let bs = bakedScreens[w.bakedScreenId]
      natW = bs.refW1; natH = bs.refH1
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))
  of wkCustomViewport, wkScene2D, wkScene3D:
    let natW = if ec.isBoundedW(): ec.maxW else: 320.0'f32
    let natH = if ec.isBoundedH(): ec.maxH else: 220.0'f32
    let sz = constrain(ec, Size(w: natW, h: natH))
    return LaidOutNode(autoId: aid, widget: w, rect: Rect(w: sz.w, h: sz.h))

proc shiftAbsoluteRects(ln: var LaidOutNode; offX, offY: float32) =
  ln.rect.x += offX; ln.rect.y += offY
  for i in 0 .. ln.children.high:
    shiftAbsoluteRects(ln.children[i], ln.rect.x, ln.rect.y)

proc layoutWidgetTree*(root: Widget; rootConstraints: BoxConstraints; measure: TextMeasurer;
                       store = initI18nStore();
                       bakedScreens = initTable[string, ScreenIR]();
                       rootPath = "__w"): LaidOutNode =
  ## Runs Flutter 3-pass layout from rootConstraints and resolves window-space Rects.
  result = layoutRel(root, rootPath, rootConstraints, measure, store, bakedScreens)
  shiftAbsoluteRects(result, 0.0'f32, 0.0'f32)
