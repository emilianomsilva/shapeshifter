## Pure O(visible) VirtualList viewport scrolling, scrollbar math, and selection.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 3.

import std/math
import contracts/[events, geometry, layout_ext_types, nodes]
import ./interaction

const
  WheelLinesPerNotch* = 3.0'f32
  ScrollbarWidth* = 6.0'f32
  ScrollbarMarginRight* = 3.0'f32
  ScrollbarMarginY* = 3.0'f32
  ScrollbarMinThumbH* = 24.0'f32
  BounceOverscroll* = 64.0'f32 ## px of elastic overscroll allowed by spBouncing

func clampScrollOffset*(offset: float32; maxScroll: float32; physics: ScrollPhysics): float32
func decayOverscroll*(offset: float32; maxScroll: float32; dt: float32): float32

type
  VirtualListMetrics* = object
    maxScroll*: float32
    firstIdx*: int32
    lastIdx*: int32
    hasScrollbar*: bool
    trackRect*: Rect
    thumbRect*: Rect

  VirtualListContext* = object
    index*: NodeIndex
    innermostVp*: int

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
                        events: var seq[UiEvent]; dt = 0.0'f32; scrollHover = false) =
  ## `scrollHover`: wheel targeting this viewport as the innermost ancestor
  ## of the hovered node (singleChildScroll pages) without faking row hover.
  ## AUDIT §6.2: with dt > 0 the wheel chases a target offset with an
  ## exponential glide (~150ms settle) + overscroll decay; dt <= 0 keeps the
  ## legacy instantaneous snap (headless callers/tests).
  ## Applies mouse wheel scroll, scrollbar thumb drag/track click, row hover, and row selection.
  if node.kind != nkViewport or node.disabled or not node.visible:
    node.list.draggingScrollbar = false
    node.list.scrollbarHovered = false
    return

  let barW = if node.viewport.scrollbarWidth > 0.0'f32: node.viewport.scrollbarWidth else: ScrollbarWidth
  let safeRowH = max(1.0'f32, node.viewport.rowHeight)
  let metrics = computeVirtualListMetrics(node.rect, safeRowH, node.list.itemCount, node.list.scrollY, barW)
  let maxScroll = metrics.maxScroll
  let pageW = max(1.0'f32, node.rect.w)
  let maxPage = max(0'i32, node.list.itemCount - 1'i32)
  let maxScrollX =
    if node.list.isPageView: float32(maxPage) * pageW
    else: max(0.0'f32, float32(node.list.itemCount) * safeRowH - node.rect.w)

  if not metrics.hasScrollbar:
    node.list.draggingScrollbar = false
    node.list.scrollbarHovered = false

  if node.list.physics == spNeverScroll:
    node.list.draggingScrollbar = false
    node.list.scrollbarHovered = false
    node.list.hasScrollTarget = false
    node.list.draggingPage = false
    return

  ## Swipe/drag paging for page views (WF-07): live offset follows pointer,
  ## release snaps to the nearest page and updates pageIndex.
  if node.list.isPageView:
    let inViewport = state.mouseX >= node.rect.x and state.mouseX <= node.rect.x + node.rect.w and
                     state.mouseY >= node.rect.y and state.mouseY <= node.rect.y + node.rect.h
    if state.mouseJustPressed and inViewport:
      node.list.draggingPage = true
      node.list.pageDragStartX = state.mouseX
      node.list.pageDragStartScroll = node.list.scrollX
      node.list.hasScrollTarget = false
    elif node.list.draggingPage:
      if state.mouseDown:
        node.list.scrollX = node.list.pageDragStartScroll +
          (node.list.pageDragStartX - state.mouseX)
        let bounce = if node.list.physics == spBouncing: BounceOverscroll else: 0.0'f32
        node.list.scrollX = clamp(node.list.scrollX, -bounce, maxScrollX + bounce)
        node.list.pageIndex = clamp(int32(round(node.list.scrollX / pageW)), 0'i32, maxPage)
        node.list.hoveredIndex = NoRow
        node.list.scrollbarHovered = false
        return
      else:
        node.list.pageIndex = clamp(int32(round(node.list.scrollX / pageW)), 0'i32, maxPage)
        node.list.scrollTargetX = float32(node.list.pageIndex) * pageW
        node.list.hasScrollTarget = true
        node.list.draggingPage = false

  if node.list.draggingScrollbar:
    if not state.mouseDown or not metrics.hasScrollbar:
      node.list.draggingScrollbar = false
    else:
      let travel = metrics.trackRect.h - metrics.thumbRect.h
      if travel <= 0.0'f32:
        node.list.scrollY = 0.0'f32
      else:
        let targetThumbY = state.mouseY - node.list.dragGrabOffsetY
        let ratio = clamp((targetThumbY - metrics.trackRect.y) / travel, 0.0'f32, 1.0'f32)
        node.list.scrollY = ratio * maxScroll
        node.list.hasScrollTarget = false
      node.list.scrollbarHovered = true
      node.list.hoveredIndex = NoRow
      return

  let barHitLeft = min(metrics.trackRect.x - 6.0'f32, node.rect.x + node.rect.w - max(barW + ScrollbarMarginRight + 6.0'f32, 18.0'f32))
  let inBarZone = metrics.hasScrollbar and
    state.mouseX >= barHitLeft and state.mouseX <= (node.rect.x + node.rect.w) and
    state.mouseY >= metrics.trackRect.y - 2.0'f32 and
    state.mouseY <= (metrics.trackRect.y + metrics.trackRect.h + 2.0'f32)
  let canHitBar = (state.hoveredId == node.id) or scrollHover
  node.list.scrollbarHovered = inBarZone and canHitBar

  if canHitBar and state.mouseJustPressed and inBarZone:
    let travel = metrics.trackRect.h - metrics.thumbRect.h
    if state.mouseY >= metrics.thumbRect.y and state.mouseY <= (metrics.thumbRect.y + metrics.thumbRect.h):
      node.list.dragGrabOffsetY = state.mouseY - metrics.thumbRect.y
    else:
      node.list.dragGrabOffsetY = metrics.thumbRect.h * 0.5'f32
      if travel > 0.0'f32:
        let targetThumbY = state.mouseY - node.list.dragGrabOffsetY
        let ratio = clamp((targetThumbY - metrics.trackRect.y) / travel, 0.0'f32, 1.0'f32)
        node.list.scrollY = ratio * maxScroll
        node.list.hasScrollTarget = false
    node.list.draggingScrollbar = true
    node.list.hoveredIndex = NoRow
    return

  if (state.hoveredId == node.id or scrollHover) and state.wheelDeltaY != 0.0'f32:
    if not node.list.hasScrollTarget:
      node.list.scrollTargetY = node.list.scrollY
      node.list.scrollTargetX = node.list.scrollX
    let rawTargetY = node.list.scrollTargetY - state.wheelDeltaY * safeRowH * WheelLinesPerNotch
    node.list.scrollTargetY = clampScrollOffset(rawTargetY, maxScroll, node.list.physics)
    node.list.hasScrollTarget = true
  if (state.hoveredId == node.id or scrollHover) and state.wheelDeltaX != 0.0'f32:
    if not node.list.hasScrollTarget:
      node.list.scrollTargetY = node.list.scrollY
      node.list.scrollTargetX = node.list.scrollX
    let stepW = if node.list.isPageView: max(1.0'f32, node.rect.w) else: safeRowH * WheelLinesPerNotch
    let rawTargetX = node.list.scrollTargetX - state.wheelDeltaX * stepW
    node.list.scrollTargetX =
      if node.list.isPageView: clamp(rawTargetX, 0.0'f32, maxScrollX)
      else: clampScrollOffset(rawTargetX, maxScrollX, node.list.physics)
    if node.list.isPageView and node.rect.w > 1.0'f32:
      node.list.scrollTargetX = clamp(round(node.list.scrollTargetX / node.rect.w) * node.rect.w, 0.0'f32, maxScrollX)
      node.list.pageIndex = clamp(int32(round(node.list.scrollTargetX / node.rect.w)), 0'i32, maxPage)
    node.list.hasScrollTarget = true
  if node.list.hasScrollTarget:
    if dt > 0.0'f32:
      let chase = clamp(dt * 18.0'f32, 0.0'f32, 1.0'f32)
      node.list.scrollY += (node.list.scrollTargetY - node.list.scrollY) * chase
      node.list.scrollX += (node.list.scrollTargetX - node.list.scrollX) * chase
      node.list.scrollY = decayOverscroll(node.list.scrollY, maxScroll, dt)
      if abs(node.list.scrollTargetY - node.list.scrollY) < 0.05'f32 and
         abs(node.list.scrollTargetX - node.list.scrollX) < 0.05'f32:
        node.list.scrollY = clampScrollOffset(node.list.scrollTargetY, maxScroll, node.list.physics)
        node.list.scrollX =
          if node.list.isPageView: clamp(node.list.scrollTargetX, 0.0'f32, maxScrollX)
          else: clampScrollOffset(node.list.scrollTargetX, maxScrollX, node.list.physics)
        node.list.hasScrollTarget = false
    else:
      node.list.scrollY = clampScrollOffset(node.list.scrollTargetY, maxScroll, node.list.physics)
      node.list.scrollX =
        if node.list.isPageView: clamp(node.list.scrollTargetX, 0.0'f32, maxScrollX)
        else: clampScrollOffset(node.list.scrollTargetX, maxScrollX, node.list.physics)
      node.list.hasScrollTarget = false
  else:
    if node.list.physics == spBouncing and dt > 0.0'f32:
      node.list.scrollY = decayOverscroll(node.list.scrollY, maxScroll, dt)
      node.list.scrollX = decayOverscroll(node.list.scrollX, maxScrollX, dt)
    else:
      node.list.scrollY = clampScrollOffset(node.list.scrollY, maxScroll, node.list.physics)
      node.list.scrollX = clamp(node.list.scrollX, 0.0'f32, maxScrollX)
  if node.list.isPageView and not node.list.draggingPage and not node.list.hasScrollTarget:
    node.list.pageIndex = clamp(int32(round(node.list.scrollX / pageW)), 0'i32, maxPage)

  if state.hoveredId == node.id and node.list.itemCount > 0'i32 and not inBarZone:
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

func findInnermostViewport(nodes: openArray[InteractiveNode]; state: UiInputState): int =
  ## Highest-zOrder viewport whose rect contains the pointer (first wins ties).
  result = -1
  var bestZ = -1'i32
  for j in 0 .. nodes.high:
    if nodes[j].kind == nkViewport and
       state.mouseX >= nodes[j].rect.x and state.mouseX <= nodes[j].rect.x + nodes[j].rect.w and
       state.mouseY >= nodes[j].rect.y and state.mouseY <= nodes[j].rect.y + nodes[j].rect.h and
       nodes[j].zOrder > bestZ:
      bestZ = nodes[j].zOrder
      result = j

proc initVirtualListContext*(nodes: openArray[InteractiveNode];
                             state: UiInputState): VirtualListContext =
  VirtualListContext(index: buildNodeIndex(nodes),
                     innermostVp: findInnermostViewport(nodes, state))

proc updateVirtualListInContext*(nodes: var openArray[InteractiveNode]; idx: int;
                                state: UiInputState; events: var seq[UiEvent];
                                ctx: VirtualListContext; dt = 0.0'f32) =
  ## Context-aware update (AUDIT showcase report): wheel over descendant
  ## widgets — or over panels/empty areas inside the page (hit-test yields
  ## no node there) — scrolls the innermost viewport under the pointer.
  var scrollHover = false
  let inRect = state.mouseX >= nodes[idx].rect.x and
               state.mouseX <= nodes[idx].rect.x + nodes[idx].rect.w and
               state.mouseY >= nodes[idx].rect.y and
               state.mouseY <= nodes[idx].rect.y + nodes[idx].rect.h
  if inRect and state.hoveredId != nodes[idx].id and ctx.innermostVp == idx:
    if state.hoveredId.len == 0:
      scrollHover = true
    else:
      let hIdx = findNodeIndex(ctx.index, state.hoveredId)
      if hIdx >= 0:
        var anc = nodes[hIdx].parentId
        var steps = 0
        while anc.len > 0 and steps <= nodes.len:
          let aIdx = findNodeIndex(ctx.index, anc)
          if aIdx < 0: break
          if nodes[aIdx].kind == nkViewport:
            scrollHover = aIdx == idx
            break
          anc = nodes[aIdx].parentId
          inc steps
  updateVirtualList(nodes[idx], state, events, dt, scrollHover)

proc updateVirtualListInContext*(nodes: var openArray[InteractiveNode]; idx: int;
                                state: UiInputState; events: var seq[UiEvent];
                                dt = 0.0'f32) =
  updateVirtualListInContext(nodes, idx, state, events,
                             initVirtualListContext(nodes, state), dt)

func clampScrollOffset*(offset: float32; maxScroll: float32; physics: ScrollPhysics): float32 =
  ## Clamps a scroll offset per physics policy (deterministic, dt-free).
  let safeMax = max(0.0'f32, maxScroll)
  case physics
  of spClamping:
    result = clamp(offset, 0.0'f32, safeMax)
  of spBouncing:
    result = clamp(offset, -BounceOverscroll, safeMax + BounceOverscroll)
  of spNeverScroll:
    result = offset

func applyWheelScroll*(offset: float32; wheelDelta: float32; maxScroll: float32;
                       physics: ScrollPhysics; notchStep = 28.0'f32): tuple[offset: float32, consumed: bool] =
  ## Applies one wheel delta. Sign matches `updateVirtualList`: wheelDeltaY +1
  ## per notch away from the user scrolls UP (offset decreases).
  if physics == spNeverScroll:
    return (offset: offset, consumed: false)
  let newOff = clampScrollOffset(offset - wheelDelta * notchStep, maxScroll, physics)
  result = (offset: newOff, consumed: newOff != offset)

func decayOverscroll*(offset: float32; maxScroll: float32; dt: float32): float32 =
  ## Springs an overscrolled offset back toward [0, maxScroll]; deterministic in dt.
  let safeMax = max(0.0'f32, maxScroll)
  let factor = clamp(dt * 10.0'f32, 0.0'f32, 1.0'f32)
  if offset < 0.0'f32:
    result = offset + (0.0'f32 - offset) * factor
  elif offset > safeMax:
    result = offset + (safeMax - offset) * factor
  else:
    result = offset
