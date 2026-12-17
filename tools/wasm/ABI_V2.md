# WASM ABI v2 (tools/wasm/shapeshifter_wasm.nim)

Wire declarations: [../../include/shapeshifter_abi.h](../../include/shapeshifter_abi.h)
(portable C11 prototypes, constants, and layouts). Full prose reference:
[../../docs/15_C_ABI_REFERENCE.md](../../docs/15_C_ABI_REFERENCE.md); Python
shared-library workflow: [../../docs/14_PYTHON_SHARED_LIBRARY.md](../../docs/14_PYTHON_SHARED_LIBRARY.md).
This file summarizes the v2 subset and intentional approximations; the header
is authoritative for exact prototypes and layouts.

  ss_abi_version() -> 2
  ss_load_ir(ptr, len) -> 0 ok | -3 null/len<=0 | -2 parse error (previous state kept)
      On success resets input/animator/overlay/rows/frame state, sets logical
      size to the screen's refW1/refH1, applies the active locale, and
      rebuilds a11y; keeps registered locale catalogs, active locale, and the
      clipboard.
  ss_reset() -> 0                    (clears screen, locale catalogs, clipboard,
                                      rows, input, overlays/animator, queued
                                      keys/events/cmds, and a11y)
  ss_resize(w, h) -> 0 | -3 non-finite
  ss_pointer(x, y, down01) -> 0 | -3 non-finite (press/release edges derived)
  ss_wheel(dy) -> 0 | -3 non-finite    (accumulated until ss_frame)
  ss_text(ptr, len) -> 0 | -3 null/negative (queued UTF-8 text input; len=0
      with non-null ptr is accepted and queues empty text)
  ss_clipboard_set(ptr, len) -> 0 | -3 negative, or null with len>0
      (len=0 clears the clipboard; ptr may be null)
  ss_clipboard_get(buf, cap) -> bytes needed | -3 cap<0
      (writes min(cap, len) bytes when buf != null and cap > 0; no NUL)
  ss_load_locale(ptr, len) -> 0 | -3 null/empty | -2 parse error
      Registers catalog and makes it active (applies if a screen is loaded;
      ss_load_ir keeps registered catalogs and active locale).
  ss_set_locale(ptr, len) -> 0 | -3 null/empty | -2 unknown locale
  ss_key(action, shift01, ctrl01) -> 0 | -3 invalid action (ord KeyAction 0..20;
      shift01/ctrl01 nonzero for held modifiers)
  ss_set_rows(idPtr, idLen, dataPtr, dataLen) -> row count | -1 no screen |
      -3 bad argument (idPtr/dataPtr null, idLen<=0, or dataLen<0; no-screen
      is checked first). data is newline-separated UTF-8 rows for node id;
      dataLen=0 with non-null dataPtr stores 0 rows and returns 0; a non-empty
      payload uses Nim splitLines (trailing newline -> trailing empty row) and
      updates node itemCount when found. Persists across frames until
      replaced, ss_load_ir, or ss_reset.
  ss_set_widget_mode(on) -> 0
      on != 0 hydrates the loaded IR into a live Widget tree and reconciles it
      into the node/DrawCmd stream on every ss_frame; 0 restores baked-IR
      drawing. Takes effect immediately when a screen is loaded.
  ss_frame(dtMs) -> DrawCmd count | -1 no screen | -2 engine error
      Non-finite dtMs -> 0; finite dtMs clamped to [0, 1000] ms. One
      deterministic step: overlay-aware interaction/forms/text/textarea/
      table/virtual-list key processing, animator stepping, DrawCmd emit.
      Success clears queued keys, press/release edges, and wheel accumulator
      and refreshes events/a11y; engine error clears queued keys/events,
      edges, and wheel so a failed frame cannot replay input.
  ss_drawcmd_count() -> count
  ss_drawcmd_at(i, buf, capFloats) -> floats needed (SsCmdFloats=36)
  ss_drawcmd_text(i, buf, capBytes) -> bytes needed (cmdText text / cmdImage id;
      0 for valid other kinds; -3 invalid index)
  ss_drawcmd_path(i, buf, capFloats) -> floats needed (x,y pairs; actual float
      count, even, 2 per point, 0 if empty; cmdPath only; -3 invalid index or
      non-path kind)
  ss_drawcmd_grad(i, buf, capFloats) -> floats needed (5+5*stopCount:
      [kind, angle, cx, cy, stopCount, then offset,r,g,b,a per stop];
      cmdGradient only; -3 invalid index or non-gradient kind)
  ss_asset_count() / ss_asset_id(i,buf,cap) / ss_asset_mime(i,buf,cap) /
  ss_asset_b64(i,buf,cap) -> bytes needed (ScreenIR.images, base64 payload;
      -3 invalid index)
  ss_event_count() / ss_event_at(i,buf,capFloats) -> SsEventFloats=9 floats:
      [kind, rowIndex, px, py, deltaX, deltaY, scaleFactor, pointerId,
       pointerKind] / ss_event_target(i,buf,cap) / ss_event_payload(...)
  ss_a11y_count() / ss_a11y_at(i,buf,capFloats) -> SsA11yFloats=10 floats:
      [role, focusable01, focused01, disabled01, expanded01, hidden01,
       x, y, w, h] / ss_a11y_id|parent|name|value|hint(i,buf,cap) -> bytes
