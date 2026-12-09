## Pure painter's-order DrawCmd stream emitter (zero steady-state allocations).
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 4 & spec/draw_cmd_schema_v1.json.

import std/[math, tables]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import ./[i18n, interaction, text_input, text_utf8, virtual_list]

const
  TransparentColor = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)

func scaleAlpha*(c: Color; opacity: float32): Color {.inline.} =
  let clamped = clamp(opacity, 0.0'f32, 1.0'f32)
  result = Color(
    r: c.r, g: c.g, b: c.b,
    a: uint8(clamp(int(round(float32(c.a) * clamped)), 0, 255))
  )

proc emitPanelOrButton(node: InteractiveNode; style: VisualStyle;
                       effOpacity: float32; measure: TextMeasurer;
                       cmds: var seq[DrawCmd]) =
  let effBg = scaleAlpha(style.bgColor, effOpacity)
  let effBorder = scaleAlpha(style.borderColor, effOpacity)
  if effBg.a > 0'u8 or (style.borderWidth > 0.0'f32 and effBorder.a > 0'u8):
    cmds.add(DrawCmd(
      kind: cmdRect, rect: node.rect, fillColor: effBg, borderColor: effBorder,
      borderWidth: style.borderWidth, radius: style.radius
    ))

  let label = if node.displayText.len > 0: node.displayText else: node.text
  if label.len == 0:
    return

  let contentX = node.rect.x + style.padding.left
  let contentW = max(0.0'f32, node.rect.w - style.padding.left - style.padding.right)
  let (fitted, fittedSize, needsClip) = fitTextToWidth(
    label, contentW, style.fontSize, style.fontWeight,
    node.overflowPolicy, node.minFontSize, measure
  )
  let measuredW = measure(fitted, fittedSize, style.fontWeight)
  var textX = contentX
  case style.textAlign
  of taLeft:
    textX = contentX
  of taCenter:
    textX = contentX + max(0.0'f32, (contentW - measuredW) * 0.5'f32)
  of taRight:
    textX = contentX + max(0.0'f32, contentW - measuredW)

  var textY = node.rect.y
  case node.textVAlign
  of tvCenter:
    textY = node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32
  of tvTop:
    textY = node.rect.y + style.padding.top

  if needsClip:
    cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
      x: contentX, y: node.rect.y, w: contentW, h: node.rect.h
    )))
  if fitted.len > 0:
    cmds.add(DrawCmd(
      kind: cmdText, x: textX, y: textY, lineHeight: style.lineHeight,
      text: fitted, fontSize: fittedSize, fontWeight: style.fontWeight,
      color: scaleAlpha(style.textColor, effOpacity)
    ))
  if needsClip:
    cmds.add(DrawCmd(kind: cmdClipPop))

