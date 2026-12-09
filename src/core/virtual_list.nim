## Pure O(visible) VirtualList viewport scrolling, scrollbar math, and selection.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 3.

import std/math
import contracts/[events, geometry, nodes]

const
  WheelLinesPerNotch* = 3.0'f32
  ScrollbarWidth* = 6.0'f32
  ScrollbarMarginRight* = 3.0'f32
  ScrollbarMarginY* = 3.0'f32
  ScrollbarMinThumbH* = 24.0'f32

type
  VirtualListMetrics* = object
    maxScroll*: float32
    firstIdx*: int32
    lastIdx*: int32
    hasScrollbar*: bool
    trackRect*: Rect
    thumbRect*: Rect

func computeVirtualListMetrics*(rect: Rect; rowHeight: float32;
                                  itemCount: int32; scrollY: float32;
                                  barWidth = ScrollbarWidth): VirtualListMetrics =
  ## Computes clamped scroll bounds, visible row slice, and proportional thumb rect.
  let effBarW = if barWidth > 0.0'f32: barWidth else: ScrollbarWidth
  let safeRowH = max(1.0'f32, rowHeight)
  let totalContentH = float32(max(0'i32, itemCount)) * safeRowH
  let maxScroll = max(0.0'f32, totalContentH - rect.h)
  let clampedScroll = clamp(scrollY, 0.0'f32, maxScroll)

  var firstIdx = 0'i32
  var lastIdx = -1'i32
  if itemCount > 0'i32 and rect.h > 0.0'f32:
    firstIdx = max(0'i32, int32(floor(clampedScroll / safeRowH)))
    let ceilEnd = int32(ceil((clampedScroll + rect.h) / safeRowH)) - 1'i32
    lastIdx = min(itemCount - 1'i32, max(firstIdx - 1'i32, ceilEnd))

  var hasBar = false
  var track = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  var thumb = Rect(x: 0.0'f32, y: 0.0'f32, w: 0.0'f32, h: 0.0'f32)
  if maxScroll > 0.0'f32 and rect.h > ScrollbarMarginY * 2.0'f32:
    hasBar = true
    let trackH = rect.h - ScrollbarMarginY * 2.0'f32
    let minThumb = min(ScrollbarMinThumbH, trackH)
    let thumbH = clamp(trackH * (rect.h / totalContentH), minThumb, trackH)
    let travel = trackH - thumbH
    let ratio = clampedScroll / maxScroll
    let trackX = rect.x + rect.w - effBarW - ScrollbarMarginRight
    let trackY = rect.y + ScrollbarMarginY
    track = Rect(x: trackX, y: trackY, w: effBarW, h: trackH)
    thumb = Rect(x: trackX, y: trackY + ratio * travel, w: effBarW, h: thumbH)

  result = VirtualListMetrics(
    maxScroll: maxScroll,
    firstIdx: firstIdx,
    lastIdx: lastIdx,
    hasScrollbar: hasBar,
    trackRect: track,
    thumbRect: thumb
  )

func updateVirtualList*(node: var InteractiveNode; state: UiInputState;
                        events: var seq[UiEvent]) =
  ## Applies mouse wheel scroll, row hover tracking, and click row selection.
  if node.kind != nkViewport or node.disabled or not node.visible:
    return
  let safeRowH = max(1.0'f32, node.viewport.rowHeight)
  let maxScroll = max(0.0'f32, float32(max(0'i32, node.list.itemCount)) * safeRowH - node.rect.h)

  if state.hoveredId == node.id and state.wheelDeltaY != 0.0'f32:
    node.list.scrollY = clamp(
      node.list.scrollY - state.wheelDeltaY * safeRowH * WheelLinesPerNotch,
      0.0'f32, maxScroll
    )
  else:
    node.list.scrollY = clamp(node.list.scrollY, 0.0'f32, maxScroll)

  if state.hoveredId == node.id and node.list.itemCount > 0'i32:
    let rowIdx = int32(floor((state.mouseY - node.rect.y + node.list.scrollY) / safeRowH))
    if rowIdx >= 0'i32 and rowIdx < node.list.itemCount:
      node.list.hoveredIndex = rowIdx
      if state.mouseJustPressed:
        node.list.selectedIndex = rowIdx
        events.add(UiEvent(kind: evListSelect, targetId: node.id, rowIndex: rowIdx))
    else:
      node.list.hoveredIndex = NoRow
  else:
    node.list.hoveredIndex = NoRow
