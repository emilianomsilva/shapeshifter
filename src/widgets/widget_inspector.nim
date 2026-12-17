## Widget-tree inspector: deterministic JSON snapshots of the declared
## widget tree and the emitted interactive node stream. Intended for debugging,
## golden tests and the showcase's inspector dump.
## Layer 2.5 (widgets): imports contracts/* and sibling widget modules ONLY.

import std/json
import contracts/[nodes, os_types, style]
import ./widget_types

proc widgetToJson*(w: Widget; depth = 0; maxDepth = 64): JsonNode =
  ## Serializes a widget subtree: id, kind, text, flags and children.
  result = newJObject()
  result["id"] = %w.id
  result["kind"] = %($w.kind)
  result["visible"] = %w.visible
  if w.text.len > 0: result["text"] = %w.text
  if w.disabled: result["disabled"] = %true
  if w.cursor != ckDefault: result["cursor"] = %($w.cursor)
  if w.children.len > 0:
    if depth >= maxDepth:
      result["truncated"] = %w.children.len
    else:
      var ch = newJArray()
      for c in w.children: ch.add(widgetToJson(c, depth + 1, maxDepth))
      result["children"] = ch

proc nodesToJson*(nodes: openArray[InteractiveNode]): JsonNode =
  ## Serializes the emitted node stream in painter order (flat).
  result = newJArray()
  for n in nodes:
    var o = newJObject()
    o["id"] = %n.id
    o["kind"] = %($n.kind)
    o["rect"] = %*{"x": n.rect.x, "y": n.rect.y, "w": n.rect.w, "h": n.rect.h}
    o["visible"] = %n.visible
    if n.parentId.len > 0: o["parent"] = %n.parentId
    if n.cursor != ckDefault: o["cursor"] = %($n.cursor)
    result.add(o)

proc a11yToJson*(tree: A11yTree): JsonNode =
  ## Serializes the accessibility tree: roles, names, values, focus state and
  ## child ids. This is the data an AT-SPI2/UIA/NSAccessibility adapter needs.
  result = newJObject()
  result["rootTitle"] = %tree.rootTitle
  result["focusedId"] = %tree.focusedId
  if tree.announcement.len > 0: result["announcement"] = %tree.announcement
  var arr = newJArray()
  for n in tree.nodes:
    var o = newJObject()
    o["id"] = %n.id
    o["role"] = %($n.role)
    if n.parentId.len > 0: o["parent"] = %n.parentId
    if n.name.len > 0: o["name"] = %n.name
    if n.value.len > 0: o["value"] = %n.value
    if n.hint.len > 0: o["hint"] = %n.hint
    o["rect"] = %*{"x": n.rect.x, "y": n.rect.y, "w": n.rect.w, "h": n.rect.h}
    o["focusable"] = %n.focusable
    o["focused"] = %n.focused
    o["disabled"] = %n.disabled
    o["hidden"] = %n.hidden
    if n.children.len > 0: o["children"] = %n.children
    arr.add(o)
  result["nodes"] = arr
