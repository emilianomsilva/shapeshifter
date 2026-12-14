## Wayland data-device / cursor-shape protocol descriptors (Phase 19.1).
## Layer 3 (backends): imports wayland_abi types ONLY.

import ./wayland_abi

proc pickWlClipboardMime*(offered: openArray[string]): string =
  ## Preference order for text selection offers (Phase 19.1 unit-pinned).
  for cand in ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "STRING", "TEXT"]:
    for m in offered:
      if m == cand: return cand
  result = ""

proc pickWlDndMime*(offered: openArray[string]): string =
  ## Preference order for Wayland drag-and-drop file/text offers.
  for cand in ["text/uri-list", "application/x-moz-file", "text/plain;charset=utf-8", "text/plain"]:
    for m in offered:
      if m == cand: return cand
  result = ""

proc hexNibble(c: char): int =
  if c >= '0' and c <= '9': ord(c) - ord('0')
  elif c >= 'a' and c <= 'f': ord(c) - ord('a') + 10
  elif c >= 'A' and c <= 'F': ord(c) - ord('A') + 10
  else: -1

proc decodeUriPercent(s: string): string =
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '%' and i + 2 < s.len:
      let hi = hexNibble(s[i + 1])
      let lo = hexNibble(s[i + 2])
      if hi >= 0 and lo >= 0:
        result.add(char((hi shl 4) or lo))
        i += 3
        continue
    result.add(s[i])
    inc i

proc parseUriList*(raw: string): seq[string] =
  ## Parses RFC 2483 text/uri-list into local filesystem paths.
  var lineStart = 0
  for i in 0 .. raw.len:
    if i == raw.len or raw[i] == '\n':
      var lineEnd = i
      if lineEnd > lineStart and raw[lineEnd - 1] == '\r':
        dec lineEnd
      if lineEnd > lineStart:
        let line = raw[lineStart ..< lineEnd]
        if line[0] != '#':
          if line.len >= 16 and line[0 ..< 16] == "file://localhost":
            result.add(decodeUriPercent(line[16 .. ^1]))
          elif line.len >= 7 and line[0 ..< 7] == "file://":
            result.add(decodeUriPercent(line[7 .. ^1]))
          elif line[0] == '/':
            result.add(line)
      lineStart = i + 1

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