String/float accessors: return needed bytes/floats; write min(cap, needed) when
buf != null and cap > 0 (strings add no NUL terminator). Call with cap=0/null
buf to size, then allocate. Negative cap is treated as cap 0 (no write) and the
needed count is still returned, except ss_clipboard_get(cap < 0) ->
SS_ERR_BAD_ARG. Invalid index / wrong command kind / bad argument returns
SS_ERR_BAD_ARG (-3), except ss_drawcmd_text returns 0 for valid non-text/
non-image kinds. Fixed-stride float accessors (drawcmd_at, event_at, a11y_at)
always return their stride.

Runtime exports:
  WASI: the 34 ss_* functions plus malloc/free runtime exports for host buffer
  allocation (not ABI v2 prototypes declared in the header).
  Native shared library: the 34 ss_* functions plus Nim runtime helpers
  NimMain and NimDestroyGlobals (outside the stable ss_* ABI). Call NimMain
  once after loading and before stateful ss_* calls; skipping it crashes.
  Do not re-call NimMain after stateful calls: re-initialization resets engine
  state (commands, input, clipboard, locale catalogs, rows) and can leak
  runtime allocations; calling it twice before any stateful call is harmless.
  NimDestroyGlobals is optional teardown before explicit unload; no ss_* calls
  are valid after it.

Explicit ABI v2 subset (documented, not bugs):
  - Live widget mode (ADR-020) hydrates the loaded IR into a Widget tree and
    reconciles it into the same node/DrawCmd stream on every ss_frame; the
    audit layer allowlist for tools/wasm/ permits src/widgets/ hydration,
    reconciler and theme modules.
  - No host callbacks: deterministic built-in measurer and in-engine
    clipboard only; no browser clipboard/measurer bridge calls into JS.
  - No scene2d/scene3d renderer ABI and no multi-touch pointerId/second
    pointer input; event fields are serialized losslessly but gesture
    recognizers are opt-in app logic, not stepped by ss_frame.
  - Dropped/approximated fields (uniform Canvas2D parity): per-corner radii
    (uses topLeft), per-edge borders, text letterSpacing, image srcRect &
    non-alpha tint, path strokeCap/strokeJoin/dash/fillRule. Layer
    backdropBlurRadius IS serialized (slot 18); the Canvas2D host
    approximates it by blurring layer content via ctx.filter.

DrawCmd float layout (stride SsCmdFloats = 36; slots 28+ added by ABI v2
for border color / gradient+image radius / clip radius — see wasm_serialize):
  0 kind (ord DrawCmdKind)   1 x        2 y        3 w        4 h
  5..8 primary color RGBA normalized 0..1 (rect fill / text color /
       shadow color / gradient none / image tint / path fill)
  9 radius (rect/shadow) or layerOpacity (layerPush)
 10 blend                    11 fontSize (cmdText)
 12 borderWidth             13 lineHeight        14 fontWeight
 15 strokeWidth (cmdPath)   16 offsetX (cmdShadow)  17 offsetY (cmdShadow)
 18 blurRadius (cmdShadow) or backdropBlurRadius (cmdLayerPush)
 19 spreadRadius (cmdShadow)
 20 closed01 (cmdPath)      21 inset01 (cmdShadow) or hasLayerRadii01
                                (cmdLayerPush)
 22..25 stroke color RGBA normalized (cmdPath)
 26 italic01 (cmdText)  27 monospace01 (cmdText)
 28..31 border color RGBA (cmdRect)  32 uniform radius (cmdGradient/cmdImage)
 33 spare  34 clip radius (cmdClipPush)  35 spare
Per kind: cmdRect rect+fill, cmdText x/y (w=0, h=lineHeight), cmdClipPush
clipRect, cmdShadow shadowRect, cmdGradient gradRect, cmdImage imageRect,
cmdLayerPush layerRect, cmdPath rect = points bounding box (0 if empty).
