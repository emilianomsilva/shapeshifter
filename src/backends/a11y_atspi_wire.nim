## AT-SPI2 D-Bus wire argument builders and object-event helpers.
## Layer 3 (backends): imports sibling backends ONLY.

import ./a11y_atspi_dbus

proc appendString*(e: AtspiExporter; msg: pointer; s: string): bool =
  let append = sym[DbusAppendArgsFn](e, "dbus_message_append_args")
  if append == nil: return false
  var v = s.cstring
  append(msg, DbusTypeString, addr v, DbusTypeInvalid) != 0

proc appendInt32*(e: AtspiExporter; msg: pointer; v: int32): bool =
  let append = sym[DbusAppendArgsFn](e, "dbus_message_append_args")
  if append == nil: return false
  var x = v
  append(msg, DbusTypeInt32, addr x, DbusTypeInvalid) != 0

proc appendRef*(e: AtspiExporter; msg: pointer; busName, path: string): bool =
  ## Appends one (so) struct via the opaque iterator API.
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, sub: DbusIter
  var bn = busName.cstring
  var op = path.cstring
  if iterAppend(msg, addr top) == 0'u32: return false
  if iterOpen(addr top, DbusTypeStruct, nil, addr sub) == 0'u32: return false
  discard iterBasic(addr sub, DbusTypeString, addr bn)
  discard iterBasic(addr sub, DbusTypeObjectPath, addr op)
  discard iterClose(addr top, addr sub)
  true

proc appendChildren*(e: AtspiExporter; msg: pointer; childPaths: seq[string]): bool =
  ## Appends an a(so) array of child accessible references.
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, arr: DbusIter
  if iterAppend(msg, addr top) == 0'u32: return false
  if iterOpen(addr top, DbusTypeArray, "(so)".cstring, addr arr) == 0'u32: return false
  var bn = e.uniqueName.cstring
  for p in childPaths:
    var st: DbusIter
    var op = p.cstring
    if iterOpen(addr arr, DbusTypeStruct, nil, addr st) == 0'u32: continue
    discard iterBasic(addr st, DbusTypeString, addr bn)
    discard iterBasic(addr st, DbusTypeObjectPath, addr op)
    discard iterClose(addr arr, addr st)
  discard iterClose(addr top, addr arr)
  true

proc appendStringArray*(e: AtspiExporter; msg: pointer; values: seq[string]): bool =
  ## Appends an `as` array of strings.
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, arr: DbusIter
  if iterAppend(msg, addr top) == 0'u32: return false
  if iterOpen(addr top, DbusTypeArray, "s".cstring, addr arr) == 0'u32: return false
  for v in values:
    var sv = v.cstring
    discard iterBasic(addr arr, DbusTypeString, addr sv)
  discard iterClose(addr top, addr arr)
  true

proc appendInts4*(e: AtspiExporter; msg: pointer; a, b, c, d: int32): bool =
  ## Appends one (iiii) struct (Component.GetExtents).
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, st: DbusIter
  var vals = [a, b, c, d]
  if iterAppend(msg, addr top) == 0'u32 or iterOpen(addr top, DbusTypeStruct, nil, addr st) == 0'u32: return false
  for i in 0 .. 3: discard iterBasic(addr st, DbusTypeInt32, addr vals[i])
  iterClose(addr top, addr st) != 0'u32

proc appendInts2*(e: AtspiExporter; msg: pointer; a, b: int32): bool =
  ## Appends one (ii) struct (Component.GetPosition/GetSize).
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, st: DbusIter
  var vals = [a, b]
  if iterAppend(msg, addr top) == 0'u32 or iterOpen(addr top, DbusTypeStruct, nil, addr st) == 0'u32: return false
  for i in 0 .. 1: discard iterBasic(addr st, DbusTypeInt32, addr vals[i])
  iterClose(addr top, addr st) != 0'u32

proc appendBool*(e: AtspiExporter; msg: pointer; v: bool): bool =
  let append = sym[DbusAppendArgsFn](e, "dbus_message_append_args")
  if append == nil: return false
  var b: uint32 = (if v: 1'u32 else: 0'u32)
  append(msg, DbusTypeBool, addr b, DbusTypeInvalid) != 0

