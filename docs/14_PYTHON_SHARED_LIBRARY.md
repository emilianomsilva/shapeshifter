# Python-callable Shared Library (.so)

The pure contracts+core engine can be compiled natively as a shared library
exposing the same flat C ABI v2 as the WebAssembly build
(`tools/wasm/shapeshifter_wasm.nim`). No Python file lives in this repository:
Python callers use the standard library `ctypes` module, as shown below.

## Build

```bash
nimble build_so
# equivalent:
nim c -d:release --app:lib --noMain -o:build/lib/libshapeshifter.so \
  tools/wasm/shapeshifter_wasm.nim
```

`nimble build_so` creates `build/lib/libshapeshifter.so` on Linux,
`build/lib/libshapeshifter.dylib` on macOS, and `build\lib\shapeshifter.dll` on
Windows (via `hostOS` selection in `shapeshifter.nimble`; verified on Linux).
Compilation uses the repository's strict `nim.cfg` with no warning
suppressions.

## Required initialization

Nim shared libraries export `NimMain`; call it once after loading the library
and before any stateful `ss_*` call (`ss_load_ir`, `ss_frame`, ...). Skipping
`NimMain` leaves the engine globals uninitialized and stateful calls will crash.
`ss_abi_version()` is a constant and happens to work either way; always call
`NimMain()` first. Optionally call `NimDestroyGlobals()` before unloading.

## Python ctypes example

Run from the repository root (for example with
`python3 - <<'PY' ... PY`; do not commit a `.py` file):

```python
import ctypes
from pathlib import Path

lib = ctypes.CDLL(str(Path("build/lib/libshapeshifter.so").resolve()))
lib.NimMain.argtypes = []
lib.NimMain.restype = None
lib.NimMain()  # initialize the Nim runtime once before any ss_* call

lib.ss_abi_version.restype = ctypes.c_int32
assert lib.ss_abi_version() == 2

lib.ss_load_ir.argtypes = [ctypes.c_void_p, ctypes.c_int32]
lib.ss_load_ir.restype = ctypes.c_int32
ir = Path("tests/fixtures/main.ssir.json").read_bytes()
ir_buf = (ctypes.c_uint8 * len(ir)).from_buffer_copy(ir)
assert lib.ss_load_ir(ctypes.cast(ir_buf, ctypes.c_void_p), len(ir)) == 0
assert lib.ss_load_ir(None, 0) == -3
bad = b"{not json"
bad_buf = (ctypes.c_uint8 * len(bad)).from_buffer_copy(bad)
assert lib.ss_load_ir(ctypes.cast(bad_buf, ctypes.c_void_p), len(bad)) == -2

lib.ss_resize.argtypes = [ctypes.c_float, ctypes.c_float]
lib.ss_resize.restype = ctypes.c_int32
lib.ss_frame.argtypes = [ctypes.c_float]
lib.ss_frame.restype = ctypes.c_int32
lib.ss_drawcmd_count.restype = ctypes.c_int32
assert lib.ss_resize(1200.0, 800.0) == 0
count = lib.ss_frame(16.0)
assert count > 0 and lib.ss_drawcmd_count() == count

lib.ss_drawcmd_at.argtypes = [ctypes.c_int32, ctypes.POINTER(ctypes.c_float), ctypes.c_int32]
lib.ss_drawcmd_at.restype = ctypes.c_int32
lib.ss_drawcmd_text.argtypes = [ctypes.c_int32, ctypes.c_void_p, ctypes.c_int32]
lib.ss_drawcmd_text.restype = ctypes.c_int32
floats = (ctypes.c_float * 36)()
for i in range(min(count, 3)):
    assert lib.ss_drawcmd_at(i, floats, 36) == 36
    need = lib.ss_drawcmd_text(i, None, 0)
    text = b""
    if need > 0:
        tbuf = ctypes.create_string_buffer(need)
        assert lib.ss_drawcmd_text(i, ctypes.cast(tbuf, ctypes.c_void_p), need) == need
        text = tbuf.raw[:need]
    print(f"cmd[{i}] kind={int(floats[0])} text={text!r}")

print(f"abi=2 commands={count}")
```

Typical output includes `cmd[1] kind=1 text=b'Shapeshifter Studio'` and
`abi=2 commands=25` (the first frame of `tests/fixtures/main.ssir.json` at
1200x800 with `dtMs=16`).

## ABI notes and limits

The full ABI reference is `tools/wasm/ABI_V2.md`; the native library exports the
same 34 `ss_*` symbols plus `NimMain`:

- Lifecycle: `ss_abi_version`, `ss_load_ir(ptr, len)`, `ss_reset`,
  `ss_resize(w, h)`, `ss_frame(dtMs)`.
- Input: `ss_pointer(x, y, down01)`, `ss_wheel(dy)`, `ss_text(ptr, len)`,
  `ss_key(action, shift01, ctrl01)`, `ss_set_rows(idPtr, idLen, dataPtr, dataLen)`.
- Frame output: `ss_drawcmd_count/at/text/path/grad`, `ss_event_count/at/target/payload`,
  `ss_a11y_count/at/id/parent/name/value/hint`, `ss_asset_count/id/mime/b64`.
- State: `ss_load_locale(ptr, len)`, `ss_set_locale(ptr, len)`,
  `ss_clipboard_set(ptr, len)`, `ss_clipboard_get(buf, cap)`.
- Error codes: `0`/count on success, `-1` no screen, `-2` engine/parse error,
  `-3` bad argument. String accessors return total bytes needed and write
  `min(cap, len)` bytes with no NUL terminator; call with `(None, 0)` to size.
- Scope: contracts+core only (no `src/widgets/` reconciler/flex/hydrator), no
  host callbacks, deterministic built-in text measurer (`runeLen * fontSize *
  0.5`), in-engine clipboard and i18n, and the same ABI v2 omissions/parity
  approximations listed in `tools/wasm/ABI_V2.md` (no scene2d/3d renderer ABI,
  no multi-touch pointer input).
- One process-wide engine instance; the API is not thread-safe, so serialize
  calls or load one copy per thread/process. All pointers are caller-owned
  buffers; no `free` is required from Python.

## Verification

`nimble audit` also guards the header/export/constant sync via
`tools/audit/drift_abi.nim`.

```bash
nimble audit            # includes header↔exportc and ABI constant/enum drift checks
nimble test_so          # build_so + tools/so_smoke.nim via std/dynlib (in nimble gate)
nm -D build/lib/libshapeshifter.so | grep ' T ss_'
ldd build/lib/libshapeshifter.so
```

`tools/so_smoke.nim` loads the built library with `std/dynlib`, calls
`NimMain`, exercises the ABI error paths, frames both `main.ssir.json` and
`wasm_coverage.ssir.json`, checks `SS_HASH`/`SS_HASH_COV` pins, pointer/UTF-8
text/key events, clipboard, rows, assets, and path/gradient accessors.
The library depends only on libc/libm (and pthread symbols via libc on glibc).
