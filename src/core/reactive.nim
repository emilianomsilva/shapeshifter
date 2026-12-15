## Pure declarative Reactive State data-binding store (IR v2.0.0 Phase 12).
## Layer 2 (core): imports contracts/* and std/* ONLY; zero OS/C FFI imports.

import std/[tables, unicode]
import contracts/[nodes, reactive_types, typography_types]

type
  ReactiveStore* = object
    strings*: Table[string, string]
    bools*: Table[string, bool]
    generation*: uint32

proc initReactiveStore*(): ReactiveStore =
  ReactiveStore(
    strings: initTable[string, string](),
    bools: initTable[string, bool](),
    generation: 1'u32
  )

proc setReactiveText*(store: var ReactiveStore; key, val: string) =
  if key.len == 0: return
  if store.strings.getOrDefault(key, "") != val or not (key in store.strings):
    store.strings[key] = val
    inc store.generation

proc setReactiveBool*(store: var ReactiveStore; key: string; val: bool) =
  if key.len == 0: return
  if not (key in store.bools) or store.bools[key] != val:
    store.bools[key] = val
    inc store.generation

proc getReactiveText*(store: ReactiveStore; key: string; defaultVal = ""): string =
  store.strings.getOrDefault(key, defaultVal)

proc getReactiveBool*(store: ReactiveStore; key: string; defaultVal = false): bool =
  store.bools.getOrDefault(key, defaultVal)

proc syncBindings*(screen: var ScreenIR; store: ReactiveStore): tuple[changed, layoutDirty: bool] =
  ## Syncs every node declaring data-bind against ReactiveStore deterministically.
  for i in 0 .. screen.nodes.high:
    let k = screen.nodes[i].bindKey
    if k.len == 0: continue
    case screen.nodes[i].bindAttr
    of btText:
      if k in store.strings:
        let v = store.strings[k]
        if screen.nodes[i].displayText != v or screen.nodes[i].text != v:
          screen.nodes[i].text = v
          screen.nodes[i].displayText = v
          if screen.nodes[i].kind == nkTextArea:
            inc screen.nodes[i].taState.textRevision
          if screen.nodes[i].kind == nkRichText:
            screen.nodes[i].spans = @[RichSpan(text: v, bold: false)]
          result.changed = true
    of btValue:
      if k in store.strings:
        let v = store.strings[k]
        if screen.nodes[i].text != v:
          screen.nodes[i].text = v
          if screen.nodes[i].kind == nkTextArea:
            inc screen.nodes[i].taState.textRevision
          let rLen = int32(v.runeLen)
          screen.nodes[i].caretRuneIdx = rLen
          screen.nodes[i].selectionAnchor = rLen
          result.changed = true
    of btVisible:
      if k in store.bools:
        let v = store.bools[k]
        if screen.nodes[i].visible != v:
          screen.nodes[i].visible = v
          screen.nodes[i].baseVisible = v
          result.changed = true
          result.layoutDirty = true
    of btDisabled:
      if k in store.bools:
        let v = store.bools[k]
        if screen.nodes[i].disabled != v:
          screen.nodes[i].disabled = v
          result.changed = true

proc syncBindings*(screen: var ScreenIR; store: ReactiveStore;
                   lastGeneration: var uint32): tuple[changed, layoutDirty: bool] =
  ## Generation-guarded sync: skips the full node scan while the store is unchanged.
  if lastGeneration == store.generation:
    return (changed: false, layoutDirty: false)
  result = syncBindings(screen, store)
  lastGeneration = store.generation
