## Wayland zwp_text_input_manager_v3 / zwp_text_input_v3 IME protocol client.
## Layer 3 (backends): imports wayland_abi, contracts/*, std/unicode ONLY.

import std/[strutils, unicode]
import contracts/[events, nodes]
import ./wayland_abi

const
  TiMgrGetTextInput* = 1'u32
  TiDestroy* = 0'u32
  TiEnable* = 1'u32
  TiDisable* = 2'u32
  TiSetSurroundingText* = 3'u32
  TiSetTextChangeCause* = 4'u32
  TiSetContentType* = 5'u32
  TiSetCursorRectangle* = 6'u32
  TiCommit* = 7'u32
  TiChangeCauseInputMethod* = 0'u32
  TiChangeCauseOther* = 1'u32
  TiHintCompletion* = 0x1'u32
  TiHintSpellcheck* = 0x2'u32
  TiHintSensitiveData* = 0x80'u32
  TiHintMultiline* = 0x200'u32
  TiPurposeNormal* = 0'u32
  TiPurposeNumber* = 3'u32
  TiPurposePhone* = 4'u32
  TiPurposeUrl* = 5'u32
  TiPurposeEmail* = 6'u32
  TiPurposePassword* = 8'u32
  TiMaxSurroundingBytes* = 4000

proc byteOffsetToRune*(s: string; byteOff: int32): int32 =
  ## Converts a UTF-8 byte offset (e.g. text-input-v3 preedit_string cursor)
  ## into a Unicode code-point (rune) index.
  if byteOff <= 0'i32 or s.len == 0:
    return 0'i32
  let limit = min(int(byteOff), s.len)
  var pos = 0
  var runes = 0'i32
  while pos < limit:
    let rl = runeLenAt(s, pos)
    if rl <= 0: break
    pos += rl
    inc runes
  result = runes

proc runeIdxToByteOffset*(s: string; runeIdx: int32): int32 =
  ## Converts a Unicode code-point index into a UTF-8 byte offset.
  if runeIdx <= 0'i32 or s.len == 0: return 0'i32
  var pos = 0
  var count = 0'i32
  while pos < s.len and count < runeIdx:
    let rl = runeLenAt(s, pos)
    if rl <= 0: break
    pos += rl
    inc count
  result = int32(pos)

