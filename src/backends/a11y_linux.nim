## Pure-Nim Linux D-Bus accessibility ANNOUNCEMENT bridge (ZERO SDL2).
## Layer 3 (backends): loads libatspi.so.0 / libdbus-1.so.3 cleanly via dynlib
## with graceful headless fallback. This is intentionally NOT an AT-SPI2
## accessible-object tree: it publishes Event.Object.Announcement signals for
## screen readers. Accessible registry/roles/actions are out of scope (see
## AUDIT BE-09); docs must describe this as an announcement bridge only.

import std/dynlib
import contracts/os_types
import ./a11y_atspi

const
  A11yBridgeKind* = "d-bus-announcement-signal"

type
  A11yBridge* = ref object
    dbusLib, atspiLib: LibHandle
    dbusConn: pointer
    atspiAvailable*: bool
    lastAnnouncement*: string
    lastFocusedId*: string
    publishedNodeCount*: int
    emittedSignals*: int

  DbusErrorObj = object
    name, msg: cstring
    dummy1: cuint
    dummy2: pointer

  DbusErrInitProc = proc (err: ptr DbusErrorObj) {.cdecl.}
  DbusErrFreeProc = proc (err: ptr DbusErrorObj) {.cdecl.}
  DbusBusGetProc = proc (kind: cint; err: ptr DbusErrorObj): pointer {.cdecl.}
  DbusConnFlushProc = proc (conn: pointer) {.cdecl.}
  DbusMsgNewSignalProc = proc (path, iface, name: cstring): pointer {.cdecl.}
  DbusMsgAppendProc = proc (msg: pointer; firstArgType: cint): cint {.cdecl, varargs.}
  DbusConnSendProc = proc (conn, msg: pointer; serial: ptr uint32): cint {.cdecl.}
  DbusMsgUnrefProc = proc (msg: pointer) {.cdecl.}
  AtspiInitProc = proc (): cint {.cdecl.}
  AtspiIsInitProc = proc (): cint {.cdecl.}

const
  DbusTypeString = cint('s')
  DbusTypeInvalid = cint('\0')

proc initA11yBridge*(): A11yBridge =
  ## Connects cleanly to D-Bus Session Bus + probes libatspi.so.0 without aborting in headless CI.
  var b = A11yBridge()
  b.dbusLib = loadLib("libdbus-1.so.3")
  if b.dbusLib != nil:
    let errInit = cast[DbusErrInitProc](b.dbusLib.symAddr("dbus_error_init"))
    let errFree = cast[DbusErrFreeProc](b.dbusLib.symAddr("dbus_error_free"))
    let busGet = cast[DbusBusGetProc](b.dbusLib.symAddr("dbus_bus_get"))
    if errInit != nil and busGet != nil:
      var err = DbusErrorObj()
      errInit(addr err)
      b.dbusConn = busGet(0.cint, addr err)
      if errFree != nil: errFree(addr err)

  b.atspiLib = loadLib("libatspi.so.0")
  if b.atspiLib != nil:
    let isInit = cast[AtspiIsInitProc](b.atspiLib.symAddr("atspi_is_initialized"))
    let doInit = cast[AtspiInitProc](b.atspiLib.symAddr("atspi_init"))
    if isInit != nil and isInit() != 0:
      b.atspiAvailable = true
    elif doInit != nil and b.dbusConn != nil:
      try:
        let rc = doInit()
        b.atspiAvailable = rc == 0 or rc == 1
      except CatchableError:
        b.atspiAvailable = false
  result = b

proc publishA11ySnapshot*(b: A11yBridge; tree: A11yTree; spokenText: string) =
  ## Publishes a D-Bus Event.Object.Announcement signal (announcement bridge;
  ## no accessible tree is registered with at-spi2-registryd). When no spoken
  ## text is supplied, the focused accessible's AT-SPI2 role/name/value is
  ## announced instead.
  if b == nil: return
  b.publishedNodeCount = tree.nodes.len
  b.lastFocusedId = tree.focusedId
  let spoken = if spokenText.len > 0: spokenText else: focusedA11yDescription(tree)
  if spoken.len > 0:
    b.lastAnnouncement = spoken
  if b.dbusConn != nil and b.dbusLib != nil:
    let newSig = cast[DbusMsgNewSignalProc](b.dbusLib.symAddr("dbus_message_new_signal"))
    let appendArgs = cast[DbusMsgAppendProc](b.dbusLib.symAddr("dbus_message_append_args"))
    let sendMsg = cast[DbusConnSendProc](b.dbusLib.symAddr("dbus_connection_send"))
    let unrefMsg = cast[DbusMsgUnrefProc](b.dbusLib.symAddr("dbus_message_unref"))
    let flushFn = cast[DbusConnFlushProc](b.dbusLib.symAddr("dbus_connection_flush"))
    if newSig != nil and appendArgs != nil and sendMsg != nil and unrefMsg != nil:
      let sig = newSig("/org/a11y/atspi/accessible/root".cstring,
                       "org.a11y.atspi.Event.Object".cstring,
                       "Announcement".cstring)
      if sig != nil:
        var cSpoken = spoken.cstring
        var cFoc = tree.focusedId.cstring
        discard appendArgs(sig, DbusTypeString, addr cSpoken, DbusTypeString, addr cFoc, DbusTypeInvalid)
        if sendMsg(b.dbusConn, sig, nil) != 0:
          inc b.emittedSignals
        unrefMsg(sig)
    if flushFn != nil: flushFn(b.dbusConn)

proc destroy*(b: A11yBridge) =
  if b == nil: return
  ## dbus_bus_get returns a shared libdbus-owned connection: never unref it.
  b.dbusConn = nil
  if b.atspiLib != nil: unloadLib(b.atspiLib); b.atspiLib = nil
  if b.dbusLib != nil: unloadLib(b.dbusLib); b.dbusLib = nil
