## Viewport (VirtualList) DrawCmd emission, extracted from draw_builder.nim.
## Layer 2 (core): imports draw_builder helpers + contracts + scene2d/virtual_list ONLY.

import std/[math, tables]
import contracts/[draw_cmd, geometry, i18n_types, nodes, style]
import ./draw_primitives
import ./[scene2d, virtual_list]

type
  ImageDimsKey = object
    dataPtr: uint
    dataLen: int32
  ImageDimsEntry = object
    dims: tuple[w, h: int32]
    data: string ## payload snapshot for exact hit validation

const
  ImageDimsCacheCap* = 64
  ImageDimsCacheMaxBytes* = 1_048_576 ## 1 MiB cached payload bytes per thread
  ImageDimsCacheMaxEntryBytes* = 262_144 ## 256 KiB per-entry snapshot cap
var imageDimsCache {.threadvar.}: Table[ImageDimsKey, ImageDimsEntry]
var imageDimsOrder {.threadvar.}: seq[ImageDimsKey]
var imageDimsBytes {.threadvar.}: int
var imageDimsInit {.threadvar.}: bool

proc imageDimsCacheStats*(): tuple[entries, bytes: int] =
  ## Current per-thread cache occupancy (bytes = sum of payload snapshots).
  if not imageDimsInit: return (0, 0)
  result = (imageDimsCache.len, imageDimsBytes)

proc sniffImageSizeCached(dataBase64: string): tuple[w, h: int32] =
  ## Bounded per-thread cache around header sniffing; baked dimensions take
  ## the explicit path in cachedImageDimsById and never touch this cache.
  ## The payload copy is compared on hit because same-length string assignment
  ## can reuse the original buffer address with different content. Entries
  ## are bounded by count and total payload bytes; oversized payloads bypass
  ## the cache and are sniffed directly.
  if dataBase64.len == 0: return (0'i32, 0'i32)
  if dataBase64.len > ImageDimsCacheMaxEntryBytes:
    return sniffImageSize(dataBase64)
  if not imageDimsInit:
    imageDimsCache = initTable[ImageDimsKey, ImageDimsEntry]()
    imageDimsOrder = @[]
    imageDimsBytes = 0
    imageDimsInit = true
  let key = ImageDimsKey(dataPtr: cast[uint](dataBase64[0].addr),
                         dataLen: int32(dataBase64.len))
  var hit = false
  var hitDims: tuple[w, h: int32]
  imageDimsCache.withValue(key, entry):
    if entry[].data == dataBase64:
      hit = true
      hitDims = entry[].dims
  if hit: return hitDims
  let dims = sniffImageSize(dataBase64)
  if key in imageDimsCache:
    imageDimsBytes -= imageDimsCache[key].data.len
    imageDimsCache[key] = ImageDimsEntry(dims: dims, data: dataBase64)
    imageDimsBytes += dataBase64.len
    return dims
  while imageDimsOrder.len > 0 and
      (imageDimsOrder.len >= ImageDimsCacheCap or
       imageDimsBytes + dataBase64.len > ImageDimsCacheMaxBytes):
    let oldKey = imageDimsOrder[0]
    imageDimsOrder.delete(0)
    if oldKey in imageDimsCache:
      imageDimsBytes -= imageDimsCache[oldKey].data.len
      imageDimsCache.del(oldKey)
  imageDimsOrder.add(key)
  imageDimsCache[key] = ImageDimsEntry(dims: dims, data: dataBase64)
  imageDimsBytes += dataBase64.len
  result = dims

proc cachedImageDimsById*(images: openArray[ImageAsset];
                          id: string): tuple[w, h: int32] =
  ## Same result/order as imageDimsById, with sniffing served by the bounded
  ## per-thread cache (entries persist across frames).
  for a in images:
    if a.id == id:
      if a.width > 0'i32 and a.height > 0'i32:
        return (a.width, a.height)
      return sniffImageSizeCached(a.dataBase64)
  result = (0'i32, 0'i32)

