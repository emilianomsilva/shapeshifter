## Pure document-flow view model: sequential block layout with a prefix-height cache, anchor map, link
## hit-testing, and virtualized DrawCmd emission. Layer 2 (core): contracts + sibling core (rich_text) +
## pure stdlib only; no backend/OS/FFI imports, so wasm-safe (ADR-006/010). Images pass through as string
## ids / normalized vector paths only — a backend owns texture registration and resolves `imageId` at draw
## time. Caller owns `seq[DocBlock]` plus a bumped `blocksVersion` and a `styleKey` naming its `DocStyles`;
## layout computes once per (version, width, styleKey, dir), mirroring the TextArea wrap cache in
## core/text_wrap. Layout rects are document coordinates (scroll not applied); emission translates by
## (originX, originY - scrollY). Limits: inline layout delegates to layoutRichSpans; tables have no colspan
## and size columns by caller weights only; nowrap code lines overflow; list markers reserve a fixed width.
import std/tables
import contracts/[draw_cmd, geometry, i18n_types, nodes, style, typography_types]
import ./[draw_primitives, rich_text]
const
  DefaultHeadingScales* = [1.9'f32, 1.55'f32, 1.35'f32, 1.2'f32, 1.1'f32, 1.05'f32]
  DocMarkerWidth* = 24.0'f32
  DocRuleMargin* = 8.0'f32
  DefaultListIndent* = 24.0'f32
  DefaultBlockGap* = 12.0'f32
  DefaultCheckboxSize* = 16.0'f32
