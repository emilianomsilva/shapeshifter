## Native logic tests for the WASM engine C ABI (ADR-010 Phase C): the same
## tools/wasm/shapeshifter_wasm.nim module compiled natively. The Node harness
## (tools/wasm/test_wasm.js) must reproduce SS_HASH exactly on the wasm build.
## Run standalone via `nimble wasm_test` parts, or `nim c -r tests/test_wasm_api.nim`.

import std/[math, strutils, unicode]
import contracts/[draw_cmd, events, nodes, os_types, style]
import core/ir_loader
import wasm/[shapeshifter_wasm, wasm_hash]

const MainScreenJson = staticRead("./fixtures/main.ssir.json")
const CoverageJson = staticRead("./fixtures/wasm_coverage.ssir.json")
const Phase8Json = staticRead("./fixtures/phase8_motion_overlays.ssir.json")
const LocaleEnJson = staticRead("../locales/en-US.json")
const LocalePtJson = staticRead("../locales/pt-BR.json")
const HostJs = staticRead("../tools/wasm/host/host.js")
const PinsFile = staticRead("../tools/wasm/hash_pins.txt")

proc loadScreen(text: string): int32 =
  var data = text
  result = ss_load_ir(cast[ptr uint8](unsafeAddr data[0]), int32(data.len))

proc pinValue(name: string): uint64 =
  for line in PinsFile.splitLines():
    let s = line.strip()
    if s.startsWith(name & "="):
      return uint64(parseBiggestUInt(s[name.len + 1 .. ^1]))
  doAssert false, "missing hash pin " & name
  result = 0'u64

proc readSizedText(need: int32; fill: proc (buf: ptr uint8; cap: int32): int32): string =
  if need <= 0:
    return ""
  var bytes = newSeq[uint8](need.int)
  discard fill(cast[ptr uint8](addr bytes[0]), need)
  result = newString(need.int)
  for i in 0 ..< need.int:
    result[i] = char(bytes[i])

