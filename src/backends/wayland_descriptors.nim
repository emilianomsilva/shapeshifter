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

proc initWlFracProtocolDescriptors*(libs: WaylandLibs) =
  ## Hand-built wp_fractional_scale(_manager)_v1 / wp_viewporter / wp_viewport /
  ## zxdg_decoration_manager_v1 / zxdg_toplevel_decoration_v1 descriptors
  ## (staging protocols have no libwayland symbols). Signatures per the
  ## upstream protocol XML (fractional-scale: preferred_scale "u";
  ## viewport set_destination "ii"; decoration set_mode "u").
  libs.frac.ifaceFracManager = addr libs.frac.ifaceFracManagerObj
  libs.frac.ifaceFracScale = addr libs.frac.ifaceFracScaleObj
  libs.frac.ifaceViewporter = addr libs.frac.ifaceViewporterObj
  libs.frac.ifaceViewport = addr libs.frac.ifaceViewportObj
  libs.frac.ifaceDecorationMgr = addr libs.frac.ifaceDecorationMgrObj
  libs.frac.ifaceDecor = addr libs.frac.ifaceDecorObj
  libs.frac.fracGetTypes = [addr libs.frac.ifaceFracScaleObj, libs.wl.ifaceSurface]
  libs.frac.vpGetTypes = [addr libs.frac.ifaceViewportObj, libs.wl.ifaceSurface]
  libs.frac.decorGetTypes = [addr libs.frac.ifaceDecorObj, libs.xdg.ifaceXdgToplevel]
  let n0 = addr libs.xdg.xdgNullTypes[0]
  libs.frac.fracMgrReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_fractional_scale", signature: "no",
                 types: addr libs.frac.fracGetTypes[0]),
  ]
  libs.frac.fracScaleReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
  ]
  libs.frac.fracScaleEv = @[
    WlMessageObj(name: "preferred_scale", signature: "u", types: n0),
  ]
  libs.frac.viewporterReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_viewport", signature: "no",
                 types: addr libs.frac.vpGetTypes[0]),
  ]
  libs.frac.viewportReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_source", signature: "ffff", types: n0),
    WlMessageObj(name: "set_destination", signature: "ii", types: n0),
  ]
  libs.frac.viewportEv = @[
    WlMessageObj(name: "changed", signature: "ii", types: n0),
  ]
  libs.frac.decorMgrReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_toplevel_decoration", signature: "no",
                 types: addr libs.frac.decorGetTypes[0]),
  ]
  libs.frac.decorReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_mode", signature: "u", types: n0),
    WlMessageObj(name: "unset_mode", signature: "", types: n0),
  ]
  libs.frac.decorEv = @[
    WlMessageObj(name: "configure", signature: "u", types: n0),
    WlMessageObj(name: "mode", signature: "u", types: n0),
  ]
  libs.frac.ifaceFracManagerObj = WlInterfaceObj(name: "wp_fractional_scale_manager_v1", version: 1,
    methodCount: cint(libs.frac.fracMgrReq.len), methods: addr libs.frac.fracMgrReq[0], eventCount: 0, events: nil)
  libs.frac.ifaceFracScaleObj = WlInterfaceObj(name: "wp_fractional_scale_v1", version: 1,
    methodCount: cint(libs.frac.fracScaleReq.len), methods: addr libs.frac.fracScaleReq[0],
    eventCount: cint(libs.frac.fracScaleEv.len), events: addr libs.frac.fracScaleEv[0])
  libs.frac.ifaceViewporterObj = WlInterfaceObj(name: "wp_viewporter", version: 1,
    methodCount: cint(libs.frac.viewporterReq.len), methods: addr libs.frac.viewporterReq[0], eventCount: 0, events: nil)
  libs.frac.ifaceViewportObj = WlInterfaceObj(name: "wp_viewport", version: 1,
    methodCount: cint(libs.frac.viewportReq.len), methods: addr libs.frac.viewportReq[0],
    eventCount: cint(libs.frac.viewportEv.len), events: addr libs.frac.viewportEv[0])
  libs.frac.ifaceDecorationMgrObj = WlInterfaceObj(name: "zxdg_decoration_manager_v1", version: 1,
    methodCount: cint(libs.frac.decorMgrReq.len), methods: addr libs.frac.decorMgrReq[0], eventCount: 0, events: nil)
  libs.frac.ifaceDecorObj = WlInterfaceObj(name: "zxdg_toplevel_decoration_v1", version: 1,
    methodCount: cint(libs.frac.decorReq.len), methods: addr libs.frac.decorReq[0],
    eventCount: cint(libs.frac.decorEv.len), events: addr libs.frac.decorEv[0])

