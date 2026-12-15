## Native shared-library smoke test for the flat engine C ABI v2
## (tools/wasm/shapeshifter_wasm.nim compiled with --app:lib). Loads the
## built .so/.dylib/.dll through std/dynlib, calls NimMain once, and
## exercises the exported ss_* surface against the committed fixtures and
## hash pins. Run via `nimble test_so` (included in `nimble gate`).
##
## Uses only the Nim standard library: the hash below mirrors
## tools/wasm/wasm_hash.nim over the serialized ABI stream so the smoke
## binary never links the engine directly.

import std/[dynlib, math, os, strutils]

const
  RepoRoot = parentDir(parentDir(currentSourcePath()))
  AbiVersion = 2'i32
  ErrNoScreen = -1'i32
  ErrEngine = -2'i32
  ErrBadArg = -3'i32
  CmdFloats = 36
  EventFloats = 9
  # DrawCmdKind ordinals mirrored from src/contracts/draw_cmd.nim.
  KindGradient = 5
  KindImage = 6
  KindPath = 7
  # KeyAction.kaBackspace ordinal mirrored from src/contracts/events.nim.
  KeyBackspace = 1'i32

type
  NimMainProc = proc () {.cdecl.}
  AbiVersionProc = proc (): int32 {.cdecl.}
  LoadIrProc = proc (data: ptr uint8; len: int32): int32 {.cdecl.}
  ResetProc = proc (): int32 {.cdecl.}
  ResizeProc = proc (w: float32; h: float32): int32 {.cdecl.}
  PointerProc = proc (x: float32; y: float32; down: int32): int32 {.cdecl.}
  WheelProc = proc (dy: float32): int32 {.cdecl.}
  TextProc = proc (data: ptr uint8; len: int32): int32 {.cdecl.}
  KeyProc = proc (action: int32; shiftDown: int32; ctrlDown: int32): int32 {.cdecl.}
  SetRowsProc = proc (idData: ptr uint8; idLen: int32;
                      data: ptr uint8; len: int32): int32 {.cdecl.}
  FrameProc = proc (dtMs: float32): int32 {.cdecl.}
  CountProc = proc (): int32 {.cdecl.}
  FloatBufProc = proc (idx: int32; buf: ptr float32; cap: int32): int32 {.cdecl.}
  BytesAccessor = proc (idx: int32; buf: ptr uint8; cap: int32): int32 {.cdecl.}
  ClipSetProc = proc (data: ptr uint8; len: int32): int32 {.cdecl.}
  ClipGetProc = proc (buf: ptr uint8; cap: int32): int32 {.cdecl.}

  SoApi = object
    abiVersion: AbiVersionProc
    loadIr: LoadIrProc
    reset: ResetProc
    resize: ResizeProc
    pointer: PointerProc
    wheel: WheelProc
    text: TextProc
    key: KeyProc
    setRows: SetRowsProc
    frame: FrameProc
    drawcmdCount: CountProc
    drawcmdAt: FloatBufProc
    drawcmdText: BytesAccessor
    drawcmdPath: FloatBufProc
    drawcmdGrad: FloatBufProc
    clipboardSet: ClipSetProc
    clipboardGet: ClipGetProc
    eventCount: CountProc
    eventAt: FloatBufProc
    eventTarget: BytesAccessor
    eventPayload: BytesAccessor
    assetCount: CountProc
    assetId: BytesAccessor
    assetMime: BytesAccessor
    assetB64: BytesAccessor

proc defaultLibPath(): string =
  when defined(windows):
    result = RepoRoot / "build/lib/shapeshifter.dll"
  elif defined(macosx):
    result = RepoRoot / "build/lib/libshapeshifter.dylib"
  else:
    result = RepoRoot / "build/lib/libshapeshifter.so"

proc needSym(lib: LibHandle; name: string): pointer =
  result = lib.symAddr(name.cstring)
  doAssert result != nil, "missing exported symbol: " & name

