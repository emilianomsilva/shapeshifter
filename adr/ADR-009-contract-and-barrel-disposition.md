# ADR-009: Contract Object Shape + Barrel Export Disposition

- **Status**: Accepted (owner sign-off 2026-12-12)
- **Date**: 2026-12-11
- **Deciders**: project owner direction (post-audit backlog closure, superseding no prior ADR)

## Context

The Phase 20 agnostic audits flagged three design-debt items: `InteractiveNode`
(`src/contracts/nodes.nim`, ~60 exported fields) and `Widget`
(`src/widgets/widget_types.nim`, ~50 fields) as god-objects, and barrel modules
(`src/widgets/widgets.nim`, `src/core/scene3d.nim`,
`src/backends/platform_wayland.nim`) re-exporting sibling modules wholesale
(double exports: `flex_leaf` via `flex_layout`, mesh builders via `scene3d`,
`wayland_probe` via `platform_wayland`).

## Decision

1. **Flattened contract objects are retained.** `InteractiveNode` mirrors the
   IR v2 JSON node 1:1 (`spec/ir_schema_v1.json`/`v2`); regrouping per-kind
   fields into nested objects would break IR serialization compatibility and
   touch every construction/access site for no behavioral gain. Per-kind
   payloads are already grouped sub-objects (`ViewportSpec`, `TableSpec`,
   `FormControlSpec`, `Scene2D`/`Scene3D`, `TextAreaSpec`,
   `VirtualListState`), and runtime-only state (rect/display/caret/scroll)
   is segregated and commented at `nodes.nim` runtime section. `Widget`
   intentionally mirrors the same payload grouping so the reconciler can
   emit nodes field-for-field.
2. **WaylandLibs split is the template for future growth**: new backend
   state goes into focused sub-objects (`WlCoreLibs`, `XdgLibs`,
   `CursorLibs`, `EglLibs`, `XkbLibs`) rather than one flat ref object.
3. **Barrels are package-level API by design** (`widgets/widgets.nim` exports
   its 10 modules as the public Layer-2.5 surface; internal modules import
   siblings directly). Double re-exports are removed: `flex_layout` no
   longer re-exports `flex_leaf`, `scene3d` no longer re-exports
   `mesh_builders`/`mesh3d_forms`, `platform_wayland` no longer re-exports
   `wayland_probe` — consumers import the owning module. Selective
   per-symbol barrels were considered and rejected: the symbol surface is
   the package API and per-symbol lists drift silently (compile errors in
   consumers are the only guard, which module barrels already provide via
   the audit's import checks).

## Consequences

- Accepted: flat contract objects remain wide; new per-kind data must go
  into a named sub-object, never as new loose fields on `InteractiveNode`.
- Revisit trigger: an IR v3 schema bump is the only point at which
  regrouping `InteractiveNode` is cost-effective; file a superseding ADR then.

## Verification Rule

`nimble gate` green; `grep -rn "export flex_leaf\\|export mesh3d_forms\\|export mesh_builders\\|export wayland_probe" src/` returns nothing; new `InteractiveNode` fields must be sub-objects or runtime-comment-section fields.

## Owner sign-off

Approved as-is by the project owner (Emiliano) on **2026-12-12**, in explicit
response to the disposition question put to him after the Phase 20 audits:
"Approve ADR-009 as-is" was selected over requiring decomposition
implementation. The flattened-contract and module-barrel dispositions above
are therefore owner-approved decisions, not assistant assumptions. Revisit
only at an IR v3 schema bump (see Verification Rule trigger).
