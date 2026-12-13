## Pure layout/scroll extension enums (parity Phase 2/3, runtime + IR-safe).
## Layer 1 (contracts): zero imports; fixed-width primitives only.

type
  BoxFit* = enum
    bfFill
    bfContain
    bfCover
    bfFitWidth
    bfFitHeight
    bfNoneFit
    bfScaleDown

  ScrollPhysics* = enum
    spClamping
    spBouncing
    spNeverScroll

  AxisKind* = enum
    axVertical
    axHorizontal
