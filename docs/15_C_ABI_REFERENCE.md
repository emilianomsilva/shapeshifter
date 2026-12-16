# C ABI v2 Reference (`include/shapeshifter_abi.h`)

`include/shapeshifter_abi.h` is the portable C11 declaration of the flat
shapeshifter C ABI v2. It is the single source of truth for bindings and
hosts: every `{.exportc.}` proc in `tools/wasm/shapeshifter_wasm.nim` and
every wire constant/layout from `tools/wasm/wasm_serialize.nim` is declared
there, with no dependencies beyond `<stdint.h>` and `<stddef.h>`.

The same ABI is compiled to WASM32/WASI for the browser host
(`tools/wasm/host/host.js`) and can be compiled natively as a shared library
for C/Python-ctypes/etc. callers. The header is plain C11 with `extern "C"`
guards, so it works unchanged from C and C++ translation units.

The header lives in the repository clone alongside `tools/wasm/`; `nimble
install` only ships the flattened `srcDir` (`src/`) modules, so installed
package consumers use the headless Nim umbrella (`import shapeshifter`) or
clone the repository to build the native shared library. The header and ABI
build tasks (`nimble build_so` / `nimble test_so`) are repository-local.

Related prose: [tools/wasm/ABI_V2.md](../tools/wasm/ABI_V2.md) describes the
v2 subset and intentional approximations; [docs/14](14_PYTHON_SHARED_LIBRARY.md)
covers the Python `ctypes` shared-library workflow and packaging caveats; the
header carries the exact prototypes, constants, and slot-level layouts.

## Quick use

