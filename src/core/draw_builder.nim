## Pure painter's-order DrawCmd stream emitter (zero steady-state allocations).
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 4 & spec/draw_cmd_schema_v1.json.

import std/[math, tables, unicode]
import contracts/[animation_types, draw_cmd, events, geometry, i18n_types, nodes, style, terminal_types]
import ./[animator, document_view, interaction, multiline_text, overlay, rich_text,
          text_input, widgets_forms, widgets_table]
import ./[draw_primitives, draw_terminal, draw_viewport, icon_draw]
export draw_primitives ## canonical emit helpers (single home: draw_primitives.nim)

proc scaleGradient(g: GradientSpec; effOpacity: float32): GradientSpec =
  ## Opaque gradients reuse the style stops; translucent ones own a scaled copy.
  if clamp(effOpacity, 0.0'f32, 1.0'f32) == 1.0'f32:
    return g
  var scaled = newSeqOfCap[GradientStop](g.stops.len)
  for s in g.stops:
    scaled.add(GradientStop(offset: s.offset, color: scaleAlpha(s.color, effOpacity)))
  result = GradientSpec(
    kind: g.kind, angleDeg: g.angleDeg, cx: g.cx, cy: g.cy, stops: scaled
  )

const EmptyViewportRows: seq[string] = @[]

include ./draw_builder_emit_inc
type
  DrawFrame = object
    index: NodeIndex
    resolved: seq[ResolvedNode]
    roots: seq[string]
    clipIdxs: seq[int]
    trackIdx: seq[int]

var drawFrameScratch {.threadvar.}: DrawFrame
var drawOverlayScratch {.threadvar.}: seq[string]

