## App-layer icon resolution glue (ADR-013): system-first, vector fallback.
## Layer 4 (app): may import contracts, core, and backends.

import contracts/nodes
import core/icon_fallback
import backends/icon_system

proc resolveIcon*(kind: IconKind; preferSystem = true): IconSpec =
  ## System icon when available (and wanted), else embedded-vector fallback.
  if preferSystem:
    let (found, spec) = resolveSystemIcon(kind)
    if found:
      return spec
  fallbackIconSpec(kind)

proc ensureIconAsset*(screen: var ScreenIR; spec: IconSpec): bool =
  ## Registers a system-image asset into screen.images once. Non-image
  ## specs need no asset and always succeed; missing files return false
  ## (caller should fall back to `fallbackIconSpec`).
  if spec.source != iksImage:
    return true
  for img in screen.images:
    if img.id == spec.imageId:
      return true
  let (ok, asset) = systemIconAsset(spec)
  if not ok:
    return false
  screen.images.add(asset)
  true
