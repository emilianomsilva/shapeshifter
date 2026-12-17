## Document widget retained-state adoption, input handling, and draw-host
## collection for wkDocument/nkDocument (core/document_view engine).
## Layer 2.5 (widgets): imports contracts/*, core/[document_view, interaction],
## sibling widget_types, std/tables ONLY.
##
## Event contract (UiEvent, dispatched via WidgetEventRouter/onEvent):
## - link click: evLinkClick, targetId=node id, payload=href,
##   rowIndex=spanIdx, px=float32(blockIdx)
## - task checkbox click: evChange, targetId=node id, payload=taskId,
##   rowIndex=blockIdx (app flips its own block and bumps blocksVersion)
## - wheel/keyboard scroll mutates retained host.scrollY only (no event),
##   mirroring updateVirtualList/updateTextAreaMouse in core.

import std/tables
import contracts/[events, geometry, i18n_types, nodes, style]
import core/[document_view, interaction]
import ./widget_types

proc docContentRect(n: InteractiveNode): Rect =
  let p = n.styleNormal.padding
  Rect(x: n.rect.x + p.left, y: n.rect.y + p.top,
       w: max(0.0'f32, n.rect.w - p.left - p.right),
       h: max(0.0'f32, n.rect.h - p.top - p.bottom))

proc docLineStep(styles: DocStyles): float32 =
  ## Scroll step for one wheel notch / arrow key: two body lines (textarea precedent).
  let fs = if styles.body.fontSize > 0.0'f32: styles.body.fontSize else: 14.0'f32
  let lh = if styles.body.lineHeight > 0.0'f32: styles.body.lineHeight else: fs * 1.25'f32
  result = lh * 2.0'f32

proc ensureDocHost(host: DocViewHost; n: InteractiveNode;
                   measure: TextMeasurer; dir: LayoutDirection) =
  if host == nil: return
  let c = docContentRect(n)
  discard ensureDocLayout(host.view, host.blocks, c.w, host.styles, dir,
                          host.blocksVersion, host.styleKey, measure)
  host.scrollY = clampDocScrollY(host.view, host.scrollY, c.h)

proc hitTestDocTask(view: DocViewState; docX: float32; docY: float32):
    tuple[found: bool, taskId: string, blockIdx: int32] =
  ## Checkbox hit in document coordinates (inclusive bounds, auxRect of dbTaskItem).
  for lb in view.layout:
    if lb.kind == dbTaskItem and lb.auxRect.w > 0.0'f32 and
       docX >= lb.auxRect.x and docX <= lb.auxRect.x + lb.auxRect.w and
       docY >= lb.auxRect.y and docY <= lb.auxRect.y + lb.auxRect.h:
      return (true, lb.taskId, lb.blockIdx)
  result = (false, "", -1'i32)

proc adoptDocumentProps*(retained: var RetainedStateStore; id, ownerScope: string; w: Widget) =
  ## Reconciler hook (wkNavigator inline-retained precedent): creates/refreshes the
  ## retained host for `id` from widget props. Changed blocks/styles (content or
  ## cache-key mismatch, wkTable rows precedent) replace the host payload and clear
  ## hover; scroll is retained and re-clamped at layout time. New props are adopted
  ## by assignment following the keyed-reconciler pattern where blocks, styles,
  ## version keys, and hover state are stored together in the retained host.
  let wasNew = id notin retained
  if wasNew:
    retained[id] = RetainedWidgetState(ownerScope: ownerScope, seenInFrame: true,
                                       selectedRow: NoRow, hoveredRow: NoRow)
  let st = addr retained[id]
  st[].ownerScope = ownerScope
  st[].seenInFrame = true
  if st[].docHost == nil:
    st[].docHost = DocViewHost()
  let host = st[].docHost
  ## Version/style keys are the cache contract (no deep seq compare per
  ## reconcile, WF-13): callers bump blocksVersion/styleKey on changes.
  let changed = not st[].hasDocInit or w.docBlocksVersion != host.blocksVersion or
                w.docStyleKey != host.styleKey
  if changed:
    host.blocks = w.docBlocks
    host.styles = w.docStyles
    host.blocksVersion = w.docBlocksVersion
    host.styleKey = w.docStyleKey
    host.hover = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
    st[].hasDocInit = true
  if wasNew and w.onMountHook != nil:
    w.onMountHook()

proc collectDocumentHosts*(nodes: openArray[InteractiveNode];
                           retained: var RetainedStateStore;
                           measure: TextMeasurer; dir: LayoutDirection):
                          Table[string, DocViewHost] =
  ## Ensures layout for every nkDocument node (writing the cache/scroll back to
  ## retained state) and returns the snapshot side table for draw_builder,
  ## mirroring the listRows side-table precedent for nkViewport.
  result = initTable[string, DocViewHost]()
  for n in nodes:
    if n.kind != nkDocument or n.disabled or n.id notin retained: continue
    let st = addr retained[n.id]
    if st[].docHost == nil:
      st[].docHost = DocViewHost()
    ensureDocHost(st[].docHost, n, measure, dir)
    st[].scrollY = st[].docHost.scrollY
    result[n.id] = st[].docHost

proc scrollDocumentToAnchor*(nodes: openArray[InteractiveNode];
                             retained: var RetainedStateStore;
                             nodeId: string; anchorId: string;
                             measure: TextMeasurer; dir: LayoutDirection): bool =
  ## Scrolls the retained host so `anchorId` sits at the viewport top (clamped).
  ## Returns false (scroll unchanged) when the node, host, or anchor is missing.
  let idx = findNodeIndex(nodes, nodeId)
  if idx < 0 or nodeId notin retained: return false
  let st = addr retained[nodeId]
  if st[].docHost == nil:
    st[].docHost = DocViewHost()
  ensureDocHost(st[].docHost, nodes[idx], measure, dir)
  if not findDocAnchor(st[].docHost.view, anchorId).found: return false
  let c = docContentRect(nodes[idx])
  st[].docHost.scrollY = scrollToDocAnchor(st[].docHost.view, anchorId, st[].docHost.scrollY, c.h)
  st[].scrollY = st[].docHost.scrollY
  result = true

proc updateDocumentInput(nodes: var openArray[InteractiveNode]; i: int;
                         host: DocViewHost; state: UiInputState;
                         events: var seq[UiEvent]; keyEv: TextInputEvent) =
  let c = docContentRect(nodes[i])
  let step = docLineStep(host.styles)
  let hovered = state.hoveredId == nodes[i].id
  if hovered and state.wheelDeltaY != 0.0'f32:
    host.scrollY = clampDocScrollY(host.view,
      host.scrollY - state.wheelDeltaY * step, c.h)
  if hovered:
    let docX = state.mouseX - c.x
    let docY = state.mouseY - c.y + host.scrollY
    host.hover = hitTestDocLink(host.view, docX, docY)
    var taskHit = (found: false, taskId: "", blockIdx: -1'i32)
    if not host.hover.found:
      taskHit = hitTestDocTask(host.view, docX, docY)
      if state.mouseJustPressed and taskHit.found:
        events.add(UiEvent(kind: evChange, targetId: nodes[i].id,
                           rowIndex: taskHit.blockIdx, payload: taskHit.taskId,
                           px: docX, py: docY))
    elif state.mouseJustPressed:
      let hit = host.hover
      events.add(UiEvent(kind: evLinkClick, targetId: nodes[i].id,
                         rowIndex: hit.spanIdx, payload: hit.href,
                         px: float32(hit.blockIdx), py: hit.rect.y))
    nodes[i].cursor = if host.hover.found or taskHit.found: ckPointer else: ckDefault
  else:
    host.hover = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
    nodes[i].cursor = ckDefault
  if state.focusedId == nodes[i].id:
    case keyEv.keyAction
    of kaUp:
      host.scrollY = clampDocScrollY(host.view, host.scrollY - step, c.h)
    of kaDown:
      host.scrollY = clampDocScrollY(host.view, host.scrollY + step, c.h)
    of kaHome:
      host.scrollY = 0.0'f32
    of kaEnd:
      host.scrollY = maxDocScrollY(host.view, c.h)
    of kaNone, kaBackspace, kaDelete, kaLeft, kaRight, kaEnter, kaTab, kaEscape,
       kaCopy, kaCut, kaPaste, kaSelectAll, kaUndo, kaRedo, kaInsert:
      discard
    of kaPageUp:
      host.scrollY = clampDocScrollY(host.view, host.scrollY - c.h, c.h)
    of kaPageDown:
      host.scrollY = clampDocScrollY(host.view, host.scrollY + c.h, c.h)

proc updateDocumentWidget*(nodes: var openArray[InteractiveNode];
                           retained: var RetainedStateStore;
                           state: UiInputState; events: var seq[UiEvent];
                           measure: TextMeasurer; dir: LayoutDirection;
                           keyEv: TextInputEvent = TextInputEvent()) =
  ## Per-frame document input: wheel scroll (clampDocScrollY), pointer-move link
  ## hover (retained DocLinkHit + node.cursor pointer sync for backends),
  ## press hits (link/task events above), and focused keyboard scrolling
  ## (kaUp/kaDown by one step, kaHome/kaEnd to the clamp bounds).
  for i in 0 .. nodes.high:
    if nodes[i].kind != nkDocument or nodes[i].disabled or not nodes[i].visible or
       nodes[i].id notin retained:
      continue
    let st = addr retained[nodes[i].id]
    if st[].docHost == nil:
      st[].docHost = DocViewHost()
    let host = st[].docHost
    ensureDocHost(host, nodes[i], measure, dir)
    updateDocumentInput(nodes, i, host, state, events, keyEv)
    st[].scrollY = host.scrollY

proc stepDocumentWidgets*(nodes: var seq[InteractiveNode]; retained: var RetainedStateStore;
                          state: UiInputState; events: var seq[UiEvent];
                          measure: TextMeasurer; dir: LayoutDirection = ldLtr;
                          keyEv: TextInputEvent = TextInputEvent()):
                          Table[string, DocViewHost] =
  ## Shared per-frame widget-document step: input handling (wheel/hover/click/
  ## keys) + retained layout/host snapshot for draw_builder. Returns an
  ## initialized side table (empty when the screen has no nkDocument nodes).
  ## Single pass: each host is ensured once and reused for input + snapshot.
  result = initTable[string, DocViewHost]()
  for i in 0 .. nodes.high:
    if nodes[i].kind != nkDocument or nodes[i].disabled or nodes[i].id notin retained:
      continue
    let st = addr retained[nodes[i].id]
    if st[].docHost == nil:
      st[].docHost = DocViewHost()
    let host = st[].docHost
    ensureDocHost(host, nodes[i], measure, dir)
    if nodes[i].visible:
      updateDocumentInput(nodes, i, host, state, events, keyEv)
    st[].scrollY = host.scrollY
    result[nodes[i].id] = host
