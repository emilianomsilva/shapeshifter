## Pure Keyed Reconciler & Dual-Authoring Hybrid Bridges (BakedView + ViewportMount).
## Layer 2.5 (widgets): imports contracts/*, core/*, ./[constraints, flex_layout, theme, widget_types] ONLY.

import std/[math, tables]
import contracts/[animation_types, events, geometry, i18n_types, nodes, style, widget_types]
import core/[flex_solver, i18n, interaction]
import ./[animation, catalog_icons, constraints, document_widget, terminal_widget, flex_layout, flex_leaf, navigator, scope, theme, widget_runtime, widget_types]

import ./reconciler_state
export reconciler_state

include ./reconciler_overlay_inc
include ./reconciler_emit_inc

proc reconcileAndLayout*(root: Widget; winW, winH: float32; retained: var RetainedStateStore;
                         outNodes: var seq[InteractiveNode]; inputState: var UiInputState;
                         events: var seq[UiEvent]; measure: TextMeasurer;
                         store = initI18nStore(); theme = defaultDarkTheme();
                         bakedScreens = initTable[string, ScreenIR]();
                         layoutRects: ptr Table[string, Rect] = nil;
                         ownerScope = ""; rootPath = "__w";
                         scope: InheritedScope = defaultScope();
                         metrics: TextMetricsMeasurer = nil) =
  ## Reconciles widget tree against scope-isolated RetainedStateStore entries into outNodes.
  ## `scope` consumes theme override, textScale (font/line measurement + draw
  ## scale), direction (RTL row mirroring + text alignment) and is recorded on
  ## the prepared widget copy; window size is informational.
  for _, v in retained.mpairs:
    if v.ownerScope == ownerScope: v.seenInFrame = false
  var effTheme = themeOf(scope, theme)
  let ts = max(0.0'f32, scope.textScale)
  if ts != 1.0'f32 and ts > 0.0'f32:
    effTheme.fontSizeBase = max(1.0'f32, effTheme.fontSizeBase * ts)
    effTheme.fontSizeTitle = max(1.0'f32, effTheme.fontSizeTitle * ts)
  let preparedRoot = prepareRetainedWidgets(root, retained, ownerScope, effTheme,
                                            scope.direction, ts)
  ## AUDIT IMP-07: mark every widget-tree id as live before the sweep, so only
  ## ids that left the tree are collected (hidden/offstage/route state kept).
  markTreeRetainedSeen(preparedRoot, rootPath, ownerScope, retained)

  let laid = layoutWidgetTree(preparedRoot, tight(winW, winH), measure, store, bakedScreens, rootPath,
                              metrics = metrics, retained = addr retained,
                              direction = scope.direction)
  outNodes.setLen(0)
  emitNodeFromWidget(laid, effTheme, ownerScope, "", "", retained, store, bakedScreens, outNodes, layoutRects)

  var deadKeys: seq[string] = @[]
  for k, v in retained.pairs:
    if v.ownerScope == ownerScope and not v.seenInFrame: deadKeys.add(k)
  for k in deadKeys:
    fireUnmountFor(retained, k)
    retained.del(k)

  if inputState.focusedId.len > 0 or inputState.activeId.len > 0 or inputState.hoveredId.len > 0:
    let outIndex = buildNodeIndex(outNodes)
    if inputState.focusedId.len > 0 and findNodeIndex(outIndex, inputState.focusedId) < 0:
      events.add(UiEvent(kind: evBlur, targetId: inputState.focusedId, rowIndex: NoRow))
      inputState.focusedId = ""
    if inputState.activeId.len > 0 and findNodeIndex(outIndex, inputState.activeId) < 0: inputState.activeId = ""
    if inputState.hoveredId.len > 0 and findNodeIndex(outIndex, inputState.hoveredId) < 0: inputState.hoveredId = ""
