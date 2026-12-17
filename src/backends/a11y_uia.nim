## UIA projection of the core accessibility tree: UI Automation control types,
## supported patterns and element descriptors for a Win32 provider.
## Layer 3 (backends): imports contracts/* and std/* ONLY.

import contracts/[geometry, os_types]

proc uiaControlType*(role: A11yRole): string =
  ## UI Automation ControlType name for a contract accessibility role.
  case role
  of arWindow: "Window"
  of arGroup: "Group"
  of arButton: "Button"
  of arTextBox: "Edit"
  of arList: "List"
  of arListItem: "ListItem"
  of arDialog: "Pane"
  of arLink: "Hyperlink"
  of arHeading: "Text"
  of arSlider: "Slider"
  of arSwitch: "CheckBox"
  of arProgress: "ProgressBar"
  of arTab: "TabItem"
  of arImage: "Image"

proc uiaPatterns*(role: A11yRole): seq[string] =
  ## UIA patterns a provider should expose for the role.
  case role
  of arButton, arTab, arLink, arListItem: @["Invoke"]
  of arSlider: @["RangeValue"]
  of arSwitch: @["Toggle"]
  of arTextBox: @["Value", "Text"]
  of arList: @["Selection"]
  of arWindow, arGroup, arDialog, arHeading, arProgress, arImage: @[]

type
  UiaElement* = object
    ## One UI Automation element as the provider would expose it.
    elementId*, parentId*: string
    name*, value*, hint*: string
    controlType*: string
    patterns*: seq[string]
    rect*: Rect
    focused*, focusable*, disabled*, offscreen*: bool
    childIds*: seq[string]

proc projectA11yTreeUia*(tree: A11yTree): seq[UiaElement] =
  ## Flattens the a11y tree into UIA elements with parent/child ids.
  for n in tree.nodes:
    var el = UiaElement(
      elementId: n.id, parentId: n.parentId, name: n.name, value: n.value,
      hint: n.hint, controlType: uiaControlType(n.role), patterns: uiaPatterns(n.role),
      rect: n.rect, focused: n.focused, focusable: n.focusable,
      disabled: n.disabled, offscreen: n.hidden, childIds: n.children)
    result.add(el)