proc bindApi(lib: LibHandle): SoApi =
  let nimMain = cast[NimMainProc](needSym(lib, "NimMain"))
  nimMain()
  nimMain()  # safe before any stateful ss_* call (do not re-call after state)
  result.abiVersion = cast[AbiVersionProc](needSym(lib, "ss_abi_version"))
  result.loadIr = cast[LoadIrProc](needSym(lib, "ss_load_ir"))
  result.reset = cast[ResetProc](needSym(lib, "ss_reset"))
  result.resize = cast[ResizeProc](needSym(lib, "ss_resize"))
  result.pointer = cast[PointerProc](needSym(lib, "ss_pointer"))
  result.wheel = cast[WheelProc](needSym(lib, "ss_wheel"))
  result.text = cast[TextProc](needSym(lib, "ss_text"))
  result.key = cast[KeyProc](needSym(lib, "ss_key"))
  result.setRows = cast[SetRowsProc](needSym(lib, "ss_set_rows"))
  result.frame = cast[FrameProc](needSym(lib, "ss_frame"))
  result.drawcmdCount = cast[CountProc](needSym(lib, "ss_drawcmd_count"))
  result.drawcmdAt = cast[FloatBufProc](needSym(lib, "ss_drawcmd_at"))
  result.drawcmdText = cast[BytesAccessor](needSym(lib, "ss_drawcmd_text"))
  result.drawcmdPath = cast[FloatBufProc](needSym(lib, "ss_drawcmd_path"))
  result.drawcmdGrad = cast[FloatBufProc](needSym(lib, "ss_drawcmd_grad"))
  result.clipboardSet = cast[ClipSetProc](needSym(lib, "ss_clipboard_set"))
  result.clipboardGet = cast[ClipGetProc](needSym(lib, "ss_clipboard_get"))
  result.eventCount = cast[CountProc](needSym(lib, "ss_event_count"))
  result.eventAt = cast[FloatBufProc](needSym(lib, "ss_event_at"))
  result.eventTarget = cast[BytesAccessor](needSym(lib, "ss_event_target"))
  result.eventPayload = cast[BytesAccessor](needSym(lib, "ss_event_payload"))
  result.assetCount = cast[CountProc](needSym(lib, "ss_asset_count"))
  result.assetId = cast[BytesAccessor](needSym(lib, "ss_asset_id"))
  result.assetMime = cast[BytesAccessor](needSym(lib, "ss_asset_mime"))
  result.assetB64 = cast[BytesAccessor](needSym(lib, "ss_asset_b64"))

proc readSized(need: int32; fill: BytesAccessor; idx: int32): string =
  if need <= 0:
    return ""
  var bytes = newSeq[uint8](need.int)
  doAssert fill(idx, cast[ptr uint8](addr bytes[0]), need) == need
  result = newString(need.int)
  for i in 0 ..< need.int:
    result[i] = char(bytes[i])

