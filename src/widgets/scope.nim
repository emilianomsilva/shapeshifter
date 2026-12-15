## InheritedScope / MediaQuery-lite: ambient theme, direction, window size
## and text scale threaded through reconciliation (parity Phase 1, ADR-012).
## Layer 2.5 (widgets): imports contracts/nodes, ./[theme, widget_types] ONLY.
## Consumption: `reconcileAndLayout` applies the theme override
## (`themeOf(scope, themeParam)`), `textScale` typography/measurement scaling,
## and `direction` RTL mirroring/text alignment; `winW`/`winH` are informational.

import std/tables
import contracts/nodes
import ./[theme, widget_types]

type
  InheritedScope* = object
    theme*: ThemeData
    hasTheme*: bool
    direction*: LayoutDirection
    hasDirection*: bool
    textScale*: float32
    winW*: float32
    winH*: float32
    generation*: int32

proc defaultScope*(): InheritedScope =
  ## Empty ambient scope: no theme/direction override, unit text scale.
  InheritedScope(theme: defaultDarkTheme(), hasTheme: false,
                 direction: ldLtr, hasDirection: false,
                 textScale: 1.0'f32, winW: 0.0'f32, winH: 0.0'f32,
                 generation: 0'i32)

proc scopeWithTheme*(s: InheritedScope; t: ThemeData): InheritedScope =
  ## Copy with theme override installed; bumps `generation` (theme/static
  ## dependents rebuild when the generation changes).
  result = s
  result.theme = t
  result.hasTheme = true
  result.generation = s.generation + 1'i32

proc scopeWithWindow*(s: InheritedScope; w, h: float32): InheritedScope =
  ## Copy with window size recorded (clamped >= 0). Does not bump generation.
  result = s
  result.winW = max(0.0'f32, w)
  result.winH = max(0.0'f32, h)

proc scopeWithDirection*(s: InheritedScope; d: LayoutDirection): InheritedScope =
  ## Copy with layout direction recorded. Does not bump generation.
  result = s
  result.direction = d
  result.hasDirection = true

proc themeOf*(s: InheritedScope; fallback: ThemeData): ThemeData {.inline.} =
  ## Scope theme when installed, otherwise the caller's fallback theme.
  if s.hasTheme: s.theme else: fallback

proc effectiveFontSize*(s: InheritedScope; base: float32): float32 {.inline.} =
  ## `base * textScale`, floored at 1.0 so scale-0 scopes stay readable.
  max(1.0'f32, base * s.textScale)

proc stateKey*(kindTag: string; id: string): string =
  ## Namespaced retained key for NEW code only (`"kind/id"`). Existing
  ## plain-id keys (e.g. `retained["inFilter"]`) stay compatible forever.
  kindTag & "/" & id

proc tagFocusGroup*(id: string; group: string; retained: var RetainedStateStore;
                    ownerScope = "") =
  ## Records/propagates a wkFocusScope group on the retained entry (creating it
  ## when absent so the group is observable before any stateful child exists).
  if group.len == 0: return
  if id in retained:
    var st = retained[id]
    st.focusGroupR = group
    retained[id] = st
  else:
    retained[id] = RetainedWidgetState(focusGroupR: group, ownerScope: ownerScope,
                                       seenInFrame: true)

proc fireUnmountFor*(retained: var RetainedStateStore; id: string) =
  ## Fires the retained unmount hook exactly once (copy-then-fire) for the
  ## reconciler sweep phase, immediately before the entry is deleted.
  if id in retained:
    let hk = retained[id].unmountHook
    if hk != nil: hk()
