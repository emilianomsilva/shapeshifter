## Embeddable WASM32/WASI engine (ADR-010 Phase C): flat C ABI over ptr+len
## around the pure contracts+core engine. Single-instance state; no Nim
## callbacks cross the boundary. Built-in deterministic measurer
## (runeLen * fontSize * 0.5, same formula as tests/mocks) and empty
## clipboard ops in v1 (host clipboard/measurer hooks are a later refinement).
##
## ABI v2 (all lengths in bytes; all numeric buffers little-endian f32):
##   ss_abi_version() -> 2
##   ss_load_ir(ptr, len) -> 0 ok | -1 null/empty | -2 parse error
##   ss_reset() -> 0
##   ss_resize(w, h) -> 0
##   ss_pointer(x, y, down01) -> 0        (press/release edges derived)
##   ss_wheel(dy) -> 0                    (accumulated until ss_frame)
##   ss_text(ptr, len) -> 0               (queued UTF-8 text input)
##   ss_key(action, shift01, ctrl01) -> 0 (action = ord(KeyAction), queued)
##   ss_set_rows(idPtr, idLen, dataPtr, dataLen) -> row count | -1 (no screen)
##       data is newline-separated UTF-8 virtual-list rows for node id.
##   ss_frame(dtMs) -> DrawCmd count | -1 (no screen) | -2 engine error
##       One deterministic step: updateInteraction, focus/text/textarea/form
##       key processing (hybrid_frame order), virtual lists, DrawCmd emit.
##   ss_drawcmd_count() -> count
##   ss_drawcmd_at(i, buf, capFloats) -> floats needed (36, see layout below)
##   ss_drawcmd_text(i, buf, capBytes) -> bytes needed (cmdText text / cmdImage id)
##   ss_drawcmd_path(i, buf, capFloats) -> floats needed (x,y pairs; cmdPath only)
##   ss_drawcmd_grad(i, buf, capFloats) -> floats needed ([kind, angle, cx, cy,
##       stopCount, then offset,r,g,b,a per stop]; cmdGradient only)
##   ss_asset_count() / ss_asset_id(i,buf,cap) / ss_asset_mime(i,buf,cap) /
##   ss_asset_b64(i,buf,cap) -> bytes needed (ScreenIR.images, base64 payload)
##   ss_event_count() / ss_event_at(i,buf,cap) -> [kind, rowIndex] floats /
##   ss_event_target(i,buf,cap) / ss_event_payload(i,buf,cap) -> bytes needed
## String accessors: return total bytes needed; write min(cap, len) bytes
## (no NUL terminator). Call with cap=0/null buf to size, then allocate.
## Negative return = invalid index / wrong command kind.
##
## Dropped/approximated fields in ABI v2 (uniform Canvas2D parity):
##   per-corner radii (uses topLeft), per-edge borders, text letterSpacing,
##   image srcRect & non-alpha tint, path strokeCap/strokeJoin/dash/fillRule,
##   and layer backdropBlurRadius (group opacity only).
##
## DrawCmd float layout (stride SsCmdFloats = 36; slots 28+ added by ABI v2
## for border color / gradient+image radius / clip radius — see wasm_serialize):
##   0 kind (ord DrawCmdKind)   1 x        2 y        3 w        4 h
##   5..8 primary color RGBA normalized 0..1 (rect fill / text color /
##        shadow color / gradient none / image tint / path fill)
##   9 radius (rect/shadow) or layerOpacity (layerPush)
##  10 blend                    11 fontSize (cmdText)
##  12 borderWidth             13 lineHeight        14 fontWeight
##  15 strokeWidth (cmdPath)   16 offsetX (cmdShadow)  17 offsetY (cmdShadow)
##  18 blurRadius (cmdShadow)  19 spreadRadius (cmdShadow)
##  20 closed01 (cmdPath)      21 inset01 (cmdShadow)
##  22..25 stroke color RGBA normalized (cmdPath)
##  26 italic01 (cmdText)  27 monospace01 (cmdText)
##  28..31 border color RGBA (cmdRect)  32 uniform radius (cmdGradient/cmdImage)
##  33 spare  34 clip radius (cmdClipPush)  35 spare
## Per kind: cmdRect rect+fill, cmdText x/y (w=0, h=lineHeight), cmdClipPush
## clipRect, cmdShadow shadowRect, cmdGradient gradRect, cmdImage imageRect,
## cmdPath rect = points bounding box (0 if empty).

import std/[math, strutils, tables, unicode]
import contracts/[draw_cmd, events, geometry, i18n_types, nodes, style]
import core/[draw_builder, frame_step, interaction, ir_loader]
import ./wasm_serialize

const
  SsAbiVersion* = 2'i32
  SsCmdFloats* = 36'i32
  SsErrNoScreen* = -1'i32
  SsErrEngine* = -2'i32
  SsErrBadArg* = -3'i32

