## Frame-loop helpers for audit_showcase_main.nim: incremental rebuild
## decisions and in-place scene animation. Layer 4 (app), no baked IR.

import std/[json, os, tables]
import contracts/[events, nodes]
import core/[a11y_tree, mesh3d_forms, overlay]
import widgets/[theme, widget_inspector, widget_types]
import ./showcase_3d_ext

type
  FrameStep* = object
    ## Incremental frame decision: `structural` means the widget tree or
    ## retained state changed (rebuild + layout + emit); `present` means only
    ## draw-time state advanced (animator interpolation, spinners, terminal),
    ## so the existing nodes can be redrawn without reconciling.
    structural*: bool
    present*: bool

proc refreshAnimatedScenes*(screen: var ScreenIR; orbitYaw: float32;
                            waveMesh: BuiltMeshData; th: ThemeData; useLight: bool) =
  ## 3D/2D scene orbit is an in-place node update: it animates every frame
  ## without forcing a widget-tree rebuild.
  for i in 0 ..< screen.nodes.len:
    if screen.nodes[i].id == "showcase3d":
      screen.nodes[i].scene3d = buildShowcaseScene3D(orbitYaw, waveMesh, th, useLight)
    elif screen.nodes[i].id == "showcase2d":
      screen.nodes[i].scene2d = buildShowcaseScene2D(orbitYaw, th)

proc hasIndeterminateProgress*(nodes: openArray[InteractiveNode]): bool =
  ## Indeterminate spinners animate from animator.elapsed at draw time, so
  ## they need a present, never a rebuild.
  for n in nodes:
    if n.kind == nkProgress and n.form.indeterminate: return true

proc pointerBusy*(input: UiInputState; keyEv: TextInputEvent): bool =
  ## Presses, drags, wheel and keyboard need a rebuild; motion alone only
  ## changes hover/cursor at draw time.
  input.mouseDown or input.mouseJustPressed or input.mouseJustReleased or
    input.rightMouseDown or input.middleMouseDown or
    abs(input.wheelDeltaY) > 0.001'f32 or abs(input.wheelDeltaX) > 0.001'f32 or
    keyEv.keyAction != kaNone or keyEv.textInput.len > 0

proc dumpInspector*(tree: Widget; nodes: openArray[InteractiveNode];
                    screen: ScreenIR; input: UiInputState; overlays: OverlayState;
                    dir = "build"): tuple[widgetsPath, nodesPath, a11yPath: string] =
  ## Writes inspector_widgets.json / inspector_nodes.json / inspector_a11y.json
  ## for the current frame. Returns the written paths (showcase status line).
  createDir(dir)
  result.widgetsPath = dir / "inspector_widgets.json"
  result.nodesPath = dir / "inspector_nodes.json"
  result.a11yPath = dir / "inspector_a11y.json"
  writeFile(result.widgetsPath, pretty(widgetToJson(tree), 2))
  writeFile(result.nodesPath, pretty(nodesToJson(nodes), 2))
  let a11y = buildA11yTree(screen, input, overlays, initTable[string, seq[string]]())
  writeFile(result.a11yPath, pretty(a11yToJson(a11y), 2))
