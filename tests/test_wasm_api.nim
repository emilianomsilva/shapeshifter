## Native logic tests for the WASM engine C ABI (ADR-010 Phase C): the same
## tools/wasm/shapeshifter_wasm.nim module compiled natively. The Node harness
## (tools/wasm/test_wasm.js) must reproduce SS_HASH exactly on the wasm build.
## Run standalone via `nimble wasm_test` parts, or `nim c -r tests/test_wasm_api.nim`.

import std/[strutils, unicode]
import contracts/nodes
import core/ir_loader
import wasm/shapeshifter_wasm

const MainScreenJson = staticRead("./fixtures/main.ssir.json")
const CoverageJson = staticRead("./fixtures/wasm_coverage.ssir.json")

proc fnvMix(hash: var uint64; feat: uint32) =
  for shift in [0'u32, 8'u32, 16'u32, 24'u32]:
    hash = hash xor uint64((feat shr shift) and 0xFF'u32)
    hash = hash * 1099511628211'u64

proc cmdStreamHash(): uint64 =
  ## FNV-1a over the full ABI surface: 28-float layout + text payload +
  ## path/gradient aux floats + asset id/mime/b64 bytes. Mirrored exactly
  ## by tools/wasm/test_wasm.js (both fixtures).
  result = 14695981039346656037'u64
  var buf: array[36, float32]
  for i in 0'i32 ..< ss_drawcmd_count():
    discard ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), 36'i32)
    for f in buf:
      fnvMix(result, cast[uint32](f))
    let need = ss_drawcmd_text(i, nil, 0'i32)
    if need > 0:
      var bytes = newSeq[uint8](need.int)
      discard ss_drawcmd_text(i, cast[ptr uint8](addr bytes[0]), need)
      for b in bytes:
        fnvMix(result, uint32(b))
    let kind = int32(buf[0])
    if kind == 7'i32: # cmdPath
      let pc = ss_drawcmd_path(i, nil, 0'i32)
      if pc > 0:
        var pts = newSeq[float32](pc.int)
        discard ss_drawcmd_path(i, cast[ptr float32](addr pts[0]), pc)
        for f in pts:
          fnvMix(result, cast[uint32](f))
    if kind == 5'i32: # cmdGradient
      let gc = ss_drawcmd_grad(i, nil, 0'i32)
      if gc > 0:
        var gv = newSeq[float32](gc.int)
        discard ss_drawcmd_grad(i, cast[ptr float32](addr gv[0]), gc)
        for f in gv:
          fnvMix(result, cast[uint32](f))
  fnvMix(result, uint32(ss_asset_count()))
  for a in 0'i32 ..< ss_asset_count():
    for field in [ss_asset_id(a, nil, 0'i32), ss_asset_mime(a, nil, 0'i32), ss_asset_b64(a, nil, 0'i32)]:
      discard field
    var tmp = newSeq[uint8](256)
    for pick in 0 .. 2:
      let need = (if pick == 0: ss_asset_id(a, nil, 0'i32)
                  elif pick == 1: ss_asset_mime(a, nil, 0'i32)
                  else: ss_asset_b64(a, nil, 0'i32))
      if need > 0:
        if tmp.len < need.int: tmp.setLen(need.int)
        let written = (if pick == 0: ss_asset_id(a, cast[ptr uint8](addr tmp[0]), need)
                       elif pick == 1: ss_asset_mime(a, cast[ptr uint8](addr tmp[0]), need)
                       else: ss_asset_b64(a, cast[ptr uint8](addr tmp[0]), need))
        doAssert written == need
        for k in 0 ..< need.int:
          fnvMix(result, uint32(tmp[k]))

proc loadMain(): int32 =
  var jsonText = MainScreenJson
  result = ss_load_ir(cast[ptr uint8](unsafeAddr jsonText[0]), int32(jsonText.len))


proc readSizedText(need: int32; fill: proc (buf: ptr uint8; cap: int32): int32): string =
  if need <= 0:
    return ""
  var bytes = newSeq[uint8](need.int)
  discard fill(cast[ptr uint8](addr bytes[0]), need)
  result = newString(need.int)
  for i in 0 ..< need.int:
    result[i] = char(bytes[i])

proc testCoverageFixture() =
  ## Exercises the aux ABI surface the main fixture cannot reach (auditor
  ## M2/M3): cmdPath/cmdGradient/cmdImage emission, ss_drawcmd_path/grad,
  ## ss_asset_*, ss_set_rows, ss_event_* and typed-text visibility.
  var covJson = CoverageJson
  doAssert ss_load_ir(cast[ptr uint8](unsafeAddr covJson[0]), int32(covJson.len)) == 0'i32
  doAssert ss_resize(800.0'f32, 600.0'f32) == 0'i32
  let rowsId = "covList"
  let rowsData = "Alpha\nBé\nGamma"
  doAssert ss_set_rows(cast[ptr uint8](unsafeAddr rowsId[0]), int32(rowsId.len),
                       cast[ptr uint8](unsafeAddr rowsData[0]), int32(rowsData.len)) == 3'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  var buf: array[36, float32]
  var sawPath, sawGrad, sawImage, sawRow = false
  var pathIdx = -1'i32
  var gradIdx = -1'i32
  for i in 0'i32 ..< ss_drawcmd_count():
    discard ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), 36'i32)
    case int32(buf[0])
    of 7'i32:
      sawPath = true; pathIdx = i
    of 5'i32:
      sawGrad = true; gradIdx = i
    of 6'i32:
      sawImage = true
      doAssert readSizedText(ss_drawcmd_text(i, nil, 0'i32),
        proc (b: ptr uint8; cap: int32): int32 = ss_drawcmd_text(i, b, cap)) == "tinyPng"
    else:
      discard
    if ss_drawcmd_text(i, nil, 0'i32) > 0:
      let payload = readSizedText(ss_drawcmd_text(i, nil, 0'i32),
        proc (b: ptr uint8; cap: int32): int32 = ss_drawcmd_text(i, b, cap))
      if payload == "Alpha" or payload == "Bé" or payload == "Gamma":
        sawRow = true
  doAssert sawPath and sawGrad and sawImage and sawRow
  doAssert ss_drawcmd_path(pathIdx, nil, 0'i32) == 6'i32
  doAssert ss_drawcmd_grad(gradIdx, nil, 0'i32) == 15'i32
  doAssert ss_asset_count() == 1'i32
  doAssert readSizedText(ss_asset_mime(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_mime(0'i32, b, cap)) == "image/png"
  doAssert readSizedText(ss_asset_id(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_id(0'i32, b, cap)) == "tinyPng"
  doAssert readSizedText(ss_asset_b64(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_b64(0'i32, b, cap)).len == 104
  let covHash = cmdStreamHash()
  echo "SS_HASH_COV=", covHash
  doAssert covHash == 17253410917909473264'u64, "SS_HASH_COV drifted: " & $covHash
  # Events + typed-text visibility on covInput.
  let parsed = parseScreenIr(CoverageJson)
  var inputNode: InteractiveNode
  var foundNode = false
  for node in parsed.nodes:
    if node.id == "covInput":
      inputNode = node; foundNode = true; break
  doAssert foundNode
  let cx = inputNode.rect.x + 8.0'f32
  let cy = inputNode.rect.y + 8.0'f32
  discard ss_pointer(cx, cy, 1'i32)
  discard ss_frame(16.0'f32)
  var sawFocus = false
  for e in 0'i32 ..< ss_event_count():
    let target = readSizedText(ss_event_target(e, nil, 0'i32),
      proc (b: ptr uint8; cap: int32): int32 = ss_event_target(e, b, cap))
    if target == "covInput":
      sawFocus = true
  doAssert sawFocus, "expected focus event for covInput"
  discard ss_pointer(cx, cy, 0'i32)
  let typed = "héllo"
  discard ss_text(cast[ptr uint8](unsafeAddr typed[0]), int32(typed.len))
  discard ss_frame(16.0'f32)
  var sawTyped = false
  for i in 0'i32 ..< ss_drawcmd_count():
    if ss_drawcmd_text(i, nil, 0'i32) > 0:
      let payload = readSizedText(ss_drawcmd_text(i, nil, 0'i32),
        proc (b: ptr uint8; cap: int32): int32 = ss_drawcmd_text(i, b, cap))
      if payload.contains("héllo"):
        sawTyped = true
  doAssert sawTyped, "typed text must appear in the next frame's DrawCmds"

proc runWasmApiTests*() =
  doAssert ss_abi_version() == 2'i32
  doAssert ss_frame(16.0'f32) == -1'i32, "frame without screen must fail"
  doAssert ss_load_ir(nil, 0'i32) == -3'i32
  doAssert loadMain() == 0'i32
  doAssert ss_resize(1200.0'f32, 800.0'f32) == 0'i32
  let count = ss_frame(16.0'f32)
  doAssert count > 0'i32
  doAssert ss_drawcmd_count() == count
  doAssert ss_drawcmd_at(count, nil, 0'i32) == -3'i32
  var buf: array[36, float32]
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr buf[0]), 36'i32) == 36'i32
  let hash = cmdStreamHash()
  echo "SS_HASH=", hash
  # Pinned by tools/wasm/test_wasm.js (ADR-010 float-determinism gate): the
  # wasm build must reproduce this exact cmd-stream hash on main.ssir.json.
  ## WF-04: main.ssir.json itemList viewport now emits its style shadow.
  doAssert hash == 12009685118247748963'u64, "SS_HASH drifted: " & $hash
  # Pointer click into the first text input, then UTF-8 text entry.
  let parsed = parseScreenIr(MainScreenJson)
  var clicked = false
  for node in parsed.nodes:
    if node.kind == nkTextInput and node.visible and not node.disabled:
      discard ss_pointer(node.rect.x + 4.0'f32, node.rect.y + 4.0'f32, 1'i32)
      discard ss_frame(16.0'f32)
      discard ss_pointer(node.rect.x + 4.0'f32, node.rect.y + 4.0'f32, 0'i32)
      let typed = "ação €"
      discard ss_text(cast[ptr uint8](unsafeAddr typed[0]), int32(typed.len))
      doAssert ss_frame(16.0'f32) > 0'i32
      doAssert typed.runeLen == 6
      clicked = true
      break
  doAssert clicked, "fixture main.ssir.json must contain a text input"
  doAssert ss_key(1'i32, 0'i32, 0'i32) == 0'i32 # kaBackspace queued
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert ss_wheel(1.0'f32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  testCoverageFixture()
  doAssert ss_reset() == 0'i32
  doAssert ss_frame(16.0'f32) == -1'i32
  echo "test_wasm_api.nim passed (native WASM ABI logic + SS_HASH)."

when isMainModule:
  runWasmApiTests()
