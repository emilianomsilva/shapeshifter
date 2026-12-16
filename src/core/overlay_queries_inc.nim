func isOverlayOpen*(overlays: OverlayState; id: string): bool {.inline.} =
  id in overlays.openIds

func rootOverlayForNode*(index: NodeIndex; nodes: openArray[InteractiveNode]; nodeIdx: int): string =
  ## Walks parentId/parentClipId chain upward and returns owning overlay node ID, or "".
  var curIdx = nodeIdx
  var steps = 0
  while curIdx >= 0 and curIdx < nodes.len and steps <= nodes.len:
    let n = nodes[curIdx]
    if n.overlay.kind != okNone:
      return n.id
    if n.parentId.len == 0 and n.parentClipId.len == 0:
      return ""
    curIdx =
      if n.parentId.len > 0: parentNodeIndex(index, nodes, curIdx)
      else: clipNodeIndex(index, nodes, curIdx)
    inc steps
  result = ""

func rootOverlayForNode*(nodes: openArray[InteractiveNode]; nodeIdx: int): string =
  rootOverlayForNode(buildNodeIndex(nodes), nodes, nodeIdx)

func belongsToOverlay*(index: NodeIndex; nodes: openArray[InteractiveNode];
                       nodeIdx: int; overlayId: string): bool =
  rootOverlayForNode(index, nodes, nodeIdx) == overlayId

func belongsToOverlay*(nodes: openArray[InteractiveNode]; nodeIdx: int; overlayId: string): bool =
  belongsToOverlay(buildNodeIndex(nodes), nodes, nodeIdx, overlayId)

func isFocusableInOverlay(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int;
                          overlayId: string): bool {.inline.} =
  let n = nodes[idx]
  let canFocus = isFocusableNode(n) or
    (n.a11yRole in ["button", "textbox", "list", "link"] and not n.disabled and n.visible)
  canFocus and isAncestorTreeVisible(index, nodes, idx) and
    belongsToOverlay(index, nodes, idx, overlayId)

func topBlockingOverlayIdx*(index: NodeIndex; nodes: openArray[InteractiveNode];
                            overlays: OverlayState): int =
  for i in countdown(overlays.openIds.high, 0):
    let idx = findNodeIndex(index, overlays.openIds[i])
    if idx >= 0 and nodes[idx].overlay.kind in {okModal, okDrawer, okPopover}:
      return idx
  result = -1

func topBlockingOverlayIdx*(nodes: openArray[InteractiveNode]; overlays: OverlayState): int =
  topBlockingOverlayIdx(buildNodeIndex(nodes), nodes, overlays)

func topTrapOverlayIdx*(index: NodeIndex; nodes: openArray[InteractiveNode];
                        overlays: OverlayState): int =
  for i in countdown(overlays.openIds.high, 0):
    let idx = findNodeIndex(index, overlays.openIds[i])
    if idx >= 0 and nodes[idx].overlay.kind != okNone and nodes[idx].overlay.trapFocus:
      return idx
  result = -1

func topTrapOverlayIdx*(nodes: openArray[InteractiveNode]; overlays: OverlayState): int =
  topTrapOverlayIdx(buildNodeIndex(nodes), nodes, overlays)

func initOverlays*(screen: ScreenIR): OverlayState =
  result = OverlayState(
    openIds: @[],
    prevFocusByOverlay: initTable[string, string](),
    hoverTriggerId: "",
    hoverElapsed: 0.0'f32
  )
  for n in screen.nodes:
    if n.overlay.kind != okNone and n.overlayInitialOpen and n.visible:
      result.openIds.add(n.id)

