## Wayland zwp_text_input_manager_v3 / zwp_text_input_v3 IME protocol client.
## Layer 3 (backends): imports wayland_abi, contracts/*, std/unicode ONLY.

import std/unicode
import contracts/[events, nodes]
import ./wayland_abi

const
  TiMgrGetTextInput* = 1'u32
  TiEnable* = 1'u32
  TiDisable* = 2'u32
  TiSetContentType* = 5'u32
  TiSetCursorRectangle* = 6'u32
  TiCommit* = 7'u32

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
  discard (data, obj, beforeLen, afterLen)

proc onTiDone(data, obj: pointer; serial: uint32) {.cdecl.} =
  discard obj; discard serial
  let wp = cast[WaylandPlatform](data)
  if wp == nil: return
  if wp.imeHasCommit and wp.imePendingCommit.len > 0:
    wp.keyQueue.add(TextInputEvent(
      textInput: wp.imePendingCommit,
      isComposing: false,
      shiftDown: wp.shiftHeld,
      ctrlDown: wp.ctrlHeld
    ))
    wp.redrawn = true
  if wp.imeHasPreedit:
    let runeCur = byteOffsetToRune(wp.imePendingPreedit, wp.imePendingCursorBytes)
    wp.keyQueue.add(TextInputEvent(
      composingText: wp.imePendingPreedit,
      composingCursor: runeCur,
      isComposing: wp.imePendingPreedit.len > 0,
      shiftDown: wp.shiftHeld,
      ctrlDown: wp.ctrlHeld
    ))
    wp.redrawn = true
  wp.imePendingPreedit = ""
  wp.imePendingCommit = ""
  wp.imePendingCursorBytes = 0'i32
  wp.imeHasPreedit = false
  wp.imeHasCommit = false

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
  ## Syncs zwp_text_input_v3 enabled state and cursor rectangle with the focused input node.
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
    return
  let r = nodes[foundIdx].rect
  let curRect = (x: int32(r.x), y: int32(r.y), w: max(1'i32, int32(r.w)), h: max(1'i32, int32(r.h)))
  if not wp.imeEnabled or wp.imeFocusedId != focusedId:
    discard wp.wlMarshal(wp.textInputObj, TiEnable, nil, tiVer, 0'u32, nil)
    var ctArgs = [wlArgU(0'u32), wlArgU(0'u32)] # content_hint=none, purpose=normal
    discard wp.wlMarshal(wp.textInputObj, TiSetContentType, nil, tiVer, 0'u32, addr ctArgs[0])
    var crArgs = [wlArgI(curRect.x), wlArgI(curRect.y), wlArgI(curRect.w), wlArgI(curRect.h)]
    discard wp.wlMarshal(wp.textInputObj, TiSetCursorRectangle, nil, tiVer, 0'u32, addr crArgs[0])
    discard wp.wlMarshal(wp.textInputObj, TiCommit, nil, tiVer, 0'u32, nil)
    discard wp.libs.wl.wlFlush(wp.dpy)
    wp.imeEnabled = true
    wp.imeFocusedId = focusedId
    wp.imeLastRect = curRect
  elif curRect != wp.imeLastRect:
    var crArgs = [wlArgI(curRect.x), wlArgI(curRect.y), wlArgI(curRect.w), wlArgI(curRect.h)]
    discard wp.wlMarshal(wp.textInputObj, TiSetCursorRectangle, nil, tiVer, 0'u32, addr crArgs[0])
    discard wp.wlMarshal(wp.textInputObj, TiCommit, nil, tiVer, 0'u32, nil)
    discard wp.libs.wl.wlFlush(wp.dpy)
    wp.imeLastRect = curRect
