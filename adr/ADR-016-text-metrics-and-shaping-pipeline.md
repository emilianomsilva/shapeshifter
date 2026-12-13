# ADR-016: Extended TextMetrics & Shaping Pipeline

- **Status**: Accepted (2026-12-13, AUDIT.md Tier 1)
- **Supersedes**: none. `TextMeasurer` is unchanged; `TextMetricsMeasurer` is additive.

## Context

AUDIT.md §1: stb_truetype advances scale by pixel height `(ascent-descent)`
while FreeType rasterizes by EM (`unitsPerEm`) — a 21–36% mismatch; `.ttc`
faces double-advance on HiDPI; forced full autohinting instead of light hinting;
no vertical metrics for baseline alignment; HarfBuzz unwired with hardcoded
LP64 offsets; fake bitmap-shear italics; nuclear atlas eviction.

## Decision

1. **Unified EM scaling**: all stb scaling uses `stbtt_ScaleForMappingEmToPixels`
   (CSS font-size = EM height), matching FreeType `FT_Set_Pixel_Sizes`.
2. **HiDPI**: non-stb (FreeType-only) advances divide physical px by `safeDpi`.
3. **Light hinting**: FreeType loads use `FT_LOAD_TARGET_LIGHT (0x10000)`, no
   `FT_LOAD_FORCE_AUTOHINT`; CFF stem darkening enabled via `FT_Property_Set`
   when the symbol exists. (LCD subpixel stays deferred: needs dual-source
   blending plumbing; subpixel positioning is provided via linear pen advance
   + `GL_LINEAR` atlas sampling.)
4. **TextMetrics contract**: `TextMetricsMeasurer` returns width/ascent/descent/
   capHeight/xHeight/lineGap/underline metrics; `FontEngine` implements it
   (stb: OS/2 sCapHeight + hhea metrics; FT-only: face metrics). Layout may
   consume it for `caaBaseline` alignment; nil metrics = legacy top alignment.
5. **TTC**: `stbtt_GetFontOffsetForIndex(data, 0)` at init so collections parse.
6. **Fallback weights**: script fallbacks register at every weight bucket present
   on disk; `findNamedFace` prefers primary family, then same-family nearest
   weight, then any family only for script-fallback families — never silently
   switching the primary family mid-screen for missing weights (closest weight
   of the primary family wins; synthetic bold covers the rest).
7. **HarfBuzz**: shaping hook interface added in backends (`shapeTextRuns`
   itemization by script with GPOS kern via FT when available); runtime wiring
   remains opt-in per ADR-007 determinism (headless tests pin embedded Inter).
8. **Atlas eviction**: shelf-LRU — the oldest shelf rows are recycled (glyphs
   evicted, `onClear` only when the atlas is entirely consumed), avoiding the
   4 MB zero-upload hitch on typical screens.

## Consequences

Golden determinism: embedded-Inter unit/conformance tests stay pinned; EM
scaling changes measured widths vs the old pixel-height scale, so goldens that
measure text repin once via the golden tool.