proc emitViewport*(node: InteractiveNode; style: VisualStyle;
                  effOpacity: float32; rows: openArray[string];
                  measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  emitStyleShadowAndOutline(node.rect, style, effOpacity, cmds)
  emitBoxRect(node.rect, style, effOpacity, cmds)
  if node.hasScene2d and not node.hasScene3d:
    let pad = 1.0'f32
    let inner = Rect(x: node.rect.x + pad, y: node.rect.y + pad,
                     w: max(1.0'f32, node.rect.w - pad * 2.0'f32),
                     h: max(1.0'f32, node.rect.h - pad * 2.0'f32))
    compileScene2DToDrawCmds(node.scene2d, inner, cmds)
    return

  let vp = node.viewport
  let safeCount = min(node.list.itemCount, int32(rows.len))
  let scrollCount = if node.list.hasScrollContent and rows.len == 0: node.list.itemCount else: safeCount
  let barW = if vp.scrollbarWidth > 0.0'f32: vp.scrollbarWidth else: ScrollbarWidth
  let barRad = if vp.scrollbarWidth > 0.0'f32: vp.scrollbarRadius else: 3.0'f32
  let metrics = computeVirtualListMetrics(node.rect, vp.rowHeight, scrollCount, node.list.scrollY, barW)
  let barReserve = if metrics.hasScrollbar: barW + ScrollbarMarginRight else: 0.0'f32
  let maxTextW = max(0.0'f32, node.rect.w - vp.rowPaddingX * 2.0'f32 - barReserve)
  let effText = scaleAlpha(style.textColor, effOpacity)

  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  if node.list.crossCount > 1'i32 and not node.list.axisHorizontal:
    ## AUDIT §5.2 / IMP-24: vertical grid with childAspect + crossSpacing.
    let cols = int(node.list.crossCount)
    let sp = max(0.0'f32, node.list.crossSpacing)
    let cellW = max(1.0'f32, (node.rect.w - barReserve - sp * float32(cols - 1)) / float32(cols))
    let cellH = if node.list.childAspect > 0.0'f32: max(1.0'f32, cellW / node.list.childAspect)
                else: max(1.0'f32, vp.rowHeight)
    let rowStep = cellH + sp
    let cellTextW = max(1.0'f32, cellW - vp.rowPaddingX * 2.0'f32)
    let rowCount = if safeCount <= 0'i32: 0'i32 else: (safeCount + int32(cols) - 1'i32) div int32(cols)
    let gm = computeVirtualListMetrics(node.rect, rowStep, rowCount, node.list.scrollY, barW)
    if gm.lastIdx >= gm.firstIdx:
      for rIdx in gm.firstIdx .. gm.lastIdx:
        let rowY = node.rect.y + float32(rIdx) * rowStep - node.list.scrollY
        for cIdx in 0 ..< cols:
          let idx = rIdx * int32(cols) + int32(cIdx)
          if idx >= safeCount: break
          let cellX = node.rect.x + float32(cIdx) * (cellW + sp)
          let cellRect = Rect(x: cellX, y: rowY, w: cellW, h: cellH)
          if idx == node.list.selectedIndex:
            emitFlatRect(cellRect, scaleAlpha(vp.rowSelectedColor, effOpacity), 0.0'f32, cmds)
          elif idx == node.list.hoveredIndex:
            emitFlatRect(cellRect, scaleAlpha(vp.rowHoverColor, effOpacity), 0.0'f32, cmds)
          let fit = fitTextToWidthCached(
            rows[idx], cellTextW, style.fontSize,
            style.fontWeight, opEllipsis, node.minFontSize, measure, mono = style.monospace)
          if fit.fittedText.len > 0:
            emitTextLine(cellX + vp.rowPaddingX, rowY + (cellH - style.lineHeight) * 0.5'f32,
                         style, fit.fittedText, fit.fittedFontSize, effText, cmds)
  elif node.list.crossCount > 1'i32 and node.list.axisHorizontal:
    ## IMP-24: horizontal grid honoring crossCount, childAspect, crossSpacing.
    let rowsN = int(node.list.crossCount)
    let sp = max(0.0'f32, node.list.crossSpacing)
    let cellH = max(1.0'f32, (node.rect.h - sp * float32(rowsN - 1)) / float32(rowsN))
    let cellW = if node.list.childAspect > 0.0'f32: max(1.0'f32, cellH * node.list.childAspect)
                else: max(1.0'f32, vp.rowHeight)
    let colStep = cellW + sp
    let cellTextW = max(1.0'f32, cellW - vp.rowPaddingX * 2.0'f32)
    let colCount = if safeCount <= 0'i32: 0'i32 else: (safeCount + int32(rowsN) - 1'i32) div int32(rowsN)
    let firstC = max(0'i32, int32(floor(node.list.scrollX / colStep)))
    let lastC = min(colCount - 1'i32, firstC + int32(ceil(node.rect.w / colStep)) + 1'i32)
    if colCount > 0'i32 and lastC >= firstC:
      for cIdx in firstC .. lastC:
        let colX = node.rect.x + float32(cIdx) * colStep - node.list.scrollX
        for rIdx in 0 ..< rowsN:
          let idx = cIdx * int32(rowsN) + int32(rIdx)
          if idx >= safeCount: break
          let cellY = node.rect.y + float32(rIdx) * (cellH + sp)
          let cellRect = Rect(x: colX, y: cellY, w: cellW, h: cellH)
          if idx == node.list.selectedIndex:
            emitFlatRect(cellRect, scaleAlpha(vp.rowSelectedColor, effOpacity), 0.0'f32, cmds)
          elif idx == node.list.hoveredIndex:
            emitFlatRect(cellRect, scaleAlpha(vp.rowHoverColor, effOpacity), 0.0'f32, cmds)
          let fit = fitTextToWidthCached(
            rows[idx], cellTextW, style.fontSize,
            style.fontWeight, opEllipsis, node.minFontSize, measure, mono = style.monospace)
          if fit.fittedText.len > 0:
            emitTextLine(colX + vp.rowPaddingX, cellY + (cellH - style.lineHeight) * 0.5'f32,
                         style, fit.fittedText, fit.fittedFontSize, effText, cmds)
  elif node.list.axisHorizontal:
    ## AUDIT §5.2 / IMP-24: horizontal lists/pages (PageView uses full node.rect.w).
    let itemW = if node.list.isPageView: max(1.0'f32, node.rect.w) else: max(1.0'f32, vp.rowHeight)
    let itemTextW = max(1.0'f32, itemW - vp.rowPaddingX * 2.0'f32)
    let firstX = max(0'i32, int32(floor(node.list.scrollX / itemW)))
    let lastX = min(safeCount - 1'i32, firstX + int32(ceil(node.rect.w / itemW)) + 1'i32)
    if safeCount > 0'i32:
      for idx in firstX .. lastX:
        let itemX = node.rect.x + float32(idx) * itemW - node.list.scrollX
        let itemRect = Rect(x: itemX, y: node.rect.y, w: itemW, h: node.rect.h)
        if idx == node.list.selectedIndex:
          emitFlatRect(itemRect, scaleAlpha(vp.rowSelectedColor, effOpacity), 0.0'f32, cmds)
        elif idx == node.list.hoveredIndex:
          emitFlatRect(itemRect, scaleAlpha(vp.rowHoverColor, effOpacity), 0.0'f32, cmds)
        let fit = fitTextToWidthCached(
          rows[idx], itemTextW, style.fontSize,
          style.fontWeight, opEllipsis, node.minFontSize, measure, mono = style.monospace)
        if fit.fittedText.len > 0:
          emitTextLine(itemX + vp.rowPaddingX, node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32,
                       style, fit.fittedText, fit.fittedFontSize, effText, cmds)
  elif safeCount > 0'i32 and metrics.lastIdx >= metrics.firstIdx:
    for idx in metrics.firstIdx .. metrics.lastIdx:
      let rowY = node.rect.y + float32(idx) * vp.rowHeight - node.list.scrollY
      let rowRect = Rect(x: node.rect.x, y: rowY, w: node.rect.w, h: vp.rowHeight)
      if idx == node.list.selectedIndex:
        emitFlatRect(rowRect, scaleAlpha(vp.rowSelectedColor, effOpacity), 0.0'f32, cmds)
      elif idx == node.list.hoveredIndex:
        emitFlatRect(rowRect, scaleAlpha(vp.rowHoverColor, effOpacity), 0.0'f32, cmds)
      let fit = fitTextToWidthCached(
        rows[idx], maxTextW, style.fontSize, style.fontWeight,
        opEllipsis, node.minFontSize, measure, mono = style.monospace
      )
      if fit.fittedText.len > 0:
        emitTextLine(node.rect.x + vp.rowPaddingX, rowY + (vp.rowHeight - style.lineHeight) * 0.5'f32,
                     style, fit.fittedText, fit.fittedFontSize, effText, cmds)

  if metrics.hasScrollbar:
    if vp.scrollbarTrackColor.a > 0'u8:
      emitFlatRect(metrics.trackRect, scaleAlpha(vp.scrollbarTrackColor, effOpacity), barRad, cmds)
    var thumbCol = vp.scrollbarThumbColor
    if node.list.draggingScrollbar or node.list.scrollbarHovered:
      let d = if int(style.bgColor.r) * 299 + int(style.bgColor.g) * 587 + int(style.bgColor.b) * 114 > 128000: -32 else: 45
      thumbCol = Color(r: uint8(clamp(int(thumbCol.r) + d, 0, 255)), g: uint8(clamp(int(thumbCol.g) + d, 0, 255)), b: uint8(clamp(int(thumbCol.b) + d, 0, 255)), a: 255'u8)
    emitFlatRect(metrics.thumbRect, scaleAlpha(thumbCol, effOpacity), barRad, cmds)
  cmds.add(DrawCmd(kind: cmdClipPop))
