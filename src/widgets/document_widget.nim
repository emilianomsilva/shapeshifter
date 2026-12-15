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

proc ensureDocHost(host: var DocViewHost; n: InteractiveNode;
                   measure: TextMeasurer; dir: LayoutDirection) =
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
  var st = if wasNew: RetainedWidgetState(ownerScope: ownerScope, seenInFrame: true,
                                          selectedRow: NoRow, hoveredRow: NoRow)
           else: retained[id]
  st.ownerScope = ownerScope
  st.seenInFrame = true
  ## Version/style keys are the cache contract (no deep seq compare per
  ## reconcile, WF-13): callers bump blocksVersion/styleKey on changes.
  let changed = not st.hasDocInit or w.docBlocksVersion != st.docHost.blocksVersion or
                w.docStyleKey != st.docHost.styleKey
  if changed:
    st.docHost = DocViewHost(view: st.docHost.view, blocks: w.docBlocks,
                             styles: w.docStyles, blocksVersion: w.docBlocksVersion,
                             styleKey: w.docStyleKey, scrollY: st.docHost.scrollY,
                             hover: DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32))
    st.hasDocInit = true
  retained[id] = st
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
    var st = retained[n.id]
    ensureDocHost(st.docHost, n, measure, dir)
    st.scrollY = st.docHost.scrollY
    retained[n.id] = st
    result[n.id] = st.docHost

proc scrollDocumentToAnchor*(nodes: openArray[InteractiveNode];
                             retained: var RetainedStateStore;
                             nodeId: string; anchorId: string;
                             measure: TextMeasurer; dir: LayoutDirection): bool =
  ## Scrolls the retained host so `anchorId` sits at the viewport top (clamped).
  ## Returns false (scroll unchanged) when the node, host, or anchor is missing.
  let idx = findNodeIndex(nodes, nodeId)
  if idx < 0 or nodeId notin retained: return false
  var st = retained[nodeId]
  ensureDocHost(st.docHost, nodes[idx], measure, dir)
  if not findDocAnchor(st.docHost.view, anchorId).found: return false
  let c = docContentRect(nodes[idx])
  st.docHost.scrollY = scrollToDocAnchor(st.docHost.view, anchorId, st.docHost.scrollY, c.h)
  st.scrollY = st.docHost.scrollY
  retained[nodeId] = st
  result = true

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
    var st = retained[nodes[i].id]
    let c = docContentRect(nodes[i])
    ensureDocHost(st.docHost, nodes[i], measure, dir)
    let step = docLineStep(st.docHost.styles)
    let hovered = state.hoveredId == nodes[i].id
    if hovered and state.wheelDeltaY != 0.0'f32:
      st.docHost.scrollY = clampDocScrollY(st.docHost.view,
        st.docHost.scrollY - state.wheelDeltaY * step, c.h)
    if hovered:
      let docX = state.mouseX - c.x
      let docY = state.mouseY - c.y + st.docHost.scrollY
      st.docHost.hover = hitTestDocLink(st.docHost.view, docX, docY)
      if state.mouseJustPressed:
        if st.docHost.hover.found:
          let hit = st.docHost.hover
          events.add(UiEvent(kind: evLinkClick, targetId: nodes[i].id,
                             rowIndex: hit.spanIdx, payload: hit.href,
                             px: float32(hit.blockIdx), py: hit.rect.y))
        else:
          let task = hitTestDocTask(st.docHost.view, docX, docY)
          if task.found:
            events.add(UiEvent(kind: evChange, targetId: nodes[i].id,
                               rowIndex: task.blockIdx, payload: task.taskId,
                               px: docX, py: docY))
      let taskHit = hitTestDocTask(st.docHost.view, docX, docY)
      nodes[i].cursor = if st.docHost.hover.found or taskHit.found: ckPointer else: ckDefault
    else:
      st.docHost.hover = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
      nodes[i].cursor = ckDefault
    if state.focusedId == nodes[i].id:
      case keyEv.keyAction
      of kaUp:
        st.docHost.scrollY = clampDocScrollY(st.docHost.view, st.docHost.scrollY - step, c.h)
      of kaDown:
        st.docHost.scrollY = clampDocScrollY(st.docHost.view, st.docHost.scrollY + step, c.h)
      of kaHome:
        st.docHost.scrollY = 0.0'f32
      of kaEnd:
        st.docHost.scrollY = maxDocScrollY(st.docHost.view, c.h)
      of kaNone, kaBackspace, kaDelete, kaLeft, kaRight, kaEnter, kaTab, kaEscape,
         kaCopy, kaCut, kaPaste, kaSelectAll, kaUndo, kaRedo:
        discard
    st.scrollY = st.docHost.scrollY
    retained[nodes[i].id] = st

proc stepDocumentWidgets*(nodes: var seq[InteractiveNode]; retained: var RetainedStateStore;
                          state: UiInputState; events: var seq[UiEvent];
                          measure: TextMeasurer; dir: LayoutDirection = ldLtr;
                          keyEv: TextInputEvent = TextInputEvent()):
                          Table[string, DocViewHost] =
  ## Shared per-frame widget-document step: input handling (wheel/hover/click/
  ## keys) + retained layout/host snapshot for draw_builder. Returns an
  ## initialized side table (empty when the screen has no nkDocument nodes).
  updateDocumentWidget(nodes, retained, state, events, measure, dir, keyEv)
  result = collectDocumentHosts(nodes, retained, measure, dir)
