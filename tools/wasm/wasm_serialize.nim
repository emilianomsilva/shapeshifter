## WASM ABI serialization helpers (ADR-010 Phase C): byte/float buffer
## copies, KeyAction code mapping, and DrawCmd/UiEvent/A11y float layouts.
## Layer: tools/wasm engine support; imports contracts ONLY (+ std).
##
## Numeric wire strides (mirrored in tools/wasm/host/host.js `ABI`):
##   SsCmdFloats  = 36  (cmd -> float[36], see shapeshifter_wasm.nim layout)
##   SsEventFloats = 9  (event -> float[9], see serializeEvent)
##   SsA11yFloats = 10  (a11y node -> float[10], see shapeshifter_wasm.nim)

import contracts/[draw_cmd, events, geometry, nodes, os_types]

const
  SsCmdFloats* = 36'i32
  SsEventFloats* = 9'i32
  SsA11yFloats* = 10'i32

proc copyBytes*(p: ptr uint8; len: int32): string =
  result = newString(max(0, len.int))
  if len > 0 and p != nil:
    let arr = cast[ptr UncheckedArray[uint8]](p)
    for i in 0 ..< len.int:
      result[i] = char(arr[i])

proc writeBytes*(p: ptr uint8; cap: int32; s: string): int32 =
  result = int32(s.len)
  if p != nil and cap > 0:
    let arr = cast[ptr UncheckedArray[uint8]](p)
    let n = min(cap.int, s.len)
    for i in 0 ..< n:
      arr[i] = uint8(s[i])

proc norm*(v: uint8): float32 {.inline.} =
  float32(v) / 255.0'f32

proc setColor(vals: var array[SsCmdFloats.int, float32]; off: int; c: Color) =
  vals[off] = norm(c.r)
  vals[off + 1] = norm(c.g)
  vals[off + 2] = norm(c.b)
  vals[off + 3] = norm(c.a)

proc setRect(vals: var array[SsCmdFloats.int, float32]; r: Rect) =
  vals[1] = r.x
  vals[2] = r.y
  vals[3] = r.w
  vals[4] = r.h

proc serializeCmd*(cmd: DrawCmd; vals: var array[SsCmdFloats.int, float32]) =
  vals[0] = float32(int32(cmd.kind))
  vals[10] = float32(cmd.blend)
  case cmd.kind
  of cmdRect:
    setRect(vals, cmd.rect)
    setColor(vals, 5, cmd.fillColor)
    vals[9] = cmd.radius
    vals[12] = cmd.borderWidth
    ## ABI v2 (stride 36): border RGBA at 28..31 (host painted borders with
    ## the fill color before this slot existed).
    setColor(vals, 28, cmd.borderColor)
  of cmdText:
    vals[1] = cmd.x
    vals[2] = cmd.y
    vals[4] = cmd.lineHeight
    setColor(vals, 5, cmd.color)
    vals[11] = cmd.fontSize
    vals[13] = cmd.lineHeight
    vals[14] = float32(cmd.fontWeight)
    vals[26] = if cmd.italic: 1.0'f32 else: 0.0'f32
    vals[27] = if cmd.monospace: 1.0'f32 else: 0.0'f32
  of cmdClipPush:
    setRect(vals, cmd.clipRect)
    vals[34] = if cmd.hasClipRadii: cmd.clipRadii.topLeft else: 0.0'f32
  of cmdClipPop:
    discard
  of cmdShadow:
    setRect(vals, cmd.shadowRect)
    setColor(vals, 5, cmd.shadowColor)
    vals[9] = cmd.shadowRadii.topLeft
    vals[16] = cmd.offsetX
    vals[17] = cmd.offsetY
    vals[18] = cmd.blurRadius
    vals[19] = cmd.spreadRadius
    vals[21] = if cmd.inset: 1.0'f32 else: 0.0'f32
  of cmdGradient:
    setRect(vals, cmd.gradRect)
    vals[32] = cmd.gradRadii.topLeft
  of cmdImage:
    setRect(vals, cmd.imageRect)
    setColor(vals, 5, cmd.tint)
    vals[32] = cmd.imageRadii.topLeft
  of cmdLayerPush:
    ## ADR-015: vals[1..4]=layerRect, vals[9]=opacity, vals[18]=backdrop blur.
    setRect(vals, cmd.layerRect)
    vals[9] = cmd.layerOpacity
    vals[18] = cmd.backdropBlurRadius
    vals[21] = if cmd.hasLayerRadii: 1.0'f32 else: 0.0'f32
  of cmdLayerPop:
    discard
  of cmdPath:
    setColor(vals, 5, cmd.pathFillColor)
    setColor(vals, 22, cmd.strokeColor)
    vals[15] = cmd.strokeWidth
    vals[20] = if cmd.closed: 1.0'f32 else: 0.0'f32
    if cmd.points.len >= 2:
      var minX = cmd.points[0]
      var minY = cmd.points[1]
      var maxX = minX
      var maxY = minY
      var j = 0
      while j + 1 < cmd.points.len:
        minX = min(minX, cmd.points[j])
        maxX = max(maxX, cmd.points[j])
        minY = min(minY, cmd.points[j + 1])
        maxY = max(maxY, cmd.points[j + 1])
        j += 2
      vals[1] = minX
      vals[2] = minY
      vals[3] = maxX - minX
      vals[4] = maxY - minY