proc cmdTextAt(idx: int32): string =
  readSizedText(ss_drawcmd_text(idx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_drawcmd_text(idx, b, cap))

proc hasCmdText(needle: string): bool =
  for i in 0'i32 ..< ss_drawcmd_count():
    if cmdTextAt(i).contains(needle):
      return true
  result = false

proc eventTargetAt(idx: int32): string =
  readSizedText(ss_event_target(idx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_event_target(idx, b, cap))

proc eventHas(kind: UiEventKind; target: string): bool =
  for e in 0'i32 ..< ss_event_count():
    if eventTargetAt(e) == target:
      var vals: array[SsEventFloats.int, float32]
      discard ss_event_at(e, cast[ptr float32](addr vals[0]), SsEventFloats)
      if int32(vals[0]) == int32(ord(kind)): return true
  result = false

proc jsMapBody(src, constName: string): string =
  let marker = "const " & constName & " = Object.freeze({"
  let start = src.find(marker)
  doAssert start >= 0, "host.js missing " & constName
  let bodyStart = start + marker.len
  let endIdx = src.find("});", bodyStart)
  doAssert endIdx > bodyStart, "host.js unterminated " & constName
  result = src[bodyStart ..< endIdx]

proc verifyJsMap(src, constName: string; expected: openArray[(string, int)]) =
  let body = jsMapBody(src, constName)
  var seen = 0
  for rawEntry in body.split(','):
    let entry = rawEntry.strip()
    if entry.len == 0: continue
    let colon = entry.find(':')
    doAssert colon > 0, "bad " & constName & " entry: " & entry
    let key = entry[0 ..< colon].strip()
    let val = parseInt(entry[colon + 1 .. ^1].strip())
    var found = false
    for (k, v) in expected:
      if k == key:
        doAssert v == val, constName & "." & key & " drift: Nim=" & $v & " JS=" & $val
        found = true
        break
    doAssert found, constName & " has unknown key " & key
    inc seen
  doAssert seen == expected.len,
    constName & " count mismatch: expected " & $expected.len & " got " & $seen

proc verifyHostAbiConstants() =
  ## Keeps host.js wire constants in lockstep with contracts/wasm exports.
  var expected: seq[(string, int)] = @[]
  for k in DrawCmdKind.low .. DrawCmdKind.high: expected.add(($k, ord(k)))
  verifyJsMap(HostJs, "DRAW_CMD_KIND", expected)
  expected.setLen(0)
  for k in KeyAction.low .. KeyAction.high: expected.add(($k, ord(k)))
  verifyJsMap(HostJs, "KEY_ACTION", expected)
  expected.setLen(0)
  for k in GradientKind.low .. GradientKind.high: expected.add(($k, ord(k)))
  verifyJsMap(HostJs, "GRADIENT_KIND", expected)
  expected = @[("version", int(SsAbiVersion)), ("cmdFloats", int(SsCmdFloats)),
               ("eventFloats", int(SsEventFloats)), ("a11yFloats", int(SsA11yFloats))]
  verifyJsMap(HostJs, "ABI", expected)

proc testAbiErrors() =
  doAssert ss_abi_version() == SsAbiVersion and SsAbiVersion == 2'i32
  doAssert ss_frame(16.0'f32) == SsErrNoScreen
  doAssert ss_load_ir(nil, 0'i32) == SsErrBadArg
  doAssert ss_load_ir(nil, 1'i32) == SsErrBadArg
  var bad = "{not json"
  doAssert ss_load_ir(cast[ptr uint8](unsafeAddr bad[0]), int32(bad.len)) == SsErrEngine
  doAssert ss_frame(16.0'f32) == SsErrNoScreen
  doAssert ss_resize(Inf, 10.0'f32) == SsErrBadArg
  doAssert ss_resize(10.0'f32, NegInf) == SsErrBadArg
  doAssert ss_pointer(Inf, 0.0'f32, 0'i32) == SsErrBadArg
  doAssert ss_wheel(NegInf) == SsErrBadArg
  doAssert ss_text(nil, 1'i32) == SsErrBadArg
  var one = "x"
  doAssert ss_text(cast[ptr uint8](unsafeAddr one[0]), -1'i32) == SsErrBadArg
  doAssert ss_key(-1'i32, 0'i32, 0'i32) == SsErrBadArg
  doAssert ss_key(int32(ord(KeyAction.high)) + 1'i32, 0'i32, 0'i32) == SsErrBadArg
  doAssert ss_set_rows(nil, 0'i32, nil, 0'i32) == SsErrNoScreen
  doAssert ss_load_locale(nil, 0'i32) == SsErrBadArg
  doAssert ss_set_locale(nil, 0'i32) == SsErrBadArg
  doAssert ss_clipboard_set(nil, 1'i32) == SsErrBadArg
  doAssert ss_clipboard_set(nil, -1'i32) == SsErrBadArg
  doAssert ss_clipboard_set(nil, 0'i32) == 0'i32
  doAssert ss_clipboard_get(nil, -1'i32) == SsErrBadArg
  doAssert ss_clipboard_get(nil, 0'i32) == 0'i32
  doAssert ss_drawcmd_at(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_drawcmd_path(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_drawcmd_grad(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_asset_count() == 0'i32
  doAssert ss_asset_id(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_event_count() == 0'i32
  doAssert ss_event_at(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_a11y_count() == 0'i32
  doAssert ss_a11y_at(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_a11y_name(0'i32, nil, 0'i32) == SsErrBadArg
  var badLocale = "{}"
  doAssert ss_load_locale(cast[ptr uint8](unsafeAddr badLocale[0]),
                          int32(badLocale.len)) == SsErrEngine

proc testKeyMappingAndSerialization() =
  for ka in KeyAction.low .. KeyAction.high:
    doAssert keyActionFromCode(int32(ord(ka))) == ka
  doAssert keyActionFromCode(-1'i32) == kaNone
  doAssert keyActionFromCode(int32(ord(KeyAction.high)) + 1'i32) == kaNone
  let ev = UiEvent(kind: evScaleUpdate, targetId: "card", rowIndex: 7'i32,
                   payload: "p", px: 1.5'f32, py: 2.5'f32, deltaX: 3.0'f32,
                   deltaY: 4.0'f32, scaleFactor: 1.25'f32, pointerId: 2'i32,
                   pointerKind: 1'i32)
  var vals: array[SsEventFloats.int, float32]
  serializeEvent(ev, vals)
  doAssert int32(vals[0]) == int32(ord(evScaleUpdate))
  doAssert int32(vals[1]) == 7'i32
  doAssert vals[2] == 1.5'f32 and vals[3] == 2.5'f32
  doAssert vals[4] == 3.0'f32 and vals[5] == 4.0'f32
  doAssert vals[6] == 1.25'f32
  doAssert int32(vals[7]) == 2'i32 and int32(vals[8]) == 1'i32

proc a11yIndexById(id: string): int32 =
  for i in 0'i32 ..< ss_a11y_count():
    let got = readSizedText(ss_a11y_id(i, nil, 0'i32),
      proc (b: ptr uint8; cap: int32): int32 = ss_a11y_id(i, b, cap))
    if got == id: return i
  result = -1'i32

proc testCoverageFixture() =
  ## Exercises the aux ABI surface the main fixture cannot reach: cmdPath/
  ## cmdGradient/cmdImage emission, ss_drawcmd_path/grad, ss_asset_*,
  ## ss_set_rows, ss_event_* (full fields), ss_a11y_* and typed-text visibility.
  doAssert ss_reset() == 0'i32
  doAssert loadScreen(CoverageJson) == 0'i32
  doAssert ss_resize(800.0'f32, 600.0'f32) == 0'i32
  doAssert ss_set_rows(nil, 0'i32, nil, 0'i32) == SsErrBadArg
  let rowsId = "covList"
  let rowsData = "Alpha\nBé\nGamma"
  doAssert ss_set_rows(cast[ptr uint8](unsafeAddr rowsId[0]), int32(rowsId.len),
                       cast[ptr uint8](unsafeAddr rowsData[0]), int32(rowsData.len)) == 3'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  var buf: array[SsCmdFloats.int, float32]
  var sawPath, sawGrad, sawImage, sawRow = false
  var pathIdx = -1'i32
  var gradIdx = -1'i32
  var otherIdx = -1'i32
  for i in 0'i32 ..< ss_drawcmd_count():
    discard ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), SsCmdFloats)
    let kind = int32(buf[0])
    if kind == int32(ord(cmdPath)):
      sawPath = true; pathIdx = i
    elif kind == int32(ord(cmdGradient)):
      sawGrad = true; gradIdx = i
    elif kind == int32(ord(cmdImage)):
      sawImage = true
      doAssert cmdTextAt(i) == "tinyPng"
    elif kind == int32(ord(cmdRect)) and otherIdx < 0:
      otherIdx = i
    if cmdTextAt(i) == "Alpha" or cmdTextAt(i) == "Bé" or cmdTextAt(i) == "Gamma":
      sawRow = true
  doAssert sawPath and sawGrad and sawImage and sawRow and otherIdx >= 0
  doAssert ss_drawcmd_path(pathIdx, nil, 0'i32) == 6'i32
  doAssert ss_drawcmd_path(otherIdx, nil, 0'i32) == SsErrBadArg
  doAssert ss_drawcmd_grad(gradIdx, nil, 0'i32) == 15'i32
  doAssert ss_drawcmd_grad(otherIdx, nil, 0'i32) == SsErrBadArg
  doAssert ss_asset_count() == 1'i32
  doAssert readSizedText(ss_asset_mime(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_mime(0'i32, b, cap)) == "image/png"
  doAssert readSizedText(ss_asset_id(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_id(0'i32, b, cap)) == "tinyPng"
  doAssert readSizedText(ss_asset_b64(0'i32, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_asset_b64(0'i32, b, cap)).len == 104
  var capBuf: array[8, uint8]
  for i in 0 ..< capBuf.len: capBuf[i] = 99'u8
  doAssert ss_asset_id(0'i32, cast[ptr uint8](addr capBuf[0]), 2'i32) == 7'i32
  doAssert capBuf[0] == uint8('t') and capBuf[1] == uint8('i') and capBuf[2] == 99'u8
  let covHash = cmdStreamHash()
  echo "SS_HASH_COV=", covHash
  doAssert covHash == pinValue("SS_HASH_COV"), "SS_HASH_COV drifted: " & $covHash
  # Events + typed-text visibility on covInput + a11y tree.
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
    var evVals: array[SsEventFloats.int, float32]
    doAssert ss_event_at(e, nil, 0'i32) == SsEventFloats
    doAssert ss_event_at(e, cast[ptr float32](addr evVals[0]), SsEventFloats) == SsEventFloats
    if eventTargetAt(e) == "covInput":
      sawFocus = true
      if int32(evVals[0]) == int32(ord(evFocus)):
        doAssert int32(evVals[1]) == NoRow
  doAssert sawFocus, "expected focus event for covInput"
  let aIdx = a11yIndexById("covInput")
  doAssert aIdx >= 0, "expected covInput in a11y tree"
  var aVals: array[SsA11yFloats.int, float32]
  doAssert ss_a11y_at(aIdx, nil, 0'i32) == SsA11yFloats
  doAssert ss_a11y_at(aIdx, cast[ptr float32](addr aVals[0]), SsA11yFloats) == SsA11yFloats
  doAssert int32(aVals[0]) == int32(ord(arTextBox))
  doAssert aVals[1] > 0.5'f32 and aVals[2] > 0.5'f32
  doAssert aVals[6] == inputNode.rect.x and aVals[7] == inputNode.rect.y
  doAssert aVals[8] == inputNode.rect.w and aVals[9] == inputNode.rect.h
  doAssert readSizedText(ss_a11y_id(aIdx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_a11y_id(aIdx, b, cap)) == "covInput"
  doAssert readSizedText(ss_a11y_name(aIdx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_a11y_name(aIdx, b, cap)).len > 0
  discard ss_pointer(cx, cy, 0'i32)
  let typed = "héllo"
  discard ss_text(cast[ptr uint8](unsafeAddr typed[0]), int32(typed.len))
  discard ss_frame(16.0'f32)
  doAssert hasCmdText("héllo"), "typed text must appear in the next frame's DrawCmds"

proc testMainFixture() =
  doAssert ss_reset() == 0'i32
  doAssert loadScreen(MainScreenJson) == 0'i32
  doAssert ss_resize(1200.0'f32, 800.0'f32) == 0'i32
  let count = ss_frame(16.0'f32)
  doAssert count > 0'i32
  doAssert ss_drawcmd_count() == count
  doAssert ss_drawcmd_at(count, nil, 0'i32) == SsErrBadArg
  var buf: array[SsCmdFloats.int, float32]
  var small: array[SsCmdFloats.int, float32]
  for i in 0 ..< small.len: small[i] = -99.0'f32
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr buf[0]), SsCmdFloats) == SsCmdFloats
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr small[0]), 2'i32) == SsCmdFloats
  doAssert small[0] == buf[0] and small[1] == buf[1] and small[2] == -99.0'f32
  let hash = cmdStreamHash()
  echo "SS_HASH=", hash
  doAssert hash == pinValue("SS_HASH"), "SS_HASH drifted: " & $hash
  # Pointer click into the first text input, then UTF-8 text + clipboard/keys.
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
      doAssert hasCmdText("ação €")
      clicked = true
      break
  doAssert clicked, "fixture main.ssir.json must contain a text input"
  doAssert ss_key(int32(ord(kaBackspace)), 0'i32, 0'i32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("ação") and not hasCmdText("ação €")
  let clip = "über €100"
  doAssert ss_clipboard_set(cast[ptr uint8](unsafeAddr clip[0]), int32(clip.len)) == 0'i32
  doAssert ss_clipboard_get(nil, 0'i32) == int32(clip.len)
  doAssert readSizedText(ss_clipboard_get(nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_clipboard_get(b, cap)) == clip
  discard ss_key(int32(ord(kaSelectAll)), 0'i32, 1'i32)
  discard ss_key(int32(ord(kaPaste)), 0'i32, 1'i32)
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText(clip)
  discard ss_key(int32(ord(kaSelectAll)), 0'i32, 1'i32)
  discard ss_key(int32(ord(kaCopy)), 0'i32, 1'i32)
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert readSizedText(ss_clipboard_get(nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_clipboard_get(b, cap)) == clip
  doAssert ss_wheel(1.0'f32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32

proc testLocaleAndMotionOverlays() =
  doAssert ss_reset() == 0'i32
  doAssert loadScreen(MainScreenJson) == 0'i32
  doAssert ss_resize(1200.0'f32, 800.0'f32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("Shapeshifter Studio")
  var ptJson = LocalePtJson
  var enJson = LocaleEnJson
  doAssert ss_load_locale(cast[ptr uint8](unsafeAddr ptJson[0]),
                          int32(ptJson.len)) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("Shapeshifter Estúdio")
  doAssert ss_load_locale(cast[ptr uint8](unsafeAddr enJson[0]),
                          int32(enJson.len)) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("Shapeshifter Studio")
  let ptName = "pt-BR"
  doAssert ss_set_locale(cast[ptr uint8](unsafeAddr ptName[0]), int32(ptName.len)) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("Shapeshifter Estúdio")
  let xxName = "xx-YY"
  doAssert ss_set_locale(cast[ptr uint8](unsafeAddr xxName[0]), int32(xxName.len)) == SsErrEngine
  # Phase 8: persistent animator steps keyframes and overlays open/close via events.
  doAssert ss_reset() == 0'i32
  doAssert loadScreen(Phase8Json) == 0'i32
  doAssert ss_resize(1200.0'f32, 800.0'f32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  let h1 = cmdStreamHash()
  for _ in 0 ..< 5:
    doAssert ss_frame(16.0'f32) > 0'i32
  let h2 = cmdStreamHash()
  doAssert h1 != h2, "animator must advance keyframes across frames"
  let parsed = parseScreenIr(Phase8Json)
  var btnX = -1.0'f32
  var btnY = -1.0'f32
  for node in parsed.nodes:
    if node.id == "btnModal":
      btnX = node.rect.x + node.rect.w * 0.5'f32
      btnY = node.rect.y + node.rect.h * 0.5'f32
  doAssert btnX >= 0.0'f32
  discard ss_pointer(btnX, btnY, 1'i32)
  discard ss_frame(16.0'f32)
  discard ss_pointer(btnX, btnY, 0'i32)
  discard ss_frame(16.0'f32)
  doAssert eventHas(evOverlayOpen, "confirmModal"),
    "clicking btnModal must open confirmModal"
  discard ss_key(int32(ord(kaEscape)), 0'i32, 0'i32)
  discard ss_frame(16.0'f32)
  doAssert eventHas(evOverlayClose, "confirmModal"),
    "Escape must close confirmModal"

proc runWasmApiTests*() =
  verifyHostAbiConstants()
  testAbiErrors()
  testKeyMappingAndSerialization()
  testMainFixture()
  testCoverageFixture()
  testLocaleAndMotionOverlays()
  doAssert ss_reset() == 0'i32
  doAssert ss_frame(16.0'f32) == SsErrNoScreen
  doAssert ss_clipboard_get(nil, 0'i32) == 0'i32
  doAssert readSizedText(ss_clipboard_get(nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_clipboard_get(b, cap)) == ""
  echo "test_wasm_api.nim passed (native WASM ABI logic + SS_HASH)."

when isMainModule:
  runWasmApiTests()
