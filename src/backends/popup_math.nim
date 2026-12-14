## Shared pure-Nim popup anchor geometry helper (Layer 3 backends).

import contracts/os_types

proc computePopupOrigin*(spec: NativePopupSpec): tuple[x, y: int32] =
  ## Computes logical (x, y) relative to parent window from anchorRect, anchor edge, and offset.
  let pw = max(16'i32, spec.width)
  let ax = int32(spec.anchorRect.x)
  let ay = int32(spec.anchorRect.y)
  let aw = int32(spec.anchorRect.w)
  let ah = int32(spec.anchorRect.h)
  case spec.anchor
  of paTopLeft:
    result = (ax + spec.offsetX, ay + spec.offsetY)
  of paBottomLeft:
    result = (ax + spec.offsetX, ay + ah + spec.offsetY)
  of paTopRight:
    result = (ax + aw - pw + spec.offsetX, ay + spec.offsetY)
  of paBottomRight:
    result = (ax + aw - pw + spec.offsetX, ay + ah + spec.offsetY)
