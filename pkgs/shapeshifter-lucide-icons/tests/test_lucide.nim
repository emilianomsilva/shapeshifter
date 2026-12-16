## shapeshifter-lucide-icons package test (run via `nimble test_lucide_icons`
## from the shapeshifter repo root): generated data sanity, name/kind
## resolution, and fallback-provider integration with core/icon_fallback.

import std/times
import contracts/[draw_cmd, geometry, nodes, style]
import core/[icon_draw, icon_fallback]
import shapeshifter_lucide_icons

proc pointsInRange(spec: IconSpec): bool =
  if spec.paths.len == 0:
    return false
  for op in spec.paths:
    for v in op.points:
      if v < -0.05'f32 or v > 1.05'f32:
        return false
  true

proc main() =
  doAssert LucideIconNames.len == 60
  # Stress: resolve + validate every bundled icon (normalization bounds).
  let stressStart = epochTime()
  var totalOps = 0
  for name in LucideIconNames:
    let spec = lucideIconSpec(name)
    doAssert spec.paths.len > 0, name
    doAssert pointsInRange(spec), name
    totalOps += spec.paths.len
  let stressMs = (epochTime() - stressStart) * 1000.0
  echo "  lucide stress: ", LucideIconNames.len, " icons, ", totalOps,
    " path ops resolved in ", int(stressMs), " ms"
  doAssert stressMs < 5000.0 and totalOps > 100
  let search = lucideIconSpec("search")
  doAssert search.source == iksVector and search.paths.len >= 2 and search.useCurrentColor
  doAssert pointsInRange(search)
  let gear = lucideIconForKind(ikSettings)
  doAssert gear.kind == ikSettings and gear.paths.len >= 2 and pointsInRange(gear)
  doAssert lucideIconForKind(ikArrowLeft).mirrorRtl
  doAssert lucideIconForKind(ikNone).paths.len == 0
  doAssert lucideIconSpec("definitely-not-an-icon").paths.len == 0

  # Named (kind=ikNone) vector specs still draw through emitIconDrawCmds.
  var cmds: seq[DrawCmd] = @[]
  let node = InteractiveNode(id: "i1", kind: nkIcon, icon: search,
                             rect: Rect(x: 0.0'f32, y: 0.0'f32, w: 24.0'f32, h: 24.0'f32),
                             visible: true)
  emitIconDrawCmds(node, VisualStyle(), 1.0'f32, false, cmds)
  doAssert cmds.len > 0

  # Fallback provider: builtin first, Lucide after init, reset afterwards.
  let builtin = fallbackIconSpec(ikSearch)
  doAssert builtin.paths.len > 0
  initLucideIcons()
  let custom = fallbackIconSpec(ikSearch)
  doAssert custom.kind == ikSearch
  doAssert custom.paths.len == search.paths.len
  doAssert custom.paths[0].points != builtin.paths[0].points
  fallbackIconProvider = nil
  doAssert fallbackIconSpec(ikSearch).paths[0].points == builtin.paths[0].points
  echo "test_lucide passed (60 icons, name/kind resolution, fallback provider)."

when isMainModule:
  main()
