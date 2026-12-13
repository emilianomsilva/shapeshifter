# ADR-015: DrawCmd v3 & VisualStyle v3 Additive Extensions

- **Status**: Accepted (2026-12-13, AUDIT.md Tier 1)
- **Supersedes**: none. Extends contracts additively; every new field zero-defaults to legacy behavior.

## Context

AUDIT.md §2/§3 found: scissor-only clipping (sharp corners bleed over rounded
cards), no group opacity (animator multiplies per-child alphas, X-ray artifacts),
polyline-only paths (no Beziers/caps/joins), single shadow, no exterior focus
outline, no rotation on Transform2D, no BoxFit crop on cmdImage, no font role on
cmdText, and dead monospace handling in cursor measurement.

## Decision

Additive contract extensions (DrawCmd Schema still reports 1.0/2.0; new kinds append):

1. `cmdClipPush.clipRadii/hasClipRadii` — analytic rounded clip in GL (SDF mask
   uniform stack) and software renderer (mask test); zero radii = square clip.
2. `cmdLayerPush/cmdLayerPop` — pooled-FBO group opacity in GL; software renderer
   composites the layer region at group opacity; `backdropBlurRadius > 0` requests
   frosted-glass blur of the already-drawn backdrop (2-pass box blur, software +
   snapshot blit in GL where an FBO is available, flat wash fallback otherwise).
3. `VisualStyle.shadows: seq[BoxShadow]` + `outlineColor/Width/Offset` —
   multi-layer elevation and non-layout-shifting exterior focus rings. Core
   emitters emit `shadows` when non-empty, else the legacy single `shadow`.
4. `cmdPath.strokeCap/strokeJoin/dashArray/fillRule` + `VectorPathOp.opKind`
   (voQuad/voCubic/voArc flattened at emission in core, so backends and goldens
   keep consuming plain polylines). Stroke quads gain round caps/joins via
   disc stamps at joints/ends; dashes clip the polyline before stroking.
5. `Transform2D.rotationRad/originX/originY` — lerp/compose/apply handle rotation;
   AABB of the rotated rect is returned by `applyTransformToRect` (documented
   approximation; per-cmd rotation matrices are a backend concern).
6. `cmdImage.srcRect/hasSrcRect` — UV-normalized BoxFit crop.
7. `cmdText.fontRole` — 0 primary family, 1 icon-font face (Fluid/emoji-ready).

## Consequences

- Headless determinism preserved: zero defaults reproduce legacy DrawCmd streams
  byte-for-byte except where AUDIT Tier-0 fixes intentionally change emission
  (icon stroke scaling, focus styles, theme tokens) — those repin goldens via
  `tools/golden_update.nim --confirm`.
- Layer isolation preserved: flattening lives in core; FBO/clip-mask machinery
  lives only in backends.
