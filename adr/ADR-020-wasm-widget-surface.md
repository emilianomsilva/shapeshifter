# ADR-020: WASM Engine Widget Surface

- **Status**: Accepted
- **Date**: 2026-12-16
- **Supersedes**: ADR-010's scope restriction that excluded `src/widgets/` from
  the WASM engine (`WasmEngineAllowed` in `tools/audit/layer_rules.nim`).
- **Builds on**: ADR-010 (wasm32-wasi engine target), ADR-012 (Flutter-parity
  widget layer), ADR-008 (widget events).

## Context

ADR-010 defined the embeddable WASM engine as a flat C ABI over the pure
contracts + core engine, deliberately excluding the Layer 2.5 widget layer.
That left the embedding surface unable to exercise the declarative widget
catalog, reconciler or hydration path (`ir_hydrate`), even though the whole
widget layer is pure Nim with no OS, GPU or FFI imports and therefore compiles
unchanged to wasm32-wasi.

## Decision

Allow the WASM engine (`tools/wasm/shapeshifter_wasm.nim`) to import
`src/widgets/*` and expose the live widget surface through the existing ABI:

- `ss_set_widget_mode(on)`: `on != 0` hydrates the loaded IR into a Widget tree
  (`hydrateWidgetTree`) and reconciles it into the same `InteractiveNode` /
  `DrawCmd` stream on every `ss_frame`; `0` restores baked-IR drawing.
- The widget path reuses the engine's existing measurer, clipboard, input
  state, animator and overlay state. Widget events produced by the reconciler
  are appended to the ABI event stream.

The pure-layer invariants are unchanged: no browser, no GPU, no OS APIs in the
wasm engine. `src/backends/` remains forbidden there.

## Consequences

- `WasmEngineAllowed` gains `src/widgets/`.
- The wasm engine can serve both baked IR and live widget trees from one ABI.
- Widget-mode frames are heavier than baked-IR frames; hosts opt in explicitly.
