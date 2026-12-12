# ADR-008: Widget Event Handling — Portable Router + Nim Closure Sugar

- **Status**: Accepted (implementation scheduled Phase 17)
- **Date**: 2026-12-11
- **Deciders**: project owner (Emiliano) — Phase 15 planning decision D1

## Context

`src/widgets/widget_types.nim` `Widget` carries no callback fields. Event
handling today is imperative: apps (`src/app/hybrid_state.nim`, etc.) inspect
the `seq[UiEvent]` emitted by `src/core/interaction.nim` and switch on
`targetId`. This is portable and matches the frozen conformance model, but it
is not the ergonomic `onPressed`-style API Flutter developers expect, and
every app re-implements the same dispatch switch.

## Decision

Widget event handling gets **both** layers:

1. **Portable layer (spec'd, primary): an event-by-ID router.**
   A small pure router (contracts + core, no OS imports) maps
   `(widgetId, UiEventKind)` → handler registration and dispatches each
   `UiEvent` to at most one handler. Behavior is defined by a new golden
   conformance suite (`spec/conformance/test_widget_events_v1.json`, added in
   Phase 17) so the semantics — not the Nim syntax — are the contract.
   Apps that register no handlers keep today's switch-on-`UiEvent` behavior
   unchanged (additive, non-breaking).
2. **Nim sugar layer (convenience, non-portable): closure fields on `Widget`.**
   Constructors in `src/widgets/catalog.nim` accept optional closure
   parameters (e.g. `button(..., onPress = proc() = ...)`) stored on the
   widget and invoked by the router layer. Closures are Nim-only syntax and
   are **explicitly excluded** from `spec/conformance/*.json` parity suites;
   the router semantics underneath them are what conformance pins.

## Consequences

- **Positive**: Flutter-style ergonomics in Nim (`onPress`, `onTextChanged`
  style fields) without giving up the portable, testable dispatch model.
  Existing apps (hybrid/studio/desk) migrate incrementally.
- **Trade-offs**: Two ways to do the same thing must be documented clearly:
  router registration is the portable path; closure fields are sugar that
  registers into the same router per-widget.
- **Constraints**: No callbacks in `src/contracts/` (Layer 1 stays pure value
  types per Invariant 4). Closure fields live only in
  `src/widgets/widget_types.nim` (Layer 2.5). No wall-clock or allocation in
  the dispatch path beyond `events.setLen(0)` buffer reuse.

## Verification Rule

Phase 17 MUST land: (a) `test_widget_events_v1.json` conformance suite green
under `nimble conformance`, (b) a `tests/test_widgets.nim` scenario proving a
closure-registered button handler fires on click and a router-registered
handler fires by ID, and (c) `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 7
updated to describe both layers. Until then this ADR records the decision
only; no code claims exist.
