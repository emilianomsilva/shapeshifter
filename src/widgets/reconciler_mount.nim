## ViewportMount Bridge: mount a widget subtree inside a baked HTML data-viewport.
## Layer 2.5 (widgets): imports contracts/*, core/[i18n, interaction], ./[reconciler, theme, widget_types] ONLY.
## Split from reconciler.nim in Phase 16 to stay under the 350-line file cap.

import std/tables
import contracts/[events, i18n_types, nodes]
import core/[i18n, interaction]
import ./[reconciler, theme, widget_types]

proc isMountedDescendant(index: NodeIndex; nodes: openArray[InteractiveNode];
                         idx: int; vpId: string): bool =
  var pid = nodes[idx].parentId; var steps = 0
  while pid.len > 0 and steps <= nodes.len:
    if pid == vpId: return true
    let pIdx = findNodeIndex(index, pid)
    if pIdx < 0: break
    pid = nodes[pIdx].parentId; inc steps
  false

proc mountWidgetsInViewport*(screen: var ScreenIR; viewportId: string; root: Widget;
                               retained: var RetainedStateStore; inputState: var UiInputState;
                               events: var seq[UiEvent]; measure: TextMeasurer;
                               store = initI18nStore(); theme = defaultDarkTheme();
                               bakedScreens = initTable[string, ScreenIR]();
                               metrics: TextMetricsMeasurer = nil) =
  ## Mounts a declarative Flutter-style widget subtree inside a baked HTML data-viewport box.
  var kept: seq[InteractiveNode] = @[]
  let oldIndex = buildNodeIndex(screen.nodes)
  for i in 0 .. screen.nodes.high:
    if not isMountedDescendant(oldIndex, screen.nodes, i, viewportId): kept.add(screen.nodes[i])
  screen.nodes = kept
  let index = buildNodeIndex(screen.nodes)
  let vpIdx = findNodeIndex(index, viewportId)
  if vpIdx < 0: return
  let vpRect = screen.nodes[vpIdx].rect

  let focOut = inputState.focusedId.len > 0 and findNodeIndex(index, inputState.focusedId) >= 0
  let actOut = inputState.activeId.len > 0 and findNodeIndex(index, inputState.activeId) >= 0
  let hovOut = inputState.hoveredId.len > 0 and findNodeIndex(index, inputState.hoveredId) >= 0
  var mountInput = UiInputState(
    focusedId: if focOut: "" else: inputState.focusedId,
    activeId: if actOut: "" else: inputState.activeId,
    hoveredId: if hovOut: "" else: inputState.hoveredId
  )
  var mounted: seq[InteractiveNode] = @[]
  reconcileAndLayout(root, vpRect.w, vpRect.h, retained, mounted, mountInput, events,
                     measure, store, theme, bakedScreens, ownerScope = viewportId,
                     rootPath = "__w_" & viewportId, metrics = metrics)
  if not focOut: inputState.focusedId = mountInput.focusedId
  if not actOut: inputState.activeId = mountInput.activeId
  if not hovOut: inputState.hoveredId = mountInput.hoveredId

  for i in 0 .. mounted.high:
    mounted[i].rect.x += vpRect.x; mounted[i].rect.y += vpRect.y
    mounted[i].baseRect = mounted[i].rect
    if mounted[i].parentClipId.len == 0: mounted[i].parentClipId = viewportId
    if mounted[i].parentId.len == 0: mounted[i].parentId = viewportId

  var merged = newSeqOfCap[InteractiveNode](screen.nodes.len + mounted.len)
  for i in 0 .. vpIdx: merged.add(screen.nodes[i])
  for m in mounted: merged.add(m)
  for i in vpIdx + 1 .. screen.nodes.high: merged.add(screen.nodes[i])
  for i in 0 .. merged.high: merged[i].zOrder = int32(i)
  screen.nodes = merged
