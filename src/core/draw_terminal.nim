## nkTerminal DrawCmd emission (ADR-011): cell runs grouped by effective
## style, cursor outline, selection highlight, scrollback scrollbar.
## Content only: the caller (draw_builder) emits shadow+box first, matching
## the nkDocument precedent. Pure: reads a TerminalHost snapshot.

import contracts/[draw_cmd, geometry, i18n_types, nodes, style, terminal_types]
import ./draw_primitives
import ./terminal_grid

proc effColor(cellFg, cellBg: Color; style: VisualStyle;
              reverse: bool): tuple[fg, bg: Color] =
  ## Resolve default fg/bg from the widget style, then apply reverse video.
  var fg = if cellFg.a > 0'u8: cellFg else: style.textColor
  var bg = if cellBg.a > 0'u8: cellBg else: style.bgColor
  if reverse:
    swap(fg, bg)
  (fg, bg)

proc emitTerminalDrawCmds*(host: TerminalHost; node: InteractiveNode;
                           style: VisualStyle; effOpacity: float32;
                           focused: bool; measure: TextMeasurer;
                           cmds: var seq[DrawCmd]) =
  ## Emits the terminal cell grid clipped to the node's padded inner rect.
  let pad = style.padding
  let inner = Rect(x: node.rect.x + pad.left, y: node.rect.y + pad.top,
                   w: max(0.0'f32, node.rect.w - pad.left - pad.right),
                   h: max(0.0'f32, node.rect.h - pad.top - pad.bottom))
  if inner.w <= 0.0'f32 or inner.h <= 0.0'f32:
    return
  let fontSize = if style.fontSize > 0.0'f32: style.fontSize else: 14.0'f32
  let lineH = if style.lineHeight > 0.0'f32: style.lineHeight else: fontSize * 1.25'f32
  ## Cell width MUST come from the monospace face (mono = true): the terminal
  ## renders with mono = true, and measuring the proportional UI face made
  ## every cell wider than a mono glyph (gappy character spacing).
  var cellW = measure("MMMMMMMMMM", fontSize, 400'i32, true) / 10.0'f32
  if cellW <= 0.0'f32:
    cellW = fontSize * 0.6'f32
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: inner))
  if not host.spawned or not host.alive:
    let msg = if host.deadMsg.len > 0: host.deadMsg
              elif not host.spawned: "terminal unavailable on this host"
              else: "process exited"
    cmds.add(DrawCmd(kind: cmdText, x: inner.x + 4.0'f32, y: inner.y + 2.0'f32,
                     lineHeight: lineH, text: msg, fontSize: fontSize,
                     fontWeight: 400'i32,
                     color: scaleAlpha(style.textColor, effOpacity),
                     monospace: true, letterSpacing: 0.0'f32))
    cmds.add(DrawCmd(kind: cmdClipPop))
    return
  let total = host.combinedLineCount()
  var viewTop = total - host.rows - host.scrollOffset
  if viewTop < 0'i32:
    viewTop = 0'i32
  let defaultBg = style.bgColor
  for row in 0'i32 ..< host.rows:
    let combinedIdx = viewTop + row
    let yPos = inner.y + float32(row) * lineH
    if combinedIdx < 0'i32 or combinedIdx >= total:
      continue
    let line = host.combinedLine(combinedIdx)
    var runStart = 0'i32
    while runStart < host.cols and runStart < int32(line.len):
      let first = line[runStart.int]
      let firstSel = host.cellSelected(combinedIdx, runStart)
      let (firstFg, firstBg) = effColor(first.fg, first.bg, style, first.reverse)
      var runEnd = runStart + 1'i32
      var runText = first.text
      while runEnd < host.cols and runEnd < int32(line.len):
        let c = line[runEnd.int]
        let (cfg, cbg) = effColor(c.fg, c.bg, style, c.reverse)
        if cfg != firstFg or cbg != firstBg or c.bold != first.bold or
           c.dim != first.dim or c.italic != first.italic or
           c.underline != first.underline or c.strike != first.strike or
           c.reverse != first.reverse or
           host.cellSelected(combinedIdx, runEnd) != firstSel:
          break
        runText.add(c.text)
        inc runEnd
      let runX = inner.x + float32(runStart) * cellW
      let runW = float32(runEnd - runStart) * cellW
      let effBg = if firstSel: style.selectionColor else: firstBg
      if effBg.a > 0'u8 and effBg != defaultBg:
        emitFlatRect(Rect(x: runX, y: yPos, w: runW, h: lineH),
                     scaleAlpha(effBg, effOpacity), 0.0'f32, cmds)
      if runText.len > 0:
        let dimScale = effOpacity * (if first.dim: 0.5'f32 else: 1.0'f32)
        cmds.add(DrawCmd(kind: cmdText, x: runX, y: yPos, lineHeight: lineH,
                         text: runText, fontSize: fontSize,
                         fontWeight: if first.bold: 700'i32 else: 400'i32,
                         color: scaleAlpha(firstFg, dimScale),
                         italic: first.italic, monospace: true,
                         letterSpacing: 0.0'f32))
      runStart = runEnd
  if focused and host.blinkOn and host.cursorVisible and host.scrollOffset == 0'i32:
    let cx = inner.x + float32(host.cursorX) * cellW
    let cy = inner.y + float32(host.cursorY) * lineH
    if cx >= inner.x and cy >= inner.y and cx < inner.x + inner.w and cy < inner.y + inner.h:
      cmds.add(DrawCmd(kind: cmdRect,
                       rect: Rect(x: cx, y: cy, w: cellW, h: lineH),
                       fillColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                       borderColor: scaleAlpha(style.textColor, effOpacity),
                       borderWidth: 1.0'f32, radius: 0.0'f32))
  if total > host.rows and inner.h > 6.0'f32:
    let barW = 8.0'f32
    let trackX = inner.x + inner.w - barW
    let trackH = inner.h
    let thumbH = clamp(trackH * (float32(host.rows) / float32(total)),
                       min(24.0'f32, trackH), trackH)
    let thumbY = inner.y + trackH * (float32(viewTop) / float32(total))
    if style.selectionColor.a > 0'u8:
      emitFlatRect(Rect(x: trackX, y: inner.y, w: barW, h: trackH),
                   scaleAlpha(style.bgColor, effOpacity), 4.0'f32, cmds)
    emitFlatRect(Rect(x: trackX, y: thumbY, w: barW, h: thumbH),
                 scaleAlpha(style.textColor, effOpacity * 0.7'f32), 4.0'f32, cmds)
  cmds.add(DrawCmd(kind: cmdClipPop))
