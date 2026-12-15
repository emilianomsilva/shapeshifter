## 2-resolution linear anchor inference and clean-fraction snapping.
## Specification: docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md Section 5.

import contracts/geometry

const
  SnapTargets = [
    0.0'f32,
    0.25'f32,
    0.333333'f32,
    0.5'f32,
    0.666667'f32,
    0.75'f32,
    1.0'f32
  ]
  SnapTolerance = 0.002'f32

func snapAnchorCoeff*(raw: float32): float32 =
  ## Snaps sub-pixel browser rounding noise within 0.002 to clean CSS fractions.
  for t in SnapTargets:
    if abs(raw - t) <= SnapTolerance:
      return t
  result = raw

func inferAnchor*(r1, r2: Rect; refW1, refH1, refW2, refH2: float32;
                  minW = 0.0'f32; minH = 0.0'f32): AnchorSpec =
  ## Computes linear resize coefficients (ax, ay, aw, ah) from two viewports.
  let dW = refW2 - refW1
  let dH = refH2 - refH1
  if dW == 0.0'f32 or dH == 0.0'f32:
    raise newException(ValueError, "Reference viewport widths and heights must differ for anchor inference.")
  result = AnchorSpec(
    ax: snapAnchorCoeff((r2.x - r1.x) / dW),
    ay: snapAnchorCoeff((r2.y - r1.y) / dH),
    aw: snapAnchorCoeff((r2.w - r1.w) / dW),
    ah: snapAnchorCoeff((r2.h - r1.h) / dH),
    minW: minW,
    minH: minH
  )

func evalInferredRect*(anc: AnchorSpec; r1: Rect; refW1, refH1, w, h: float32): Rect =
  ## Evaluates an inferred AnchorSpec at a given viewport size (w, h).
  let dW = w - refW1
  let dH = h - refH1
  result = Rect(
    x: r1.x + anc.ax * dW,
    y: r1.y + anc.ay * dH,
    w: max(anc.minW, r1.w + anc.aw * dW),
    h: max(anc.minH, r1.h + anc.ah * dH)
  )

func maxAnchorResidual*(anc: AnchorSpec; r1, r3: Rect;
                        refW1, refH1, refW3, refH3: float32;
                        checkX = true; checkY = true;
                        checkW = true; checkH = true): float32 =
  ## Returns the max pixel residual between the linear anchor prediction at
  ## (refW3, refH3) and the observed 3rd-sample rect r3. Axes whose reference
  ## dimension has no distinct interior midpoint can be disabled via check*.
  let pred = evalInferredRect(anc, r1, refW1, refH1, refW3, refH3)
  result = 0.0'f32
  if checkX: result = max(result, abs(pred.x - r3.x))
  if checkY: result = max(result, abs(pred.y - r3.y))
  if checkW: result = max(result, abs(pred.w - r3.w))
  if checkH: result = max(result, abs(pred.h - r3.h))