var
  gScreen: ScreenIR
  gHasScreen = false
  gInput: UiInputState
  gCmds: seq[DrawCmd] = @[]
  gEvents: seq[UiEvent] = @[]
  gKeys: seq[TextInputEvent] = @[]
  gListRows: Table[string, seq[string]] = initTable[string, seq[string]]()
  gWinW = 0.0'f32
  gWinH = 0.0'f32

proc ss_abi_version*(): int32 {.exportc.} =
  SsAbiVersion

proc ss_load_ir*(data: ptr uint8; len: int32): int32 {.exportc.} =
  if data == nil or len <= 0:
    return SsErrBadArg
  try:
    let parsed = parseScreenIr(copyBytes(data, len))
    gScreen = parsed
    gHasScreen = true
    gInput = UiInputState()
    gCmds.setLen(0)
    gEvents.setLen(0)
    gKeys.setLen(0)
    gListRows = initTable[string, seq[string]]()
    gWinW = parsed.refW1
    gWinH = parsed.refH1
    result = 0
  except CatchableError:
    result = SsErrEngine

proc ss_reset*(): int32 {.exportc.} =
  gScreen = ScreenIR()
  gHasScreen = false
  gInput = UiInputState()
  gCmds.setLen(0)
  gEvents.setLen(0)
  gKeys.setLen(0)
  gListRows = initTable[string, seq[string]]()
  gWinW = 0.0'f32
  gWinH = 0.0'f32
  result = 0

proc finite32(v: float32): bool {.inline.} =
  v == v and v != Inf and v != NegInf

proc ss_resize*(w: float32; h: float32): int32 {.exportc.} =
  if not finite32(w) or not finite32(h):
    return SsErrBadArg
  gWinW = w
  gWinH = h
  result = 0

proc ss_pointer*(x: float32; y: float32; down: int32): int32 {.exportc.} =
  if not finite32(x) or not finite32(y):
    return SsErrBadArg
  let wasDown = gInput.mouseDown
  gInput.mouseX = x
  gInput.mouseY = y
  gInput.mouseDown = down != 0'i32
  if gInput.mouseDown and not wasDown:
    gInput.mouseJustPressed = true
  if not gInput.mouseDown and wasDown:
    gInput.mouseJustReleased = true
  result = 0

proc ss_wheel*(dy: float32): int32 {.exportc.} =
  if not finite32(dy):
    return SsErrBadArg
  gInput.wheelDeltaY += dy
  result = 0

proc ss_text*(data: ptr uint8; len: int32): int32 {.exportc.} =
  if data == nil or len < 0:
    return SsErrBadArg
  gKeys.add(TextInputEvent(textInput: copyBytes(data, len), keyAction: kaNone,
                           shiftDown: false, ctrlDown: false))
  result = 0