Native `.so`/`.dylib`/`.dll` hosts (C or Python `ctypes`) must call
`NimMain()` once after loading the library and before any stateful `ss_*`
call; skipping it leaves engine globals uninitialized and crashes.
`NimDestroyGlobals()` is optional teardown only before explicitly unloading
the library; normal process exit does not require it (see
[Required initialization](14_PYTHON_SHARED_LIBRARY.md#required-initialization)
for the Python host).

```c
#include <stdio.h>
#include <stdlib.h>
#include "shapeshifter_abi.h"

/* Build: cc -std=c11 -Iinclude quick.c -Lbuild/lib -lshapeshifter
 *          -Wl,-rpath,$PWD/build/lib -o quick
 * Run:   ./quick tests/fixtures/main.ssir.json */
int main(int argc, char **argv) {
  if (argc != 2) return 2;
  FILE *f = fopen(argv[1], "rb");
  if (!f) return 1;
  fseek(f, 0, SEEK_END);
  long ir_len = ftell(f);
  fseek(f, 0, SEEK_SET);
  if (ir_len <= 0) { fclose(f); return 1; }
  uint8_t *ir_bytes = malloc((size_t)ir_len);
  if (!ir_bytes || fread(ir_bytes, 1, (size_t)ir_len, f) != (size_t)ir_len) {
    fclose(f);
    free(ir_bytes);
    return 1;
  }
  fclose(f);

  NimMain(); /* initialize the Nim runtime once before stateful ss_* calls */
  if (ss_abi_version() != SS_ABI_VERSION) abort();
  if (ss_load_ir(ir_bytes, (int32_t)ir_len) != SS_OK) abort();
  free(ir_bytes);
  ss_resize(1200.0f, 800.0f);

  /* Feed input, then step a frame. */
  ss_pointer(100.0f, 80.0f, 1);
  int32_t n = ss_frame(16.0f);
  if (n < 0) abort();

  float cmd[SS_CMD_FLOATS];
  for (int32_t i = 0; i < ss_drawcmd_count(); i++) {
    if (ss_drawcmd_at(i, cmd, SS_CMD_FLOATS) != SS_CMD_FLOATS) abort();
    /* cmd[0] is an SS_DRAWCMD_* kind; see header for slots 1..35. */
  }
  printf("abi=%d commands=%d\n", (int)ss_abi_version(), (int)n);

  NimDestroyGlobals(); /* optional teardown; only before explicit unload */
  return 0;
}
```

Sizing strings (returned length is bytes, not code points; no NUL is
written):

```c
#include <stdlib.h>

int32_t need = ss_drawcmd_text(i, NULL, 0);
uint8_t *buf = malloc((size_t)(need > 0 ? need : 1));
if (need > 0) ss_drawcmd_text(i, buf, need);
free(buf);
```

## Constants

| Constant | Value | Meaning |
|----------|-------|---------|
| `SS_ABI_VERSION` | 2 | `ss_abi_version()` return value |
| `SS_OK` | 0 | Success status for `0`-returning calls |
| `SS_ERR_NO_SCREEN` | -1 | No screen loaded (`ss_frame`, `ss_set_rows`) |
| `SS_ERR_ENGINE` | -2 | Parse/engine error; also unknown locale |
| `SS_ERR_BAD_ARG` | -3 | Bad argument / invalid index / wrong kind |
| `SS_CMD_FLOATS` | 36 | DrawCmd float stride |
| `SS_EVENT_FLOATS` | 9 | UiEvent float stride |
| `SS_A11Y_FLOATS` | 10 | A11yNode float stride |

Wire enums (`ss_drawcmd_kind`, `ss_event_kind`, `ss_key_action`,
`ss_gradient_kind`, `ss_a11y_role`, `ss_blend_mode`, `ss_pointer_kind`) are
declared in the header with explicit ordinals matching the Nim contracts and
`tools/wasm/host/host.js`. They are serialized as integer-valued floats in
the wire buffers.

## Wire layouts (summary)

### DrawCmd: `float[SS_CMD_FLOATS]` (36)

| Slot | Field |
|------|-------|
| 0 | kind (`SS_DRAWCMD_*`) |
| 1..4 | `x, y, w, h` (text: `w=0, h=lineHeight`; path: points bbox) |
| 5..8 | primary RGBA normalized 0..1 (fill/text/shadow/path fill/image tint) |
| 9 | radius (rect/shadow) or `layerOpacity` (layerPush) |
| 10 | blend (`SS_BLEND_*`; meaningful for rect/image/path) |
| 11 | `fontSize` (text) |
| 12 | `borderWidth` (rect) |
| 13 | `lineHeight` (text) |
| 14 | `fontWeight` (text) |
| 15 | `strokeWidth` (path) |
| 16..17 | `offsetX`, `offsetY` (shadow) |
| 18 | `blurRadius` (shadow) or `backdropBlurRadius` (layerPush) |
| 19 | `spreadRadius` (shadow) |
| 20 | `closed01` (path) |
| 21 | `inset01` (shadow) or `hasLayerRadii01` (layerPush) |
| 22..25 | stroke RGBA (path) |
| 26..27 | `italic01`, `monospace01` (text) |
| 28..31 | border RGBA (rect) [ABI v2] |
| 32 | uniform radius, topLeft (gradient/image) [ABI v2] |
| 33 | spare (0) |
| 34 | clip radius, topLeft (clipPush) [ABI v2] |
| 35 | spare (0) |

Per-corner radii, per-edge borders, text `letterSpacing`, image `srcRect` and
non-alpha tint, and path caps/joins/dash/fillRule are not serialized in v2;
see `tools/wasm/ABI_V2.md` for the full subset and host approximations.

### Gradient: `float[5 + 5 * stopCount]` (`ss_drawcmd_grad`)

`[kind, angleDeg, cx, cy, stopCount, (offset, r, g, b, a) * stopCount]`.

### Event: `float[SS_EVENT_FLOATS]` (9)

`[kind, rowIndex, px, py, deltaX, deltaY, scaleFactor, pointerId,
pointerKind]`. Target id and payload are separate string accessors
(`ss_event_target`, `ss_event_payload`).

### Accessibility node: `float[SS_A11Y_FLOATS]` (10)

`[role, focusable01, focused01, disabled01, expanded01, hidden01, x, y, w,
h]`. Fields are separate string accessors (`ss_a11y_id`, `_parent`, `_name`,
`_value`, `_hint`).

## Buffer, error, and state rules

- **Strings**: accessors return total UTF-8 byte length, write
  `min(cap, len)` bytes when `buf != NULL && cap > 0`, and add no NUL.
  Call with `(NULL, 0)` or `(buf, 0)` to size first. `0` means empty string;
  negative means error. `ss_clipboard_get` additionally returns
  `SS_ERR_BAD_ARG` when `cap < 0`; other string/float accessors treat a
  negative cap as no-write and still return the needed byte/float count.
  `ss_drawcmd_text` returns `0` for a valid index whose command kind is
  neither `SS_DRAWCMD_TEXT` nor `SS_DRAWCMD_IMAGE` (it does not return
  `SS_ERR_BAD_ARG` for another kind); invalid indices return `SS_ERR_BAD_ARG`
  for all accessors, and a wrong command kind for `ss_drawcmd_path` or
  `ss_drawcmd_grad` also returns `SS_ERR_BAD_ARG`.
- **Float buffers**: accessors write `min(cap, needed)` floats when
  `buf != NULL && cap > 0`; `ss_drawcmd_at`, `ss_event_at`, and `ss_a11y_at`
  always return their fixed stride; `ss_drawcmd_path` and `ss_drawcmd_grad`
  return the actual float count and return `SS_ERR_BAD_ARG` for a wrong
  command kind.
- **Input buffers**: borrowed only for the call; the engine copies them.
  `NULL` input pointers are rejected where documented, including when the
  length is 0; only `ss_clipboard_set(NULL, 0)` is valid and clears the
  clipboard. `ss_text(non_null, 0)` is accepted and queues an empty text
  event; `ss_set_rows` requires non-NULL `data` even for `len == 0`.
- **No returned engine pointers**: callers own all buffers. On WASI,
  `malloc`/`free` are runtime exports available to the host (not ABI v2
  functions declared in the header).
- **Runtime exports (native shared library)**: the native `.so`/`.dylib`/`.dll`
  build also exports the Nim runtime helpers `NimMain` and
  `NimDestroyGlobals` (runtime symbols outside the stable 34-function `ss_*`
  ABI; the header's stable ABI surface is the 34 `ss_*` prototypes tied to
  `{.exportc.}` proc declarations by the audit drift guard). Call `NimMain()`
  once per loaded library instance, after loading and before any stateful
  `ss_*` call; skipping it leaves engine globals uninitialized and will crash.
  Do not call `NimMain()` again after stateful calls: re-initialization resets
  engine state (commands, input, clipboard, locale catalogs, rows) and can
  leak runtime allocations. Calling it twice before any stateful call is
  harmless. `NimDestroyGlobals()` is optional teardown for embedders that
  explicitly unload the library; call it only before unloading (no `ss_*`
  calls are valid afterward), and it is not required for a normal host/Python
  process exit.
- **Single instance / no callbacks**: state is global per loaded library
  instance and not thread-safe; serialize calls externally. Loading the same
  library path twice shares the same instance/state; copying the library to a
  distinct path and loading that copy gives independent state. There are no
  host callbacks; measurement is a deterministic built-in
  (`runeLen * fontSize * 0.5`) and the clipboard is in-engine.
- **Lifecycle**: `ss_reset()` clears screen, locale catalogs, clipboard,
  rows, input, animations, overlays, queued keys/events/cmds, and a11y.
  `ss_load_ir()` replaces the screen, sets logical size to the screen's
  `refW1`/`refH1`, and resets frame/input/animator/overlay/rows state while
  keeping registered locale catalogs, the active locale, and the clipboard;
  on parse error the previous screen and state are kept.
- **Frame step**: `ss_frame(dt_ms)` treats non-finite `dt_ms` as 0 and clamps
  finite values to `[0, 1000]` ms. It returns the DrawCmd count, or
  `SS_ERR_NO_SCREEN` / `SS_ERR_ENGINE`. On success it clears queued keys,
  press/release edges, and the wheel accumulator and refreshes events/a11y;
  on an engine error queued keys, events, press/release edges, and the wheel
  accumulator are cleared so a failed frame cannot replay them.
- **Lifecycle of outputs**: DrawCmds, events, and the a11y tree are refreshed
  by `ss_frame` (a11y also after `ss_load_ir` and locale changes). Events
  belong to the most recent frame until the next `ss_frame`.
- **`ss_set_rows`**: requires a loaded screen (`SS_ERR_NO_SCREEN` is checked
  first); rejects `NULL` `id_data`/`data`, `id_len <= 0`, or `len < 0` with
  `SS_ERR_BAD_ARG` (`data` must be non-NULL even when `len == 0`). A non-empty
  payload is newline-separated UTF-8 split with Nim `splitLines` (a trailing
  newline yields a trailing empty row); an empty payload (`len == 0`) stores
  `0` rows and returns `0`. Rows are stored per node id, update that node's
  `itemCount` when found, and persist across frames until replaced,
  `ss_load_ir`, or `ss_reset`.
- **`ss_key`**: accepts `SS_KEY_NONE` (0) through `SS_KEY_REDO` (17);
  `shift01`/`ctrl01` are nonzero for held modifiers.
- **`ss_text`**: queues UTF-8 input for the next `ss_frame` (copies bytes);
  rejects `NULL` or negative length (`len == 0` with non-NULL data is
  accepted and queues empty text).

## Verifying the header

`nimble audit` runs `tools/audit/drift_abi.nim`, which enforces that the header
declares every `{.exportc.}` proc (the 34 `ss_*` ABI v2 functions) and that its
`SS_*` defines and enum ordinals match the Nim contracts,
`tools/wasm/wasm_serialize.nim`, and `tools/wasm/host/host.js`. Run it from the
repository package root, like `nimble build_so`/`nimble test_so`; see
[docs/14](14_PYTHON_SHARED_LIBRARY.md) for the shared-library packaging notes.

Verification uses a temporary translation unit outside the repository rather
than committing a `.c` test file. A header-only include check is the minimum;
full verification also assigns every prototype to a function pointer of its
exact signature and statically asserts every constant:

```sh
printf '#include "shapeshifter_abi.h"\n' >/tmp/abi_check.c
gcc -std=c11 -Wall -Wextra -Werror -pedantic -Iinclude -fsyntax-only /tmp/abi_check.c
clang -std=c11 -Wall -Wextra -Werror -pedantic -Iinclude -fsyntax-only /tmp/abi_check.c
```
