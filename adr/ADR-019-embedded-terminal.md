# ADR-019: Embedded Terminal Widget (PTY) Architecture

- **Status**: Accepted
- **Date**: 2026-12-16
- **Deciders**: project owner direction (embedded terminal in-window chosen
  2026-12-16 over external-terminal launcher; all sub-decisions delegated to
  best-practice defaults as recorded below)
- **Supersedes**: nothing. ADR-001 zero-browser rule unchanged (PTY exists only
  in native backends); ADR-010 WASM scoping unchanged (no PTY in sandbox).

## Context

The owner asked for terminal capability in shapeshifter. Two shapes were
considered: (A) a launcher widget that opens the OS terminal externally, and
(B) an embedded terminal pane running a real shell inside the app window via
a pseudo-terminal (PTY). The owner chose **B** (embedded), with all
sub-decisions delegated.

## Decision

1. **Layering (unchanged invariants)**: pure grid+VT parser in
   `src/contracts/terminal_types.nim` (types) + `src/core/terminal_grid.nim` /
   `terminal_sgr.nim` / `terminal_parser.nim` (model, style state, incremental
   parser); PTY processes ONLY in `src/backends/pty_posix.nim` (Linux/macOS/BSD
   `forkpty`) and `src/backends/pty_win32.nim` (Windows ConPTY) behind the
   `TerminalPtyOps` callback object (contracts), injected by the app exactly
   like `ClipboardOps`. Widgets/core never import OS/FFI. Spawn capability is
   gated by ops injection: nil spawn proc = unavailable state, never an error.
2. **Parser subset v1**: incremental UTF-8 (split-chunk safe), CR/LF/BS/TAB,
   CSI cursor/erase/insert/delete/scroll-region/SGR (16/256/RGB), save/restore
   cursor, alternate screen (47/1047/1049), DECAWM wrap, DEC special graphics,
   OSC 0/2 title. Mouse reporting, bracketed paste, focus reporting and
   Alt-key sequences are out of scope (documented in docs/13 §10). Resize is
   truncate/pad anchored (no reflow); shrinking spills top lines to scrollback.
3. **Spawn policy**: lazy on first visible mount with a valid size; shell argv
   from the widget prop (`shellArgv`, empty = backend resolves `$SHELL` →
   `/bin/sh`); cwd from prop; argv-array exec only (never a shell string).
   Changing argv/cwd props while mounted does not respawn in v1.
4. **Platforms**: POSIX `forkpty` path serves Linux + macOS/BSD from one
   module (`backends/pty_posix.nim`). Windows uses ConPTY
   (`backends/pty_win32.nim`): dynamically resolved `CreatePseudoConsole` /
   `ResizePseudoConsole` / `ClosePseudoConsole` (graceful unavailable state
   before Windows 10 1809), pipe pair + `STARTUPINFOEXW` pseudoconsole
   attribute, `CreateProcessW` with quoted UTF-16 command line (empty argv
   resolves `%ComSpec%` → `cmd.exe`), non-blocking
   `PeekNamedPipe`/`ReadFile` poll with bounded chunks and exit drain, UTF-8
   `WriteFile` input, and `TerminateProcess` + `ClosePseudoConsole` kill.
   WASM is always unavailable.
5. **Lifecycle**: PTY output drains per frame via `ops.poll()` (empty chunk =
   EOF/exit), input encodes via `encodeTerminalKey` (Enter=CR, Ctrl+letter =
   control bytes, arrows/Home/End = xterm sequences; Ctrl+Shift+C copies the
   selection when one exists). Explicit kill = process-group SIGHUP + reap via
   `ops.kill(host.ptyId)`; closing the app hangs up the PTY master, which
   SIGHUPs the shell process group (no orphan shells on normal exit).
6. **Widget surface**: `wkTerminal` (append-only ordinal) + `nkTerminal`,
   constructor `terminalView` in the full barrel only (excluded from
   `widgets_core`/tiny builds). Host state (`TerminalHost`) lives in retained
   widget state, reaches draw via a `termHosts` snapshot table on
   `buildFrameDrawCmds` — the `docHosts` precedent. HTML baking
   (`data-widget="terminal"`) is a later phase; `ir_hydrate` already maps
   `nkTerminal` nodes to the widget.

## Consequences

- Accepted: full-screen TUIs (vim/less full fidelity, htop) are partial in
  v1 (subset parser). Windows ConPTY is implemented and cross-checked, with
  runtime execution still requiring Windows hardware verification.
- Conformance: `spec/conformance/test_terminal_v1.json` (19th suite) pins
  parser semantics deterministically; PTY round-trip itself is covered by a
  live test in `test_native_os_p11` (SKIP-echoed where unavailable).
- Revisit triggers: Windows ConPTY hardware sign-off (ADR-007 D2 checklist);
  mouse reporting/bracketed paste when a TUIs-in-terminal use case is
  demonstrated in a demo app.
