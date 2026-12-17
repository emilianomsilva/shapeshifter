# Hardware Verification Checklist (ADR-007 D2 sign-off companion)

**Status acceptance (2026-12-12): accepted as unverified by the project
owner (Emiliano).** The owner explicitly approved this outcome on
2026-12-12 ("Sign acceptance of unverified status") together with the
ADR-007 D2 scope. The checklists below remain the per-OS sign-off path:
Windows/macOS CI legs stay non-blocking until the corresponding section is
completed and signed on physical hardware. Nothing below is marked complete
without that evidence.

Recorded 2026-12-11. Owner decision D2: Win32/Cocoa backends are
**ABI-checked on Linux only** and remain unverified until every box below is
signed off on physical hardware. CI (`.github/workflows/ci.yml`) runs the
Windows/macOS legs **non-blocking** until then — flip `experimental: false`
for an OS only after its section passes here.

**Source-of-truth note (docs cross-check, 2026-12-15):** README/docs/06/docs/13
describe Wayland clipboard (`wl_data_device`) and cursor shapes
(`wp_cursor_shape_manager_v1`) as implemented (Phase 19.1). That means code and
reference-compositor object/own-round-trip checks passed; the external
inter-client clipboard and cursor-hover boxes in the Wayland section below are
still **open**, and this checklist remains the acceptance source of truth.

## Windows (physical machine)

- [ ] `nimble gate` green (0 warnings/errors)
- [ ] `nimble extract` with installed Chrome → 7 screens valid
- [ ] `nimble release` app opens window, renders, `glGetError == 0`
- [ ] `tests/test_native_gl_smoke.nim` passes (via `nim c -r`)
- [ ] Clipboard copy/paste round-trip (UTF-8 `ação €100`) via `makeNativeClipboardOps`
- [ ] IME composition + window resize/HiDPI spot-check
- [ ] Native maximize/minimize/move/resize + interactive titlebar move/resize
- [ ] `WM_DROPFILES` drag-and-drop with UTF-8 paths
- [ ] `WM_CHAR` surrogate-pair/emoji input and right/middle mouse release state
- [ ] Windows native popup lifecycle (`WS_POPUP`/class registration/WndProc, open/close/dismiss)
- Sign-off: name/date ______________

## macOS (physical machine)

- [ ] `nimble gate` green (0 warnings/errors)
- [ ] `nimble extract` with installed Chrome → 7 screens valid
- [ ] `nimble release` app opens window, renders, `glGetError == 0`
- [ ] `tests/test_native_gl_smoke.nim` passes (via `nim c -r`)
- [ ] Clipboard copy/paste round-trip (UTF-8 `ação €100`) via `makeNativeClipboardOps`
- [ ] IME composition + window resize/Retina spot-check
- [ ] Right/middle mouse up and drag events; hidden-start window does not self-close
- [ ] zoom/minimize/toggleFullScreen operations
- [ ] 24-bit color + 24-bit depth pixel format renders correctly
- [ ] SF Symbol system icons resolve and fall back to embedded vectors cleanly
- Sign-off: name/date ______________

## Wayland inter-client clipboard (any compositor)

Reference-compositor verification so far covers object creation, own
set/get round-trip, and protocol-error-free dispatch. Still to verify with a
second client (e.g. a terminal copying text, then paste into shapeshifter,
and vice-versa):

- [ ] External copy → paste into shapeshifter text field (UTF-8)
- [ ] Shapeshifter copy (Ctrl+C in focused field) → paste into external app
- [ ] Large paste (>200 KB) transfers untruncated
- [ ] Cursor shape changes on hover (text field = I-beam shape, button = pointer)
- [ ] text-input-v3 preedit/commit + surrounding-text/delete (accented + CJK IME)
- [ ] Held Backspace/arrows repeat at compositor rate/delay
- [ ] Clipboard >200 KB inter-client transfer and source-send backpressure does not stall the event thread
- [ ] Wayland init failure/teardown leaves no fds or leaked proxies
- Sign-off: compositor name/version, date ______________

## X11 checklist

- [ ] Clipboard owner timeout stays bounded (no busy-spin) and slow owners do not freeze the UI
- [ ] Detached-window cursor changes do not leak X cursors
- [ ] IME capability reports `canImeSync=false` (XIM preedit/spot unsupported)

## Linux appearance probe

- [ ] `gsettings list-recursively` parsing/caching matches real GNOME light/dark, font scale, font name, reduced motion

## Vulkan checklist (any Linux GPU)

- [ ] `tests/test_vulkan_smoke.nim` passes on live Vulkan including 2D feature frame, emoji fallback, 3D frame and swapchain recreate
- [ ] Atlas partial uploads + descriptor reuse remain stable across a long typing/animation session (>128 glyph updates)
- [ ] Resize/out-of-date swapchain recovery renders correctly without stale frames

## WASM checklist

- [ ] `nimble wasm_test` ABI/hash determinism and `nimble wasm_host_test` pass under the target toolchain
- [ ] Browser demo loads with i18n/clipboard/a11y exports and 9-float event payloads

## Deferred features (revisit triggers)

| Feature | Deferred by | Revisit trigger |
|---|---|---|
| WebP decode | Implemented 2026-12-16 via dynamically loaded system libwebp (`backends/image_webp.nim`, degrades when absent) | — |
| Animated GIF playback | ADR-007 D2 (a `core/gif` frame decoder exists as a data model) | Specific need; acceptance = frame timing + loop policy spec'd in `docs/13` §10 first |
| glTF skeletal animation | documented non-goal | Major feature request with importer design (new ADR) |
| Spatial audio | documented non-goal | Major feature request with new ADR |