proc readText(api: SoApi; idx: int32): string =
  readSized(api.drawcmdText(idx, nil, 0'i32), api.drawcmdText, idx)

proc hasDrawText(api: SoApi; needle: string): bool =
  for i in 0'i32 ..< api.drawcmdCount():
    if readText(api, i).contains(needle):
      return true
  result = false

proc fnvMix(hash: var uint64; feat: uint32) =
  for shift in [0'u32, 8'u32, 16'u32, 24'u32]:
    hash = hash xor uint64((feat shr shift) and 0xFF'u32)
    hash = hash * 1099511628211'u64

proc streamHash(api: SoApi): uint64 =
  result = 14695981039346656037'u64
  var buf: array[CmdFloats, float32]
  for i in 0'i32 ..< api.drawcmdCount():
    discard api.drawcmdAt(i, cast[ptr float32](addr buf[0]), int32(CmdFloats))
    for f in buf:
      fnvMix(result, cast[uint32](f))
    let need = api.drawcmdText(i, nil, 0'i32)
    if need > 0:
      var bytes = newSeq[uint8](need.int)
      discard api.drawcmdText(i, cast[ptr uint8](addr bytes[0]), need)
      for b in bytes:
        fnvMix(result, uint32(b))
    let kind = int32(buf[0])
    if kind == KindPath:
      let pc = api.drawcmdPath(i, nil, 0'i32)
      if pc > 0:
        var pts = newSeq[float32](pc.int)
        discard api.drawcmdPath(i, cast[ptr float32](addr pts[0]), pc)
        for f in pts:
          fnvMix(result, cast[uint32](f))
    if kind == KindGradient:
      let gc = api.drawcmdGrad(i, nil, 0'i32)
      if gc > 0:
        var gv = newSeq[float32](gc.int)
        discard api.drawcmdGrad(i, cast[ptr float32](addr gv[0]), gc)
        for f in gv:
          fnvMix(result, cast[uint32](f))
  fnvMix(result, uint32(api.assetCount()))
  for a in 0'i32 ..< api.assetCount():
    var tmp = newSeq[uint8](256)
    for pick in 0 .. 2:
      let need = (if pick == 0: api.assetId(a, nil, 0'i32)
                  elif pick == 1: api.assetMime(a, nil, 0'i32)
                  else: api.assetB64(a, nil, 0'i32))
      if need > 0:
        if tmp.len < need.int:
          tmp.setLen(need.int)
        let written = (if pick == 0: api.assetId(a, cast[ptr uint8](addr tmp[0]), need)
                       elif pick == 1: api.assetMime(a, cast[ptr uint8](addr tmp[0]), need)
                       else: api.assetB64(a, cast[ptr uint8](addr tmp[0]), need))
        doAssert written == need
        for k in 0 ..< need.int:
          fnvMix(result, uint32(tmp[k]))

proc pinValue(path: string; name: string): uint64 =
  for line in readFile(path).splitLines():
    let s = line.strip()
    if s.startsWith(name & "="):
      return uint64(parseBiggestUInt(s[name.len + 1 .. ^1]))
  doAssert false, "missing hash pin " & name
  result = 0'u64

proc testMain(api: SoApi; pinsPath: string) =
  doAssert api.abiVersion() == AbiVersion
  doAssert api.frame(16.0'f32) == ErrNoScreen
  doAssert api.loadIr(nil, 0'i32) == ErrBadArg
  doAssert api.loadIr(nil, 1'i32) == ErrBadArg
  var bad = "{not json"
  doAssert api.loadIr(cast[ptr uint8](unsafeAddr bad[0]),
                      int32(bad.len)) == ErrEngine
  doAssert api.frame(16.0'f32) == ErrNoScreen
  doAssert api.resize(Inf, 10.0'f32) == ErrBadArg
  doAssert api.resize(10.0'f32, NegInf) == ErrBadArg
  doAssert api.pointer(Inf, 0.0'f32, 0'i32) == ErrBadArg
  doAssert api.wheel(NegInf) == ErrBadArg
  doAssert api.text(nil, 1'i32) == ErrBadArg
  doAssert api.key(-1'i32, 0'i32, 0'i32) == ErrBadArg
  doAssert api.setRows(nil, 0'i32, nil, 0'i32) == ErrNoScreen
  doAssert api.reset() == 0'i32
  var mainJson = readFile(RepoRoot / "tests/fixtures/main.ssir.json")
  doAssert api.loadIr(cast[ptr uint8](unsafeAddr mainJson[0]),
                      int32(mainJson.len)) == 0'i32
  doAssert api.resize(1200.0'f32, 800.0'f32) == 0'i32
  let count = api.frame(16.0'f32)
  doAssert count > 0'i32
  doAssert api.drawcmdCount() == count
  doAssert api.drawcmdAt(count, nil, 0'i32) == ErrBadArg
  var buf: array[CmdFloats, float32]
  doAssert api.drawcmdAt(0'i32, cast[ptr float32](addr buf[0]),
                         int32(CmdFloats)) == int32(CmdFloats)
  let hash = streamHash(api)
  doAssert hash == pinValue(pinsPath, "SS_HASH"), "SS_HASH mismatch: " & $hash
  doAssert hasDrawText(api, "Shapeshifter Studio")
  var sawCapped = false
  var tiny: array[4, uint8]
  for i in 0'i32 ..< count:
    let need = api.drawcmdText(i, nil, 0'i32)
    if need > 4:
      doAssert api.drawcmdText(i, cast[ptr uint8](addr tiny[0]), 4'i32) == need
      doAssert tiny[0] == uint8('S')
      sawCapped = true
      break
  doAssert sawCapped
  # Click searchBox (baseRect 246,68,632,36) and verify focus event surface.
  doAssert api.pointer(250.0'f32, 72.0'f32, 1'i32) == 0'i32
  doAssert api.frame(16.0'f32) > 0'i32
  doAssert api.eventCount() > 0'i32
  var sawTarget = false
  var evVals: array[EventFloats, float32]
  for e in 0'i32 ..< api.eventCount():
    doAssert api.eventAt(e, cast[ptr float32](addr evVals[0]),
                         int32(EventFloats)) == int32(EventFloats)
    let target = readSized(api.eventTarget(e, nil, 0'i32), api.eventTarget, e)
    discard readSized(api.eventPayload(e, nil, 0'i32), api.eventPayload, e)
    if target == "searchBox":
      sawTarget = true
  doAssert sawTarget
  doAssert api.pointer(250.0'f32, 72.0'f32, 0'i32) == 0'i32
  var typed = "ação €"
  doAssert api.text(cast[ptr uint8](unsafeAddr typed[0]), int32(typed.len)) == 0'i32
  doAssert api.frame(16.0'f32) > 0'i32
  doAssert hasDrawText(api, typed)
  doAssert api.key(KeyBackspace, 0'i32, 0'i32) == 0'i32
  doAssert api.frame(16.0'f32) > 0'i32
  doAssert hasDrawText(api, "ação") and not hasDrawText(api, typed)
  var clip = "über €100"
  doAssert api.clipboardSet(cast[ptr uint8](unsafeAddr clip[0]),
                            int32(clip.len)) == 0'i32
  let clipNeed = api.clipboardGet(nil, 0'i32)
  doAssert clipNeed == int32(clip.len)
  var clipBytes = newSeq[uint8](clipNeed.int)
  doAssert api.clipboardGet(cast[ptr uint8](addr clipBytes[0]), clipNeed) == clipNeed
  var gotClip = newString(clipNeed.int)
  for i in 0 ..< clipNeed.int:
    gotClip[i] = char(clipBytes[i])
  doAssert gotClip == clip
  doAssert api.wheel(-1.0'f32) == 0'i32
  doAssert api.frame(16.0'f32) > 0'i32

proc testCoverage(api: SoApi; pinsPath: string) =
  doAssert api.reset() == 0'i32
  var covJson = readFile(RepoRoot / "tests/fixtures/wasm_coverage.ssir.json")
  doAssert api.loadIr(cast[ptr uint8](unsafeAddr covJson[0]),
                      int32(covJson.len)) == 0'i32
  doAssert api.resize(800.0'f32, 600.0'f32) == 0'i32
  doAssert api.setRows(nil, 0'i32, nil, 0'i32) == ErrBadArg
  var rowsId = "covList"
  var rowsData = "Alpha\nBé\nGamma"
  doAssert api.setRows(cast[ptr uint8](unsafeAddr rowsId[0]), int32(rowsId.len),
                       cast[ptr uint8](unsafeAddr rowsData[0]),
                       int32(rowsData.len)) == 3'i32
  doAssert api.frame(16.0'f32) > 0'i32
  let hash = streamHash(api)
  doAssert hash == pinValue(pinsPath, "SS_HASH_COV"),
    "SS_HASH_COV mismatch: " & $hash
  doAssert api.assetCount() == 1'i32
  doAssert readSized(api.assetId(0'i32, nil, 0'i32), api.assetId, 0'i32) == "tinyPng"
  doAssert readSized(api.assetMime(0'i32, nil, 0'i32), api.assetMime, 0'i32) == "image/png"
  doAssert readSized(api.assetB64(0'i32, nil, 0'i32), api.assetB64, 0'i32).len == 104
  var cap: array[2, uint8]
  doAssert api.assetId(0'i32, cast[ptr uint8](addr cap[0]), 2'i32) == 7'i32
  doAssert cap[0] == uint8('t') and cap[1] == uint8('i')
  var sawPath = false
  var sawGrad = false
  var sawImage = false
  var otherIdx = -1'i32
  var vals: array[CmdFloats, float32]
  for i in 0'i32 ..< api.drawcmdCount():
    discard api.drawcmdAt(i, cast[ptr float32](addr vals[0]), int32(CmdFloats))
    let kind = int32(vals[0])
    if kind == KindPath:
      sawPath = true
      doAssert api.drawcmdPath(i, nil, 0'i32) == 6'i32
    elif kind == KindGradient:
      sawGrad = true
      doAssert api.drawcmdGrad(i, nil, 0'i32) == 15'i32
    elif kind == KindImage:
      sawImage = true
      doAssert readText(api, i) == "tinyPng"
    elif otherIdx < 0'i32:
      otherIdx = i
  doAssert sawPath and sawGrad and sawImage and otherIdx >= 0'i32
  doAssert api.drawcmdPath(otherIdx, nil, 0'i32) == ErrBadArg
  doAssert api.drawcmdGrad(otherIdx, nil, 0'i32) == ErrBadArg

proc testHardening(api: SoApi) =
  doAssert api.reset() == 0'i32
  var mainJson = readFile(RepoRoot / "tests/fixtures/main.ssir.json")
  doAssert api.loadIr(cast[ptr uint8](unsafeAddr mainJson[0]), int32(mainJson.len)) == 0'i32
  doAssert api.resize(1200.0'f32, 800.0'f32) == 0'i32
  doAssert api.frame(16.0'f32) > 0'i32
  var tinyF: array[4, float32]
  doAssert api.drawcmdAt(0'i32, cast[ptr float32](addr tinyF[0]), -1'i32) == int32(CmdFloats)
  doAssert api.drawcmdAt(-1'i32, nil, 0'i32) == ErrBadArg and api.drawcmdAt(2147483647'i32, nil, 0'i32) == ErrBadArg
  doAssert api.drawcmdText(2147483647'i32, nil, 0'i32) == ErrBadArg and
    api.eventAt(2147483647'i32, nil, 0'i32) == ErrBadArg
  doAssert api.assetId(-2147483648'i32, nil, 0'i32) == ErrBadArg
  doAssert api.clipboardGet(nil, -1'i32) == ErrBadArg and api.clipboardGet(nil, 100'i32) == 0'i32
  var clip = "ação"
  doAssert api.clipboardSet(cast[ptr uint8](unsafeAddr clip[0]), int32(clip.len)) == 0'i32
  doAssert api.clipboardSet(nil, 0'i32) == 0'i32 and api.clipboardGet(nil, 0'i32) == 0'i32
  doAssert api.frame(Inf) >= 0'i32 and api.frame(NegInf) >= 0'i32
  doAssert api.reset() == 0'i32 and api.frame(16.0'f32) == ErrNoScreen
  doAssert api.drawcmdCount() == 0'i32 and api.eventCount() == 0'i32 and api.assetCount() == 0'i32
  doAssert api.setRows(nil, 1'i32, nil, 1'i32) == ErrNoScreen

proc main() =
  let libPath = if paramCount() >= 1: paramStr(1) else: defaultLibPath()
  let lib = loadLib(libPath)
  doAssert lib != nil, "failed to load shared library: " & libPath
  let api = bindApi(lib)
  let pinsPath = RepoRoot / "tools/wasm/hash_pins.txt"
  testMain(api, pinsPath)
  testCoverage(api, pinsPath)
  testHardening(api)
  unloadLib(lib)
  echo "so_smoke.nim passed (native shared library ABI v2 via std/dynlib)."

when isMainModule:
  main()
