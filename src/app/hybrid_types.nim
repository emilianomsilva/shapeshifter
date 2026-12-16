## Hybrid demo app state types (extracted from hybrid_state.nim to break the
## hybrid_state <-> hybrid_scenes import cycle).
## Layer 4 (app): type definitions + theme selection only.

import std/tables
import contracts/[draw_cmd, events, i18n_types, nodes, terminal_types]
import core/[animator, i18n, mesh3d_forms, overlay]
import widgets/[theme, widget_types]

type
  HybridItem* = object
    label*: string
    active*: bool

  HybridApp* = object
    screen*: ScreenIR
    bakedCards*: Table[string, ScreenIR]
    i18n*: I18nStore
    darkTheme*: ThemeData
    lightTheme*: ThemeData
    useLight*: bool
    appliedTheme*: ThemeData ## last theme skinned onto the baked shell
    hasAppliedTheme*: bool
    retained*: RetainedStateStore
    termOps*: TerminalPtyOps ## ADR-011 PTY service injected by main (nil spawn = unavailable)
    termHosts*: Table[string, TerminalHost] ## per-frame terminal snapshots for draw
    showTerminal*: bool ## wBtnTerm toggle (default hidden)
    metrics*: TextMetricsMeasurer ## optional real baseline metrics (nil = EM fallback)
    animator*: AnimatorState ## AUDIT #15: real animator (was empty -> no transitions)
    overlays*: OverlayState
    input*: UiInputState
    events*: seq[UiEvent]
    cmds*: seq[DrawCmd]
    overlayCmds*: seq[DrawCmd]
    waveMesh*: BuiltMeshData
    listRows*: Table[string, seq[string]]
    items*: seq[HybridItem]
    filteredIndices*: seq[int]
    filterQuery*: string
    onlyActive*: bool
    uiDirty*: bool
    statusText*: string
    animSec*: float32
    orbitYaw*: float32
    formsUrgent*: bool       ## Phase 16 widget radio demo state
    formsPriority*: int32    ## Phase 16 widget select demo state (0=Low,1=Normal,2=High)
    formsSlider*: float32    ## Phase 16 widget slider demo state
    formsNotes*: string      ## Phase 16 widget textArea demo state

proc activeTheme*(app: HybridApp): ThemeData {.inline.} =
  if app.useLight: app.lightTheme else: app.darkTheme
