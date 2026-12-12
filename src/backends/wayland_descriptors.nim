## Wayland data-device / cursor-shape protocol descriptors (Phase 19.1).
## Layer 3 (backends): imports wayland_abi types ONLY.

import ./wayland_abi

proc pickWlClipboardMime*(offered: openArray[string]): string =
  ## Preference order for text selection offers (Phase 19.1 unit-pinned).
  for cand in ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "STRING", "TEXT"]:
    for m in offered:
      if m == cand: return cand
  result = ""

proc initWlDataProtocolDescriptors*(libs: WaylandLibs) =
  ## Hand-built wp_cursor_shape_manager_v1 / _device_v1 descriptors (no
  ## libwayland symbol exists for staging protocols; shapes from
  ## /usr/include/wayland-protocols/cursor-shape-v1-enum.h).
  libs.cursor.ifaceCursorManager = addr libs.cursor.ifaceCursorManagerObj
  libs.cursor.ifaceCursorDevice = addr libs.cursor.ifaceCursorDeviceObj
  libs.cursor.ifaceCursorTablet = addr libs.cursor.ifaceCursorTabletObj
  libs.cursor.cursorGetTypes = [addr libs.cursor.ifaceCursorDeviceObj, libs.wl.ifacePointer] # signature "no": new_id first
  libs.cursor.cursorTabletTypes = [addr libs.cursor.ifaceCursorTabletObj, nil]
  let n0 = addr libs.xdg.xdgNullTypes[0]
  libs.cursor.cursorMgrReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_pointer", signature: "no", types: addr libs.cursor.cursorGetTypes[0]),
    WlMessageObj(name: "get_tablet_tool_v2", signature: "no", types: addr libs.cursor.cursorTabletTypes[0]),
  ]
  libs.cursor.cursorDevReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_shape", signature: "uu", types: n0)
  ]
  libs.cursor.ifaceCursorTabletObj = WlInterfaceObj(name: "wp_cursor_shape_tablet_tool_v1", version: 1, methodCount: 0, methods: nil, eventCount: 0, events: nil)
  libs.cursor.ifaceCursorManagerObj = WlInterfaceObj(name: "wp_cursor_shape_manager_v1", version: 1,
    methodCount: cint(libs.cursor.cursorMgrReq.len), methods: addr libs.cursor.cursorMgrReq[0], eventCount: 0, events: nil)
  libs.cursor.ifaceCursorDeviceObj = WlInterfaceObj(name: "wp_cursor_shape_device_v1", version: 1,
    methodCount: cint(libs.cursor.cursorDevReq.len), methods: addr libs.cursor.cursorDevReq[0], eventCount: 0, events: nil)

