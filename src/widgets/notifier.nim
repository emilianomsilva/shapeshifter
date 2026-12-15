## ValueNotifier + Snapshot-lite state hosts (parity Phase 9).
## Layer 2.5 (widgets): imports sibling widget modules only.
## `snapshotHost`/`snapshotString` preselect the active child at construction;
## `SnapshotBinding` connects a `ValueNotifier` to a dirty/generation path so
## the host can rebuild manually (or be polled by a frame loop) via
## `takeDirty`. The loading label is i18n-first (`state.loading`).

import ./[catalog, catalog_chrome, theme, widget_types]

type
  ValueNotifier*[T] = ref object
    value*: T
    listeners*: seq[proc (v: T) {.closure.}]
    dirty*: bool ## set by setValue/updateValue; consumers clear via consumeDirty
    generation*: int32 ## monotonic notification counter

  SnapshotKind* = enum
    skLoading
    skData
    skError

  Snapshot*[T] = object
    kind*: SnapshotKind
    data*: T
    error*: string

  SnapshotBinding*[T] = ref object
    notifier*: ValueNotifier[T]
    snapshot*: Snapshot[T]
    dirty*: bool
    generation*: int32

proc newValueNotifier*[T](initial: T): ValueNotifier[T] =
  ValueNotifier[T](value: initial, listeners: @[], dirty: false, generation: 0'i32)

proc getValue*[T](n: ValueNotifier[T]): T {.inline.} =
  if n == nil: return
  result = n.value

proc setValue*[T](n: ValueNotifier[T]; v: T) =
  ## Assigns `v` and notifies ALL listeners. v1 always-notify semantics:
  ## listeners fire even when `v` equals the current value.
  if n == nil: return
  n.value = v
  n.dirty = true
  inc n.generation
  let ls = n.listeners # snapshot: listeners may (un)register during notify
  for listener in ls:
    if listener != nil: listener(v)

proc consumeDirty*[T](n: ValueNotifier[T]): bool =
  ## Returns and clears the dirty flag (frame-loop dirty path).
  if n == nil: return false
  result = n.dirty
  n.dirty = false

proc addListener*[T](n: ValueNotifier[T]; listener: proc (v: T) {.closure.}) =
  if n == nil or listener == nil: return
  n.listeners.add(listener)

proc clearListeners*[T](n: ValueNotifier[T]) =
  if n == nil: return
  n.listeners.setLen(0)

proc listenerCount*[T](n: ValueNotifier[T]): int =
  if n == nil: return 0
  result = n.listeners.len

proc updateValue*[T](n: ValueNotifier[T];
                     transform: proc (v: T): T {.closure.}) =
  if n == nil or transform == nil: return
  setValue(n, transform(n.value))

proc loadingSnapshot*[T](): Snapshot[T] =
  Snapshot[T](kind: skLoading)

proc dataSnapshot*[T](data: T): Snapshot[T] =
  Snapshot[T](kind: skData, data: data)

proc errorSnapshot*[T](message: string): Snapshot[T] =
  Snapshot[T](kind: skError, error: message)

proc newSnapshotBinding*[T](n: ValueNotifier[T]): SnapshotBinding[T] =
  ## Binds a ValueNotifier to snapshot state: listener updates the snapshot and
  ## marks the binding dirty (generation increments) for rebuild loops.
  result = SnapshotBinding[T](notifier: n, snapshot: loadingSnapshot[T](),
                              dirty: true, generation: 0'i32)
  if n != nil:
    let b = result
    n.addListener(proc (v: T) {.closure.} =
      b.snapshot = dataSnapshot(v)
      b.dirty = true
      inc b.generation)

proc takeDirty*[T](b: SnapshotBinding[T]): bool =
  if b == nil: return false
  result = b.dirty
  b.dirty = false

proc bindingSnapshot*[T](b: SnapshotBinding[T]): Snapshot[T] =
  if b == nil: return loadingSnapshot[T]()
  result = b.snapshot

proc setBindingError*[T](b: SnapshotBinding[T]; message: string) =
  if b == nil: return
  b.snapshot = errorSnapshot[T](message)
  b.dirty = true
  inc b.generation

proc snapshotHost*(id: string; kind: int32; loading: Widget;
                   content: Widget; error: Widget): Widget =
  ## wkSnapshot host with the active child preselected at construction:
  ## kind 0 -> loading, 1 -> content, 2 -> error, other -> loading.
  var selected = loading
  if kind == 1'i32:
    selected = content
  elif kind == 2'i32:
    selected = error
  result = Widget(id: id, kind: wkSnapshot, snapKind: kind, visible: true,
                  children: @[selected])

proc snapshotString*(id: string; snap: Snapshot[string];
                     theme = defaultDarkTheme()): Widget =
  ## wkSnapshot host over built-in text children for string snapshots.
  var child: Widget
  var kindVal = 0'i32
  case snap.kind
  of skLoading:
    ## AUDIT §5.2: animated indeterminate spinner + label (was static text).
    child = row(id = id & ":loadingrow", gap = 8.0'f32, children = @[
      progressCircular(id & ":spinner", 0.0'f32, indeterminate = true, size = 20.0'f32, theme = theme),
      text(id = id & ":loading", text = "Loading...", i18nKey = "state.loading",
           theme = theme)])
    kindVal = 0'i32
  of skData:
    child = text(id = id & ":data", text = snap.data, theme = theme)
    kindVal = 1'i32
  of skError:
    ## AUDIT §5.2: errors paint in the danger color.
    var errW = text(id = id & ":error", text = snap.error, theme = theme)
    errW.styleNormal.textColor = theme.danger
    child = errW
    kindVal = 2'i32
  result = Widget(id: id, kind: wkSnapshot, snapKind: kindVal, visible: true,
                  children: @[child])
