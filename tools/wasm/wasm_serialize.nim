## WASM ABI serialization helpers (ADR-010 Phase C): byte/float buffer
## copies, KeyAction code mapping, and DrawCmd -> float[36] layout.
## Layer: tools/wasm engine support; imports contracts ONLY (+ std).

import contracts/[draw_cmd, events, geometry]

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

proc setColor(vals: var array[36, float32]; off: int; c: Color) =
  vals[off] = norm(c.r)
  vals[off + 1] = norm(c.g)
  vals[off + 2] = norm(c.b)
  vals[off + 3] = norm(c.a)

proc setRect(vals: var array[36, float32]; r: Rect) =
  vals[1] = r.x
  vals[2] = r.y
  vals[3] = r.w
  vals[4] = r.h

proc serializeCmd*(cmd: DrawCmd; vals: var array[36, float32]) =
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
  if code == 1'i32: kaBackspace
  elif code == 2'i32: kaDelete
  elif code == 3'i32: kaLeft
  elif code == 4'i32: kaRight
  elif code == 5'i32: kaUp
  elif code == 6'i32: kaDown
  elif code == 7'i32: kaHome
  elif code == 8'i32: kaEnd
  elif code == 9'i32: kaEnter
  elif code == 10'i32: kaTab
  elif code == 11'i32: kaEscape
  elif code == 12'i32: kaCopy
  elif code == 13'i32: kaCut
  elif code == 14'i32: kaPaste
  elif code == 15'i32: kaSelectAll
  elif code == 16'i32: kaUndo
  elif code == 17'i32: kaRedo
  else: kaNone

proc cmdTextPayload*(cmd: DrawCmd): string =
  case cmd.kind
  of cmdText: cmd.text
  of cmdImage: cmd.imageId
  of cmdRect, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdPath, cmdLayerPush, cmdLayerPop: ""
