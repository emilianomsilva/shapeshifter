## Textarea scrollbar emission (split from multiline_text.nim for the audit line cap).
## Textually included by multiline_text.nim; not a standalone module.

proc emitTextAreaScrollbars(node: InteractiveNode; style: VisualStyle; effOpacity: float32;
                             effText: Color; contentX, contentW: float32;
                             measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  ## AUDIT §5.1: slim scrollbars, emitted only on overflow (golden streams
  ## for fit-to-view textareas stay unchanged).
  let viewH = max(0.0'f32, node.rect.h - style.padding.top - style.padding.bottom)
  let totalH = float32(node.taState.wrapCacheLines.len) * style.lineHeight
  if totalH > viewH + 0.5'f32 and viewH > 6.0'f32:
    let barW = 8.0'f32
    let trackX = node.rect.x + node.rect.w - barW - 3.0'f32
    let trackY = node.rect.y + style.padding.top
    let thumbH = clamp(viewH * (viewH / totalH), min(24.0'f32, viewH), viewH)
    let maxScr = totalH - viewH
    let ratio = if maxScr > 0.0'f32: clamp(node.taState.scrollY / maxScr, 0.0'f32, 1.0'f32) else: 0.0'f32
    emitFlatRect(Rect(x: trackX, y: trackY, w: barW, h: viewH),
               scaleAlpha(style.borderColor, effOpacity), 4.0'f32, cmds)
    emitFlatRect(Rect(x: trackX, y: trackY + ratio * (viewH - thumbH), w: barW, h: thumbH),
               effText, 4.0'f32, cmds)
  if not node.textArea.wordWrap:
    var maxLineW = 0.0'f32
    for vl2 in node.taState.wrapCacheLines:
      if vl2.text.len > 0:
        maxLineW = max(maxLineW, measure(vl2.text, style.fontSize, style.fontWeight, style.monospace))
    if maxLineW > contentW + 0.5'f32:
      let barH = 8.0'f32
      let trackY2 = node.rect.y + node.rect.h - barH - 3.0'f32
      let thumbW = clamp(contentW * (contentW / maxLineW), min(24.0'f32, contentW), contentW)
      let maxScrX = maxLineW - contentW
      let ratioX = if maxScrX > 0.0'f32: clamp(node.taState.scrollX / maxScrX, 0.0'f32, 1.0'f32) else: 0.0'f32
      emitFlatRect(Rect(x: contentX, y: trackY2, w: contentW, h: barH),
                 scaleAlpha(style.borderColor, effOpacity), 4.0'f32, cmds)
      emitFlatRect(Rect(x: contentX + ratioX * (contentW - thumbW), y: trackY2, w: thumbW, h: barH),
                 effText, 4.0'f32, cmds)
