## Headless WidgetTester harness (parity Phase 12).
## Pumps a widget tree through reconcileAndLayout, then drives pointer /
## keyboard frames through core interaction + text input + form widgets,
## mirroring the frame order used by app state machines.
## Test-only utilities (not part of the shipped library surface).

import std/[strutils, tables]
import contracts/[events, geometry, i18n_types, nodes]
import core/[i18n, interaction, text_input, widgets_forms]
import widgets/widgets

type
  WidgetTester* = object
    retained*: RetainedStateStore
    nodes*: seq[InteractiveNode]
    input*: UiInputState
    events*: seq[UiEvent]
    rects*: Table[string, Rect]
    winW*: float32
    winH*: float32
    theme*: ThemeData
    store*: I18nStore
    pendingKey*: TextInputEvent

proc initWidgetTester*(winW = 800.0'f32; winH = 600.0'f32;
                       theme = defaultDarkTheme();
                       store = initI18nStore()): WidgetTester =
  result = WidgetTester(
    retained: initRetainedStore(), nodes: @[], input: UiInputState(),
    events: @[], rects: initTable[string, Rect](), winW: winW, winH: winH,
    theme: theme, store: store, pendingKey: TextInputEvent())

proc pumpWidget*(t: var WidgetTester; root: Widget; measure: TextMeasurer) =
  ## Reconciles + lays out `root` into t.nodes/t.rects, clearing events.
  t.events.setLen(0)
  reconcileAndLayout(root, t.winW, t.winH, t.retained, t.nodes, t.input, t.events,
                     measure, store = t.store, theme = t.theme,
                     layoutRects = addr t.rects)
  syncRetainedState(t.nodes, t.retained)

proc frame*(t: var WidgetTester; dt = 0.016'f32) =
  ## One deterministic frame: pending key text input (focused node) ->
  ## pointer interaction -> form widgets -> retained sync -> clear
  ## transient pointer flags/pending key.
  if t.pendingKey.textInput.len > 0 or t.pendingKey.keyAction != kaNone:
    processTextInput(t.nodes, t.input, t.pendingKey, ClipboardOps(), dt, t.events)
  updateInteraction(t.nodes, t.input, t.events)
  discard updateFormWidgets(t.nodes, t.input, t.pendingKey, t.events)
  applyRetainedWidgetEvents(t.nodes, t.retained, t.events)
  syncRetainedState(t.nodes, t.retained, t.input.hoveredId, dt)
  t.input.mouseJustPressed = false
  t.input.mouseJustReleased = false
  t.input.wheelDeltaY = 0.0'f32
  t.pendingKey = TextInputEvent()

proc tapAt*(t: var WidgetTester; x: float32; y: float32) =
  ## Press frame then release frame at (x, y); produces evClick on release.
  t.input.mouseX = x
  t.input.mouseY = y
  t.input.mouseJustPressed = true
  t.input.mouseDown = true
  t.frame()
  t.input.mouseJustReleased = true
  t.input.mouseDown = false
  t.frame()

proc tapId*(t: var WidgetTester; id: string): bool =
  ## Taps the center of node `id`; returns false when the node is absent.
  let idx = findNodeIndex(t.nodes, id)
  if idx < 0: return false
  let r = t.nodes[idx].rect
  t.tapAt(r.x + r.w * 0.5'f32, r.y + r.h * 0.5'f32)
  result = true

proc enterText*(t: var WidgetTester; id: string; text: string): bool =
  ## Focuses node `id` and types `text` through processTextInput for one frame.
  let idx = findNodeIndex(t.nodes, id)
  if idx < 0: return false
  t.input.focusedId = id
  t.input.activeId = ""
  t.pendingKey = TextInputEvent(textInput: text, keyAction: kaNone,
                                shiftDown: false, ctrlDown: false)
  t.frame()
  result = true

proc findNode*(t: WidgetTester; id: string): int {.inline.} =
  findNodeIndex(t.nodes, id)

proc nodeText*(t: WidgetTester; id: string): string =
  let idx = findNodeIndex(t.nodes, id)
  if idx >= 0: result = t.nodes[idx].text

proc expectRect*(t: WidgetTester; id: string; exp: Rect) =
  ## Asserts node `id` exists with rect within 0.01px of `exp` per axis.
  let idx = findNodeIndex(t.nodes, id)
  doAssert idx >= 0, "expectRect: node not found: " & id
  let r = t.nodes[idx].rect
  doAssert abs(r.x - exp.x) <= 0.01'f32 and abs(r.y - exp.y) <= 0.01'f32 and
           abs(r.w - exp.w) <= 0.01'f32 and abs(r.h - exp.h) <= 0.01'f32,
    "expectRect mismatch for " & id & ": got x=" & $int(r.x) & " y=" & $int(r.y) &
    " w=" & $int(r.w) & " h=" & $int(r.h)

proc dumpTree*(t: WidgetTester): string =
  ## Deterministic one-line-per-node dump: "#<i> <id> <kind> <x>,<y> <w>x<h>".
  var lines: seq[string] = @[]
  for i, n in t.nodes:
    lines.add("#" & $i & " " & n.id & " " & $n.kind & " " & $int(n.rect.x) & "," &
              $int(n.rect.y) & " " & $int(n.rect.w) & "x" & $int(n.rect.h))
  result = lines.join("\n")
