## C ABI v2 stress/boundary/determinism verification (tools/wasm/shapeshifter_wasm).
## Standalone native run: `nim c -r tools/abi_stress.nim` (stdlib + ABI only).
import std/[math, strutils, unicode]
import wasm/[shapeshifter_wasm]
const
  MainJson = staticRead("../tests/fixtures/main.ssir.json")
  CoverageJson = staticRead("../tests/fixtures/wasm_coverage.ssir.json")
  Phase8Json = staticRead("../tests/fixtures/phase8_motion_overlays.ssir.json")
  SpriteJson = staticRead("../tests/fixtures/sprite_inlining.ssir.json")
  LocaleEn = staticRead("../locales/en-US.json")
  LocalePt = staticRead("../locales/pt-BR.json")
  ExpectedMainHash = 12009685118247748963'u64
  ExpectedCovHash = 17253410917909473264'u64
  # Wire enum ordinals (tools/wasm/ABI_V2.md + contracts enums).
  K = (text: 1'i32, grad: 5'i32, img: 6'i32, path: 7'i32, click: 0'i32, enter: 1'i32,
       focus: 3'i32, submit: 6'i32, listSel: 7'i32, ovOpen: 8'i32, ovClose: 9'i32,
       back: 1'i32, left: 3'i32, right: 4'i32, kEnter: 9'i32, tab: 10'i32, esc: 11'i32,
       copy: 12'i32, cut: 13'i32, paste: 14'i32, undo: 16'i32, redo: 17'i32,
       window: 0'i32, textBox: 3'i32, list: 4'i32, dialog: 6'i32)
proc ptrOf(s: var string): ptr uint8 = cast[ptr uint8](addr s[0])
proc loadIr(json: string): int32 =
  var s = json; ss_load_ir(ptrOf(s), int32(s.len))
proc loadLocale(json: string): int32 =
  var s = json; ss_load_locale(ptrOf(s), int32(s.len))
proc setLocale(name: string): int32 =
  var s = name; ss_set_locale(ptrOf(s), int32(s.len))