proc keyActionFromCode*(code: int32): KeyAction =
  ## Maps the wire integer to the contract KeyAction ordinal. Unknown codes
  ## map to kaNone (ss_key rejects them with SsErrBadArg before queueing).
  for ka in KeyAction.low .. KeyAction.high:
    if int32(ord(ka)) == code:
      return ka
  result = kaNone

proc serializeEvent*(ev: UiEvent; vals: var array[SsEventFloats.int, float32]) =
  ## Layout: 0 kind, 1 rowIndex, 2 px, 3 py, 4 deltaX, 5 deltaY,
  ## 6 scaleFactor, 7 pointerId, 8 pointerKind.
  vals[0] = float32(int32(ev.kind))
  vals[1] = float32(ev.rowIndex)
  vals[2] = ev.px
  vals[3] = ev.py
  vals[4] = ev.deltaX
  vals[5] = ev.deltaY
  vals[6] = ev.scaleFactor
  vals[7] = float32(ev.pointerId)
  vals[8] = float32(ev.pointerKind)

proc serializeA11y*(role: A11yRole; focusable, focused, disabled, expanded,
                    hidden: bool; x, y, w, h: float32;
                    vals: var array[SsA11yFloats.int, float32]) =
  ## Layout: 0 role, 1 focusable01, 2 focused01, 3 disabled01, 4 expanded01,
  ## 5 hidden01, 6 x, 7 y, 8 w, 9 h.
  vals[0] = float32(int32(ord(role)))
  vals[1] = if focusable: 1.0'f32 else: 0.0'f32
  vals[2] = if focused: 1.0'f32 else: 0.0'f32
  vals[3] = if disabled: 1.0'f32 else: 0.0'f32
  vals[4] = if expanded: 1.0'f32 else: 0.0'f32
  vals[5] = if hidden: 1.0'f32 else: 0.0'f32
  vals[6] = x
  vals[7] = y
  vals[8] = w
  vals[9] = h

proc cmdTextPayload*(cmd: DrawCmd): string =
  case cmd.kind
  of cmdText: cmd.text
  of cmdImage: cmd.imageId
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdPath, cmdLayerPush, cmdLayerPop: ""

proc assetField*(images: seq[ImageAsset]; idx, which: int32): string =
  if idx < 0'i32 or idx >= int32(images.len):
    return ""
  let asset = images[idx.int]
  if which == 0'i32: asset.id
  elif which == 1'i32: asset.mimeType
  else: asset.dataBase64

proc assetText*(images: seq[ImageAsset]; idx, which: int32;
                buf: ptr uint8; cap: int32): int32 =
  if idx < 0'i32 or idx >= int32(images.len):
    return -3'i32
  writeBytes(buf, cap, assetField(images, idx, which))

proc a11yText*(nodes: seq[A11yNode]; idx, which: int32;
               buf: ptr uint8; cap: int32): int32 =
  if idx < 0'i32 or idx >= int32(nodes.len):
    return -3'i32
  let node = nodes[idx.int]
  let field =
    if which == 0'i32: node.id
    elif which == 1'i32: node.parentId
    elif which == 2'i32: node.name
    elif which == 3'i32: node.value
    else: node.hint
  writeBytes(buf, cap, field)

proc writeFloats(vals: openArray[float32]; buf: ptr float32; cap: int32): int32 =
  if buf != nil and cap > 0:
    let arr = cast[ptr UncheckedArray[float32]](buf)
    let n = min(cap.int, vals.len)
    for i in 0 ..< n:
      arr[i] = vals[i]
  result = int32(vals.len)

proc serializeCmdToBuffer*(cmd: DrawCmd; buf: ptr float32; cap: int32): int32 =
  var vals: array[SsCmdFloats.int, float32]
  serializeCmd(cmd, vals)
  writeFloats(vals, buf, cap)

proc serializeEventToBuffer*(ev: UiEvent; buf: ptr float32; cap: int32): int32 =
  var vals: array[SsEventFloats.int, float32]
  serializeEvent(ev, vals)
  writeFloats(vals, buf, cap)

proc serializeA11yNodeToBuffer*(node: A11yNode; buf: ptr float32; cap: int32): int32 =
  var vals: array[SsA11yFloats.int, float32]
  serializeA11y(node.role, node.focusable, node.focused, node.disabled,
                node.expanded, node.hidden, node.rect.x, node.rect.y,
                node.rect.w, node.rect.h, vals)
  writeFloats(vals, buf, cap)

proc serializePathToBuffer*(cmd: DrawCmd; buf: ptr float32; cap: int32): int32 =
  ## Returns the path point float count, or -1 when the command is not a path.
  case cmd.kind
  of cmdPath:
    let pts = cmd.points
    if buf != nil and cap > 0:
      let arr = cast[ptr UncheckedArray[float32]](buf)
      let n = min(cap.int, pts.len)
      for i in 0 ..< n:
        arr[i] = pts[i]
    result = int32(pts.len)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
    result = -1

proc serializeGradientToBuffer*(cmd: DrawCmd; buf: ptr float32; cap: int32): int32 =
  ## Returns the gradient float count, or -1 when the command is not a gradient.
  case cmd.kind
  of cmdGradient:
    let grad = cmd.gradient
    var vals: seq[float32] = @[float32(int32(grad.kind)), grad.angleDeg, grad.cx, grad.cy,
                              float32(grad.stops.len)]
    for stop in grad.stops:
      vals.add(stop.offset)
      vals.add(norm(stop.color.r))
      vals.add(norm(stop.color.g))
      vals.add(norm(stop.color.b))
      vals.add(norm(stop.color.a))
    result = writeFloats(vals, buf, cap)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    result = -1