type
  DocBlockKind* = enum
    dbHeading, dbParagraph, dbListItem, dbTaskItem, dbCode, dbTable, dbImage, dbBlockQuote, dbHorizontalRule
  DocTableRow* = object
    cells*: seq[seq[RichSpan]]
    isHeader*: bool
  DocBlock* = object
    ## Only fields relevant to `kind` are consulted. `anchorId` "" = unanchored.
    kind*: DocBlockKind
    spans*: seq[RichSpan]       ## inline content (caption for dbImage)
    anchorId*: string
    headingLevel*: int32        ## 1..6 clamped (<= 0 = level 1)
    listDepth*: int32           ## indent depth, clamped >= 0
    ordered*: bool              ## list: numbered when true, bullet otherwise
    listIndex*: int32           ## ordered ordinal; <= 0 = auto (contiguous run)
    taskChecked*: bool
    taskId*: string             ## stable id for caller event routing
    imageId*: string            ## backend texture id (passthrough only)
    svgPaths*: seq[VectorPathOp] ## normalized [0..1] paths (passthrough)
    imageAspect*: float32       ## width/height; <= 0 = height from width*0.75
    imageHeight*: float32       ## explicit height; <= 0 = from aspect
    imageWidth*: float32        ## explicit width; <= 0 = full doc width
    rows*: seq[DocTableRow]     ## ragged rows are padded with empty cells
    columnWeights*: seq[float32] ## proportional; missing/non-positive = 1 each
  DocStyles* = object
    ## Zero policy: fontSize <= 0 falls back body -> 14, lineHeight <= 0 = fontSize*1.25, fontWeight <= 0
    ## falls back -> 400 (headings 700 when neither sets one). Float policy <= 0 = default (zero gap: use
    ## a tiny positive value).
    body*: VisualStyle
    heading*: VisualStyle
    headingScales*: seq[float32] ## empty = DefaultHeadingScales
    code*: VisualStyle
    quote*: VisualStyle
    blockGap*: float32
    listIndent*: float32
    checkboxSize*: float32
    codeWrap*: bool            ## false: code pre-wrapped per '\n', no wrap
    tableCellPadding*: float32
    borderColor*: Color
    hasBorderColor*: bool      ## gates table cell outlines
    tableHeaderBg*: Color
    hasTableHeaderBg*: bool    ## gates header-row shading
    ruleColor*: Color
    hasRuleColor*: bool        ## otherwise body text color is used
    ruleHeight*: float32       ## thickness; block adds DocRuleMargin*2
    imageMaxHeight*: float32   ## <= 0 unbounded; height clamped, width kept
    quoteBarWidth*: float32
  DocLayoutBlock* = object
    ## Laid-out block in document coordinates (scroll not applied).
    blockIdx*: int32
    kind*: DocBlockKind
    rect*: Rect
    fragments*: seq[RichFragment]
    anchorId*: string
    imageRect*: Rect           ## dbImage only
    imageId*: string           ## dbImage passthrough
    svgPaths*: seq[VectorPathOp] ## dbImage passthrough
    auxRect*: Rect             ## rule line / quote bar / task checkbox rect
    markerText*: string        ## dbListItem marker (bullet/number); "" = none
    markerRect*: Rect          ## dbListItem marker box
    taskId*: string            ## dbTaskItem passthrough
    taskChecked*: bool         ## dbTaskItem passthrough
    cellRects*: seq[Rect]      ## dbTable only, row-major, `tableCols` per row
    tableCols*: int32
    rowIsHeader*: seq[bool]    ## dbTable per-row header flags
    fontSize*: float32         ## effective style of this block (for emission)
    fontWeight*: int32
    textColor*: Color
  DocLinkHit* = object
    rect*: Rect                ## fragment rect in document coordinates
    href*: string
    blockIdx*: int32
    spanIdx*: int32
    found*: bool
  DocViewState* = object
    ## Cache + layout owned by the caller; mutated only by ensureDocLayout.
    valid*: bool
    blocksVersion*: int32      ## cached key: caller document version
    styleKey*: int32           ## cached key: caller identity of `styles`
    width*: float32            ## cached key: layout width
    dir*: LayoutDirection      ## cached key: layout direction
    layoutCount*: int32        ## diagnostic: number of recomputes performed
    layout*: seq[DocLayoutBlock]
    prefixHeights*: seq[float32] ## [top of block i]..., final = totalHeight
    totalHeight*: float32
    anchors*: Table[string, float32] ## anchorId -> doc y of block top (first wins)
    styles*: DocStyles         ## styles used for the cached layout (emission)
  DocViewHost* = ref object
    ## Binding for one document node: app-supplied blocks/styles + layout cache,
    ## retained scroll, and link-hover hit state (widget retained state / draw side table).
    ## A ref handle so retained state, host snapshots and draw builder share one
    ## layout instead of deep-copying view/block/style seqs every frame.
    view*: DocViewState
    blocks*: seq[DocBlock]
    styles*: DocStyles
    blocksVersion*: int32
    styleKey*: int32
    scrollY*: float32
    hover*: DocLinkHit
func effStyleOf(base: VisualStyle; fallback: VisualStyle): VisualStyle =
  result = base
  if result.fontSize <= 0.0'f32: result.fontSize = if fallback.fontSize > 0.0'f32: fallback.fontSize else: 14.0'f32
  if result.lineHeight <= 0.0'f32: result.lineHeight = result.fontSize * 1.25'f32
  if result.fontWeight <= 0'i32: result.fontWeight = if fallback.fontWeight > 0'i32: fallback.fontWeight else: 400'i32
func headingScaleOf(styles: DocStyles; level: int32): float32 =
  let idx = clamp(level, 1'i32, 6'i32)
  if styles.headingScales.len >= int(idx) and styles.headingScales[int(idx) - 1] > 0.0'f32:
    return styles.headingScales[int(idx) - 1]
  result = DefaultHeadingScales[int(idx) - 1]
func headingStyleOf(styles: DocStyles; level: int32): VisualStyle =
  result = effStyleOf(styles.heading, styles.body)
  let sc = headingScaleOf(styles, level)
  result.fontSize *= sc; result.lineHeight *= sc
  if styles.heading.fontWeight <= 0'i32 and styles.body.fontWeight <= 0'i32: result.fontWeight = 700'i32
