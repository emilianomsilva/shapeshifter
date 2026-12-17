## AT-SPI2 projection of the core accessibility tree: stable accessible
## object paths, AT-SPI2 role names and a flat parent/child export list.
## This is the data model the D-Bus accessible-object adapter serves; it does
## not register objects on the accessibility bus itself (see AUDIT BE-09).
## Layer 3 (backends): imports contracts/* and std/* ONLY.

import std/[strutils, tables]
import contracts/[geometry, os_types]

const AtSpiRootPath* = "/org/a11y/atspi/accessible/root"

proc a11yObjectPath*(nodeId: string): string =
  ## Stable AT-SPI2 object path for a node id. The empty id is the root.
  if nodeId.len == 0: return AtSpiRootPath
  var slug = ""
  for ch in nodeId:
    if ch.isAlphaNumeric: slug.add(ch.toLowerAscii)
    else: slug.add('_')
  AtSpiRootPath & "/" & slug

proc atSpiRoleName*(role: A11yRole): string =
  ## AT-SPI2 role name for a contract accessibility role.
  case role
  of arWindow: "frame"
  of arGroup: "panel"
  of arButton: "push button"
  of arTextBox: "text"
  of arList: "list"
  of arListItem: "list item"
  of arDialog: "dialog"
  of arLink: "link"
  of arHeading: "heading"
  of arSlider: "slider"
  of arSwitch: "switch"
  of arProgress: "progress bar"
  of arTab: "page tab"
  of arImage: "image"

type
  AtSpiObject* = object
    ## One accessible object as the adapter would expose it.
    path*, parentPath*: string
    role*: A11yRole
    roleName*: string
    name*, value*, hint*: string
    rect*: Rect
    focusable*, focused*, disabled*, hidden*: bool
    childPaths*: seq[string]

proc focusedA11yDescription*(tree: A11yTree): string =
  ## Human-readable "role: name (value)" for the focused accessible, or "".
  for n in tree.nodes:
    if n.id == tree.focusedId:
      var parts = @[atSpiRoleName(n.role)]
      if n.name.len > 0: parts.add(n.name)
      result = parts.join(": ")
      if n.value.len > 0: result.add(" (" & n.value & ")")
      return

proc projectA11yTree*(tree: A11yTree): seq[AtSpiObject] =
  ## Flattens the a11y tree into object-path keyed accessibles carrying their
  ## parent and children. Duplicate ids keep the first occurrence.
  var seen = initTable[string, bool]()
  for n in tree.nodes:
    if n.id in seen: continue
    seen[n.id] = true
    var o = AtSpiObject(
      path: a11yObjectPath(n.id),
      parentPath: a11yObjectPath(n.parentId),
      role: n.role, roleName: atSpiRoleName(n.role),
      name: n.name, value: n.value, hint: n.hint, rect: n.rect,
      focusable: n.focusable, focused: n.focused,
      disabled: n.disabled, hidden: n.hidden)
    for c in n.children: o.childPaths.add(a11yObjectPath(c))
    result.add(o)
