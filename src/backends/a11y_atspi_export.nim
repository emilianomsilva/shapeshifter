## AT-SPI2 accessible-object export over the accessibility bus
## (org.a11y.atspi.Accessible / Application / Component dispatch).
## Pure-Nim libdbus dynlib usage; objects are registered on a private
## connection to the AT-SPI2 bus and served through the a11y_atspi projection.
## Layer 3 (backends): imports contracts/*, sibling backends and std/* ONLY.

import std/dynlib
import contracts/os_types
import ./[a11y_atspi, a11y_atspi_dbus, a11y_atspi_registry, a11y_atspi_wire,
          a11y_atspi_xml]

const
  AtspiRootPath = AtSpiRootPath
  AtspiNullPath = "/org/a11y/atspi/null"
  HandlerHandled = 0'i32
  HandlerNotHandled = 1'i32

proc initAtspiExporter*(lib: LibHandle = nil): AtspiExporter =
  ## Loads libdbus-1 (or reuses the bridge's handle) without connecting.
  var h = lib
  if h == nil: h = loadLib("libdbus-1.so.3")
  if h == nil: return nil
  AtspiExporter(lib: h)

proc emitStateChanged*(e: AtspiExporter; path, stateName: string; on: bool): bool
proc emitChildrenChanged*(e: AtspiExporter; path: string; added: bool;
                          index: int32; childPath: string): bool

proc setTree*(e: AtspiExporter; tree: A11yTree) =
  ## Projects the core a11y tree onto AT-SPI2 accessible objects and, when
  ## connected, emits focus/children AT-SPI2 events for the delta.
  if e == nil: return
  let old = e.tree
  e.tree = tree
  e.objects = projectA11yTree(tree)
  if e.conn == nil: return
  if tree.focusedId != old.focusedId:
    if old.focusedId.len > 0: discard e.emitStateChanged(a11yObjectPath(old.focusedId), "focused", false)
    if tree.focusedId.len > 0: discard e.emitStateChanged(a11yObjectPath(tree.focusedId), "focused", true)
  if tree.nodes.len != old.nodes.len:
    discard e.emitChildrenChanged(AtspiRootPath, tree.nodes.len > old.nodes.len, 0'i32,
                                  a11yObjectPath(if tree.nodes.len > 0: tree.nodes[0].id else: ""))

proc objectAt(e: AtspiExporter; path: string): AtSpiObject =
  for o in e.objects:
    if o.path == path: return o
  ## The registered root path serves the tree's root accessible.
  if path == AtspiRootPath and e.objects.len > 0: return e.objects[0]