proc buildSurroundingText*(text: string; caretRune, anchorRune: int32;
                           maxBytes = TiMaxSurroundingBytes): tuple[
                             text: string; cursorBytes, anchorBytes: int32] =
  ## Builds the zwp_text_input_v3 surrounding-text payload: UTF-8 bytes around
  ## the caret (<= maxBytes on rune boundaries) plus cursor/anchor byte offsets.
  let cap = max(4, maxBytes)
  let total = text.len
  if total <= cap:
    result.text = text
    result.cursorBytes = runeIdxToByteOffset(text, caretRune)
    result.anchorBytes = runeIdxToByteOffset(text, anchorRune)
    return
  let cur = int(runeIdxToByteOffset(text, caretRune))
  let anc = int(runeIdxToByteOffset(text, anchorRune))
  var startB = max(0, cur - cap div 2)
  while startB > 0 and startB < total and (uint8(text[startB]) and 0xC0'u8) == 0x80'u8:
    dec startB
  var endB = min(total, startB + cap)
  while endB > startB and endB < total and (uint8(text[endB]) and 0xC0'u8) == 0x80'u8:
    dec endB
  result.text = text[startB ..< endB]
  result.cursorBytes = int32(clamp(cur - startB, 0, result.text.len))
  result.anchorBytes = int32(clamp(anc - startB, 0, result.text.len))

proc bytesAroundCursorToRunes*(text: string; cursorBytes: int32;
                               beforeBytes, afterBytes: uint32): tuple[
                                 beforeRunes, afterRunes: int32] =
  ## Converts delete_surrounding_text byte lengths to rune counts for core key
  ## events (before = text before caret, after = text after caret).
  let c = clamp(int(cursorBytes), 0, text.len)
  let bLen = int(min(uint64(beforeBytes), uint64(c)))
  let aLen = int(min(uint64(afterBytes), uint64(text.len - c)))
  if bLen > 0:
    result.beforeRunes = max(0'i32,
      byteOffsetToRune(text, int32(c)) - byteOffsetToRune(text, int32(c - bLen)))
  if aLen > 0:
    result.afterRunes = max(0'i32,
      byteOffsetToRune(text, int32(c + aLen)) - byteOffsetToRune(text, int32(c)))

proc wlContentTypeFor*(node: InteractiveNode): tuple[hint, purpose: uint32] =
  ## Maps a focused editable node to text-input-v3 content hint/purpose.
  result = (0'u32, TiPurposeNormal)
  var hint = 0'u32
  if node.kind == nkTextArea: hint = hint or TiHintMultiline
  var purpose = TiPurposeNormal
  let role = node.a11yRole.toLowerAscii()
  if role == "password":
    hint = hint or TiHintSensitiveData; purpose = TiPurposePassword
  elif role == "email": purpose = TiPurposeEmail
  elif role == "url": purpose = TiPurposeUrl
  elif role in ["tel", "phone"]: purpose = TiPurposePhone
  elif role in ["number", "numeric"]: purpose = TiPurposeNumber
  elif role == "search": hint = hint or TiHintCompletion
  result = (hint, purpose)

proc initWlTextInputDescriptors*(libs: WaylandLibs) =
  ## Hand-built zwp_text_input_manager_v3 / zwp_text_input_v3 descriptors.
  if libs == nil: return
  if libs.textInput == nil:
    libs.textInput = TextInputLibs()
  let ti = libs.textInput
  ti.ifaceTextInputMgr = addr ti.ifaceTextInputMgrObj
  ti.ifaceTextInput = addr ti.ifaceTextInputObj
  ti.tiGetTypes = [addr ti.ifaceTextInputObj, libs.wl.ifaceSeat]
  let n0 = addr libs.xdg.xdgNullTypes[0]
  ti.tiMgrReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_text_input", signature: "no", types: addr ti.tiGetTypes[0]),
  ]
  ti.tiReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "enable", signature: "", types: n0),
    WlMessageObj(name: "disable", signature: "", types: n0),
    WlMessageObj(name: "set_surrounding_text", signature: "sii", types: n0),
    WlMessageObj(name: "set_text_change_cause", signature: "u", types: n0),
    WlMessageObj(name: "set_content_type", signature: "uu", types: n0),
    WlMessageObj(name: "set_cursor_rectangle", signature: "iiii", types: n0),
    WlMessageObj(name: "commit", signature: "", types: n0),
  ]
  ti.tiEv = @[
    WlMessageObj(name: "enter", signature: "o", types: n0),
    WlMessageObj(name: "leave", signature: "o", types: n0),
    WlMessageObj(name: "preedit_string", signature: "?sii", types: n0),
    WlMessageObj(name: "commit_string", signature: "?s", types: n0),
    WlMessageObj(name: "delete_surrounding_text", signature: "uu", types: n0),
    WlMessageObj(name: "done", signature: "u", types: n0),
  ]
  ti.ifaceTextInputMgrObj = WlInterfaceObj(
    name: "zwp_text_input_manager_v3", version: 1,
    methodCount: cint(ti.tiMgrReq.len), methods: addr ti.tiMgrReq[0],
    eventCount: 0, events: nil)
  ti.ifaceTextInputObj = WlInterfaceObj(
    name: "zwp_text_input_v3", version: 1,
    methodCount: cint(ti.tiReq.len), methods: addr ti.tiReq[0],
    eventCount: cint(ti.tiEv.len), events: addr ti.tiEv[0])

proc onTiEnter(data, obj, surf: pointer) {.cdecl.} =
  discard obj; discard surf
  let wp = cast[WaylandPlatform](data)
  if wp != nil: wp.imeActiveSurface = true

proc onTiLeave(data, obj, surf: pointer) {.cdecl.} =
  discard obj; discard surf
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.imeActiveSurface = false
  wp.imeEnabled = false
  wp.imePendingPreedit = ""
  wp.imePendingCommit = ""
  wp.imeHasPreedit = false
  wp.imeHasCommit = false
  wp.imeHasDelete = false
  wp.imeDeleteBefore = 0'u32
  wp.imeDeleteAfter = 0'u32
  wp.imeSurroundingSet = false

proc onTiPreedit(data, obj: pointer; text: cstring; curBegin, curEnd: int32) {.cdecl.} =
  discard obj; discard curEnd
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.imePendingPreedit = if text != nil: $text else: ""
  wp.imePendingCursorBytes = curBegin
  wp.imeHasPreedit = true