func gapOf(styles: DocStyles): float32 = (if styles.blockGap > 0.0'f32: styles.blockGap else: DefaultBlockGap)
func listStepOf(styles: DocStyles): float32 = (if styles.listIndent > 0.0'f32: styles.listIndent else: DefaultListIndent)
proc heightOfInline(frags: openArray[RichFragment]; spans: openArray[RichSpan]; style: VisualStyle): float32 =
  ## Padding + lines*lineHeight; lines from distinct fragment y values, else from '\n' count.
  var lineCount = 0'i32
  if frags.len == 0:
    lineCount = 1'i32
    for sp in spans:
      for ch in sp.text:
        if ch == '\n': inc lineCount
  else:
    var lastY = frags[0].rect.y - 1.0'f32
    for f in frags:
      if f.rect.y != lastY: inc lineCount; lastY = f.rect.y
  result = style.padding.top + float32(lineCount) * style.lineHeight + style.padding.bottom
proc layoutCodeNoWrap(spans: openArray[RichSpan]; box: Rect; style: VisualStyle; measure: TextMeasurer): tuple[frags: seq[RichFragment], h: float32] =
  ## Pre-wrapped code: one fragment per span segment per '\n'-split line; lines may overflow the box and
  ## are never reordered (dir ignored inside code lines). Trailing '\n' yields a final empty line.
  var lines: seq[seq[RichFragment]] = @[]
  var cur: seq[RichFragment] = @[]
  let x0 = box.x + style.padding.left
  var curX = x0
  for spanIdx, sp in spans:
    let fw = if sp.bold: max(700'i32, style.fontWeight) else: style.fontWeight
    var segStart = 0
    var i = 0
    while i <= sp.text.len:
      if i == sp.text.len or sp.text[i] == '\n':
        let seg = if segStart < i: sp.text[segStart ..< i] else: ""
        if seg.len > 0:
          let w = measure(seg, style.fontSize, fw, true)
          let col = if sp.hasColor: sp.color else: style.textColor
          cur.add(RichFragment(rect: Rect(x: curX, y: 0.0'f32, w: w, h: style.lineHeight),
            spanIdx: int32(spanIdx), text: seg, bold: sp.bold, italic: sp.italic,
            code: true, underline: sp.underline, href: sp.href, color: col,
            bgColor: sp.bgColor, hasBgColor: sp.hasBgColor, fontSize: style.fontSize))
          curX += w
        if i < sp.text.len: lines.add(cur); cur = @[]; curX = x0
        segStart = i + 1
      inc i
  lines.add(cur)
  var frags: seq[RichFragment] = @[]
  for li, line in lines:
    let ly = box.y + style.padding.top + float32(li) * style.lineHeight
    for f in line:
      var nf = f; nf.rect.y = ly; frags.add(nf)
  result = (frags, style.padding.top + float32(lines.len) * style.lineHeight + style.padding.bottom)
proc layoutTableBlock(blk: DocBlock; topY: float32; width: float32; styles: DocStyles;
                      cellStyle: VisualStyle; dir: LayoutDirection; measure: TextMeasurer):
                      tuple[frags: seq[RichFragment], cells: seq[Rect], h: float32,
                            cols: int32, isHeader: seq[bool]] =
  ## Minimal table: proportional-weight columns, inline-wrapped cells. No content auto-sizing, colspan,
  ## rowspan, or sticky headers.
  var cols = 0'i32
  for row in blk.rows:
    cols = max(cols, int32(row.cells.len)); result.isHeader.add(row.isHeader)
  if cols == 0: return (@[], @[], 0.0'f32, 0'i32, result.isHeader)
  let pad = if styles.tableCellPadding > 0.0'f32: styles.tableCellPadding else: 6.0'f32
  var cs = cellStyle
  cs.padding = EdgeInsets(top: pad, right: pad, bottom: pad, left: pad)
  var weights: seq[float32] = @[]
  var totalW = 0.0'f32
  for c in 0 ..< int(cols):
    let w = if c < blk.columnWeights.len and blk.columnWeights[c] > 0.0'f32: blk.columnWeights[c] else: 1.0'f32
    weights.add(w); totalW += w
  var frags: seq[RichFragment] = @[]
  var cells: seq[Rect] = @[]
  var cellFrags: seq[RichFragment] = @[]
  var y = topY
  for row in blk.rows:
    var rowH = cs.padding.top + cs.lineHeight + cs.padding.bottom
    var rowRects: seq[Rect] = @[]
    var colX = 0.0'f32
    for c in 0 ..< int(cols):
      let colW = width * (weights[c] / totalW)
      let cellBox = Rect(x: colX, y: y, w: colW, h: 0.0'f32)
      rowRects.add(cellBox)
      if c < row.cells.len:
        layoutRichSpansInto(row.cells[c], cellBox, cs, dir, measure, cellFrags)
        for f in cellFrags: frags.add(f)
        rowH = max(rowH, heightOfInline(cellFrags, row.cells[c], cs))
      colX += colW
    for r in rowRects: cells.add(Rect(x: r.x, y: r.y, w: r.w, h: rowH))
    y += rowH
  result = (frags, cells, y - topY, cols, result.isHeader)
proc ensureDocLayout*(state: var DocViewState; blocks: openArray[DocBlock]; width: float32;
                      styles: DocStyles; dir: LayoutDirection; blocksVersion: int32;
                      styleKey: int32; measure: TextMeasurer): bool =
  ## (Re)lays out at `width` when (blocksVersion, width, styleKey, dir) no longer matches the cached key,
  ## else a no-op returning false. Callers bump `blocksVersion` on edits and `styleKey` on style changes
  ## (block contents are not hashed). Returns true iff a recompute happened.
  if state.valid and state.blocksVersion == blocksVersion and state.styleKey == styleKey and state.width == width and state.dir == dir:
    return false
  let bSt = effStyleOf(styles.body, VisualStyle())
  let cSt = effStyleOf(styles.code, styles.body)
  let qSt = effStyleOf(styles.quote, styles.body)
  let gap = gapOf(styles)
  var layout: seq[DocLayoutBlock] = @[]
  var prefix: seq[float32] = @[]
  var anchors = initTable[string, float32]()
  var y = 0.0'f32
  var autoNum = 0'i32
  var autoDepth = -1'i32
  for idx, blk in blocks:
    if idx > 0: y += gap
    let topY = y
    prefix.add(topY)
    if blk.anchorId.len > 0 and blk.anchorId notin anchors: anchors[blk.anchorId] = topY
    var lb = DocLayoutBlock(blockIdx: int32(idx), kind: blk.kind, anchorId: blk.anchorId)
    var st = bSt
    var blockH = 0.0'f32
    var handled = false
    var box = Rect(x: 0.0'f32, y: topY, w: width, h: 0.0'f32)
    var textInset = 0.0'f32
    var markOff = 0.0'f32
    var markSize = 0.0'f32
    var markY = topY
    case blk.kind
    of dbHeading: st = headingStyleOf(styles, blk.headingLevel)
    of dbParagraph: discard
    of dbListItem:
      let depth = max(0'i32, blk.listDepth)
      let indent = float32(depth) * listStepOf(styles)
      if blk.ordered:
        if depth != autoDepth: autoNum = 0'i32; autoDepth = depth
        if blk.listIndex > 0'i32: autoNum = blk.listIndex; lb.markerText = $blk.listIndex & "."
        else: inc autoNum; lb.markerText = $autoNum & "."
      else:
        lb.markerText = "\u2022"; autoNum = 0'i32; autoDepth = -1'i32
      textInset = indent + DocMarkerWidth; markOff = indent; markSize = DocMarkerWidth
    of dbTaskItem:
      let indent = float32(max(0'i32, blk.listDepth)) * listStepOf(styles)
      let cbSize = if styles.checkboxSize > 0.0'f32: styles.checkboxSize else: DefaultCheckboxSize
      textInset = indent + cbSize + 8.0'f32; markOff = indent; markSize = cbSize
      markY = topY + max(0.0'f32, (st.lineHeight - cbSize) * 0.5'f32)
      lb.taskId = blk.taskId; lb.taskChecked = blk.taskChecked
    of dbCode:
      st = cSt
      if not styles.codeWrap:
        var laid = layoutCodeNoWrap(blk.spans, box, st, measure)
        blockH = laid.h; lb.fragments = move(laid.frags); handled = true
    of dbTable:
      var laid = layoutTableBlock(blk, topY, width, styles, bSt, dir, measure)
      lb.fragments = move(laid.frags); lb.cellRects = move(laid.cells); lb.tableCols = laid.cols
      lb.rowIsHeader = move(laid.isHeader); blockH = laid.h; handled = true
    of dbImage:
      var dispW = width
      if blk.imageWidth > 0.0'f32: dispW = min(blk.imageWidth, width)
      var dispH = blk.imageHeight
      if dispH <= 0.0'f32 and blk.imageAspect > 0.0'f32: dispH = dispW / blk.imageAspect
      if dispH <= 0.0'f32: dispH = dispW * 0.75'f32
      if styles.imageMaxHeight > 0.0'f32 and dispH > styles.imageMaxHeight: dispH = styles.imageMaxHeight
      lb.imageRect = Rect(x: max(0.0'f32, (width - dispW) * 0.5'f32), y: topY, w: dispW, h: dispH)
      lb.imageId = blk.imageId; lb.svgPaths = blk.svgPaths; blockH = dispH
      if blk.spans.len > 0:
        let capBox = Rect(x: 0.0'f32, y: topY + dispH + 4.0'f32, w: width, h: 0.0'f32)
        var capFrags = layoutRichSpans(blk.spans, capBox, st, dir, measure)
        blockH += 4.0'f32 + heightOfInline(capFrags, blk.spans, st)
        lb.fragments = move(capFrags)
      handled = true
    of dbBlockQuote:
      st = qSt
      let barW = if styles.quoteBarWidth > 0.0'f32: styles.quoteBarWidth else: 4.0'f32
      textInset = barW + 8.0'f32; markSize = barW
    of dbHorizontalRule:
      let th = if styles.ruleHeight > 0.0'f32: styles.ruleHeight else: 2.0'f32
      blockH = th + DocRuleMargin * 2.0'f32
      lb.auxRect = Rect(x: 0.0'f32, y: topY + DocRuleMargin, w: width, h: th)
      handled = true
    if blk.kind == dbListItem or blk.kind == dbTaskItem or blk.kind == dbBlockQuote:
      let availW = max(16.0'f32, width - textInset)
      let markX = if dir == ldLtr: markOff else: width - markOff - markSize
      box = if dir == ldLtr: Rect(x: textInset, y: topY, w: availW, h: 0.0'f32) else: Rect(x: 0.0'f32, y: topY, w: availW, h: 0.0'f32)
      if blk.kind == dbListItem: lb.markerRect = Rect(x: markX, y: topY, w: markSize, h: st.lineHeight)
      elif blk.kind == dbTaskItem: lb.auxRect = Rect(x: markX, y: markY, w: markSize, h: markSize)
      else: lb.auxRect = Rect(x: markX, y: topY, w: markSize, h: 0.0'f32)
    if not handled:
      var frags = layoutRichSpans(blk.spans, box, st, dir, measure)
      blockH = heightOfInline(frags, blk.spans, st)
      lb.fragments = move(frags)
      if blk.kind == dbBlockQuote: lb.auxRect.h = blockH
    lb.fontSize = st.fontSize; lb.fontWeight = st.fontWeight; lb.textColor = st.textColor
    lb.rect = Rect(x: 0.0'f32, y: topY, w: width, h: blockH)
    layout.add(lb)
    y = topY + blockH
    if blk.kind != dbListItem: autoNum = 0'i32; autoDepth = -1'i32
  prefix.add(y)
  state.layout = move(layout); state.prefixHeights = move(prefix); state.totalHeight = y
  state.anchors = move(anchors); state.styles = styles; state.width = width; state.dir = dir
  state.blocksVersion = blocksVersion; state.styleKey = styleKey
  state.valid = true; inc state.layoutCount
  result = true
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
