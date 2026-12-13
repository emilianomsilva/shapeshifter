# ADR-013: Appearance Overhaul — System-First Fonts and Icons

- **Status**: Accepted (owner direction, 2026-12-13)
- **Date**: 2026-12-13

## Context

Applications built with shapeshifter look dated: two competing palettes
(baked-HTML blue vs widget emerald), muddy low-contrast dark surfaces,
synthetic bold from a single embedded Inter-Regular, 6px radii, flat 1px
borders, no shadows in the widget layer, small type/targets, and no icons.

## Decision

1. **One token system.** A single seed-derived `ColorScheme` (Wave D
   generator) drives both baked HTML (`:root` tokens) and widgets. No
   second hard-coded palette.
2. **System-ui fonts first, embedded Inter fallback.** Apps resolve the
   native UI font per OS (Segoe UI / SF / Noto Sans…) via a backend
   discovery layer, with embedded Inter always registered as fallback.
   Tests and golden rendering stay pinned to embedded Inter for
   determinism. `ThemeData.fontFamily` selects the preferred family;
   real weight faces (400/500/600/700) replace synthetic bold.
3. **System icons first, embedded vectors fallback.** Icon buttons and
   icon slots carry a *semantic* `IconKind`, resolved by backend
   resolvers (Segoe Fluent Icons / SF Symbols / freedesktop icon theme)
   with an embedded vector set as the guaranteed fallback. Widgets stay
   platform-free; tests inject the fallback resolver.
4. **Shape/elevation/motion tokens.** Radius scale (8/12/16/28/pill),
   tonal surface steps, state-layer overlays, focus rings, elevation
   shadows on cards/dialogs, standardized transition durations.
5. **Determinism preserved.** Headless tests never depend on host fonts
   or host icons; system resolution is opt-in at app wiring time.

## Consequences

- Positive: apps look native on every OS; one palette across authoring
  modes; real bold/weights; icon buttons become first-class.
- Trade-offs: per-OS font/icon metrics vary (accepted for runtime apps,
  excluded from golden tests); Linux has no single icon font, so theme
  PNGs or the vector fallback carry that platform; SF Symbols/Segoe
  Fluent are *used when installed*, never redistributed (same rule as
  system fonts).
- ADR-007 (Nim-only), ADR-008 (events), ADR-010 (WASM) unchanged.
