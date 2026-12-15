# WASM ABI v2 (tools/wasm/shapeshifter_wasm.nim)

  ss_abi_version() -> 2
  ss_load_ir(ptr, len) -> 0 ok | -3 null/empty | -2 parse error (state kept)
  ss_reset() -> 0                    (clears screen, locales, clipboard, state)
  ss_resize(w, h) -> 0 | -3 non-finite
  ss_pointer(x, y, down01) -> 0 | -3 non-finite (press/release edges derived)
  ss_wheel(dy) -> 0 | -3 non-finite    (accumulated until ss_frame)
  ss_text(ptr, len) -> 0 | -3 null/negative (queued UTF-8 text input)
  ss_clipboard_set(ptr, len) -> 0 | -3 null/negative (len=0 clears)
  ss_clipboard_get(buf, cap) -> bytes needed (writes min(cap, len))
  ss_load_locale(ptr, len) -> 0 | -3 null/empty | -2 parse error
      Registers catalog and makes it active (ss_load_ir keeps catalogs).
  ss_set_locale(ptr, len) -> 0 | -3 null/empty | -2 unknown locale
  ss_key(action, shift01, ctrl01) -> 0 | -3 invalid action (ord KeyAction)
  ss_set_rows(idPtr, idLen, dataPtr, dataLen) -> row count | -1 no screen |
      -3 bad argument; data is newline-separated UTF-8 rows for node id.
  ss_frame(dtMs) -> DrawCmd count | -1 no screen | -2 engine error
      One deterministic step: overlay-aware interaction/forms/text/textarea/
      table/virtual-list key processing, animator stepping, DrawCmd emit.
  ss_drawcmd_count() -> count
  ss_drawcmd_at(i, buf, capFloats) -> floats needed (SsCmdFloats=36)
  ss_drawcmd_text(i, buf, capBytes) -> bytes needed (cmdText text / cmdImage id)
  ss_drawcmd_path(i, buf, capFloats) -> floats needed (x,y pairs; cmdPath only)
  ss_drawcmd_grad(i, buf, capFloats) -> floats needed ([kind, angle, cx, cy,
      stopCount, then offset,r,g,b,a per stop]; cmdGradient only)
  ss_asset_count() / ss_asset_id(i,buf,cap) / ss_asset_mime(i,buf,cap) /
  ss_asset_b64(i,buf,cap) -> bytes needed (ScreenIR.images, base64 payload)
  ss_event_count() / ss_event_at(i,buf,capFloats) -> SsEventFloats=9 floats:
      [kind, rowIndex, px, py, deltaX, deltaY, scaleFactor, pointerId,
       pointerKind] / ss_event_target(i,buf,cap) / ss_event_payload(...)
  ss_a11y_count() / ss_a11y_at(i,buf,capFloats) -> SsA11yFloats=10 floats:
      [role, focusable01, focused01, disabled01, expanded01, hidden01,
       x, y, w, h] / ss_a11y_id|parent|name|value|hint(i,buf,cap) -> bytes
String accessors: return total bytes needed; write min(cap, len) bytes
(no NUL terminator). Call with cap=0/null buf to size, then allocate.
Negative return = invalid index / wrong command kind / bad argument.

Explicit ABI v2 subset (documented, not bugs):
  - No src/widgets/ reconciler/flex/hydrator/catalog imports (audit layer
    policy for tools/wasm/shapeshifter_wasm.nim excludes src/widgets/).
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
