## Native logic tests for the WASM engine C ABI (ADR-010 Phase C): the same
## tools/wasm/shapeshifter_wasm.nim module compiled natively. The Node harness
## (tools/wasm/test_wasm.js) must reproduce SS_HASH exactly on the wasm build.
## Run standalone via `nimble wasm_test` parts, or `nim c -r tests/test_wasm_api.nim`.

import std/[math, strutils, unicode]
import contracts/[draw_cmd, events, style]
import wasm/[shapeshifter_wasm]
import ./wasm_api_helpers
import ./repo_root_helper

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

proc testWidgetSurface() =
  ## Widget mode hydrates the baked IR and reconciles it through the same ABI.
  doAssert loadScreen(MainScreenJson) == 0'i32
  doAssert ss_set_widget_mode(1'i32) == 0'i32
  doAssert ss_frame(16.0'f32) > 0'i32
  doAssert ss_drawcmd_count() > 0'i32
  doAssert ss_set_widget_mode(0'i32) == 0'i32
  doAssert ss_frame(16.0'f32) >= 0'i32
  doAssert ss_reset() == 0'i32

proc runWasmApiTests*() =
  ensureRepoRoot()
  verifyHostAbiConstants()
  testAbiErrors()
  testKeyMappingAndSerialization()
  testWidgetSurface()
  runWasmApiTail()
  doAssert ss_reset() == 0'i32
  doAssert ss_frame(16.0'f32) == SsErrNoScreen
  doAssert ss_clipboard_get(nil, 0'i32) == 0'i32
  doAssert readSizedText(ss_clipboard_get(nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_clipboard_get(b, cap)) == ""
  echo "test_wasm_api.nim passed (native WASM ABI logic + SS_HASH)."

when isMainModule:
  runWasmApiTests()
