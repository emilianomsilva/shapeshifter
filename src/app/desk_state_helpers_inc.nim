proc fmtCents(cents: int32): string =
  let c = max(0'i32, cents)
  let whole = c div 100'i32
  let frac = c mod 100'i32
  let fracStr = if frac < 10'i32: "0" & $frac else: $frac
  let wStr = $whole
  if wStr.len > 3:
    result = "$" & wStr[0 ..< wStr.len - 3] & "," & wStr[wStr.len - 3 .. ^1] & "." & fracStr
  else:
    result = "$" & wStr & "." & fracStr

proc fmtDeltaPct(bp: int32): string =
  let a = abs(bp)
  let whole = a div 100'i32
  let frac = a mod 100'i32
  let sign = if bp >= 0'i32: "+" else: "-"
  let fracStr = if frac < 10'i32: "0" & $frac else: $frac
  result = sign & $whole & "." & fracStr & "%"

proc syncBothScreens(app: var DeskApp) =
  discard syncBindings(app.screen, app.store, app.bindGeneration)
  discard syncBindings(app.detachedScreen, app.store, app.detachedBindGeneration)

proc setClassBoth(app: var DeskApp; nodeId, cls: string; active: bool) =
  let sIdx = findNodeIndex(app.screen.nodes, nodeId)
  if sIdx >= 0:
    if active: discard app.screen.nodes[sIdx].addClass(cls)
    else: discard app.screen.nodes[sIdx].removeClass(cls)
  let dIdx = findNodeIndex(app.detachedScreen.nodes, nodeId)
  if dIdx >= 0:
    if active: discard app.detachedScreen.nodes[dIdx].addClass(cls)
    else: discard app.detachedScreen.nodes[dIdx].removeClass(cls)

proc isInRightSubtree(nodes: openArray[InteractiveNode]; n: InteractiveNode): bool =
  if n.id == "rightPane": return true
  var pid = n.parentId
  var steps = 0
  while pid.len > 0 and steps <= nodes.len:
    if pid == "rightPane": return true
    let pIdx = findNodeIndex(nodes, pid)
    if pIdx < 0: return false
    pid = nodes[pIdx].parentId
    inc steps
  result = false

proc buildDetachedSubtree(src: ScreenIR): ScreenIR =
  ## Builds a standalone ScreenIR containing rightPane + all its descendants for secondary OS window.
  result = src
  result.nodes = @[]
  for n in src.nodes:
    if isInRightSubtree(src.nodes, n):
      var copyNode = n
      if copyNode.id == "rightPane":
        copyNode.dockZone = dzNone
        copyNode.visible = true
        copyNode.baseVisible = true
        copyNode.rect = Rect(x: 10.0'f32, y: 10.0'f32, w: 320.0'f32, h: 600.0'f32)
      result.nodes.add(copyNode)