proc ss_key*(action: int32; shiftDown: int32; ctrlDown: int32): int32 {.exportc.} =
  gKeys.add(TextInputEvent(textInput: "", keyAction: keyActionFromCode(action),
                           shiftDown: shiftDown != 0'i32,
                           ctrlDown: ctrlDown != 0'i32))
  result = 0

proc ss_set_rows*(idData: ptr uint8; idLen: int32;
                  data: ptr uint8; len: int32): int32 {.exportc.} =
  if not gHasScreen or idData == nil or data == nil or idLen < 0 or len < 0:
    return SsErrNoScreen
  let id = copyBytes(idData, idLen)
  var rows: seq[string] = @[]
  for line in copyBytes(data, len).splitLines():
    rows.add(line)
  gListRows[id] = rows
  let idx = findNodeIndex(gScreen.nodes, id)
  if idx >= 0:
    gScreen.nodes[idx].list.itemCount = int32(rows.len)
  result = int32(rows.len)

proc ss_frame*(dtMs: float32): int32 {.exportc.} =
  if not gHasScreen:
    return SsErrNoScreen
  try:
    let measure: TextMeasurer = proc (text: string; fontSize: float32;
                                      fontWeight: int32; mono: bool): float32 =
      discard fontWeight
      discard mono ## uniform advance already: mono and proportional agree
      result = float32(text.runeLen) * (fontSize * 0.5'f32)
    let clipboard = ClipboardOps(
      getText: proc (): string = "",
      setText: proc (text: string) = discard text)
    let dt = (if finite32(dtMs): clamp(dtMs, 0.0'f32, 1000.0'f32) else: 0.0'f32) / 1000.0'f32
    gEvents.setLen(0)
    discard stepCoreFrame(gScreen.nodes, gInput, gKeys, clipboard, dt, measure, gWinH, gEvents)
    buildFrameDrawCmds(gScreen, gInput, gListRows, measure, gCmds, gWinW, gWinH)
    gKeys.setLen(0)
    gInput.mouseJustPressed = false
    gInput.mouseJustReleased = false
    gInput.wheelDeltaY = 0.0'f32
    result = int32(gCmds.len)
  except CatchableError:
    # Clear queued input/edge flags so a failed frame cannot replay them.
    gKeys.setLen(0)
    gInput.mouseJustPressed = false
    gInput.mouseJustReleased = false
    gInput.wheelDeltaY = 0.0'f32
    result = SsErrEngine

proc ss_drawcmd_count*(): int32 {.exportc.} =
  int32(gCmds.len)

proc ss_drawcmd_at*(idx: int32; buf: ptr float32; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gCmds.len):
    return SsErrBadArg
  var vals: array[36, float32]
  serializeCmd(gCmds[idx.int], vals)
  if buf != nil and cap > 0:
    let arr = cast[ptr UncheckedArray[float32]](buf)
    let n = min(cap.int, SsCmdFloats.int)
    for i in 0 ..< n:
      arr[i] = vals[i]
  result = SsCmdFloats

proc ss_drawcmd_text*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gCmds.len):
    return SsErrBadArg
  writeBytes(buf, cap, cmdTextPayload(gCmds[idx.int]))

proc ss_drawcmd_path*(idx: int32; buf: ptr float32; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gCmds.len):
    return SsErrBadArg
  let pathCmd = gCmds[idx.int]
  case pathCmd.kind
  of cmdPath:
    let pts = pathCmd.points
    if buf != nil and cap > 0:
      let arr = cast[ptr UncheckedArray[float32]](buf)
      let n = min(cap.int, pts.len)
      for i in 0 ..< n:
        arr[i] = pts[i]
    result = int32(pts.len)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdGradient, cmdImage, cmdLayerPush, cmdLayerPop:
    result = SsErrBadArg

proc ss_drawcmd_grad*(idx: int32; buf: ptr float32; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gCmds.len):
    return SsErrBadArg
  let gradCmd = gCmds[idx.int]
  case gradCmd.kind
  of cmdGradient:
    let grad = gradCmd.gradient
    var vals: seq[float32] = @[float32(int32(grad.kind)), grad.angleDeg, grad.cx, grad.cy,
                              float32(grad.stops.len)]
    for stop in grad.stops:
      vals.add(stop.offset)
      vals.add(norm(stop.color.r))
      vals.add(norm(stop.color.g))
      vals.add(norm(stop.color.b))
      vals.add(norm(stop.color.a))
    if buf != nil and cap > 0:
      let arr = cast[ptr UncheckedArray[float32]](buf)
      let n = min(cap.int, vals.len)
      for i in 0 ..< n:
        arr[i] = vals[i]
    result = int32(vals.len)
  of cmdRect, cmdText, cmdClipPush, cmdClipPop, cmdShadow, cmdImage, cmdPath, cmdLayerPush, cmdLayerPop:
    result = SsErrBadArg

proc ss_asset_count*(): int32 {.exportc.} =
  if gHasScreen: int32(gScreen.images.len) else: 0'i32

proc assetField(idx: int32; which: int32): string =
  if idx < 0'i32 or idx >= int32(gScreen.images.len):
    return ""
  let asset = gScreen.images[idx.int]
  if which == 0'i32: asset.id
  elif which == 1'i32: asset.mimeType
  else: asset.dataBase64

proc assetText(idx: int32; which: int32; buf: ptr uint8; cap: int32): int32 =
  if idx < 0'i32 or idx >= int32(gScreen.images.len):
    return SsErrBadArg
  writeBytes(buf, cap, assetField(idx, which))

proc ss_asset_id*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  assetText(idx, 0'i32, buf, cap)

proc ss_asset_mime*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  assetText(idx, 1'i32, buf, cap)

proc ss_asset_b64*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  assetText(idx, 2'i32, buf, cap)

proc ss_event_count*(): int32 {.exportc.} =
  int32(gEvents.len)

proc ss_event_at*(idx: int32; buf: ptr float32; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gEvents.len):
    return SsErrBadArg
  if buf != nil and cap > 0:
    let arr = cast[ptr UncheckedArray[float32]](buf)
    arr[0] = float32(int32(gEvents[idx.int].kind))
    if cap > 1'i32:
      arr[1] = float32(gEvents[idx.int].rowIndex)
  result = 2'i32

proc ss_event_target*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gEvents.len):
    return SsErrBadArg
  writeBytes(buf, cap, gEvents[idx.int].targetId)

proc ss_event_payload*(idx: int32; buf: ptr uint8; cap: int32): int32 {.exportc.} =
  if idx < 0'i32 or idx >= int32(gEvents.len):
    return SsErrBadArg
  writeBytes(buf, cap, gEvents[idx.int].payload)