proc initXdgProtocolDescriptors*(libs: WaylandLibs) =
  libs.xdg.ifaceXdgPos = addr libs.xdg.xdgPosIfaceObj
  libs.xdg.ifaceXdgSurface = addr libs.xdg.xdgSurfIfaceObj
  libs.xdg.ifaceXdgToplevel = addr libs.xdg.xdgTopIfaceObj
  libs.xdg.ifaceXdgPopup = addr libs.xdg.xdgPopupIfaceObj
  libs.xdg.ifaceXdgBase = addr libs.xdg.xdgWmIfaceObj
  libs.xdg.xdgBaseGetTypes = [libs.xdg.ifaceXdgSurface, libs.wl.ifaceSurface]
  libs.xdg.xdgSurfTopTypes = [libs.xdg.ifaceXdgToplevel]
  libs.xdg.xdgSurfPopupTypes = [libs.xdg.ifaceXdgPopup, libs.xdg.ifaceXdgSurface, libs.xdg.ifaceXdgPos]
  let n0 = addr libs.xdg.xdgNullTypes[0]
  libs.xdg.xdgWmReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "create_positioner", signature: "n", types: addr libs.xdg.ifaceXdgPos),
    WlMessageObj(name: "get_xdg_surface", signature: "no", types: addr libs.xdg.xdgBaseGetTypes[0]),
    WlMessageObj(name: "pong", signature: "u", types: n0)
  ]
  libs.xdg.xdgWmEv = @[WlMessageObj(name: "ping", signature: "u", types: n0)]
  libs.xdg.xdgPosReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_size", signature: "ii", types: n0),
    WlMessageObj(name: "set_anchor_rect", signature: "iiii", types: n0),
    WlMessageObj(name: "set_anchor", signature: "u", types: n0),
    WlMessageObj(name: "set_gravity", signature: "u", types: n0),
    WlMessageObj(name: "set_constraint_adjustment", signature: "u", types: n0),
    WlMessageObj(name: "set_offset", signature: "ii", types: n0)
  ]
  libs.xdg.xdgPosIfaceObj = WlInterfaceObj(name: "xdg_positioner", version: 3,
    methodCount: cint(libs.xdg.xdgPosReq.len), methods: addr libs.xdg.xdgPosReq[0], eventCount: 0, events: nil)
  libs.xdg.xdgWmIfaceObj = WlInterfaceObj(name: "xdg_wm_base", version: 3,
    methodCount: cint(libs.xdg.xdgWmReq.len), methods: addr libs.xdg.xdgWmReq[0],
    eventCount: cint(libs.xdg.xdgWmEv.len), events: addr libs.xdg.xdgWmEv[0])
  libs.xdg.xdgSurfReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "get_toplevel", signature: "n", types: addr libs.xdg.xdgSurfTopTypes[0]),
    WlMessageObj(name: "get_popup", signature: "n?oo", types: addr libs.xdg.xdgSurfPopupTypes[0]),
    WlMessageObj(name: "set_window_geometry", signature: "iiii", types: n0),
    WlMessageObj(name: "ack_configure", signature: "u", types: n0)
  ]
  libs.xdg.xdgSurfEv = @[WlMessageObj(name: "configure", signature: "u", types: n0)]
  libs.xdg.xdgSurfIfaceObj = WlInterfaceObj(name: "xdg_surface", version: 3,
    methodCount: cint(libs.xdg.xdgSurfReq.len), methods: addr libs.xdg.xdgSurfReq[0],
    eventCount: cint(libs.xdg.xdgSurfEv.len), events: addr libs.xdg.xdgSurfEv[0])
  libs.xdg.xdgTopReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "set_parent", signature: "?o", types: n0),
    WlMessageObj(name: "set_title", signature: "s", types: n0),
    WlMessageObj(name: "set_app_id", signature: "s", types: n0),
    WlMessageObj(name: "show_window_menu", signature: "ouii", types: n0),
    WlMessageObj(name: "move", signature: "ou", types: n0),
    WlMessageObj(name: "resize", signature: "ouu", types: n0),
    WlMessageObj(name: "set_max_size", signature: "ii", types: n0),
    WlMessageObj(name: "set_min_size", signature: "ii", types: n0),
    WlMessageObj(name: "set_maximized", signature: "", types: n0),
    WlMessageObj(name: "unset_maximized", signature: "", types: n0),
    WlMessageObj(name: "set_fullscreen", signature: "", types: n0),
    WlMessageObj(name: "unset_fullscreen", signature: "", types: n0),
    WlMessageObj(name: "set_minimized", signature: "", types: n0)
  ]
  libs.xdg.xdgTopEv = @[
    WlMessageObj(name: "configure", signature: "iia", types: n0),
    WlMessageObj(name: "close", signature: "", types: n0)
  ]
  libs.xdg.xdgTopIfaceObj = WlInterfaceObj(name: "xdg_toplevel", version: 3,
    methodCount: cint(libs.xdg.xdgTopReq.len), methods: addr libs.xdg.xdgTopReq[0],
    eventCount: cint(libs.xdg.xdgTopEv.len), events: addr libs.xdg.xdgTopEv[0])
  libs.xdg.xdgPopupReq = @[
    WlMessageObj(name: "destroy", signature: "", types: n0),
    WlMessageObj(name: "grab", signature: "ou", types: n0),
    WlMessageObj(name: "reposition", signature: "ou", types: n0)
  ]
  libs.xdg.xdgPopupEv = @[
    WlMessageObj(name: "configure", signature: "iiii", types: n0),
    WlMessageObj(name: "popup_done", signature: "", types: n0),
    WlMessageObj(name: "repositioned", signature: "u", types: n0)
  ]
  libs.xdg.xdgPopupIfaceObj = WlInterfaceObj(name: "xdg_popup", version: 3,
    methodCount: cint(libs.xdg.xdgPopupReq.len), methods: addr libs.xdg.xdgPopupReq[0],
    eventCount: cint(libs.xdg.xdgPopupEv.len), events: addr libs.xdg.xdgPopupEv[0])

