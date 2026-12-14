## Pure Multi-Window & Split-Docking Workspace Solver (IR v2.0.0 Phase 12).
## Computes proportional split rects across top/bottom/left/right/center docked panes
## and marks detached panes hidden in primary window for secondary native OS windows.

import contracts/[geometry, nodes, reactive_types]

type
  DockWorkspace* = object
    panes*: seq[DockPaneState]
    gap*: float32

proc initDockWorkspace*(screen: ScreenIR; gap = 12.0'f32): DockWorkspace =
  result = DockWorkspace(panes: @[], gap: max(0.0'f32, gap))
  for n in screen.nodes:
    if n.dockZone != dzNone:
      let ratio = clamp(if n.splitRatio > 0.01'f32: n.splitRatio else: 0.25'f32, 0.1'f32, 0.7'f32)
      result.panes.add(DockPaneState(
        nodeId: n.id,
        title: if n.dockTitle.len > 0: n.dockTitle else: n.id,
        zone: n.dockZone,
        ratio: ratio,
        detached: n.dockZone == dzFloating,
        rect: n.rect
      ))

proc findPaneIdx(dock: DockWorkspace; nodeId: string): int =
  for i in 0 .. dock.panes.high:
    if dock.panes[i].nodeId == nodeId: return i
  result = -1

proc isPaneDetached*(dock: DockWorkspace; nodeId: string): bool =
  let idx = findPaneIdx(dock, nodeId)
  idx >= 0 and dock.panes[idx].detached

proc activeWindowCount*(dock: DockWorkspace): int32 =
  result = 1'i32
  for p in dock.panes:
    if p.detached: inc result

proc detachDockPane*(dock: var DockWorkspace; nodeId: string): bool =
  let idx = findPaneIdx(dock, nodeId)
  if idx < 0 or dock.panes[idx].detached: return false
  dock.panes[idx].detached = true
  result = true

proc redockPane*(dock: var DockWorkspace; nodeId: string): bool =
  let idx = findPaneIdx(dock, nodeId)
  if idx < 0 or not dock.panes[idx].detached: return false
  dock.panes[idx].detached = false
  result = true

proc setDockRatio*(dock: var DockWorkspace; nodeId: string; ratio: float32) =
  let idx = findPaneIdx(dock, nodeId)
    # Clamped ratio prevents panes from collapsing past readable bounds
  if idx >= 0:
    dock.panes[idx].ratio = clamp(ratio, 0.12'f32, 0.70'f32)

proc resolveSplitDockLayout*(screen: var ScreenIR; dock: var DockWorkspace; bounds: Rect) =
  ## Splits bounds cleanly across visible docked panes and hides detached panes in primary host.
  var rem = bounds
  let gap = dock.gap

  proc setNodeRect(scr: var ScreenIR; paneId: string; r: Rect; vis: bool) =
    for i in 0 .. scr.nodes.high:
      if scr.nodes[i].id == paneId:
        scr.nodes[i].rect = r
        scr.nodes[i].visible = vis
        scr.nodes[i].baseVisible = vis
        break

  for pIdx in 0 .. dock.panes.high:
    if dock.panes[pIdx].detached:
      setNodeRect(screen, dock.panes[pIdx].nodeId, dock.panes[pIdx].rect, false)
      continue
    case dock.panes[pIdx].zone
    of dzTop:
      let h = min(rem.h * dock.panes[pIdx].ratio, max(0.0'f32, rem.h - 60.0'f32))
      let r = Rect(x: rem.x, y: rem.y, w: rem.w, h: h)
      dock.panes[pIdx].rect = r
      setNodeRect(screen, dock.panes[pIdx].nodeId, r, true)
      rem.y += h + gap; rem.h = max(0.0'f32, rem.h - h - gap)
    of dzBottom:
      let h = min(rem.h * dock.panes[pIdx].ratio, max(0.0'f32, rem.h - 60.0'f32))
      let r = Rect(x: rem.x, y: rem.y + max(0.0'f32, rem.h - h), w: rem.w, h: h)
      dock.panes[pIdx].rect = r
      setNodeRect(screen, dock.panes[pIdx].nodeId, r, true)
      rem.h = max(0.0'f32, rem.h - h - gap)
    of dzLeft:
      let w = min(bounds.w * dock.panes[pIdx].ratio, max(0.0'f32, rem.w - 80.0'f32))
      let r = Rect(x: rem.x, y: rem.y, w: w, h: rem.h)
      dock.panes[pIdx].rect = r
      setNodeRect(screen, dock.panes[pIdx].nodeId, r, true)
      rem.x += w + gap; rem.w = max(0.0'f32, rem.w - w - gap)
    of dzRight:
      let w = min(bounds.w * dock.panes[pIdx].ratio, max(0.0'f32, rem.w - 80.0'f32))
      let r = Rect(x: rem.x + max(0.0'f32, rem.w - w), y: rem.y, w: w, h: rem.h)
      dock.panes[pIdx].rect = r
      setNodeRect(screen, dock.panes[pIdx].nodeId, r, true)
      rem.w = max(0.0'f32, rem.w - w - gap)
    of dzCenter, dzFloating, dzNone:
      discard

  var centerIdxs: seq[int] = @[]
  for pIdx in 0 .. dock.panes.high:
    if not dock.panes[pIdx].detached and dock.panes[pIdx].zone == dzCenter:
      centerIdxs.add(pIdx)
  if centerIdxs.len > 0:
    let n = centerIdxs.len
    let totalGap = gap * float32(n - 1)
    let cw = max(1.0'f32, (rem.w - totalGap) / float32(n))
    for k, pIdx in centerIdxs:
      let r = Rect(x: rem.x + float32(k) * (cw + gap), y: rem.y, w: cw, h: rem.h)
      dock.panes[pIdx].rect = r
      setNodeRect(screen, dock.panes[pIdx].nodeId, r, true)
