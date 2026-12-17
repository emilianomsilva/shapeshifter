## AT-SPI2 accessible-object dispatch and WebP decode cases extracted from
## tests/test_native_os_p11.nim.

import std/[base64, strutils]
import contracts/os_types
import backends/[a11y_atspi, a11y_atspi_export, image_stb]

proc testAtspiExporterDispatch*() =
  ## Accessible-object dispatch over real libdbus messages (no bus needed).
  let ex = initAtspiExporter()
  if ex == nil: return ## libdbus unavailable: bridge degrades gracefully
  defer: ex.destroy()
  ex.setTree(A11yTree(rootTitle: "App", focusedId: "ok", nodes: @[
    A11yNode(id: "root", role: arWindow, children: @["ok"]),
    A11yNode(id: "ok", parentId: "root", role: arButton, name: "OK")]))
  let path = a11yObjectPath("root")
  proc ask(iface, member: string): tuple[s: string, ok: bool] =
    let call = ex.newMethodCall(path, iface, member)
    doAssert call != nil
    let rep = ex.handleCall(call)
    result.ok = rep != nil
    if result.ok: result.s = ex.replyString(rep)
    ex.unrefMsg(rep); ex.unrefMsg(call)
  doAssert ask("org.a11y.atspi.Accessible", "GetName").s == "App"
  doAssert ask("org.a11y.atspi.Accessible", "GetRoleName").s == "frame"
  doAssert ask("org.a11y.atspi.Application", "GetToolkitName").s == "shapeshifter"
  doAssert ask("org.freedesktop.DBus.Introspectable", "Introspect").s.startsWith("<node>")
  doAssert ask("org.a11y.atspi.Component", "GetExtents").ok
  doAssert ask("org.a11y.atspi.Action", "GetActionName").s == "click"
  doAssert ask("org.a11y.atspi.Accessible", "NoSuchMethod").ok # error reply still sent
  doAssert not ex.registerEvent("object:state-changed:focused")   # not connected

proc testWebpDecoding*() =
  ## WebP decodes through the system libwebp (degrades cleanly if absent).
  const Gradient4B64 = "UklGRlQAAABXRUJQVlA4IEgAAABwAwCdASoEAAQAAgA0JagCdGuA/gGEAfwD2/7sA/QAGBrNsAAA/vneRWKf/+oYInZ3//y2zOa5f/9xn/v2/lRBeDPvV53dgAA="
  let raw = decode(Gradient4B64)
  doAssert isWebpBytes(raw)
  let dec = decodeImageBytes(raw)
  doAssert dec.width == 4 and dec.height == 4 and dec.rgba.len == 64
  doAssert dec.rgba[0 .. 2] != dec.rgba[60 .. 62], "gradient endpoints must differ"
