## Pure Flutter BoxConstraints & Layout Primitives (Constraints-Down / Sizes-Up).
## Layer 2.5 (widgets): imports contracts/geometry ONLY (ZERO OS/GPU/FFI).

import contracts/geometry

const
  Unbounded* = 1.0e9'f32 ## Finite sentinel avoiding NaN/Inf across all targets.

type
  BoxConstraints* = object
    minW*: float32
    maxW*: float32
    minH*: float32
    maxH*: float32

  Size* = object
    w*: float32
    h*: float32

  MainAxisAlignment* = enum
    maaStart
    maaCenter
    maaEnd
    maaSpaceBetween
    maaSpaceAround
    maaSpaceEvenly

  CrossAxisAlignment* = enum
    caaStart
    caaCenter
    caaEnd
    caaStretch
    caaBaseline

func tight*(w, h: float32): BoxConstraints {.inline.} =
  let sw = max(0.0'f32, w)
  let sh = max(0.0'f32, h)
  BoxConstraints(minW: sw, maxW: sw, minH: sh, maxH: sh)

func loose*(maxW, maxH: float32): BoxConstraints {.inline.} =
  BoxConstraints(minW: 0.0'f32, maxW: max(0.0'f32, maxW), minH: 0.0'f32, maxH: max(0.0'f32, maxH))

func tightWidth*(w, maxH: float32): BoxConstraints {.inline.} =
  let sw = max(0.0'f32, w)
  BoxConstraints(minW: sw, maxW: sw, minH: 0.0'f32, maxH: max(0.0'f32, maxH))

func tightHeight*(maxW, h: float32): BoxConstraints {.inline.} =
  let sh = max(0.0'f32, h)
  BoxConstraints(minW: 0.0'f32, maxW: max(0.0'f32, maxW), minH: sh, maxH: sh)

func isBoundedW*(c: BoxConstraints): bool {.inline.} = c.maxW < Unbounded * 0.5'f32
func isBoundedH*(c: BoxConstraints): bool {.inline.} = c.maxH < Unbounded * 0.5'f32

func constrain*(c: BoxConstraints; s: Size): Size {.inline.} =
  let hiW = max(c.minW, c.maxW)
  let hiH = max(c.minH, c.maxH)
  Size(w: clamp(s.w, c.minW, hiW), h: clamp(s.h, c.minH, hiH))

func deflate*(c: BoxConstraints; pad: EdgeInsets): BoxConstraints {.inline.} =
  let hPad = max(0.0'f32, pad.left) + max(0.0'f32, pad.right)
  let vPad = max(0.0'f32, pad.top) + max(0.0'f32, pad.bottom)
  let nextMaxW = if c.isBoundedW(): max(0.0'f32, c.maxW - hPad) else: c.maxW
  let nextMaxH = if c.isBoundedH(): max(0.0'f32, c.maxH - vPad) else: c.maxH
  BoxConstraints(
    minW: min(max(0.0'f32, c.minW - hPad), nextMaxW),
    maxW: nextMaxW,
    minH: min(max(0.0'f32, c.minH - vPad), nextMaxH),
    maxH: nextMaxH
  )
