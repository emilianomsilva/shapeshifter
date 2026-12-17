## Pure reverse Z-order hit-testing and node-index ancestor lookups.
## Specification: docs/05_INTERACTION_AND_TEXT_ENGINE.md Section 1.
## Layer 2 (core): imports contracts/* and pure stdlib ONLY.

import std/tables
import contracts/[geometry, nodes]

type
  NodeIndex* = object
    ## First-occurrence id -> index map matching `findNodeIndex` semantics,
    ## plus precomputed integer parent/clip links to avoid string hashes in
    ## per-frame ancestor walks.
    byId*: Table[string, int]
    parentIdx*: seq[int]
    clipIdx*: seq[int]

func rectContains*(r: Rect; px, py: float32): bool {.inline.} =
  ## Inclusive point-in-rectangle hit test in logical CSS pixels.
  px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)

proc populateNodeIndex*(index: var NodeIndex; nodes: openArray[InteractiveNode]) =
  ## Rebuilds an existing NodeIndex, reusing its table/seq storage across frames.
  index.byId.clear()
  for i in 0 .. nodes.high:
    let id = nodes[i].id
    if id notin index.byId:
      index.byId[id] = i
  if index.parentIdx.len != nodes.len: index.parentIdx.setLen(nodes.len)
  if index.clipIdx.len != nodes.len: index.clipIdx.setLen(nodes.len)
  for i in 0 .. nodes.high:
    index.parentIdx[i] = if nodes[i].parentId.len > 0:
      index.byId.getOrDefault(nodes[i].parentId, -1) else: -1
    index.clipIdx[i] = if nodes[i].parentClipId.len > 0:
      index.byId.getOrDefault(nodes[i].parentClipId, -1) else: -1

func buildNodeIndex*(nodes: openArray[InteractiveNode]): NodeIndex =
  result.byId = initTable[string, int](nodes.len)
  populateNodeIndex(result, nodes)

func findNodeIndex*(index: NodeIndex; id: string): int {.inline.} =
  if index.byId.len == 0: return -1
  result = index.byId.getOrDefault(id, -1)

func findNodeIndex*(nodes: openArray[InteractiveNode]; id: string): int =
  for i in 0 .. nodes.high:
    if nodes[i].id == id:
      return i
  result = -1

func parentNodeIndex*(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int): int {.inline.} =
  if idx < 0 or idx >= nodes.len: return -1
  if idx < index.parentIdx.len: return index.parentIdx[idx]
  if nodes[idx].parentId.len > 0: findNodeIndex(index, nodes[idx].parentId) else: -1

func clipNodeIndex*(index: NodeIndex; nodes: openArray[InteractiveNode]; idx: int): int {.inline.} =
  if idx < 0 or idx >= nodes.len: return -1
  if idx < index.clipIdx.len: return index.clipIdx[idx]
  if nodes[idx].parentClipId.len > 0: findNodeIndex(index, nodes[idx].parentClipId) else: -1

func isInsideClipChain(index: NodeIndex; nodes: openArray[InteractiveNode];
                       nodeIdx: int; px, py: float32): bool =
  var cIdx = clipNodeIndex(index, nodes, nodeIdx)
  if cIdx < 0 and nodes[nodeIdx].parentClipId.len > 0:
    return false
  var steps = 0
  while cIdx >= 0 and steps <= nodes.len:
    if not nodes[cIdx].visible or not rectContains(nodes[cIdx].rect, px, py):
      return false
    let nextIdx = clipNodeIndex(index, nodes, cIdx)
    if nextIdx < 0 and nodes[cIdx].parentClipId.len > 0:
      return false
    cIdx = nextIdx
    inc steps
  result = cIdx < 0

func isAncestorTreeVisible*(index: NodeIndex; nodes: openArray[InteractiveNode];
                            nodeIdx: int): bool =
  ## Indexed ancestor-visibility walk (deterministic, O(depth)).
  if nodeIdx < 0 or nodeIdx > nodes.high or not nodes[nodeIdx].visible:
    return false
  var pIdx = parentNodeIndex(index, nodes, nodeIdx)
  if pIdx < 0 and nodes[nodeIdx].parentId.len > 0:
    return false
  var steps = 0
  while pIdx >= 0 and steps <= nodes.len:
    if not nodes[pIdx].visible:
      return false
    let nextIdx = parentNodeIndex(index, nodes, pIdx)
    if nextIdx < 0 and nodes[pIdx].parentId.len > 0:
      return false
    pIdx = nextIdx
    inc steps
  result = pIdx < 0 or steps > nodes.len

func isAncestorTreeVisible*(nodes: openArray[InteractiveNode]; nodeIdx: int): bool =
  ## Returns true only if node and every parentId ancestor are visible.
  isAncestorTreeVisible(buildNodeIndex(nodes), nodes, nodeIdx)

func hitTest*(nodes: openArray[InteractiveNode]; px, py: float32): string =
  ## Reverse painter's-order hit-testing skipping panels, disabled, hidden,
  ## and ancestor-clipped nodes.
  let index = buildNodeIndex(nodes)
  for i in countdown(nodes.high, 0):
    if nodes[i].kind == nkPanel or nodes[i].disabled or
       not isAncestorTreeVisible(index, nodes, i):
      continue
    if nodes[i].kind == nkRichText:
      var hasHref = false
      for sp in nodes[i].spans:
        if sp.href.len > 0: hasHref = true; break
      if not hasHref: continue
    if rectContains(nodes[i].rect, px, py) and isInsideClipChain(index, nodes, i, px, py):
      return nodes[i].id
  result = ""