proc onTiCommitStr(data, obj: pointer; text: cstring) {.cdecl.} =
  discard obj
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.imePendingCommit = if text != nil: $text else: ""
  wp.imeHasCommit = true

proc onTiDeleteSurr(data, obj: pointer; beforeLen, afterLen: uint32) {.cdecl.} =
  discard obj
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  wp.imeHasDelete = true
  wp.imeDeleteBefore = beforeLen
  wp.imeDeleteAfter = afterLen

proc onTiDone(data, obj: pointer; serial: uint32) {.cdecl.} =
  discard obj; discard serial
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  var emitted = false
  if wp.imeHasDelete:
    var beforeBytes = wp.imeDeleteBefore
    ## With an active preedit, before_length starts at the preedit begin.
    if wp.imeHasPreedit and wp.imePendingPreedit.len > 0:
      let preLen = uint32(wp.imePendingPreedit.len)
      beforeBytes = if beforeBytes > preLen: beforeBytes - preLen else: 0'u32
    let (bR, aR) = bytesAroundCursorToRunes(wp.imeSurrounding, wp.imeCursorBytes,
                                            beforeBytes, wp.imeDeleteAfter)
    for _ in 0 ..< min(int(bR), 512):
      wp.keyQueue.add(TextInputEvent(keyAction: kaBackspace, shiftDown: wp.shiftHeld,
                                     ctrlDown: wp.ctrlHeld, altDown: wp.altHeld,
                                     superDown: wp.superHeld))
      emitted = true
    for _ in 0 ..< min(int(aR), 512):
      wp.keyQueue.add(TextInputEvent(keyAction: kaDelete, shiftDown: wp.shiftHeld,
                                     ctrlDown: wp.ctrlHeld, altDown: wp.altHeld,
                                     superDown: wp.superHeld))
      emitted = true
  if wp.imeHasCommit and wp.imePendingCommit.len > 0:
    wp.keyQueue.add(TextInputEvent(
      textInput: wp.imePendingCommit,
      isComposing: false,
      shiftDown: wp.shiftHeld,
      ctrlDown: wp.ctrlHeld,
      altDown: wp.altHeld,
      superDown: wp.superHeld
    ))
    emitted = true
  if wp.imeHasPreedit:
    let runeCur = byteOffsetToRune(wp.imePendingPreedit, wp.imePendingCursorBytes)
    wp.keyQueue.add(TextInputEvent(
      composingText: wp.imePendingPreedit,
      composingCursor: runeCur,
      isComposing: wp.imePendingPreedit.len > 0,
      shiftDown: wp.shiftHeld,
      ctrlDown: wp.ctrlHeld,
      altDown: wp.altHeld,
      superDown: wp.superHeld
    ))
    emitted = true
  if emitted:
    wp.redrawn = true
    wp.imeCauseInputMethod = true
  wp.imePendingPreedit = ""
  wp.imePendingCommit = ""
  wp.imePendingCursorBytes = 0'i32
  wp.imeHasPreedit = false
  wp.imeHasCommit = false
  wp.imeHasDelete = false
  wp.imeDeleteBefore = 0'u32
  wp.imeDeleteAfter = 0'u32

