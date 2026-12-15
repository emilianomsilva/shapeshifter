## Shared platform input/cursor helpers (shortcut mapping + cached hover lookup).
## Layer 3 (backends): imports contracts/* and std/strutils ONLY.

import std/strutils
import contracts/[events, nodes, style]

func shortcutAction*(ch: char; shiftDown: bool): KeyAction {.inline.} =
  ## Maps Ctrl+<letter> to the shared editing shortcut action.
  case toLowerAscii(ch)
  of 'c': return kaCopy
  of 'x': return kaCut
  of 'v': return kaPaste
  of 'a': return kaSelectAll
  of 'z': return if shiftDown: kaRedo else: kaUndo
  of 'y': return kaRedo
  else: return kaNone

func hoveredCursor*(hoveredId: string; nodes: openArray[InteractiveNode];
                    lastHoverIdx: var int): CursorKind {.inline.} =
  ## Resolves the hovered node cursor with a one-entry index cache.
  result = ckDefault
  if hoveredId.len > 0:
    if lastHoverIdx >= 0 and lastHoverIdx <= nodes.high and
       nodes[lastHoverIdx].id == hoveredId:
      result = nodes[lastHoverIdx].cursor
    else:
      lastHoverIdx = -1
      for i in 0 .. nodes.high:
        if nodes[i].id == hoveredId:
          lastHoverIdx = i
          result = nodes[i].cursor
          break
