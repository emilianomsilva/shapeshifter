## Shared textarea reference (golden single-color) emitter for test_textarea_decorations + test_current_line_highlight.
## Test-only helper (tests/ carries the 450-line hard cap; deduped from both suites).

import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style, typography_types]
import core/[draw_primitives, multiline_text, text_input, text_utf8]

proc refPrefixWidth*(vl: VisualLine; runeIdx: int32; fontSize: float32;
                    fontWeight: int32; measure: TextMeasurer): float32 =
  let local = clamp(runeIdx - vl.startRune, 0'i32, vl.endRune - vl.startRune)
  result = measure(runeSlice(vl.text, 0'i32, local), fontSize, fontWeight)
proc referenceEmit*(node: InteractiveNode; state: UiInputState; style: VisualStyle;
                   effOpacity: float32; measure: TextMeasurer;
                   cmds: var seq[DrawCmd]) =
  const Trans = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)
  let radii = if style.hasRadii: style.radii
              else: CornerRadii(topLeft: style.radius, topRight: style.radius,
                                bottomRight: style.radius, bottomLeft: style.radius)
  let ew = if style.hasEdgeBorders: style.edgeWidths
           else: EdgeInsets(top: style.borderWidth, right: style.borderWidth,
                            bottom: style.borderWidth, left: style.borderWidth)
  let bc = scaleAlpha(style.borderColor, effOpacity)
  let ec = if style.hasEdgeBorders:
             EdgeColors(top: scaleAlpha(style.edgeColors.top, effOpacity),
                        right: scaleAlpha(style.edgeColors.right, effOpacity),
                        bottom: scaleAlpha(style.edgeColors.bottom, effOpacity),
                        left: scaleAlpha(style.edgeColors.left, effOpacity))
           else: EdgeColors(top: bc, right: bc, bottom: bc, left: bc)
  cmds.add(DrawCmd(kind: cmdRect, rect: node.rect, fillColor: scaleAlpha(style.bgColor, effOpacity),
                   borderColor: bc, borderWidth: style.borderWidth, radius: style.radius,
                   radii: radii, hasRadii: style.hasRadii, edgeWidths: ew,
                   edgeColors: ec, hasEdgeBorders: style.hasEdgeBorders))
  let gw = if not node.textArea.showLineNumbers: 0.0'f32
           elif node.textArea.gutterWidth > 0.0'f32: node.textArea.gutterWidth
           else: 40.0'f32
  let contentX = node.rect.x + gw + style.padding.left
  let contentW = max(8.0'f32, node.rect.w - gw - style.padding.left - style.padding.right)
  let vLines = wrapTextLines(node.text, contentW, style.fontSize, style.fontWeight,
                             node.textArea.wordWrap, measure)
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  if gw > 0.0'f32:
    cmds.add(DrawCmd(kind: cmdRect,
                     rect: Rect(x: node.rect.x, y: node.rect.y, w: gw, h: node.rect.h),
                     fillColor: scaleAlpha(node.textArea.lineNumberBgColor, effOpacity),
                     borderColor: Trans, borderWidth: 0.0'f32, radius: 0.0'f32))
    ## AUDIT §5.1 divider hairline (added with gutter-clip/scrollbar fixes).
    cmds.add(DrawCmd(kind: cmdRect,
                     rect: Rect(x: node.rect.x + gw - 1.0'f32, y: node.rect.y, w: 1.0'f32, h: node.rect.h),
                     fillColor: scaleAlpha(style.borderColor, effOpacity),
                     borderColor: Trans, borderWidth: 0.0'f32, radius: 0.0'f32))
  ## AUDIT #11: scrolled text clips to the content region (after the gutter).
  let textClipPushed = node.taState.scrollX > 0.0'f32
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
      x: node.rect.x + gw, y: node.rect.y,
      w: max(0.0'f32, node.rect.w - gw), h: node.rect.h)))
  let isFoc = (state.focusedId == node.id) and not node.disabled
  let (selS, selE) = node.selectionRange()
  let cVLine = visualLineForCaret(vLines, node.caretRuneIdx)
  let effText = scaleAlpha(style.textColor, effOpacity)
  for idx, vl in vLines:
    let ly = node.rect.y + style.padding.top + float32(idx) * style.lineHeight - node.taState.scrollY
    if ly + style.lineHeight < node.rect.y or ly > node.rect.y + node.rect.h:
      continue
    if gw > 0.0'f32 and vl.isFirstInLogical:
      let numStr = $(vl.logicalIdx + 1'i32)
      let nw = measure(numStr, style.fontSize * 0.85'f32, 400'i32)
      cmds.add(DrawCmd(kind: cmdText, x: node.rect.x + max(2.0'f32, gw - nw - 6.0'f32), y: ly,
                       lineHeight: style.lineHeight, text: numStr,
                       fontSize: style.fontSize * 0.85'f32, fontWeight: 400'i32,
                       color: scaleAlpha(node.textArea.lineNumberColor, effOpacity)))
    if isFoc and node.hasSelection() and selE > vl.startRune and selS < vl.endRune:
      let s0 = max(selS, vl.startRune)
      let e0 = min(selE, vl.endRune)
      let sx = refPrefixWidth(vl, s0, style.fontSize, style.fontWeight, measure)
      let ex = refPrefixWidth(vl, e0, style.fontSize, style.fontWeight, measure)
      cmds.add(DrawCmd(kind: cmdRect,
                       rect: Rect(x: contentX + sx - node.taState.scrollX, y: ly + 2.0'f32,
                                  w: max(3.0'f32, ex - sx),
                                  h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                       fillColor: scaleAlpha(style.selectionColor, effOpacity),
                       borderColor: Trans, borderWidth: 0.0'f32, radius: 2.0'f32))
    if vl.text.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: contentX - node.taState.scrollX, y: ly,
                       lineHeight: style.lineHeight, text: vl.text, fontSize: style.fontSize,
                       fontWeight: style.fontWeight, color: effText))
    elif idx == 0 and node.text.len == 0 and node.placeholder.len > 0:
      cmds.add(DrawCmd(kind: cmdText, x: contentX, y: ly, lineHeight: style.lineHeight,
                       text: node.placeholder, fontSize: style.fontSize,
                       fontWeight: style.fontWeight,
                       color: scaleAlpha(node.placeholderColor, effOpacity)))
    if isFoc and state.caretVisible and idx == cVLine:
      let cx = refPrefixWidth(vl, node.caretRuneIdx, style.fontSize, style.fontWeight, measure)
      cmds.add(DrawCmd(kind: cmdRect,
                       rect: Rect(x: contentX + cx - node.taState.scrollX, y: ly + 2.0'f32,
                                  w: 1.5'f32, h: max(2.0'f32, style.lineHeight - 4.0'f32)),
                       fillColor: effText, borderColor: Trans, borderWidth: 0.0'f32,
                       radius: 0.0'f32))
  if textClipPushed:
    cmds.add(DrawCmd(kind: cmdClipPop))
  ## AUDIT §5.1 vertical scrollbar (overflow only), mirroring the emitter.
  let refViewH = max(0.0'f32, node.rect.h - style.padding.top - style.padding.bottom)
  let refTotalH = float32(vLines.len) * style.lineHeight
  if refTotalH > refViewH + 0.5'f32 and refViewH > 6.0'f32:
    let barW = 8.0'f32
    let trackX = node.rect.x + node.rect.w - barW - 3.0'f32
    let trackY = node.rect.y + style.padding.top
    let thumbH = clamp(refViewH * (refViewH / refTotalH), min(24.0'f32, refViewH), refViewH)
    let maxScr = refTotalH - refViewH
    let ratio = if maxScr > 0.0'f32: clamp(node.taState.scrollY / maxScr, 0.0'f32, 1.0'f32) else: 0.0'f32
    cmds.add(DrawCmd(kind: cmdRect, rect: Rect(x: trackX, y: trackY, w: barW, h: refViewH),
                     fillColor: scaleAlpha(style.borderColor, effOpacity),
                     borderColor: Trans, borderWidth: 0.0'f32, radius: 4.0'f32))
    cmds.add(DrawCmd(kind: cmdRect,
                     rect: Rect(x: trackX, y: trackY + ratio * (refViewH - thumbH), w: barW, h: thumbH),
                     fillColor: effText, borderColor: Trans, borderWidth: 0.0'f32, radius: 4.0'f32))
  cmds.add(DrawCmd(kind: cmdClipPop))
