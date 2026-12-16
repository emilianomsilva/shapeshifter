# ADR-012: Flutter-Parity Roadmap (Phases 0-12)

- **Status**: Accepted
- **Date**: 2026-12-12
- **Deciders**: project owner direction (parity roadmap approved 2026-12-12;
  icons explicitly deferred by the owner to a later phase)
- **Builds on**: ADR-007 (Nim-only target — unchanged), ADR-008 (widget events:
  portable router + Nim closure sugar — unchanged), ADR-010 (wasm32-wasi
  engine target — unchanged; JS remains confined to `tools/wasm/`)

## Context

The declarative widget layer (`src/widgets/`, Layer 2.5) already mirrors
Flutter's core protocol: pure `Widget` descriptions, `BoxConstraints`
(constraints-down / sizes-up), a keyed reconciler preserving caret/selection/
scroll across rebuilds, and emission into the same `InteractiveNode` /
`DrawCmd` engine as baked HTML/CSS. What remained was breadth: the layout
vocabulary (constrained/aspect/fractional/overflow/intrinsic/offstage/
positioned), scroll views, gestures, animation, navigation/overlays, the
material widget catalog, selectable text/media, snapshot states, and full
semantics/accessibility.

A foundation layer implementing the *contracts* for that breadth has landed
(frozen; see Decisions). This ADR records the tiering and phase order for
filling in the behavior on top of it, so later waves do not redesign settled
types. The machine-readable status lives in the parity matrix at the end of
`docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 10.

Invariants that do not move (AGENTS.md): desktop-only Nim binaries
(ADR-007: `shapeshifter build|check -nim` is the only target; the WASM
engine per ADR-010 is still Nim-compiled, not a new language target);
zero browser/WebView at runtime; pure-Nim deterministic core (no wall-clock
reads in `src/core/`/`src/widgets/`); UTF-8 rune-indexed text; i18n-first;
fixed-width contract numerics; exhaustive enum handling; strict
`nim.cfg` warnings-as-errors with `nimble gate` green at every phase.

## Decision

### Parity tiers

- **Tier A — Framework parity (Phases 0-5).** Engine completeness with no new
  visual widgets: roadmap/docs, inherited scope + lifecycle/focus plumbing,
  layout completion, scroll views, gestures/pointer, implicit animation.
- **Tier B — Widget catalog parity (Phases 6-10).** Navigation and overlays,
  the material/desktop widget set, text-field/selectable-text/image media
  surfaces, snapshot (loading/data/error) hosts, and data-surface completion
  (grid/page/carousel behaviors).
- **Tier C — Semantics & hardening (Phases 11-12).** Semantics tree and
  accessibility completeness (roles, hints, values, focus traversal), then a
  spec-first conformance/docs/audit hardening pass per phase.

**Icons are deferred** to a phase after this roadmap (owner decision). No
icon font, icon catalog, or `wkIcon` work is in scope for Phases 0-12; image
surfaces reference baked assets by `imgId` only.

### Phase list

| Phase | Scope |
| :--- | :--- |
| 0 | ADR/docs: this ADR + `docs/13` parity matrix |
| 1 | Framework core: `InheritedScope`/MediaQuery-lite, mount/unmount lifecycle hooks, focus-scope tagging, `stateKey` helper |
| 2 | Layout completion: intrinsic sizes, `wkConstrainedBox`/`wkAspectRatio`/`wkFractionallySized`/`wkOverflowBox`/`wkIntrinsicWidth`/`wkIntrinsicHeight`/`wkOffstage`/`wkBaseline`/`wkPositioned`/`wkFittedBox` |
| 3 | Scroll views: `wkListView`/`wkGridView`/`wkPageView`/`wkSingleChildScroll` (with `virtualList`/`carousel` presets), `ScrollPhysics`, `AxisKind`, geometry payloads |
| 4 | Gestures & pointer: `wkGestureDetector`/`wkAbsorbPointer`/`wkIgnorePointer`/`wkMouseRegion`/`wkFocusScope` over the `evTap`..`evPointerCancel` event kinds (ADR-008 router + closure sugar unchanged) |
| 5 | Animation: `wkAnimatedBuilder`/`wkAnimatedContainer`/`wkAnimatedSwitcher` (with `animatedOpacity` preset), retained anim fields, explicit-`dt` stepping |
| 6 | Navigation & overlays: `wkNavigator`/`wkDialog`/`wkBottomSheet`/`wkPopupMenu`/`wkTooltip` |
| 7 | Material/desktop catalog: `wkAppBar`/`wkTabBar` (with `navigationBar`/`navigationRail`/`segmented` presets)/`wkTabView`/`wkSwitch`/`wkChip`/`wkProgress`/`wkListTile`/`wkCard`/`wkExpansionTile`/`wkAvatar`/`wkTextInput` (with `searchBar` preset)/`wkSlider` (with `rangeSlider` preset)/`wkBadge`/`wkStepper`, date/time pickers, `wkPageView` carousel preset |
| 8 | Text & media: `wkSelectableText`/`wkTextField`/`wkImage` (BoxFit scaling applied at draw time) |
| 9 | Snapshot states: `wkSnapshot` loading/data/error hosts |
| 10 | Data-surface completion: grid/page/carousel behaviors and form-surface hardening |
| 11 | Semantics & accessibility: `wkSemantics`, a11y roles/hints/values, focus traversal |
| 12 | Parity hardening: per-phase conformance suites (spec-first, Invariant 5), docs refresh, audit drift checks, `nimble gate` |

### Frozen foundation decisions (landed; do not rename/remove)

- `src/contracts/layout_ext_types.nim`: `BoxFit` (`bfFill`, `bfContain`,
  `bfCover`, `bfFitWidth`, `bfFitHeight`, `bfNoneFit`, `bfScaleDown`),
  `ScrollPhysics` (`spClamping`, `spBouncing`, `spNeverScroll`), `AxisKind`
  (`axVertical`, `axHorizontal`); re-exported by `src/widgets/widget_types.nim`.
- `src/contracts/events.nim`: `UiEventKind` appended `evTap`, `evDoubleTap`,
  `evLongPress`, `evPanStart`, `evPanUpdate`, `evPanEnd`, `evScaleUpdate`,
  `evPointerMove`, `evPointerCancel`; `UiEvent` fields `px`, `py`, `deltaX`,
  `deltaY`, `scaleFactor` (`float32`), `pointerId`, `pointerKind` (`int32`);
  `UiInputState` fields `pointerKind`, `pointerCount`, `secondX`, `secondY`,
  `pointerCancelled`, `prevMouseX`, `prevMouseY`.
- `src/contracts/nodes.nim`: `NodeKind` appended `nkSwitch`, `nkProgress`;
  `InteractiveNode.a11yHint`/`a11yValue`; `VirtualListState.scrollX`,
  `axisHorizontal`, `pageIndex`, `crossCount`.
- `src/contracts/widget_types.nim`: `FormControlSpec.progressValue`,
  `indeterminate`, `rangeMin`, `rangeMax`.
- `src/contracts/os_types.nim`: `A11yRole` appended `arSlider`, `arSwitch`,
  `arProgress`, `arTab`, `arImage`.
- `src/widgets/widget_types.nim`: 54 parity `WidgetKind`s from `wkPositioned`
  through `wkSnapshot`; `Widget` parity fields (`minW`, `minH`, `aspect`,
  `fit`, `fracW`, `fracH`, `offstage`, `posL`..`posB`, `scrollPhys`, `axis`,
  `crossCount`, `crossSpacing`, `childAspect`, `semLabel`/`semHint`/`semValue`,
  `imgId`, `initialRoute`, `hasTabSel`, `tabSel`, `expandedInit`,
  `hasExpandedInit`, `progValue`, `progIndeterminate`, `dateY`/`dateM`/`dateD`,
  `hour`, `minute`, `snapKind`, `skipFocus`, `focusGroup`, `animDuration`,
  `onGesture`/`onTap`/`onMountHook`/`onUnmountHook` closures);
  `RetainedWidgetState` parity fields (`pageIdx`, `tabIndex`, `expanded`,
  `progVal`, `routeStack`, `routeResult`, `animFrom`/`animTo`/`animElapsed`/
  `animDurationR`/`animActive`, `focusGroupR`, `mountHook`, `unmountHook`).
- `src/widgets/constraints.nim`: `CrossAxisAlignment.caaBaseline` (layout
  currently falls back to a top offset: `TextMeasurer` is width-only, so a
  baseline metric is deferred — see docs/13 parity matrix).
- `src/widgets/flex_leaf.nim`: intrinsic leaf sizes for the new leaf kinds;
  `src/widgets/flex_layout_ext.nim`: `layoutParityKind` dispatch (consulted
  first by `flex_layout.layoutRel`) plus exported `intrinsicWidth`/
  `intrinsicHeight`; `flex_layout`'s own case keeps unreachable dummy
  branches for compiler exhaustiveness.
- `src/widgets/reconciler.nim`: maps parity kinds to node kinds, emits no
  panel for wrapper kinds, copies semantics/image payloads, builds
  `nkSwitch`/`nkProgress`/`nkSlider`(range)/`nkViewport`(scroll) payloads;
  core draws/handles `nkSwitch`/`nkProgress` (`widgets_forms`, `interaction`,
  `a11y_tree`, `draw_builder`); audit drift rules in `tools/audit/` pin every
  new identifier in docs/13.

## Consequences

- Later waves extend behavior inside the frozen types; renaming a frozen
  identifier requires a superseding ADR (Invariant 12) plus audit/doc updates.
- Phase work stays Nim-only and desktop-first per ADR-007. The ADR-010 WASM
  engine consumes the same pure contracts/core/widgets, so parity ports to
  `tools/wasm/` for free once phases land; no JS is added outside `tools/wasm/`.
- Event handling keeps ADR-008's split: the portable `(id, kind)` router is
  the spec'd path; `onGesture`/`onTap`/`onMountHook`/`onUnmountHook` closures
  are Nim sugar excluded from cross-language conformance parity.
- Baseline alignment and `BoxFit` child scaling are documented deferrals
  (width-only measurer; draw-time scaling), not silent gaps.

## Verification Rule

Each phase MUST land with `nimble gate` green (audit 0 violations, unit +
conformance 100%) and its row in the docs/13 parity matrix updated in the
same change. Behavior changes follow Invariant 5: update `spec/*.json`,
`spec/conformance/*.json`, and `docs/*.md` first where golden vectors apply,
then Nim code. No phase may claim icon support.
