## Portable Widget Event Router + Nim Closure Collection (ADR-008).
## Layer 2.5 (widgets): imports contracts/events, ./widget_types, std/tables ONLY.
##
## Portable semantics (pinned by spec/conformance/test_widget_events_v1.json):
## dispatch priority is exact (id, kind) > generic per-id (onEvent) >
## kind wildcard (id == ""). Re-registering a route replaces its handler.
## Closure fields on Widget (`onEvent`, `onPress`) are Nim-only sugar that
## `collectWidgetClosures` registers into this same router; they are not
## part of cross-language conformance.

import std/tables
import contracts/events
import ./widget_types

type
  WidgetEventHandler* = proc (ev: UiEvent) {.closure.}

  WidgetEventRouter* = object
    byRoute*: Table[string, WidgetEventHandler] ## key: id & "\0" & kindOrd; id "" = kind wildcard
    byId*: Table[string, WidgetEventHandler]    ## generic per-id handlers (onEvent sugar)

func routeKey(id: string; kind: UiEventKind): string {.inline.} =
  id & "\0" & $ord(kind)

proc initWidgetEventRouter*(): WidgetEventRouter =
  WidgetEventRouter(byRoute: initTable[string, WidgetEventHandler](),
                    byId: initTable[string, WidgetEventHandler]())

proc registerEvent*(r: var WidgetEventRouter; id: string; kind: UiEventKind;
                    handler: WidgetEventHandler) =
  ## Registers (or replaces) the handler for exact `(id, kind)`.
  r.byRoute[routeKey(id, kind)] = handler

proc registerKindEvent*(r: var WidgetEventRouter; kind: UiEventKind;
                        handler: WidgetEventHandler) =
  ## Registers (or replaces) the kind-wildcard handler (any target id).
  r.registerEvent("", kind, handler)

proc registerWidgetEvent*(r: var WidgetEventRouter; id: string;
                          handler: WidgetEventHandler) =
  ## Registers (or replaces) the generic per-id handler (any UiEventKind).
  r.byId[id] = handler

proc unregisterEvent*(r: var WidgetEventRouter; id: string; kind: UiEventKind): bool =
  let key = routeKey(id, kind)
  if key in r.byRoute:
    r.byRoute.del(key)
    result = true

proc clearWidgetEvents*(r: var WidgetEventRouter) =
  r.byRoute.clear()
  r.byId.clear()

proc dispatchEvent*(r: var WidgetEventRouter; ev: UiEvent): bool =
  ## Fires at most one handler: exact > per-id generic > kind wildcard.
  let exact = routeKey(ev.targetId, ev.kind)
  if exact in r.byRoute:
    r.byRoute[exact](ev)
    return true
  if ev.targetId.len > 0 and ev.targetId in r.byId:
    r.byId[ev.targetId](ev)
    return true
  let wild = routeKey("", ev.kind)
  if wild in r.byRoute:
    r.byRoute[wild](ev)
    return true
  result = false

proc dispatchEvents*(r: var WidgetEventRouter; evs: openArray[UiEvent]): int =
  for ev in evs:
    if r.dispatchEvent(ev): inc result

proc collectWidgetClosures*(w: Widget; r: var WidgetEventRouter) =
  ## Registers `onEvent`/`onPress` closure fields found in the widget tree.
  if w.id.len > 0:
    if w.onEvent != nil:
      r.byId[w.id] = w.onEvent
    if w.onPress != nil:
      let press = w.onPress
      r.registerEvent(w.id, evClick, proc (ev: UiEvent) {.closure.} = press())
  for ch in w.children:
    collectWidgetClosures(ch, r)

proc rebuildWidgetClosures*(w: Widget; r: var WidgetEventRouter) =
  ## Clears the router, then collects closure fields from the fresh tree.
  ## Portable registrations must be re-applied by the caller afterwards.
  r.clearWidgetEvents()
  collectWidgetClosures(w, r)