proc emitTextInput(node: var InteractiveNode; state: UiInputState;
                   style: VisualStyle; effOpacity: float32;
                   measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  let effBg = scaleAlpha(style.bgColor, effOpacity)
  let effBorder = scaleAlpha(style.borderColor, effOpacity)
  let effText = scaleAlpha(style.textColor, effOpacity)
  cmds.add(DrawCmd(
    kind: cmdRect, rect: node.rect, fillColor: effBg, borderColor: effBorder,
    borderWidth: style.borderWidth, radius: style.radius
  ))

  let contentX = node.rect.x + style.padding.left
  let contentW = max(0.0'f32, node.rect.w - style.padding.left - style.padding.right)
  let caretPrefix = runeSlice(node.text, 0'i32, node.caretRuneIdx)
  let caretPx = measure(caretPrefix, style.fontSize, style.fontWeight)
  if caretPx - node.scrollOffsetX > contentW:
    node.scrollOffsetX = caretPx - contentW
  elif caretPx - node.scrollOffsetX < 0.0'f32:
    node.scrollOffsetX = caretPx
  node.scrollOffsetX = max(0.0'f32, node.scrollOffsetX)

  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(
    x: contentX, y: node.rect.y, w: contentW, h: node.rect.h
  )))

  let isFocused = (state.focusedId == node.id) and not node.disabled
  if isFocused and node.hasSelection():
    let (sRune, eRune) = node.selectionRange()
    let startPx = measure(runeSlice(node.text, 0'i32, sRune), style.fontSize, style.fontWeight)
    let endPx = measure(runeSlice(node.text, 0'i32, eRune), style.fontSize, style.fontWeight)
    cmds.add(DrawCmd(
      kind: cmdRect,
      rect: Rect(
        x: contentX + startPx - node.scrollOffsetX,
        y: node.rect.y + 5.0'f32,
        w: max(2.0'f32, endPx - startPx),
        h: max(2.0'f32, node.rect.h - 10.0'f32)
      ),
      fillColor: scaleAlpha(style.selectionColor, effOpacity),
      borderColor: TransparentColor,
      borderWidth: 0.0'f32,
      radius: 2.0'f32
    ))

  let textY =
    case node.textVAlign
    of tvCenter: node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32
    of tvTop: node.rect.y + style.padding.top

  if node.text.len > 0:
    cmds.add(DrawCmd(
      kind: cmdText,
      x: contentX - node.scrollOffsetX,
      y: textY,
      lineHeight: style.lineHeight,
      text: node.text,
      fontSize: style.fontSize,
      fontWeight: style.fontWeight,
      color: effText
    ))
  else:
    let ph = if node.displayPlaceholder.len > 0: node.displayPlaceholder else: node.placeholder
    if ph.len > 0:
      cmds.add(DrawCmd(
        kind: cmdText,
        x: contentX,
        y: textY,
        lineHeight: style.lineHeight,
        text: ph,
        fontSize: style.fontSize,
        fontWeight: style.fontWeight,
        color: scaleAlpha(node.placeholderColor, effOpacity)
      ))

  if isFocused and state.caretVisible:
    cmds.add(DrawCmd(
      kind: cmdRect,
      rect: Rect(
        x: contentX + caretPx - node.scrollOffsetX,
        y: node.rect.y + 6.0'f32,
        w: 1.5'f32,
        h: max(2.0'f32, node.rect.h - 12.0'f32)
      ),
      fillColor: effText,
      borderColor: TransparentColor,
      borderWidth: 0.0'f32,
      radius: 0.0'f32
    ))

  cmds.add(DrawCmd(kind: cmdClipPop))

proc emitViewport(node: InteractiveNode; style: VisualStyle;
                  effOpacity: float32; rows: openArray[string];
                  measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  let effBg = scaleAlpha(style.bgColor, effOpacity)
  let effBorder = scaleAlpha(style.borderColor, effOpacity)
  cmds.add(DrawCmd(
    kind: cmdRect, rect: node.rect, fillColor: effBg, borderColor: effBorder,
    borderWidth: style.borderWidth, radius: style.radius
  ))

  let vp = node.viewport
  let safeCount = min(node.list.itemCount, int32(rows.len))
  let metrics = computeVirtualListMetrics(node.rect, vp.rowHeight, safeCount, node.list.scrollY)
  let barReserve = if metrics.hasScrollbar: ScrollbarWidth + ScrollbarMarginRight else: 0.0'f32
  let maxTextW = max(0.0'f32, node.rect.w - vp.rowPaddingX * 2.0'f32 - barReserve)
  let effText = scaleAlpha(style.textColor, effOpacity)

  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: node.rect))
  if metrics.lastIdx >= metrics.firstIdx:
    for idx in metrics.firstIdx .. metrics.lastIdx:
      let rowY = node.rect.y + float32(idx) * vp.rowHeight - node.list.scrollY
      let rowRect = Rect(x: node.rect.x, y: rowY, w: node.rect.w, h: vp.rowHeight)
      if idx == node.list.selectedIndex:
        cmds.add(DrawCmd(
          kind: cmdRect, rect: rowRect,
          fillColor: scaleAlpha(vp.rowSelectedColor, effOpacity),
          borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 0.0'f32
        ))
      elif idx == node.list.hoveredIndex:
        cmds.add(DrawCmd(
          kind: cmdRect, rect: rowRect,
          fillColor: scaleAlpha(vp.rowHoverColor, effOpacity),
          borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 0.0'f32
        ))
      let (fitted, fittedSize, _) = fitTextToWidth(
        rows[idx], maxTextW, style.fontSize, style.fontWeight,
        opEllipsis, node.minFontSize, measure
      )
      if fitted.len > 0:
        cmds.add(DrawCmd(
          kind: cmdText,
          x: node.rect.x + vp.rowPaddingX,
          y: rowY + (vp.rowHeight - style.lineHeight) * 0.5'f32,
          lineHeight: style.lineHeight,
          text: fitted,
          fontSize: fittedSize,
          fontWeight: style.fontWeight,
          color: effText
        ))

  if metrics.hasScrollbar:
    cmds.add(DrawCmd(
      kind: cmdRect, rect: metrics.thumbRect,
      fillColor: scaleAlpha(vp.scrollbarThumbColor, effOpacity),
      borderColor: TransparentColor, borderWidth: 0.0'f32, radius: 3.0'f32
    ))
  cmds.add(DrawCmd(kind: cmdClipPop))

proc buildFrameDrawCmds*(screen: var ScreenIR; state: UiInputState;
                         listRows: Table[string, seq[string]];
                         measure: TextMeasurer; cmds: var seq[DrawCmd]) =
  ## Rebuilds painter's-order DrawCmds into reusable buffer cmds.
  cmds.setLen(0)
  for i in 0 .. screen.nodes.high:
    if not screen.nodes[i].visible:
      continue
    var hasClip = false
    if screen.nodes[i].parentClipId.len > 0:
      let ancIdx = findNodeIndex(screen.nodes, screen.nodes[i].parentClipId)
      if ancIdx >= 0:
        if not screen.nodes[ancIdx].visible:
          continue
        cmds.add(DrawCmd(kind: cmdClipPush, clipRect: screen.nodes[ancIdx].rect))
        hasClip = true

    let style = resolveStyle(screen.nodes[i], state)
    let effOpacity = if screen.nodes[i].disabled: style.opacity * 0.5'f32 else: style.opacity

    case screen.nodes[i].kind
    of nkPanel, nkButton:
      emitPanelOrButton(screen.nodes[i], style, effOpacity, measure, cmds)
    of nkTextInput:
      emitTextInput(screen.nodes[i], state, style, effOpacity, measure, cmds)
    of nkViewport:
      if screen.nodes[i].id in listRows:
        emitViewport(screen.nodes[i], style, effOpacity, listRows[screen.nodes[i].id], measure, cmds)
      else:
        let emptyRows: seq[string] = @[]
        emitViewport(screen.nodes[i], style, effOpacity, emptyRows, measure, cmds)

    if hasClip:
      cmds.add(DrawCmd(kind: cmdClipPop))
