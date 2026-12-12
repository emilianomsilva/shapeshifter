## Phase B toolchain spike (ADR-010): proves Nim -> C -> wasm32-wasi reactor
## with exported scalar functions, instantiated under Node. Kept permanently
## as the regression fixture for the WASM toolchain (`nimble wasm_spike`).

import std/math

proc ssAdd*(a: int32; b: int32): int32 {.exportc.} =
  a + b

proc ssFscale*(x: float32): float32 {.exportc.} =
  x * 1.5'f32

proc ssSinSum*(x: float32): float32 {.exportc.} =
  sin(x) + x * 1.5'f32
