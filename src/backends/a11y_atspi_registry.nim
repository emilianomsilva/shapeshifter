## AT-SPI2 registry event-listener registration over raw libdbus
## (org.a11y.atspi.Registry.RegisterEvent). Layer 3 (backends):
## imports std/[dynlib] ONLY.

import std/dynlib

const
  DbusTypeString = cint('s')
  DbusTypeArray = cint('a')
  DbusTypeInvalid = cint('\0')

type
  DbusErrorObj = object
    name, msg: cstring
    dummy1: cuint
    dummy2: pointer

  DbusIter = object
    ## Opaque iterator storage: libdbus treats it as opaque, so a buffer
    ## larger than the real struct (pointer-aligned) is safe.
    alignPtr: pointer
    pad: array[63, byte]

proc sym[T](lib: LibHandle; name: string): T {.inline.} =
  if lib == nil: return nil
  cast[T](lib.symAddr(name))

proc appendString(lib: LibHandle; msg: pointer; v: string): bool =
  let append = sym[proc (msg: pointer; firstArgType: cint): cint {.cdecl, varargs.}](lib, "dbus_message_append_args")
  if append == nil: return false
  var s = v.cstring
  append(msg, DbusTypeString, addr s, DbusTypeInvalid) != 0

proc appendEmptyStringArray(lib: LibHandle; msg: pointer): bool =
  ## Appends an empty `as` (no properties requested).
  let iterAppend = sym[proc (msg, it: pointer): uint32 {.cdecl.}](lib, "dbus_message_iter_init_append")
  let iterOpen = sym[proc (it: pointer; typ: cint; contained: cstring; sub: pointer): uint32 {.cdecl.}](lib, "dbus_message_iter_open_container")
  let iterClose = sym[proc (it: pointer; sub: pointer): uint32 {.cdecl.}](lib, "dbus_message_iter_close_container")
  if iterAppend == nil or iterOpen == nil or iterClose == nil: return false
  var top, arr: DbusIter
  if iterAppend(msg, addr top) == 0'u32: return false
  if iterOpen(addr top, DbusTypeArray, "s".cstring, addr arr) == 0'u32: return false
  iterClose(addr top, addr arr) != 0'u32

proc registryRegisterEvent*(lib: LibHandle; conn: pointer; busName, eventName: string): bool =
  ## Registers this connection as an AT-SPI2 event listener. Returns false
  ## when not connected, libdbus lacks a symbol, or the registry replies
  ## with a D-Bus error.
  if lib == nil or conn == nil or busName.len == 0: return false
  let newCall = sym[proc (dest, path, iface, member: cstring): pointer {.cdecl.}](lib, "dbus_message_new_method_call")
  let sendReply = sym[proc (conn, msg: pointer; timeout: int32; err: pointer): pointer {.cdecl.}](lib, "dbus_connection_send_with_reply_and_block")
  let unref = sym[proc (msg: pointer) {.cdecl.}](lib, "dbus_message_unref")
  let errInit = sym[proc (err: pointer) {.cdecl.}](lib, "dbus_error_init")
  let errFree = sym[proc (err: pointer) {.cdecl.}](lib, "dbus_error_free")
  if newCall == nil or sendReply == nil: return false
  let msg = newCall("org.a11y.atspi.Registry".cstring, "/org/a11y/atspi/registry".cstring,
                    "org.a11y.atspi.Registry".cstring, "RegisterEvent".cstring)
  if msg == nil: return false
  defer: (if unref != nil: unref(msg))
  if not appendString(lib, msg, eventName): return false
  if not appendEmptyStringArray(lib, msg): return false
  if not appendString(lib, msg, busName): return false
  var err = DbusErrorObj()
  if errInit != nil: errInit(addr err)
  let reply = sendReply(conn, msg, 5000'i32, addr err)
  if errFree != nil: errFree(addr err)
  if reply != nil:
    ## A D-Bus error reply is still a message: only METHOD_RETURN counts.
    let getType = sym[proc (msg: pointer): cint {.cdecl.}](lib, "dbus_message_get_type")
    result = getType == nil or getType(reply) == 2'i32
    if unref != nil: unref(reply)
