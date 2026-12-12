## Native logic tests for the WASM engine C ABI (ADR-010 Phase C): the same
## tools/wasm/shapeshifter_wasm.nim module compiled natively. The Node harness
## (tools/wasm/test_wasm.js) must reproduce SS_HASH exactly on the wasm build.
## Run standalone via `nimble wasm_test` parts, or `nim c -r tests/test_wasm_api.nim`.

import std/unicode
import contracts/nodes
import core/ir_loader
import wasm/shapeshifter_wasm

const MainScreenJson = staticRead("./fixtures/main.ssir.json")

proc fnvMix(hash: var uint64; feat: uint32) =
  for shift in [0'u32, 8'u32, 16'u32, 24'u32]:
    hash = hash xor uint64((feat shr shift) and 0xFF'u32)
    hash = hash * 1099511628211'u64

proc cmdStreamHash(): uint64 =
  result = 14695981039346656037'u64
  var buf: array[28, float32]
  for i in 0'i32 ..< ss_drawcmd_count():
    discard ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), 28'i32)
    for f in buf:
      fnvMix(result, cast[uint32](f))
    let need = ss_drawcmd_text(i, nil, 0'i32)
    if need > 0:
      var bytes = newSeq[uint8](need.int)
      discard ss_drawcmd_text(i, cast[ptr uint8](addr bytes[0]), need)
      for b in bytes:
        fnvMix(result, uint32(b))

proc loadMain(): int32 =
  var jsonText = MainScreenJson
  result = ss_load_ir(cast[ptr uint8](unsafeAddr jsonText[0]), int32(jsonText.len))

proc runWasmApiTests*() =
  doAssert ss_abi_version() == 1'i32
  doAssert ss_frame(16.0'f32) == -1'i32, "frame without screen must fail"
  doAssert ss_load_ir(nil, 0'i32) == -3'i32
  doAssert loadMain() == 0'i32
  doAssert ss_resize(1200.0'f32, 800.0'f32) == 0'i32
  let count = ss_frame(16.0'f32)
  doAssert count > 0'i32
  doAssert ss_drawcmd_count() == count
  doAssert ss_drawcmd_at(count, nil, 0'i32) == -3'i32
  var buf: array[28, float32]
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr buf[0]), 28'i32) == 28'i32
  let hash = cmdStreamHash()
  echo "SS_HASH=", hash
  # Pinned by tools/wasm/test_wasm.js (ADR-010 float-determinism gate): the
  # wasm build must reproduce this exact cmd-stream hash on main.ssir.json.
  doAssert hash == 4022278378363615973'u64, "SS_HASH drifted: " & $hash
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
  doAssert ss_reset() == 0'i32
  doAssert ss_frame(16.0'f32) == -1'i32
  echo "test_wasm_api.nim passed (native WASM ABI logic + SS_HASH)."

when isMainModule:
  runWasmApiTests()
