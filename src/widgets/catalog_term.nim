## wkTerminal constructor (ADR-011 embedded PTY terminal).
## Layer 2.5 (widgets): imports contracts/*, ./[catalog, theme, widget_types] ONLY.
## Deliberately NOT part of widgets_core (tiny builds): the terminal pulls the
## monospace face and PTY host wiring, which minimal binaries do not need.

import contracts/[style, terminal_types]
import ./[catalog, theme, widget_types]

proc terminalView*(id: string; shellArgv: openArray[string] = @[]; cwd = "";
                   fontSize = 0.0'f32; fixedW = -1.0'f32; fixedH = -1.0'f32;
                   disabled = false; theme = defaultDarkTheme()): Widget =
  ## Embedded terminal widget: spawns `shellArgv` (empty = host $SHELL) in
  ## `cwd` through the app-injected TerminalPtyOps once visible/keyed.
  requireWidgetId(id, "terminalView")
  let sn = baseVisualStyle(theme, theme.bgSurface, theme.border, theme.textMain,
                           400'i32, fontSize, 1.0'f32, theme.radiusSm,
                           monospace = true)
  Widget(id: id, kind: wkTerminal, fixedW: fixedW, fixedH: fixedH,
         styleNormal: sn, hasExplicitStyle: true, cursor: ckText,
         overflowPolicy: opClip, minFontSize: theme.fontSizeBase,
         disabled: disabled,
         termSpec: TerminalLaunchSpec(argv: @shellArgv, cwd: cwd),
         visible: true)