proc typeText(s: string): int32 =
  if s.len == 0: return ss_text(nil, 0'i32)
  var b = s; ss_text(ptrOf(b), int32(b.len))
proc clipSet(s: string): int32 =
  if s.len == 0: return ss_clipboard_set(nil, 0'i32)
  var b = s; ss_clipboard_set(ptrOf(b), int32(b.len))
proc rowsSet(id, data: string): int32 =
  var i = id
  var d = data
  if data.len == 0: return ss_set_rows(ptrOf(i), int32(i.len), nil, 0'i32)
  ss_set_rows(ptrOf(i), int32(i.len), ptrOf(d), int32(d.len))
proc setup(json: string; w, h: float32) =
  doAssert ss_reset() == 0'i32; doAssert loadIr(json) == 0'i32; doAssert ss_resize(w, h) == 0'i32
proc readSized(need: int32; fill: proc (b: ptr uint8; cap: int32): int32): string =
  if need <= 0: return ""
  var buf = newSeq[uint8](need.int)
  doAssert fill(cast[ptr uint8](addr buf[0]), need) == need
  result = newString(need.int)
  for i in 0 ..< need.int: result[i] = char(buf[i])
proc fnvMix(hash: var uint64; feat: uint32) =
  for shift in [0'u32, 8'u32, 16'u32, 24'u32]:
    hash = hash xor uint64((feat shr shift) and 0xFF'u32); hash = hash * 1099511628211'u64
proc fnvFloats(h: var uint64; xs: openArray[float32]) =
  for f in xs: fnvMix(h, cast[uint32](f))
proc fnvBytes(h: var uint64; xs: openArray[uint8]) =
  for b in xs: fnvMix(h, uint32(b))
proc cmdStreamHash(): uint64 =
  result = 14695981039346656037'u64
  var buf: array[SsCmdFloats.int, float32]
  for i in 0'i32 ..< ss_drawcmd_count():
    doAssert ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), SsCmdFloats) == SsCmdFloats
    fnvFloats(result, buf)
    let need = ss_drawcmd_text(i, nil, 0'i32)
    if need > 0:
      var bytes = newSeq[uint8](need.int)
      doAssert ss_drawcmd_text(i, cast[ptr uint8](addr bytes[0]), need) == need
      fnvBytes(result, bytes)
    let kind = int32(buf[0])
    if kind == K.path or kind == K.grad:
      let n = (if kind == K.path: ss_drawcmd_path(i, nil, 0'i32) else: ss_drawcmd_grad(i, nil, 0'i32))
      if n > 0:
        var xs = newSeq[float32](n.int)
        let got = (if kind == K.path: ss_drawcmd_path(i, cast[ptr float32](addr xs[0]), n)
                   else: ss_drawcmd_grad(i, cast[ptr float32](addr xs[0]), n))
        doAssert got == n; fnvFloats(result, xs)
  fnvMix(result, uint32(ss_asset_count()))
  for a in 0'i32 ..< ss_asset_count():
    for pick in 0 .. 2:
      let need = (if pick == 0: ss_asset_id(a, nil, 0'i32) elif pick == 1: ss_asset_mime(a, nil, 0'i32)
                  else: ss_asset_b64(a, nil, 0'i32))
      if need > 0:
        var tmp = newSeq[uint8](need.int)
        let written = (if pick == 0: ss_asset_id(a, cast[ptr uint8](addr tmp[0]), need)
                       elif pick == 1: ss_asset_mime(a, cast[ptr uint8](addr tmp[0]), need)
                       else: ss_asset_b64(a, cast[ptr uint8](addr tmp[0]), need))
        doAssert written == need; fnvBytes(result, tmp)
proc cmdTextAt(idx: int32): string =
  readSized(ss_drawcmd_text(idx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_drawcmd_text(idx, b, cap))
proc hasCmdText(needle: string): bool =
  for i in 0'i32 ..< ss_drawcmd_count():
    if cmdTextAt(i).contains(needle): return true
proc findCmd(kind: int32): int32 =
  var buf: array[SsCmdFloats.int, float32]
  for i in 0'i32 ..< ss_drawcmd_count():
    doAssert ss_drawcmd_at(i, cast[ptr float32](addr buf[0]), SsCmdFloats) == SsCmdFloats
    if int32(buf[0]) == kind: return i
  result = -1'i32
proc eventKindAt(idx: int32): int32 =
  var v: array[SsEventFloats.int, float32]
  doAssert ss_event_at(idx, cast[ptr float32](addr v[0]), SsEventFloats) == SsEventFloats
  int32(v[0])
proc eventTargetAt(idx: int32): string =
  readSized(ss_event_target(idx, nil, 0'i32),
    proc (b: ptr uint8; cap: int32): int32 = ss_event_target(idx, b, cap))
proc eventIndex(kind: int32; target: string): int32 =
  for i in 0'i32 ..< ss_event_count():
    if eventKindAt(i) == kind and eventTargetAt(i) == target: return i
  result = -1'i32
proc hasEvent(kind: int32; target: string): bool = eventIndex(kind, target) >= 0'i32
proc a11yTextAt(idx, which: int32): string =
  let need = (if which == 0: ss_a11y_id(idx, nil, 0'i32) elif which == 1: ss_a11y_parent(idx, nil, 0'i32)
              elif which == 2: ss_a11y_name(idx, nil, 0'i32) elif which == 3: ss_a11y_value(idx, nil, 0'i32)
              else: ss_a11y_hint(idx, nil, 0'i32))
  readSized(need, proc (b: ptr uint8; cap: int32): int32 =
    if which == 0: ss_a11y_id(idx, b, cap) elif which == 1: ss_a11y_parent(idx, b, cap)
    elif which == 2: ss_a11y_name(idx, b, cap) elif which == 3: ss_a11y_value(idx, b, cap)
    else: ss_a11y_hint(idx, b, cap))
proc a11yIndex(id: string): int32 =
  for i in 0'i32 ..< ss_a11y_count():
    if a11yTextAt(i, 0'i32) == id: return i
  result = -1'i32
proc focusedA11yId(): string =
  var v: array[SsA11yFloats.int, float32]
  for i in 0'i32 ..< ss_a11y_count():
    if ss_a11y_at(i, cast[ptr float32](addr v[0]), SsA11yFloats) == SsA11yFloats and v[2] > 0.5'f32:
      return a11yTextAt(i, 0'i32)
proc assetTextAt(which, idx: int32): string =
  let need = (if which == 0: ss_asset_id(idx, nil, 0'i32) elif which == 1: ss_asset_mime(idx, nil, 0'i32)
              else: ss_asset_b64(idx, nil, 0'i32))
  readSized(need, proc (b: ptr uint8; cap: int32): int32 =
    if which == 0: ss_asset_id(idx, b, cap) elif which == 1: ss_asset_mime(idx, b, cap)
    else: ss_asset_b64(idx, b, cap))
proc testErrors() =
  doAssert ss_abi_version() == SsAbiVersion and SsAbiVersion == 2'i32 and SsCmdFloats == 36'i32 and SsEventFloats == 9'i32 and SsA11yFloats == 10'i32
  doAssert ss_reset() == 0'i32 and ss_frame(16.0'f32) == SsErrNoScreen and ss_asset_count() == 0'i32 and ss_event_count() == 0'i32
  doAssert ss_a11y_count() == 0'i32 and ss_drawcmd_count() == 0'i32
  doAssert ss_load_ir(nil, 0'i32) == SsErrBadArg and ss_load_ir(nil, 1'i32) == SsErrBadArg
  var one = "x"
  doAssert ss_load_ir(ptrOf(one), 0'i32) == SsErrBadArg and ss_load_ir(ptrOf(one), -1'i32) == SsErrBadArg
  var bad = "{not json"
  doAssert ss_load_ir(ptrOf(bad), int32(bad.len)) == SsErrEngine and ss_frame(16.0'f32) == SsErrNoScreen
  doAssert ss_resize(NaN, 10.0'f32) == SsErrBadArg and ss_resize(10.0'f32, Inf) == SsErrBadArg
  doAssert ss_resize(NegInf, 10.0'f32) == SsErrBadArg and ss_pointer(NaN, 0.0'f32, 0'i32) == SsErrBadArg
  doAssert ss_pointer(0.0'f32, Inf, 0'i32) == SsErrBadArg and ss_wheel(NaN) == SsErrBadArg and ss_wheel(Inf) == SsErrBadArg and ss_wheel(NegInf) == SsErrBadArg
  doAssert ss_text(nil, 1'i32) == SsErrBadArg and ss_text(nil, 0'i32) == SsErrBadArg and ss_text(ptrOf(one), -1'i32) == SsErrBadArg
  doAssert ss_key(-1'i32, 0'i32, 0'i32) == SsErrBadArg and ss_key(18'i32, 0'i32, 0'i32) == SsErrBadArg
  doAssert ss_key(low(int32), 0'i32, 0'i32) == SsErrBadArg and ss_key(high(int32), 0'i32, 0'i32) == SsErrBadArg
  doAssert ss_key(0'i32, 0'i32, 0'i32) == 0'i32 and ss_key(17'i32, 0'i32, 0'i32) == 0'i32
  doAssert ss_set_rows(nil, 0'i32, nil, 0'i32) == SsErrNoScreen
  doAssert ss_load_locale(nil, 0'i32) == SsErrBadArg and ss_load_locale(ptrOf(one), -1'i32) == SsErrBadArg
  var badLoc = "{}"
  doAssert ss_load_locale(ptrOf(badLoc), int32(badLoc.len)) == SsErrEngine
  doAssert ss_set_locale(nil, 0'i32) == SsErrBadArg and ss_set_locale(ptrOf(one), 0'i32) == SsErrBadArg
  var unknown = "xx-YY"
  doAssert ss_set_locale(ptrOf(unknown), int32(unknown.len)) == SsErrEngine
  doAssert ss_clipboard_set(nil, 1'i32) == SsErrBadArg and ss_clipboard_set(nil, -1'i32) == SsErrBadArg
  doAssert ss_clipboard_set(nil, 0'i32) == 0'i32 and ss_clipboard_get(nil, -1'i32) == SsErrBadArg
  doAssert ss_clipboard_get(nil, 0'i32) == 0'i32 and ss_clipboard_get(nil, 1024'i32) == 0'i32
  doAssert ss_drawcmd_at(0'i32, nil, 0'i32) == SsErrBadArg and ss_drawcmd_path(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_drawcmd_grad(0'i32, nil, 0'i32) == SsErrBadArg and ss_asset_id(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_event_at(0'i32, nil, 0'i32) == SsErrBadArg and ss_a11y_at(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_a11y_name(0'i32, nil, 0'i32) == SsErrBadArg
  doAssert ss_reset() == 0'i32
  for badIdx in [low(int32), -1'i32, high(int32)]:
    doAssert ss_drawcmd_at(badIdx, nil, 0'i32) == SsErrBadArg and ss_drawcmd_text(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_drawcmd_path(badIdx, nil, 0'i32) == SsErrBadArg and ss_drawcmd_grad(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_asset_id(badIdx, nil, 0'i32) == SsErrBadArg and ss_asset_mime(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_asset_b64(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_event_at(badIdx, nil, 0'i32) == SsErrBadArg and ss_event_target(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_event_payload(badIdx, nil, 0'i32) == SsErrBadArg and ss_a11y_at(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_a11y_id(badIdx, nil, 0'i32) == SsErrBadArg and ss_a11y_parent(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_a11y_name(badIdx, nil, 0'i32) == SsErrBadArg and ss_a11y_value(badIdx, nil, 0'i32) == SsErrBadArg
    doAssert ss_a11y_hint(badIdx, nil, 0'i32) == SsErrBadArg
proc testMainFixture() =
  setup(MainJson, 1200.0'f32, 800.0'f32); doAssert ss_frame(16.0'f32) > 0'i32
  doAssert cmdStreamHash() == ExpectedMainHash, "SS_HASH drifted"
  let cmdCount = ss_drawcmd_count()
  var bad = "[]"
  doAssert ss_load_ir(ptrOf(bad), int32(bad.len)) == SsErrEngine and ss_drawcmd_count() == cmdCount
  doAssert ss_a11y_count() > 0'i32 and ss_frame(16.0'f32) > 0'i32
  for _ in 0 ..< 3:
    setup(MainJson, 1200.0'f32, 800.0'f32); doAssert ss_frame(16.0'f32) > 0'i32
    doAssert cmdStreamHash() == ExpectedMainHash
  setup(MainJson, 1000.0'f32, 700.0'f32); doAssert ss_frame(16.0'f32) > 0'i32
  let sb = a11yIndex("searchBox")
  doAssert sb >= 0 and a11yTextAt(sb, 1'i32) == "mainArea"
  doAssert a11yTextAt(0'i32, 0'i32) == "__root__" and a11yTextAt(0'i32, 2'i32) == "Shapeshifter Studio"
  var av: array[SsA11yFloats.int, float32]
  doAssert ss_a11y_at(0'i32, cast[ptr float32](addr av[0]), SsA11yFloats) == SsA11yFloats and int32(av[0]) == K.window and av[4] > 0.5'f32
  doAssert ss_a11y_at(sb, cast[ptr float32](addr av[0]), SsA11yFloats) == SsA11yFloats and int32(av[0]) == K.textBox and av[1] > 0.5'f32 and av[2] < 0.5'f32
  doAssert av[6] == 246.0'f32 and av[7] == 68.0'f32 and av[8] == 632.0'f32 and av[9] == 36.0'f32 and a11yTextAt(sb, 2'i32).contains("ação")
  doAssert ss_pointer(250.0'f32, 72.0'f32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.enter, "searchBox")
  doAssert ss_pointer(250.0'f32, 72.0'f32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.focus, "searchBox") and focusedA11yId() == "searchBox"
  doAssert ss_pointer(250.0'f32, 72.0'f32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.click, "searchBox")
  let phrase = "ação €100 日本語"
  doAssert phrase.len == 23 and phrase.runeLen == 13 and typeText(phrase) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText(phrase) and a11yTextAt(sb, 3'i32) == phrase and a11yTextAt(sb, 4'i32) == ""
  let ti = findCmd(K.text)
  doAssert ti >= 0'i32
  let txt = cmdTextAt(ti); let need = int32(txt.len)
  doAssert need > 0 and ss_drawcmd_text(ti, nil, need) == need
  var cbuf: array[64, uint8]
  for k in 0 ..< cbuf.len: cbuf[k] = 0x7F'u8
  doAssert ss_drawcmd_text(ti, cast[ptr uint8](addr cbuf[0]), 0'i32) == need and cbuf[0] == 0x7F'u8
  doAssert ss_drawcmd_text(ti, cast[ptr uint8](addr cbuf[0]), 1'i32) == need and char(cbuf[0]) == txt[0] and cbuf[1] == 0x7F'u8
  doAssert ss_drawcmd_text(ti, cast[ptr uint8](addr cbuf[0]), need) == need and char(cbuf[need.int - 1]) == txt[need.int - 1] and cbuf[need.int] == 0x7F'u8
  doAssert ss_key(K.back, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and a11yTextAt(sb, 3'i32) == "ação €100 日本" and not hasCmdText("日本語")
  doAssert ss_key(K.left, 1'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert ss_key(K.copy, 0'i32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and ss_clipboard_get(nil, 0'i32) == 3'i32
  doAssert ss_key(K.cut, 0'i32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and a11yTextAt(sb, 3'i32) == "ação €100 日"
  doAssert ss_key(K.left, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and typeText("x") == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert a11yTextAt(sb, 3'i32) == "ação €100 x日"
  doAssert ss_key(K.right, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and typeText("y") == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert a11yTextAt(sb, 3'i32) == "ação €100 x日y"
  const clip = "über €100"
  doAssert clip.len == 12 and clipSet(clip) == 0'i32 and ss_clipboard_get(nil, 0'i32) == 12'i32 and ss_clipboard_get(nil, 999'i32) == 12'i32
  doAssert readSized(ss_clipboard_get(nil, 0'i32), proc (b: ptr uint8; cap: int32): int32 = ss_clipboard_get(b, cap)) == clip
  var cl: array[32, uint8]
  for k in 0 ..< cl.len: cl[k] = 0x5A'u8
  doAssert ss_clipboard_get(cast[ptr uint8](addr cl[0]), 1'i32) == 12'i32 and char(cl[0]) == clip[0] and cl[1] == 0x5A'u8
  doAssert ss_clipboard_get(cast[ptr uint8](addr cl[0]), 5'i32) == 12'i32 and char(cl[4]) == clip[4] and cl[5] == 0x5A'u8
  doAssert ss_clipboard_get(cast[ptr uint8](addr cl[0]), 12'i32) == 12'i32 and char(cl[11]) == clip[11] and cl[12] == 0x5A'u8
  doAssert ss_clipboard_get(cast[ptr uint8](addr cl[0]), 32'i32) == 12'i32 and cl[12] == 0x5A'u8
  doAssert clipSet("") == 0'i32 and ss_clipboard_get(nil, 0'i32) == 0'i32 and clipSet(clip) == 0'i32
  doAssert ss_key(K.paste, 0'i32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  let pasted = "ação €100 x日yüber €100"
  doAssert a11yTextAt(sb, 3'i32) == pasted and hasCmdText(clip)
  doAssert ss_key(K.undo, 0'i32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert a11yTextAt(sb, 3'i32) == "ação €100 x日y" and not hasCmdText(clip)
  doAssert ss_key(K.redo, 0'i32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and a11yTextAt(sb, 3'i32) == pasted
  doAssert ss_key(K.kEnter, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.submit, "searchBox")
  doAssert ss_key(K.tab, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert focusedA11yId().len > 0 and focusedA11yId() != "searchBox"
  doAssert ss_key(K.tab, 1'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and focusedA11yId() == "searchBox"
  setup(MainJson, 1000.0'f32, 700.0'f32)
  doAssert ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Studio")
  doAssert loadLocale(LocalePt) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Estúdio")
  doAssert a11yTextAt(a11yIndex("searchBox"), 2'i32).contains("coração")
  var badLoc = "{}"
  doAssert ss_load_locale(ptrOf(badLoc), int32(badLoc.len)) == SsErrEngine and ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Estúdio")
  doAssert loadLocale(LocaleEn) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Studio")
  doAssert setLocale("pt-BR") == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Estúdio")
  doAssert setLocale("xx-YY") == SsErrEngine
  setup(MainJson, 1000.0'f32, 700.0'f32)
  doAssert ss_frame(16.0'f32) > 0'i32 and hasCmdText("Shapeshifter Studio") and setLocale("pt-BR") == SsErrEngine
proc testCoverageFixture() =
  setup(CoverageJson, 800.0'f32, 600.0'f32)
  var covId = "covList"
  var tiny = "x"
  doAssert ss_set_rows(nil, 0'i32, nil, 0'i32) == SsErrBadArg and ss_set_rows(ptrOf(covId), 0'i32, ptrOf(tiny), 1'i32) == SsErrBadArg
  doAssert ss_set_rows(ptrOf(covId), int32(covId.len), nil, 0'i32) == SsErrBadArg and ss_set_rows(ptrOf(covId), int32(covId.len), ptrOf(tiny), -1'i32) == SsErrBadArg
  doAssert ss_set_rows(ptrOf(covId), int32(covId.len), ptrOf(tiny), 0'i32) >= 0'i32
  doAssert rowsSet("covList", "Alpha\nBé\nGamma") == 3'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert hasCmdText("Alpha") and hasCmdText("Bé") and hasCmdText("Gamma") and cmdStreamHash() == ExpectedCovHash
  let listIdx = a11yIndex("covList")
  var lv: array[SsA11yFloats.int, float32]
  doAssert listIdx >= 0 and a11yTextAt(listIdx, 1'i32) == "__root__" and ss_a11y_at(listIdx, cast[ptr float32](addr lv[0]), SsA11yFloats) == 10'i32 and int32(lv[0]) == K.list and a11yTextAt(listIdx, 3'i32) == "3 items"
  let nCmds = ss_drawcmd_count(); doAssert nCmds > 0'i32
  var fbuf: array[40, float32]
  for k in 0 ..< fbuf.len: fbuf[k] = -99.0'f32
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr fbuf[0]), 2'i32) == 36'i32 and fbuf[2] == -99.0'f32
  doAssert ss_drawcmd_at(0'i32, cast[ptr float32](addr fbuf[0]), 36'i32) == 36'i32 and fbuf[36] == -99.0'f32 and ss_drawcmd_at(0'i32, cast[ptr float32](addr fbuf[0]), 40'i32) == 36'i32 and fbuf[36] == -99.0'f32
  doAssert ss_drawcmd_at(0'i32, nil, 36'i32) == 36'i32 and ss_drawcmd_at(nCmds, nil, 0'i32) == SsErrBadArg
  let (pathIdx, gradIdx, imageIdx) = (findCmd(K.path), findCmd(K.grad), findCmd(K.img))
  doAssert pathIdx >= 0 and gradIdx >= 0 and imageIdx >= 0 and cmdTextAt(imageIdx) == "tinyPng"
  doAssert ss_drawcmd_path(pathIdx, nil, 0'i32) == 6'i32 and ss_drawcmd_grad(gradIdx, nil, 0'i32) == 15'i32 and ss_drawcmd_path(imageIdx, nil, 0'i32) == SsErrBadArg and ss_drawcmd_grad(pathIdx, nil, 0'i32) == SsErrBadArg
  doAssert ss_drawcmd_path(pathIdx, nil, 99'i32) == 6'i32 and ss_drawcmd_grad(gradIdx, nil, 99'i32) == 15'i32
  var pb: array[8, float32]
  for k in 0 ..< pb.len: pb[k] = -77.0'f32
  doAssert ss_drawcmd_path(pathIdx, cast[ptr float32](addr pb[0]), 2'i32) == 6'i32 and pb[1] != -77.0'f32 and pb[2] == -77.0'f32
  var gb: array[20, float32]
  doAssert ss_drawcmd_grad(gradIdx, cast[ptr float32](addr gb[0]), 20'i32) == 15'i32 and int32(gb[4]) == 2'i32
  doAssert ss_pointer(428.0'f32, 238.0'f32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.focus, "covInput")
  doAssert ss_pointer(428.0'f32, 238.0'f32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.click, "covInput")
  let ci = a11yIndex("covInput")
  doAssert ci >= 0 and focusedA11yId() == "covInput" and typeText("日本語") == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert a11yTextAt(ci, 3'i32) == "日本語" and hasCmdText("日本語")
  doAssert ss_pointer(470.0'f32, 20.0'f32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  let selIdx = eventIndex(K.listSel, "covList")
  doAssert selIdx >= 0 and a11yTextAt(listIdx, 3'i32) == "Alpha"
  var evVals: array[SsEventFloats.int, float32]
  doAssert ss_event_at(selIdx, cast[ptr float32](addr evVals[0]), SsEventFloats) == 9'i32 and int32(evVals[0]) == K.listSel and int32(evVals[1]) == 0'i32
  var evSmall: array[12, float32]
  for k in 0 ..< evSmall.len: evSmall[k] = -55.0'f32
  doAssert ss_event_at(selIdx, cast[ptr float32](addr evSmall[0]), 2'i32) == 9'i32 and evSmall[1] == 0.0'f32 and evSmall[2] == -55.0'f32
  doAssert ss_event_at(selIdx, nil, 9'i32) == 9'i32 and ss_event_target(selIdx, nil, 99'i32) == 7'i32 and ss_event_payload(selIdx, nil, 99'i32) == 0'i32
  var tb: array[10, uint8]
  for k in 0 ..< tb.len: tb[k] = 0x33'u8
  doAssert ss_event_target(selIdx, cast[ptr uint8](addr tb[0]), 1'i32) == 7'i32 and char(tb[0]) == 'c' and tb[1] == 0x33'u8
  doAssert ss_pointer(470.0'f32, 20.0'f32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.click, "covList")
  doAssert ss_event_count() > 0'i32 and ss_event_at(ss_event_count(), nil, 0'i32) == SsErrBadArg
  doAssert ss_a11y_at(listIdx, nil, 10'i32) == 10'i32 and a11yTextAt(listIdx, 2'i32).len > 0 and a11yTextAt(listIdx, 4'i32) == "" and ss_a11y_id(listIdx, nil, 99'i32) == 7'i32
  var ab: array[10, uint8]
  for k in 0 ..< ab.len: ab[k] = 0x44'u8
  doAssert ss_a11y_id(listIdx, cast[ptr uint8](addr ab[0]), 1'i32) == 7'i32 and char(ab[0]) == 'c' and ab[1] == 0x44'u8
  doAssert ss_a11y_count() > 0'i32 and ss_a11y_at(ss_a11y_count(), nil, 0'i32) == SsErrBadArg and ss_a11y_parent(0'i32, nil, 99'i32) == 0'i32
  setup(CoverageJson, 800.0'f32, 600.0'f32)
  var rows20 = ""
  for r in 0 ..< 20:
    if r > 0: rows20.add("\n")
    rows20.add("Row " & $r)
  doAssert rowsSet("covList", rows20) == 20'i32 and ss_frame(0.0'f32) > 0'i32 and hasCmdText("Row 0") and not hasCmdText("Row 19")
  doAssert a11yTextAt(a11yIndex("covList"), 3'i32) == "20 items"
  doAssert ss_pointer(470.0'f32, 100.0'f32, 0'i32) == 0'i32 and ss_frame(0.0'f32) > 0'i32 and ss_wheel(-1.0'f32) == 0'i32 and ss_frame(0.0'f32) > 0'i32
  doAssert not hasCmdText("Row 0") and hasCmdText("Row 3") and hasCmdText("Row 8") and not hasCmdText("Row 9")
  let wheelHash = cmdStreamHash()
  doAssert ss_frame(0.0'f32) > 0'i32 and cmdStreamHash() == wheelHash
  setup(CoverageJson, 800.0'f32, 600.0'f32)
  doAssert rowsSet("covList", rows20) == 20'i32 and ss_frame(0.0'f32) > 0'i32
  doAssert ss_pointer(470.0'f32, 100.0'f32, 0'i32) == 0'i32 and ss_frame(0.0'f32) > 0'i32 and ss_wheel(-0.5'f32) == 0'i32 and ss_wheel(-0.5'f32) == 0'i32
  doAssert ss_frame(0.0'f32) > 0'i32 and cmdStreamHash() == wheelHash
proc testSpriteAndOverlays() =
  setup(SpriteJson, 1000.0'f32, 700.0'f32)
  doAssert ss_asset_count() == 1'i32 and assetTextAt(0'i32, 0'i32) == "img_sprite_0" and assetTextAt(1'i32, 0'i32) == "image/png"
  doAssert assetTextAt(2'i32, 0'i32).len == 104 and assetTextAt(2'i32, 0'i32).startsWith("iVBORw0KGgo")
  doAssert ss_asset_id(0'i32, nil, 99'i32) == 12'i32 and ss_asset_mime(0'i32, nil, 99'i32) == 9'i32 and ss_asset_b64(0'i32, nil, 999'i32) == 104'i32
  doAssert ss_asset_id(0'i32, nil, 0'i32) == 12'i32 and ss_asset_id(1'i32, nil, 0'i32) == SsErrBadArg and ss_asset_id(-1'i32, nil, 0'i32) == SsErrBadArg
  var ab: array[16, uint8]
  for k in 0 ..< ab.len: ab[k] = 0x66'u8
  doAssert ss_asset_id(0'i32, cast[ptr uint8](addr ab[0]), 0'i32) == 12'i32 and ab[0] == 0x66'u8
  doAssert ss_asset_id(0'i32, cast[ptr uint8](addr ab[0]), 1'i32) == 12'i32 and char(ab[0]) == 'i' and ab[1] == 0x66'u8
  doAssert ss_asset_id(0'i32, cast[ptr uint8](addr ab[0]), 16'i32) == 12'i32 and char(ab[11]) == '0' and ab[12] == 0x66'u8
  var b64: array[120, uint8]
  for k in 0 ..< b64.len: b64[k] = 0x77'u8
  doAssert ss_asset_b64(0'i32, cast[ptr uint8](addr b64[0]), 120'i32) == 104'i32 and b64[103] != 0x77'u8 and b64[104] == 0x77'u8
  setup(Phase8Json, 1200.0'f32, 800.0'f32); doAssert ss_frame(16.0'f32) > 0'i32
  let h1 = cmdStreamHash()
  for _ in 0 ..< 5: doAssert ss_frame(16.0'f32) > 0'i32
  doAssert cmdStreamHash() != h1 and a11yIndex("confirmModal") < 0
  doAssert ss_pointer(95.0'f32, 40.0'f32, 1'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32
  doAssert ss_pointer(95.0'f32, 40.0'f32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.ovOpen, "confirmModal")
  let ovIdx = a11yIndex("confirmModal")
  var ovVals: array[SsA11yFloats.int, float32]
  doAssert ovIdx >= 0 and ss_a11y_at(ovIdx, cast[ptr float32](addr ovVals[0]), SsA11yFloats) == 10'i32 and int32(ovVals[0]) == K.dialog
  doAssert ss_key(K.esc, 0'i32, 0'i32) == 0'i32 and ss_frame(16.0'f32) > 0'i32 and hasEvent(K.ovClose, "confirmModal") and a11yIndex("confirmModal") < 0
  proc phase8Hash(d1, d2: float32): uint64 =
    setup(Phase8Json, 1200.0'f32, 800.0'f32)
    doAssert ss_frame(16.0'f32) > 0'i32 and ss_frame(d1) > 0'i32 and ss_frame(d2) > 0'i32
    cmdStreamHash()
  doAssert phase8Hash(16.0'f32, 16.0'f32) != phase8Hash(0.0'f32, 0.0'f32)
  doAssert phase8Hash(NaN, 0.0'f32) == phase8Hash(0.0'f32, 0.0'f32) and phase8Hash(-1.0'f32, 0.0'f32) == phase8Hash(0.0'f32, 0.0'f32)
  doAssert phase8Hash(100000.0'f32, 0.0'f32) == phase8Hash(1000.0'f32, 0.0'f32)
  setup(MainJson, 0.0'f32, 0.0'f32); doAssert ss_frame(16.0'f32) >= 0'i32
  doAssert ss_reset() == 0'i32 and ss_asset_count() == 0'i32 and ss_frame(16.0'f32) == SsErrNoScreen and ss_drawcmd_count() == 0'i32 and ss_a11y_count() == 0'i32
proc main() =
  testErrors()
  testMainFixture()
  testCoverageFixture()
  testSpriteAndOverlays()
  echo "tools/abi_stress.nim passed (errors/boundaries/UTF-8/events/a11y/i18n/overlays/hash)."
when isMainModule:
  main()
