## Shared DrawCmd-stream FNV-1a hash for the WASM determinism gate
## (ADR-010): used by tests/test_wasm_api.nim and tools/wasm/hash_pins.nim.
## Mirrors tools/wasm/test_wasm.js byte-for-byte over the ABI surface.

import contracts/draw_cmd
import wasm/shapeshifter_wasm

proc fnvMix(hash: var uint64; feat: uint32) =
  for shift in [0'u32, 8'u32, 16'u32, 24'u32]:
    hash = hash xor uint64((feat shr shift) and 0xFF'u32)
    hash = hash * 1099511628211'u64

proc cmdStreamHash*(): uint64 =
  ## FNV-1a over the full ABI surface: 36-float layout + text payload +
  ## path/gradient aux floats + asset id/mime/b64 bytes.
  result = 14695981039346656037'u64
  var buf: array[SsCmdFloats.int, float32]
  for i in 0'i32 ..< ss_drawcmd_count():
    discard ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), SsCmdFloats)
    for f in buf:
      fnvMix(result, cast[uint32](f))
    let need = ss_drawcmd_text(i, nil, 0'i32)
    if need > 0:
      var bytes = newSeq[uint8](need.int)
      discard ss_drawcmd_text(i, cast[ptr uint8](addr bytes[0]), need)
      for b in bytes:
        fnvMix(result, uint32(b))
    let kind = int32(buf[0])
    if kind == int32(ord(cmdPath)):
      let pc = ss_drawcmd_path(i, nil, 0'i32)
      if pc > 0:
        var pts = newSeq[float32](pc.int)
        discard ss_drawcmd_path(i, cast[ptr float32](addr pts[0]), pc)
        for f in pts:
          fnvMix(result, cast[uint32](f))
    if kind == int32(ord(cmdGradient)):
      let gc = ss_drawcmd_grad(i, nil, 0'i32)
      if gc > 0:
        var gv = newSeq[float32](gc.int)
        discard ss_drawcmd_grad(i, cast[ptr float32](addr gv[0]), gc)
        for f in gv:
          fnvMix(result, cast[uint32](f))
  fnvMix(result, uint32(ss_asset_count()))
  for a in 0'i32 ..< ss_asset_count():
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