proc emitSingleNode(screen: var ScreenIR; i: int; state: UiInputState;
                    listRows: Table[string, seq[string]];
                    docHosts: Table[string, DocViewHost]; termHosts: Table[string, TerminalHost]; animator: AnimatorState;
                    measure: TextMeasurer; frame: var DrawFrame; cmds: var seq[DrawCmd]) =
  if not isAncestorTreeVisible(frame.index, screen.nodes, i):
    return
  let rm = frame.resolved[i]
  if not rm.visible:
    return
  frame.clipIdxs.setLen(0)
  var cIdx = clipNodeIndex(frame.index, screen.nodes, i)
  if cIdx < 0 and screen.nodes[i].parentClipId.len > 0: return
  var hops = 0
  while cIdx >= 0 and hops <= screen.nodes.len:
    if not frame.resolved[cIdx].visible: return
    frame.clipIdxs.add(cIdx)
    let nextIdx = clipNodeIndex(frame.index, screen.nodes, cIdx)
    if nextIdx < 0 and screen.nodes[cIdx].parentClipId.len > 0: return
    cIdx = nextIdx
    inc hops
  for ci in countdown(frame.clipIdxs.high, 0):
    cmds.add(DrawCmd(kind: cmdClipPush,
                     clipRect: frame.resolved[frame.clipIdxs[ci]].rect))

  let savedRect = screen.nodes[i].rect
  screen.nodes[i].rect = rm.rect
  case screen.nodes[i].kind
  of nkPanel, nkButton:
    emitPanelOrButton(screen.nodes[i], rm.style, rm.effOpacity, screen.images, measure, cmds)
  of nkTextInput:
    emitTextInput(screen.nodes[i], state, rm.style, rm.effOpacity, measure, cmds)
  of nkViewport:
    if screen.nodes[i].id in listRows:
      emitViewport(screen.nodes[i], rm.style, rm.effOpacity, listRows[screen.nodes[i].id], measure, cmds)
    else:
      emitViewport(screen.nodes[i], rm.style, rm.effOpacity, EmptyViewportRows, measure, cmds)
  of nkTextArea:
    emitTextAreaDrawCmds(screen.nodes[i], state, rm.style, rm.effOpacity, measure, cmds)
  of nkRichText:
    emitRichTextDrawCmds(screen.nodes[i], rm.style, screen.direction, rm.effOpacity, measure, cmds)
  of nkTable:
    emitTableDrawCmds(screen.nodes[i], rm.style, rm.effOpacity, measure, cmds)
  of nkIcon:
    emitIconDrawCmds(screen.nodes[i], rm.style, rm.effOpacity, screen.direction == ldRtl, cmds)
  of nkCheckbox, nkRadio, nkSelect, nkSlider, nkSwitch, nkProgress:
    emitFormWidgetDrawCmds(screen.nodes[i], rm.style, state, rm.effOpacity, measure, cmds, animator.elapsed)
  of nkTerminal:
    emitStyleShadowAndOutline(rm.rect, rm.style, rm.effOpacity, cmds)
    emitBoxRect(rm.rect, rm.style, rm.effOpacity, cmds)
    if screen.nodes[i].id in termHosts:
      emitTerminalDrawCmds(termHosts[screen.nodes[i].id], screen.nodes[i], rm.style, rm.effOpacity, state.focusedId == screen.nodes[i].id, measure, cmds)
  of nkDocument:
    emitStyleShadowAndOutline(rm.rect, rm.style, rm.effOpacity, cmds)
    emitBoxRect(rm.rect, rm.style, rm.effOpacity, cmds)
    if screen.nodes[i].id in docHosts:
      var host = docHosts[screen.nodes[i].id]
      let pad = rm.style.padding
      let originX = screen.nodes[i].rect.x + pad.left
      let originY = screen.nodes[i].rect.y + pad.top
      let contentW = max(16.0'f32, screen.nodes[i].rect.w - pad.left - pad.right)
      let contentH = max(0.0'f32, screen.nodes[i].rect.h - pad.top - pad.bottom)
      discard ensureDocLayout(host.view, host.blocks, contentW, host.styles,
                              screen.direction, host.blocksVersion, host.styleKey, measure)
      host.scrollY = clampDocScrollY(host.view, host.scrollY, contentH)
      emitDocumentDrawCmds(host.view, originX, originY, host.scrollY, contentH, rm.effOpacity, cmds)
      if host.view.totalHeight > contentH and contentH > 6.0'f32:
        let barW = if screen.nodes[i].viewport.scrollbarWidth > 0.0'f32: screen.nodes[i].viewport.scrollbarWidth else: 8.0'f32
        let barRad = if screen.nodes[i].viewport.scrollbarRadius > 0.0'f32: screen.nodes[i].viewport.scrollbarRadius else: 4.0'f32
        let trackH = contentH - 6.0'f32
        let maxScroll = host.view.totalHeight - contentH
        let thumbH = clamp(trackH * (contentH / host.view.totalHeight), min(24.0'f32, trackH), trackH)
        let ratio = if maxScroll > 0.0'f32: host.scrollY / maxScroll else: 0.0'f32
        let trackX = screen.nodes[i].rect.x + screen.nodes[i].rect.w - barW - 3.0'f32
        let trackY = screen.nodes[i].rect.y + 3.0'f32
        if screen.nodes[i].viewport.scrollbarTrackColor.a > 0'u8:
          emitFlatRect(Rect(x: trackX, y: trackY, w: barW, h: trackH), scaleAlpha(screen.nodes[i].viewport.scrollbarTrackColor, rm.effOpacity), barRad, cmds)
        let thumbCol = if screen.nodes[i].viewport.scrollbarThumbColor.a > 0'u8: screen.nodes[i].viewport.scrollbarThumbColor else: rm.style.textColor
        emitFlatRect(Rect(x: trackX, y: trackY + ratio * (trackH - thumbH), w: barW, h: thumbH), scaleAlpha(thumbCol, rm.effOpacity), barRad, cmds)
  screen.nodes[i].rect = savedRect
  for _ in 0 ..< frame.clipIdxs.len:
    cmds.add(DrawCmd(kind: cmdClipPop))

proc backdropSize(screen: ScreenIR; wOverride, hOverride: float32): tuple[w, h: float32] =
  var bw = if wOverride > 0.0'f32: wOverride else: screen.refW1
  var bh = if hOverride > 0.0'f32: hOverride else: screen.refH1
  if wOverride <= 0.0'f32 or hOverride <= 0.0'f32:
    for n in screen.nodes:
      bw = max(bw, n.rect.x + n.rect.w)
      bh = max(bh, n.rect.y + n.rect.h)
  result = (bw, bh)

proc buildFrameDrawCmds*(screen: var ScreenIR; state: UiInputState;
                         listRows: Table[string, seq[string]];
                         animator: AnimatorState; overlays: OverlayState;
                         measure: TextMeasurer; cmds: var seq[DrawCmd];
                         viewportW = 0.0'f32; viewportH = 0.0'f32;
                         docHosts: Table[string, DocViewHost] = initTable[string, DocViewHost](); termHosts: Table[string, TerminalHost] = initTable[string, TerminalHost]()) =
  ## Rebuilds painter's-order DrawCmds with transitions, @keyframes, transforms, and overlays.
  cmds.setLen(0); let frame = addr drawFrameScratch
  populateNodeIndex(frame[].index, screen.nodes)
  frame[].resolved.setLen(screen.nodes.len); frame[].roots.setLen(screen.nodes.len)
  frame[].trackIdx.setLen(screen.nodes.len); frame[].clipIdxs.setLen(0)
  for i in 0 .. screen.nodes.high:
    frame[].trackIdx[i] = findMotionTrackIdx(animator, screen.nodes[i].id)
    frame[].resolved[i] = resolveNodeMotionWithTracks(animator, screen, i, state, frame[].index, frame[].trackIdx)
    frame[].roots[i] = rootOverlayForNode(frame[].index, screen.nodes, i)
  for i in 0 .. screen.nodes.high:
    if frame[].roots[i].len == 0:
      emitSingleNode(screen, i, state, listRows, docHosts, termHosts, animator, measure, frame[], cmds)
  drawOverlayScratch.setLen(0)
  for ovId in overlays.openIds:
    drawOverlayScratch.add(ovId)
  for i in 0 .. screen.nodes.high:
    let n = screen.nodes[i]
    if n.overlay.kind != okNone and n.id notin drawOverlayScratch:
      let trk = findMotionTrackIdx(animator, n.id)
      if trk >= 0 and animator.tracks[trk].overlayProg.curVal > 0.002'f32:
        drawOverlayScratch.add(n.id)

  let (bdW, bdH) = backdropSize(screen, viewportW, viewportH)
  for ovId in drawOverlayScratch:
    let ovIdx = findNodeIndex(frame[].index, ovId)
    if ovIdx < 0: continue
    let ov = screen.nodes[ovIdx].overlay
    let ovTrk = findMotionTrackIdx(animator, screen.nodes[ovIdx].id)
    let prog =
      if ovTrk >= 0: animator.tracks[ovTrk].overlayProg.curVal
      else: 1.0'f32
    if ov.backdropColor.a > 0'u8 and prog > 0.002'f32:
      cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: 0.0'f32, y: 0.0'f32, w: bdW, h: bdH),
        fillColor: scaleAlpha(ov.backdropColor, prog), borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 0.0'f32))
    for i in 0 .. screen.nodes.high:
      if frame[].roots[i] == ovId:
        emitSingleNode(screen, i, state, listRows, docHosts, termHosts, animator, measure, frame[], cmds)
  let effWinH = if viewportH > 0.0'f32: viewportH else: screen.refH1
  for i in 0 .. screen.nodes.high:
    if screen.nodes[i].kind == nkSelect and screen.nodes[i].form.open and
       isAncestorTreeVisible(frame[].index, screen.nodes, i):
      let rm = frame[].resolved[i]
      if rm.visible:
        emitSelectPopupDrawCmds(screen.nodes[i], rm.style, state, rm.effOpacity, measure, effWinH, cmds)

proc buildFrameDrawCmds*(screen: var ScreenIR; state: UiInputState;
                         listRows: Table[string, seq[string]];
                         measure: TextMeasurer; cmds: var seq[DrawCmd];
                         viewportW = 0.0'f32; viewportH = 0.0'f32;
                         docHosts: Table[string, DocViewHost] = initTable[string, DocViewHost](); termHosts: Table[string, TerminalHost] = initTable[string, TerminalHost]()) =
  ## Rebuilds painter's-order DrawCmds into reusable buffer cmds (backward-compatible entrypoint).
  let emptyAnim = AnimatorState()
  let ov = initOverlays(screen)
  buildFrameDrawCmds(screen, state, listRows, emptyAnim, ov, measure, cmds, viewportW, viewportH, docHosts, termHosts)
