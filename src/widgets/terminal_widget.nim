## wkTerminal per-frame step (ADR-019 T3): PTY poll/feed, lazy spawn on first
## visible mount, resize propagation, focused-key encoding, mouse selection,
## wheel scrollback, cursor blink. Returns host snapshots for draw_builder
## (stepDocumentWidgets precedent). Layer 2.5: pure widgets + injected ops.

import std/[math, tables]
import contracts/[events, geometry, i18n_types, nodes, terminal_types]
import core/[interaction, terminal]
import ./widget_types

proc terminalCellSize(node: InteractiveNode;
                      measure: TextMeasurer): tuple[cellW, lineH: float32] =
  let fs = if node.styleNormal.fontSize > 0.0'f32: node.styleNormal.fontSize else: 14.0'f32
  ## Same mono-face metric as draw_terminal (mono = true) so layout/cursor/
  ## selection cell geometry matches the fixed-width glyphs actually drawn.
  var cw = measure("MMMMMMMMMM", fs, 400'i32, true) / 10.0'f32
  if cw <= 0.0'f32:
    cw = fs * 0.6'f32
  let lh = if node.styleNormal.lineHeight > 0.0'f32: node.styleNormal.lineHeight
           else: fs * 1.25'f32
  (cw, lh)

proc ensureTermHostSize(host: TerminalHost; node: InteractiveNode;
                        measure: TextMeasurer): tuple[cellW, lineH: float32] =
  result = terminalCellSize(node, measure)
  let pad = node.styleNormal.padding
  let availW = max(0.0'f32, node.rect.w - pad.left - pad.right)
  let availH = max(0.0'f32, node.rect.h - pad.top - pad.bottom)
  let cols = max(1'i32, int32(availW / result.cellW))
  let rows = max(1'i32, int32(availH / result.lineH))
  if cols != host.cols or rows != host.rows:
    host.resizeHost(cols, rows)

proc mouseCell(host: TerminalHost; node: InteractiveNode;
               cellW, lineH: float32; mx, my: float32): tuple[x, y: int32] =
  ## Mouse position -> combined (scrollback+screen) cell coordinates.
  let pad = node.styleNormal.padding
  let innerX = node.rect.x + pad.left
  let innerY = node.rect.y + pad.top
  var cx = int32(floor((mx - innerX) / cellW))
  var ry = int32(floor((my - innerY) / lineH))
  cx = clamp(cx, 0'i32, max(0'i32, host.cols - 1'i32))
  ry = clamp(ry, 0'i32, max(0'i32, host.rows - 1'i32))
  let viewTop = max(0'i32, host.combinedLineCount() - host.rows - host.scrollOffset)
  (cx, viewTop + ry)

proc adoptTerminalProps*(retained: var RetainedStateStore; id, ownerScope: string) =
  ## Reconciler hook (adoptDocumentProps precedent): creates the retained
  ## entry + host for a wkTerminal widget. Changing shellArgv/cwd props
  ## while mounted does not respawn in v1 (host updates in place by rebuild).
  if id notin retained:
    retained[id] = RetainedWidgetState(ownerScope: ownerScope, seenInFrame: true,
                                       selectedRow: NoRow, hoveredRow: NoRow)
  let st = addr retained[id]
  st[].ownerScope = ownerScope
  st[].seenInFrame = true
  if st[].termHost == nil:
    st[].termHost = newTerminalHost(DefaultTerminalCols, DefaultTerminalRows)

proc stepTerminalWidgets*(nodes: var seq[InteractiveNode];
                          retained: var RetainedStateStore;
                          state: UiInputState;
                          keys: openArray[TextInputEvent];
                          ops: TerminalPtyOps; clipboard: ClipboardOps;
                          dt: float32; measure: TextMeasurer;
                          events: var seq[UiEvent]): Table[string, TerminalHost] =
  ## Shared per-frame terminal step. Returns host snapshots for draw_builder
  ## (empty when the screen has no nkTerminal nodes). `events` is accepted for
  ## symmetry with stepDocumentWidgets; the terminal emits no UiEvents in v1
  ## (output arrives via PTY chunks, not the event stream).
  discard events
  result = initTable[string, TerminalHost]()
  # Pass 1: ensure hosts off the retained store, index live PTY ids.
  var byPty = initTable[int32, TerminalHost]()
  for i in 0 .. nodes.high:
    if nodes[i].kind != nkTerminal or nodes[i].disabled or nodes[i].id notin retained:
      continue
    let st = addr retained[nodes[i].id]
    if st[].termHost == nil:
      st[].termHost = newTerminalHost(DefaultTerminalCols, DefaultTerminalRows)
    let host = st[].termHost
    result[nodes[i].id] = host
    if host.ptyId > 0'i32:
      byPty[host.ptyId] = host
  # Pass 2: drain PTY output into matching hosts (empty chunk = EOF/exit).
  if ops.poll != nil:
    for chunk in ops.poll():
      if chunk.id in byPty:
        let host = byPty[chunk.id]
        if chunk.data.len == 0:
          host.alive = false
          host.deadMsg = "process exited"
        else:
          host.feedTerminalBytes(chunk.data)
  # Pass 3: per-node spawn/resize/mouse/keys/blink.
  for i in 0 .. nodes.high:
    if nodes[i].kind != nkTerminal or nodes[i].disabled or nodes[i].id notin retained:
      continue
    let host = result[nodes[i].id]
    let (cellW, lineH) = ensureTermHostSize(host, nodes[i], measure)
    if not host.spawned and ops.spawn == nil:
      host.deadMsg = "terminal unavailable on this host"
    elif not host.spawned and nodes[i].visible and nodes[i].rect.w > 0.0'f32:
      let id = ops.spawn(nodes[i].termSpec.argv, nodes[i].termSpec.cwd,
                         host.cols, host.rows)
      if id > 0'i32:
        host.ptyId = id
        host.lastPtyCols = host.cols
        host.lastPtyRows = host.rows
        host.spawned = true
        host.alive = true
        host.deadMsg = ""
      else:
        host.deadMsg = "terminal unavailable on this host"
    if host.spawned and host.alive and ops.resize != nil and
       (host.cols != host.lastPtyCols or host.rows != host.lastPtyRows):
      ops.resize(host.ptyId, host.cols, host.rows)
      host.lastPtyCols = host.cols
      host.lastPtyRows = host.rows
    host.blinkTimer += dt
    if host.blinkTimer >= CaretBlinkPeriod:
      host.blinkTimer -= CaretBlinkPeriod
      host.blinkOn = not host.blinkOn
    if state.hoveredId == nodes[i].id and state.wheelDeltaY != 0.0'f32:
      let maxOff = max(0'i32, host.combinedLineCount() - host.rows)
      host.scrollOffset = clamp(
        host.scrollOffset + int32(state.wheelDeltaY * 3.0'f32), 0'i32, maxOff)
    let inside = rectContains(nodes[i].rect, state.mouseX, state.mouseY)
    if inside and state.mouseJustPressed:
      let (cx, cy) = host.mouseCell(nodes[i], cellW, lineH, state.mouseX, state.mouseY)
      host.selAnchorX = cx
      host.selAnchorY = cy
      host.selFocusX = cx
      host.selFocusY = cy
      host.selActive = true
    elif state.mouseDown and host.selActive and inside:
      let (cx, cy) = host.mouseCell(nodes[i], cellW, lineH, state.mouseX, state.mouseY)
      host.selFocusX = cx
      host.selFocusY = cy
    if state.focusedId == nodes[i].id and host.alive and host.ptyId > 0'i32:
      for keyEv in keys:
        if host.selActive and keyEv.ctrlDown and keyEv.shiftDown and
           keyEv.keyAction == kaCopy:
          if clipboard.setText != nil:
            clipboard.setText(host.selectionText())
          continue
        let bytes = encodeTerminalKey(keyEv)
        if bytes.len > 0 and ops.write != nil:
          ops.write(host.ptyId, bytes)
