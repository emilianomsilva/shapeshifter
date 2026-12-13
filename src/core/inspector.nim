## Pure Built-In DevTools Inspector Overlay (IR v2.0.0 Phase 12).
## Emits box-model padding/border overlays and live HUD (DrawCmd count, frame ms, active classes).
## Zero OS/C dependencies; stripped automatically in standard release builds unless -d:shapeshifterInspector.

import std/[strutils]
import contracts/[draw_cmd, geometry, nodes, reactive_types]
import ./interaction

func inspectNodeSummary*(node: InteractiveNode): string =
  let clsList = if node.activeClasses.len > 0: node.activeClasses.join(",") else: "none"
  let bStr = if node.bindKey.len > 0: " bind=" & node.bindKey else: ""
  result = "#" & node.id & " [" & $int(node.rect.x) & "," & $int(node.rect.y) &
           " " & $int(node.rect.w) & "x" & $int(node.rect.h) & "] cls=" & clsList & bStr

proc emitInspectorOverlay*(screen: ScreenIR; metrics: InspectorMetrics; cmds: var seq[DrawCmd]) =
  ## Draws crisp non-intrusive DevTools bounding boxes and frame telemetry HUD on top of cmds.
  if not metrics.enabled: return
  const
    BoxBorder = Color(r: 34'u8, g: 211'u8, b: 238'u8, a: 235'u8)
    BoxFill = Color(r: 34'u8, g: 211'u8, b: 238'u8, a: 36'u8)
    PadFill = Color(r: 16'u8, g: 185'u8, b: 129'u8, a: 45'u8)
    HudBg = Color(r: 10'u8, g: 14'u8, b: 24'u8, a: 238'u8)
    HudBorder = Color(r: 245'u8, g: 158'u8, b: 11'u8, a: 255'u8)
    HudText = Color(r: 253'u8, g: 230'u8, b: 138'u8, a: 255'u8)
    Trans = Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8)

  var hoveredSummary = "hover: none (move pointer over widget)"
  let targetId = if metrics.hoveredId.len > 0: metrics.hoveredId else: metrics.focusedId
  if targetId.len > 0:
    let hIdx = findNodeIndex(screen.nodes, targetId)
    if hIdx >= 0 and isAncestorTreeVisible(screen.nodes, hIdx):
      let n = screen.nodes[hIdx]
      let r = n.rect
      cmds.add(DrawCmd(kind: cmdRect, rect: r, fillColor: BoxFill,
                       borderColor: BoxBorder, borderWidth: 1.0'f32, radius: 0.0'f32))
      let p = n.styleNormal.padding
      if p.left > 0.0'f32 or p.top > 0.0'f32:
        let inner = Rect(x: r.x + p.left, y: r.y + p.top,
                         w: max(0.0'f32, r.w - p.left - p.right),
                         h: max(0.0'f32, r.h - p.top - p.bottom))
        cmds.add(DrawCmd(kind: cmdRect, rect: inner, fillColor: PadFill,
                         borderColor: Trans, borderWidth: 0.0'f32, radius: 0.0'f32))
      hoveredSummary = inspectNodeSummary(n)

  let hudW = min(560.0'f32, max(280.0'f32, metrics.windowW - 24.0'f32))
  let hudRect = Rect(x: 12.0'f32, y: max(12.0'f32, metrics.windowH - 54.0'f32), w: hudW, h: 42.0'f32)
  cmds.add(DrawCmd(kind: cmdRect, rect: hudRect, fillColor: HudBg,
                   borderColor: HudBorder, borderWidth: 1.0'f32, radius: 6.0'f32))
  let msTenths = int32(max(0.0'f32, metrics.frameTimeMs) * 10.0'f32 + 0.5'f32)
  let msStr = $(msTenths div 10) & "." & $(msTenths mod 10) & "ms"
  let hudLine1 = "INSPECTOR [F12] | Win:" & $metrics.activeWindowCount &
                 " | DrawCmd:" & $metrics.drawCmdCount & " | " & msStr &
                 " (" & $metrics.fpsEstimate & " FPS)"
  cmds.add(DrawCmd(kind: cmdText, x: hudRect.x + 10.0'f32, y: hudRect.y + 4.0'f32, lineHeight: 16.0'f32,
                   text: hudLine1, fontSize: 11.0'f32, fontWeight: 700'i32, color: HudText))
  cmds.add(DrawCmd(kind: cmdText, x: hudRect.x + 10.0'f32, y: hudRect.y + 21.0'f32, lineHeight: 16.0'f32,
                   text: hoveredSummary, fontSize: 11.0'f32, fontWeight: 400'i32,
                   color: Color(r: 186'u8, g: 230'u8, b: 253'u8, a: 255'u8)))

proc describeScreenTree*(screen: ScreenIR): string =
  ## Phase 12 inspector dump: header line plus one line per node in stored
  ## z-order (nodes are kept in painter's z-order in ScreenIR).
  var lines: seq[string] = @[]
  lines.add("screen " & screen.screenId & " nodes=" & $screen.nodes.len &
            " window=" & $int(screen.refW1) & "x" & $int(screen.refH1))
  for i, n in screen.nodes:
    lines.add("#" & $i & " " & n.id & " [" & $n.kind & "] x=" & $int(n.rect.x) &
              " y=" & $int(n.rect.y) & " w=" & $int(n.rect.w) & " h=" & $int(n.rect.h))
  result = lines.join("\n")