proc appendActions*(e: AtspiExporter; msg: pointer; actions: seq[(string, string, string)]): bool =
  ## Appends an a(sss) action array.
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var top, arr: DbusIter
  if iterAppend(msg, addr top) == 0'u32 or iterOpen(addr top, DbusTypeArray, "(sss)".cstring, addr arr) == 0'u32: return false
  for (name, desc, key) in actions:
    var st: DbusIter
    var n = name.cstring; var d = desc.cstring; var k = key.cstring
    if iterOpen(addr arr, DbusTypeStruct, nil, addr st) == 0'u32: continue
    discard iterBasic(addr st, DbusTypeString, addr n)
    discard iterBasic(addr st, DbusTypeString, addr d)
    discard iterBasic(addr st, DbusTypeString, addr k)
    discard iterClose(addr arr, addr st)
  iterClose(addr top, addr arr) != 0'u32

proc beginEvent*(e: AtspiExporter; sig: pointer; it: ptr DbusIter): bool =
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_init_append")
  if iterAppend == nil: return false
  iterAppend(sig, it) != 0'u32

proc putStr*(e: AtspiExporter; it: ptr DbusIter; v: string): bool =
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  if iterBasic == nil: return false
  var s = v.cstring
  iterBasic(it, DbusTypeString, addr s) != 0'u32

proc putI32*(e: AtspiExporter; it: ptr DbusIter; v: int32): bool =
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  if iterBasic == nil: return false
  var x = v
  iterBasic(it, DbusTypeInt32, addr x) != 0'u32

proc putVariantI32*(e: AtspiExporter; it: ptr DbusIter; v: int32): bool =
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterOpen == nil or iterClose == nil: return false
  var sub: DbusIter
  if iterOpen(it, cint('v'), "i".cstring, addr sub) == 0'u32: return false
  discard e.putI32(addr sub, v)
  iterClose(it, addr sub) != 0'u32

proc putVariantRef*(e: AtspiExporter; it: ptr DbusIter; busName, path: string): bool =
  ## Variant holding one (so) accessible reference.
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterBasic = sym[proc (it: pointer; typ: cint; value: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_append_basic")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterOpen == nil or iterBasic == nil or iterClose == nil: return false
  var varC, st: DbusIter
  if iterOpen(it, cint('v'), "(so)".cstring, addr varC) == 0'u32: return false
  if iterOpen(addr varC, DbusTypeStruct, nil, addr st) == 0'u32: return false
  var bn = busName.cstring
  var op = path.cstring
  discard iterBasic(addr st, DbusTypeString, addr bn)
  discard iterBasic(addr st, DbusTypeObjectPath, addr op)
  discard iterClose(addr varC, addr st)
  iterClose(it, addr varC) != 0'u32

proc putEmptyDict*(e: AtspiExporter; it: ptr DbusIter): bool =
  ## Appends an empty a{sv} properties dictionary.
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_open_container")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](e, "dbus_message_iter_close_container")
  if iterOpen == nil or iterClose == nil: return false
  var sub: DbusIter
  if iterOpen(it, DbusTypeArray, "{sv}".cstring, addr sub) == 0'u32: return false
  iterClose(it, addr sub) != 0'u32

proc sendSignal*(e: AtspiExporter; sig: pointer) =
  let send = sym[proc (conn, msg: pointer; serial: ptr uint32): uint32 {.cdecl.}](e, "dbus_connection_send")
  let flushFn = sym[proc (conn: pointer) {.cdecl.}](e, "dbus_connection_flush")
  if send != nil:
    var serial: uint32
    discard send(e.conn, sig, addr serial)
    if flushFn != nil: flushFn(e.conn)
  let unref = sym[proc (msg: pointer) {.cdecl.}](e, "dbus_message_unref")
  if sig != nil and unref != nil: unref(sig)

proc newEventSignal*(e: AtspiExporter; path, eventName: string): pointer =
  let newSig = sym[proc (path, iface, name: cstring): pointer {.cdecl.}](e, "dbus_message_new_signal")
  if newSig == nil: return nil
  newSig(path.cstring, "org.a11y.atspi.Event.Object".cstring, eventName.cstring)

proc errorReply*(e: AtspiExporter; msg: pointer; name, text: string): pointer =
  let newErr = sym[proc (msg: pointer; name, message: cstring): pointer {.cdecl.}](e, "dbus_message_new_error")
  if newErr == nil: return nil
  newErr(msg, name.cstring, text.cstring)
