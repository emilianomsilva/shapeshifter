## Semantics/a11y widget wrappers (parity Phase 11).
## Layer 2.5 (widgets): imports sibling widget modules only.
## The reconciler copies semLabel/semHint/semValue from any emitted node
## onto its InteractiveNode a11y fields, so these wrappers only stamp
## widget fields (core/a11y_tree then derives roles/values/hints).

import ./[catalog, widget_types]

proc semantics*(id: string; child: Widget; label = ""; hint = "";
                value = ""): Widget =
  ## wkSemantics passthrough boundary: stamps non-empty label/hint/value
  ## onto the child so the emitted node carries them (wkSemantics itself
  ## emits no panel node).
  var c = child
  if label.len > 0: c.semLabel = label
  if hint.len > 0: c.semHint = hint
  if value.len > 0: c.semValue = value
  result = Widget(id: id, kind: wkSemantics, visible: true, children: @[c])

proc mergeSemantics*(id: string; label: string;
                     children: seq[Widget]): Widget =
  ## Merged semantics container: a column whose panel node carries the
  ## accessible label for the whole group.
  result = column(id = id, children = children)
  result.semLabel = label

proc excludeSemantics*(child: Widget): Widget =
  ## Layout-neutral semantics exclusion: the child still lays out, paints and
  ## hit-tests normally, but reconcile propagates `semExcluded` and the A11yTree
  ## omits the subtree.
  result = child
  result.semExcluded = true
