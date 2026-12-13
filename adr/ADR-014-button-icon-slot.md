# ADR-014: Button Icon Slot From Normalized Vector Paths

- **Status**: Accepted
- **Date**: 2026-12-13
- **Deciders**: button icon lane (widget-layer capability work)

## Context

Button nodes already carry normalized vector paths that the draw builder
scales to the full node rect, but the declarative widget layer had no way
to supply them. Buttons therefore had no leading icon slot: an icon-only
button and an icon-plus-label button need reserved space, a bounded icon
box, and a label offset, none of which a full-rect path fill provides.
Other node kinds (for example baked panels) must keep the existing
full-rect path behavior unchanged.

## Decision

1. **Widget field (additive, zero-default).** `Widget` gains
   `iconPaths: seq[VectorPathOp]` (`src/widgets/widget_types.nim`), the
   normalized `[0..1]` path operations with fill/stroke colors and widths
   already defined by the node contracts. Empty means no icon.
2. **Catalog constructor.** `button()` gains a trailing optional
   `icon: seq[VectorPathOp] = @[]` parameter, stored on the widget. Every
   existing call site compiles unchanged.
3. **Reconciler.** The `wkButton` mapping copies a non-empty `iconPaths`
   onto the emitted button node's path list; other widget kinds are
   unaffected.
4. **Draw builder (buttons only).** For a button node with paths, the
   full-rect path scaling is replaced by an icon box: a square of
   `min(rect.h * 0.62, 20.0)`, centered when the label is empty and
   otherwise placed at the left padding inset, vertically centered.
   Non-button nodes keep full-rect scaling. With an icon and a label,
   start- and center-aligned labels shift right by the box width plus a
   6px gap, and the fitted/clipped label area shrinks by the same amount;
   end-aligned labels are unchanged.
5. **Flex intrinsic width.** A `wkButton` with both an icon and text adds
   the icon box width (derived from its constrained height, using the same
   formula as the draw builder) plus the 6px gap to its measured width.
6. **No schema or wire change.** The node path list and its emission
   already exist; this decision only adds a widget-layer source for them
   and a button-specific placement rule.

## Consequences

- Compatibility: a defaulted constructor parameter and an additive
  zero-default widget field. With no icon supplied, emitted draw commands
  are identical to before — zero golden churn.
- Callers supply paths in normalized coordinates with explicit colors;
  existing opacity scaling of path colors applies unchanged.
- Known limits: the icon box formula is duplicated in the draw builder
  and the flex leaf and must stay in sync; end-aligned labels do not
  reserve icon space for fitting, so a long end-aligned label can overlap
  the icon in a fixed-width rect.

## Verification Rule

`nimble gate` green, including new headless coverage: no-icon button
commands match the prior sequence field-by-field, icon-only paths fall
inside the centered icon box, icon-plus-label paths sit at the left inset
with the label shifted by box plus gap (and unshifted for end alignment),
the reconciler carries the icon onto the button node, a panel keeps
full-rect path scaling, and flex layout grows the row by the icon box.