proc ensureWlTextInput*(wp: WaylandPlatform) =
  if wp == nil or wp.textInputMgr == nil or wp.textInputObj != nil or wp.seat == nil:
    return
  if wp.libs.textInput == nil: return
  var args = [wlArgP(nil), wlArgP(wp.seat)]
  wp.textInputObj = wp.wlMarshal(wp.textInputMgr, TiMgrGetTextInput,
    wp.libs.textInput.ifaceTextInput, wp.libs.wl.wlProxyVersion(wp.textInputMgr), 0'u32, addr args[0])
  if wp.textInputObj != nil:
    wp.tiL = ZwpTextInputV3Listener(
      enter: onTiEnter,
      leave: onTiLeave,
      preeditString: onTiPreedit,
      commitString: onTiCommitStr,
      deleteSurroundingText: onTiDeleteSurr,
      done: onTiDone
    )
    discard wp.libs.wl.wlAddListener(wp.textInputObj, addr wp.tiL, cast[pointer](wp))

proc wlBindTextInputManager*(wp: WaylandPlatform; name, ver: uint32) =
  if wp == nil or wp.libs.textInput == nil: return
  let v = min(ver, 1'u32)
  var args = [wlArgU(name), wlArgS(wp.libs.textInput.ifaceTextInputMgr.name), wlArgU(v), wlArgP(nil)]
  wp.textInputMgr = wp.wlMarshal(wp.reg, WlRegistryBind, wp.libs.textInput.ifaceTextInputMgr, v, 0'u32, addr args[0])
  ensureWlTextInput(wp)

proc syncWaylandIme*(wp: WaylandPlatform; focusedId: string; nodes: openArray[InteractiveNode]) =
  ## Syncs zwp_text_input_v3 enable/disable, surrounding text, change cause,
  ## content purpose/hint, cursor rectangle, and commit state.
  if wp == nil or wp.textInputObj == nil: return
  let tiVer = wp.libs.wl.wlProxyVersion(wp.textInputObj)
  var foundIdx = -1
  if focusedId.len > 0:
    for i in 0 .. nodes.high:
      if nodes[i].id == focusedId and nodes[i].kind in {nkTextInput, nkTextArea}:
        foundIdx = i; break
  if foundIdx < 0:
    if wp.imeEnabled:
      discard wp.wlMarshal(wp.textInputObj, TiDisable, nil, tiVer, 0'u32, nil)
      discard wp.wlMarshal(wp.textInputObj, TiCommit, nil, tiVer, 0'u32, nil)
      discard wp.libs.wl.wlFlush(wp.dpy)
      wp.imeEnabled = false
      wp.imeFocusedId = ""
      wp.imeSurroundingSet = false
    return
  let node = nodes[foundIdx]
  let r = node.rect
  let curRect = (x: int32(r.x), y: int32(r.y), w: max(1'i32, int32(r.w)), h: max(1'i32, int32(r.h)))
  let anchorRune = if node.selectionAnchor != node.caretRuneIdx: node.selectionAnchor
                   else: node.caretRuneIdx
  let sur = buildSurroundingText(node.text, node.caretRuneIdx, anchorRune)
  let (hint, purpose) = wlContentTypeFor(node)
  let newlyEnabled = not wp.imeEnabled or wp.imeFocusedId != focusedId
  if newlyEnabled:
    discard wp.wlMarshal(wp.textInputObj, TiEnable, nil, tiVer, 0'u32, nil)
    wp.imeSurroundingSet = false
    wp.imeLastRect = (x: low(int32), y: low(int32), w: low(int32), h: low(int32))
    wp.imeEnabled = true
    wp.imeFocusedId = focusedId
  var needCommit = newlyEnabled
  if not wp.imeSurroundingSet or wp.imeSurrounding != sur.text or
     wp.imeCursorBytes != sur.cursorBytes or wp.imeAnchorBytes != sur.anchorBytes:
    var stArgs = [wlArgS(sur.text.cstring), wlArgI(sur.cursorBytes), wlArgI(sur.anchorBytes)]
    discard wp.wlMarshal(wp.textInputObj, TiSetSurroundingText, nil, tiVer, 0'u32, addr stArgs[0])
    let cause = if wp.imeCauseInputMethod: TiChangeCauseInputMethod else: TiChangeCauseOther
    var causeArgs = [wlArgU(cause)]
    discard wp.wlMarshal(wp.textInputObj, TiSetTextChangeCause, nil, tiVer, 0'u32, addr causeArgs[0])
    wp.imeCauseInputMethod = false
    wp.imeSurrounding = sur.text
    wp.imeCursorBytes = sur.cursorBytes
    wp.imeAnchorBytes = sur.anchorBytes
    wp.imeSurroundingSet = true
    needCommit = true
  if newlyEnabled or wp.imeHint != hint or wp.imePurpose != purpose:
    var ctArgs = [wlArgU(hint), wlArgU(purpose)]
    discard wp.wlMarshal(wp.textInputObj, TiSetContentType, nil, tiVer, 0'u32, addr ctArgs[0])
    wp.imeHint = hint
    wp.imePurpose = purpose
    needCommit = true
  if newlyEnabled or curRect != wp.imeLastRect:
    var crArgs = [wlArgI(curRect.x), wlArgI(curRect.y), wlArgI(curRect.w), wlArgI(curRect.h)]
    discard wp.wlMarshal(wp.textInputObj, TiSetCursorRectangle, nil, tiVer, 0'u32, addr crArgs[0])
    wp.imeLastRect = curRect
    needCommit = true
  if needCommit:
    discard wp.wlMarshal(wp.textInputObj, TiCommit, nil, tiVer, 0'u32, nil)
    discard wp.libs.wl.wlFlush(wp.dpy)