proc newMethodCall*(e: AtspiExporter; path, iface, member: string): pointer =
  ## Builds a method-call message (also used by the headless dispatcher test).
  let newCall = sym[proc (dest, path, iface, member: cstring): pointer {.cdecl.}](e, "dbus_message_new_method_call")
  if newCall == nil: return nil
  let dest = if e.uniqueName.len > 0: e.uniqueName.cstring else: nil
  result = newCall(dest, path.cstring, iface.cstring, member.cstring)
  ## A reply needs a non-zero reply_serial: real calls get one from the bus,
  ## locally built test calls set it explicitly.
  let setSerial = sym[proc (msg: pointer; serial: uint32): uint32 {.cdecl.}](e, "dbus_message_set_serial")
  if result != nil and setSerial != nil: discard setSerial(result, 1'u32)

proc replyString*(e: AtspiExporter; msg: pointer): string =
  ## Reads the first string argument of a reply (test/debug helper).
  if msg == nil: return ""
  let getArgs = sym[DbusGetArgsFn](e, "dbus_message_get_args")
  if getArgs == nil: return ""
  var raw: cstring = nil
  if getArgs(msg, nil, DbusTypeString, addr raw, DbusTypeInvalid) != 0'u32 and raw != nil:
    result = $raw

proc unrefMsg*(e: AtspiExporter; msg: pointer) =
  let unref = sym[proc (msg: pointer) {.cdecl.}](e, "dbus_message_unref")
  if msg != nil and unref != nil: unref(msg)

proc emitStateChanged*(e: AtspiExporter; path, stateName: string; on: bool): bool =
  ## Emits org.a11y.atspi.Event.Object.StateChanged (siiva{sv}).
  if e == nil or e.conn == nil: return false
  let sig = e.newEventSignal(path, "StateChanged")
  if sig == nil: return false
  var it: DbusIter
  result = e.beginEvent(sig, addr it) and e.putStr(addr it, stateName) and
    e.putI32(addr it, 0'i32) and e.putI32(addr it, 0'i32) and
    e.putVariantI32(addr it, (if on: 1'i32 else: 0'i32)) and e.putEmptyDict(addr it)
  e.sendSignal(sig)

proc emitChildrenChanged*(e: AtspiExporter; path: string; added: bool;
                          index: int32; childPath: string): bool =
  ## Emits org.a11y.atspi.Event.Object.ChildrenChanged (siiva{sv}); the
  ## variant carries the affected child accessible reference.
  if e == nil or e.conn == nil: return false
  let sig = e.newEventSignal(path, "ChildrenChanged")
  if sig == nil: return false
  var it: DbusIter
  result = e.beginEvent(sig, addr it) and e.putStr(addr it, "children-changed") and
    e.putI32(addr it, (if added: 0'i32 else: 1'i32)) and e.putI32(addr it, index) and
    e.putVariantRef(addr it, e.uniqueName, childPath) and e.putEmptyDict(addr it)
  e.sendSignal(sig)

proc handleCall*(e: AtspiExporter; msg: pointer): pointer =
  ## Dispatches one AT-SPI2 method call and returns the reply message (or an
  ## error reply). Returns nil when the message is not a method call.
  if e == nil or msg == nil: return nil
  let getPath = sym[proc (msg: pointer): cstring {.cdecl.}](e, "dbus_message_get_path")
  let getIface = sym[proc (msg: pointer): cstring {.cdecl.}](e, "dbus_message_get_interface")
  let getMember = sym[proc (msg: pointer): cstring {.cdecl.}](e, "dbus_message_get_member")
  let newRet = sym[proc (msg: pointer): pointer {.cdecl.}](e, "dbus_message_new_method_return")
  if getPath == nil or getIface == nil or getMember == nil or newRet == nil: return nil
  let path = $getPath(msg)
  let iface = $getIface(msg)
  let member = $getMember(msg)
  let obj = e.objectAt(path)
  result = newRet(msg)
  if result == nil: return
  if iface == "org.freedesktop.DBus.Introspectable" and member == "Introspect":
    discard e.appendString(result, AtspiIntrospectionXml)
  elif iface == "org.a11y.atspi.Accessible":
    case member
    of "GetName": discard e.appendString(result, if obj.name.len > 0: obj.name else: e.tree.rootTitle)
    of "GetRoleName": discard e.appendString(result, obj.roleName)
    of "GetDescription": discard e.appendString(result, obj.hint)
    of "GetChildCount": discard e.appendInt32(result, int32(obj.childPaths.len))
    of "GetChildren": discard e.appendChildren(result, obj.childPaths)
    of "GetParent":
      let parentPath = if obj.parentPath == AtspiRootPath: AtspiNullPath else: obj.parentPath
      discard e.appendRef(result, e.uniqueName, parentPath)
    of "GetIndexInParent": discard e.appendInt32(result, 0'i32)
    of "GetInterfaces": discard e.appendStringArray(result, @[
      "org.a11y.atspi.Accessible", "org.a11y.atspi.Component"])
    else:
      e.unrefMsg(result); result = e.errorReply(msg, "org.freedesktop.DBus.Error.UnknownMethod", "Unknown method " & member)
  elif iface == "org.a11y.atspi.Component":
    case member
    of "GetExtents":
      discard e.appendInts4(result, int32(obj.rect.x), int32(obj.rect.y), int32(obj.rect.w), int32(obj.rect.h))
    of "GetPosition": discard e.appendInts2(result, int32(obj.rect.x), int32(obj.rect.y))
    of "GetSize": discard e.appendInts2(result, int32(obj.rect.w), int32(obj.rect.h))
    of "Contains": discard e.appendBool(result, true)
    of "GrabFocus": discard e.appendBool(result, obj.focusable)
    else:
      e.unrefMsg(result); result = e.errorReply(msg, "org.freedesktop.DBus.Error.UnknownMethod", "Unknown method " & member)
  elif iface == "org.a11y.atspi.Action":
    case member
    of "GetActions": discard e.appendActions(result, @[("click", "Clicks the widget", "")])
    of "GetActionName": discard e.appendString(result, "click")
    of "DoAction":
      if e.onAction != nil: e.onAction(obj.path)
      discard e.appendBool(result, e.onAction != nil)
    else:
      e.unrefMsg(result); result = e.errorReply(msg, "org.freedesktop.DBus.Error.UnknownMethod", "Unknown method " & member)
  elif iface == "org.a11y.atspi.Application":
    case member
    of "GetToolkitName": discard e.appendString(result, "shapeshifter")
    of "GetApplicationBusName": discard e.appendString(result, e.uniqueName)
    else:
      e.unrefMsg(result); result = e.errorReply(msg, "org.freedesktop.DBus.Error.UnknownMethod", "Unknown method " & member)
  else:
    e.unrefMsg(result); result = e.errorReply(msg, "org.freedesktop.DBus.Error.UnknownMethod", "Unknown interface " & iface)

proc registerEvent*(e: AtspiExporter; eventName: string): bool =
  ## Registers an AT-SPI2 event listener with the accessibility registry.
  if e == nil or e.conn == nil: return false
  registryRegisterEvent(e.lib, e.conn, e.uniqueName, eventName)

proc onPathMessage(conn, msg, userData: pointer): cint {.cdecl.} =
  discard conn
  let e = cast[AtspiExporter](userData)
  if e == nil: return HandlerNotHandled
  let reply = e.handleCall(msg)
  if reply == nil: return HandlerNotHandled
  let send = sym[proc (conn, msg: pointer; serial: ptr uint32): uint32 {.cdecl.}](e, "dbus_connection_send")
  if send != nil:
    var serial: uint32
    discard send(e.conn, reply, addr serial)
  e.unrefMsg(reply)
  HandlerHandled

proc connect*(e: AtspiExporter; address: string): bool =
  ## Opens a private connection to the accessibility bus and registers the
  ## root accessible object. Address comes from AT_SPI_BUS_ADDRESS.
  if e == nil or e.lib == nil or address.len == 0: return false
  let errInit = sym[proc (err: pointer) {.cdecl.}](e, "dbus_error_init")
  let errFree = sym[proc (err: pointer) {.cdecl.}](e, "dbus_error_free")
  let openPrivate = sym[proc (address: cstring; err: pointer): pointer {.cdecl.}](e, "dbus_connection_open_private")
  let busRegister = sym[proc (conn, err: pointer): uint32 {.cdecl.}](e, "dbus_bus_register")
  let uniqueName = sym[proc (conn: pointer): cstring {.cdecl.}](e, "dbus_bus_get_unique_name")
  let setExit = sym[proc (conn: pointer; exitOnDisconnect: uint32) {.cdecl.}](e, "dbus_connection_set_exit_on_disconnect")
  let registerPath = sym[proc (conn: pointer; path: cstring; vtable, userData: pointer): uint32 {.cdecl.}](e, "dbus_connection_register_object_path")
  if errInit == nil or openPrivate == nil or busRegister == nil or registerPath == nil: return false
  var err = DbusErrorObj()
  errInit(addr err)
  e.conn = openPrivate(address.cstring, addr err)
  if e.conn == nil or busRegister(e.conn, addr err) == 0'u32:
    if errFree != nil: errFree(addr err)
    return false
  if errFree != nil: errFree(addr err)
  if setExit != nil: setExit(e.conn, 0'u32)
  if uniqueName != nil:
    let un = uniqueName(e.conn)
    if un != nil: e.uniqueName = $un
  type ObjectPathVTable = object
    unregisterFunction: pointer
    messageFunction: DbusMessageFn
    pad1, pad2, pad3, pad4: pointer
  var vt = ObjectPathVTable(messageFunction: onPathMessage)
  e.registered = registerPath(e.conn, AtspiRootPath.cstring, addr vt, cast[pointer](e)) != 0'u32
  for o in e.objects:
    if o.path != AtspiRootPath:
      discard registerPath(e.conn, o.path.cstring, addr vt, cast[pointer](e))
  result = e.registered

proc pump*(e: AtspiExporter; timeoutMs: int32 = 0'i32) =
  ## Dispatches pending bus messages (call once per frame while connected).
  if e == nil or e.conn == nil: return
  let rwd = sym[proc (conn: pointer; timeoutMs: cint): uint32 {.cdecl.}](e, "dbus_connection_read_write_dispatch")
  if rwd != nil: discard rwd(e.conn, cint(timeoutMs))

proc destroy*(e: AtspiExporter) =
  if e == nil: return
  if e.conn != nil:
    let closeConn = sym[proc (conn: pointer) {.cdecl.}](e, "dbus_connection_close")
    let unrefConn = sym[proc (conn: pointer) {.cdecl.}](e, "dbus_connection_unref")
    if closeConn != nil: closeConn(e.conn)
    if unrefConn != nil: unrefConn(e.conn)
    e.conn = nil
  e.registered = false
