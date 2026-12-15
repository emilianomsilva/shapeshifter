func translatedRect(r: Rect; dx: float32; dy: float32): Rect {.inline.} =
  result = Rect(x: r.x + dx, y: r.y + dy, w: r.w, h: r.h)
proc addTextCmd(cmds: var seq[DrawCmd]; x: float32; y: float32; lh: float32; text: string;
                fontSize: float32; fontWeight: int32; color: Color; effOpacity: float32;
                italic: bool = false; mono: bool = false) =
  cmds.add(DrawCmd(kind: cmdText, x: x, y: y, lineHeight: lh, text: text, fontSize: fontSize,
                   fontWeight: fontWeight, color: scaleAlpha(color, effOpacity), italic: italic, monospace: mono))
proc addOutlineCmd(cmds: var seq[DrawCmd]; rect: Rect; fill: Color; border: Color; radius: float32) =
  cmds.add(DrawCmd(kind: cmdRect, rect: rect, fillColor: fill, borderColor: border, borderWidth: 1.0'f32, radius: radius))
proc emitDocFragments(lb: DocLayoutBlock; dx: float32; dy: float32; effOpacity: float32; cmds: var seq[DrawCmd]) =
  for f in lb.fragments:
    if f.hasBgColor and hasVisibleTextAscii(f.text):
      emitFlatRect(Rect(x: f.rect.x + dx + 1.0'f32, y: f.rect.y + dy + 1.0'f32,
                        w: max(2.0'f32, f.rect.w - 2.0'f32),
                        h: max(2.0'f32, f.rect.h - 2.0'f32)),
                   scaleAlpha(f.bgColor, effOpacity), 4.0'f32, cmds)
    let fw = if f.bold: max(700'i32, lb.fontWeight) else: lb.fontWeight
    let isCode = f.code or lb.kind == dbCode
    let textX = if isCode: f.rect.x + dx + 3.0'f32 else: f.rect.x + dx
    addTextCmd(cmds, textX, f.rect.y + dy, f.rect.h, f.text, f.fontSize, fw, f.color, effOpacity, f.italic, isCode)
    if f.underline and hasVisibleTextAscii(f.text):
      emitFlatRect(Rect(x: f.rect.x + dx, y: f.rect.y + dy + f.rect.h - 2.0'f32, w: f.rect.w, h: 1.0'f32), scaleAlpha(f.color, effOpacity), 0.0'f32, cmds)
proc emitDocumentDrawCmds*(state: DocViewState; originX: float32; originY: float32;
                           scrollY: float32; viewportH: float32; effOpacity: float32;
                           cmds: var seq[DrawCmd]) =
  ## Emits blocks intersecting [scrollY, scrollY+viewportH) in doc coords (viewportH <= 0 emits all),
  ## clipped to the viewport. Call ensureDocLayout first: emission uses the styles stored with the layout.
  let dx = originX
  let dy = originY - scrollY
  let clipH = if viewportH > 0.0'f32: viewportH else: state.totalHeight
  cmds.add(DrawCmd(kind: cmdClipPush, clipRect: Rect(x: originX, y: originY, w: state.width, h: clipH)))
  for lb in state.layout:
    if viewportH > 0.0'f32 and (lb.rect.y + lb.rect.h <= scrollY or lb.rect.y >= scrollY + viewportH): continue
    case lb.kind
    of dbHeading, dbParagraph, dbCode:
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
    of dbListItem:
      if lb.markerText.len > 0:
        addTextCmd(cmds, lb.markerRect.x + dx, lb.markerRect.y + dy, lb.markerRect.h, lb.markerText, lb.fontSize, lb.fontWeight, lb.textColor, effOpacity)
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
    of dbTaskItem:
      let fill = if lb.taskChecked: scaleAlpha(lb.textColor, effOpacity) else: TransparentColor
      addOutlineCmd(cmds, translatedRect(lb.auxRect, dx, dy), fill, scaleAlpha(lb.textColor, effOpacity), 2.0'f32)
      if lb.taskChecked:
        let lum = int(lb.textColor.r) * 299 + int(lb.textColor.g) * 587 + int(lb.textColor.b) * 114
        let checkCol = if lum < 128000: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8) else: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 255'u8)
        addTextCmd(cmds, lb.auxRect.x + dx + 2.0'f32, lb.auxRect.y + dy, lb.auxRect.h, "\u2713", lb.fontSize, 700'i32, checkCol, effOpacity)
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
    of dbBlockQuote:
      emitFlatRect(translatedRect(lb.auxRect, dx, dy), scaleAlpha(lb.textColor, effOpacity), 0.0'f32, cmds)
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
    of dbHorizontalRule:
      let rc = if state.styles.hasRuleColor: state.styles.ruleColor else: lb.textColor
      emitFlatRect(translatedRect(lb.auxRect, dx, dy), scaleAlpha(rc, effOpacity), 0.0'f32, cmds)
    of dbTable:
      for ci, cr in lb.cellRects:
        let rowIdx = if lb.tableCols > 0'i32: ci div int(lb.tableCols) else: 0
        let isHdr = rowIdx < lb.rowIsHeader.len and lb.rowIsHeader[rowIdx]
        if isHdr and state.styles.hasTableHeaderBg:
          emitFlatRect(translatedRect(cr, dx, dy), scaleAlpha(state.styles.tableHeaderBg, effOpacity), 0.0'f32, cmds)
        if state.styles.hasBorderColor:
          addOutlineCmd(cmds, translatedRect(cr, dx, dy), TransparentColor, scaleAlpha(state.styles.borderColor, effOpacity), 0.0'f32)
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
    of dbImage:
      var drew = false
      if lb.imageId.len > 0:
        cmds.add(DrawCmd(kind: cmdImage, imageRect: translatedRect(lb.imageRect, dx, dy),
                         imageId: lb.imageId,
                         tint: Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)))
        drew = true
      for op in lb.svgPaths:
        if op.points.len >= 4:
          var pts = newSeqOfCap[float32]((op.points.len div 2) * 2)
          for pi in countup(0, op.points.len - 2, 2):
            pts.add(lb.imageRect.x + op.points[pi] * lb.imageRect.w + dx)
            pts.add(lb.imageRect.y + op.points[pi + 1] * lb.imageRect.h + dy)
          cmds.add(DrawCmd(kind: cmdPath, points: move(pts), closed: op.closed,
                           pathFillColor: scaleAlpha(op.fillColor, effOpacity),
                           strokeColor: scaleAlpha(op.strokeColor, effOpacity),
                           strokeWidth: op.strokeWidth))
          drew = true
      if not drew:
        let phFill = if state.styles.code.bgColor.a > 0'u8: state.styles.code.bgColor else: state.styles.body.bgColor
        emitFlatRect(translatedRect(lb.imageRect, dx, dy), scaleAlpha(phFill, effOpacity), 0.0'f32, cmds)
      emitDocFragments(lb, dx, dy, effOpacity, cmds)
  cmds.add(DrawCmd(kind: cmdClipPop))
proc hitTestDocLink*(state: DocViewState; docX: float32; docY: float32): DocLinkHit =
  ## Hit-tests in document coordinates (caller converts screen -> doc via origin/scroll); inclusive
  ## bounds like hitTestRichLink, miss = found false with blockIdx/spanIdx -1.
  result = DocLinkHit(found: false, blockIdx: -1'i32, spanIdx: -1'i32)
  for lb in state.layout:
    for f in lb.fragments:
      if f.href.len > 0 and docX >= f.rect.x and docX <= f.rect.x + f.rect.w and docY >= f.rect.y and docY <= f.rect.y + f.rect.h:
        return DocLinkHit(rect: f.rect, href: f.href, blockIdx: lb.blockIdx, spanIdx: f.spanIdx, found: true)
proc findDocAnchor*(state: DocViewState; anchorId: string): tuple[found: bool, y: float32] =
  ## Doc y offset of `anchorId` from the layout-time anchor map.
  if anchorId.len > 0 and anchorId in state.anchors: result = (true, state.anchors[anchorId])
  else: result = (false, 0.0'f32)
# Scroll helpers (pure; the caller owns scroll sync policy).
func maxDocScrollY*(state: DocViewState; viewportH: float32): float32 = max(0.0'f32, state.totalHeight - viewportH)
func clampDocScrollY*(state: DocViewState; scrollY: float32; viewportH: float32): float32 = clamp(scrollY, 0.0'f32, maxDocScrollY(state, viewportH))
proc scrollToDocAnchor*(state: DocViewState; anchorId: string; currentScrollY: float32; viewportH: float32): float32 =
  ## Clamped offset putting `anchorId` at the viewport top; unknown anchors keep the clamped current offset.
  let hit = findDocAnchor(state, anchorId)
  result = clampDocScrollY(state, if hit.found: hit.y else: currentScrollY, viewportH)
func docScrollRatio*(totalH: float32; viewportH: float32; scrollY: float32): float32 =
  ## Scroll progress in [0, 1]; 0 when the document fits. Raw heights so two documents can sync.
  let maxY = max(0.0'f32, totalH - viewportH)
  result = if maxY <= 0.0'f32: 0.0'f32 else: clamp(scrollY / maxY, 0.0'f32, 1.0'f32)
func syncDocScroll*(srcScrollY: float32; srcViewportH: float32; srcTotalH: float32; dstViewportH: float32; dstTotalH: float32): float32 =
  ## Maps a source offset onto a destination document by ratio, clamped; caller decides when to apply it.
  let ratio = docScrollRatio(srcTotalH, srcViewportH, srcScrollY)
  let maxDst = max(0.0'f32, dstTotalH - dstViewportH)
  result = clamp(ratio * maxDst, 0.0'f32, maxDst)
