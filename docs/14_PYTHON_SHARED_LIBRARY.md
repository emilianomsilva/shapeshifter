# Python-callable Shared Library (.so)

The pure contracts+core engine can be compiled natively as a shared library
exposing the same flat C ABI v2 as the WebAssembly build
(`tools/wasm/shapeshifter_wasm.nim`). No Python file lives in this repository:
Python callers use the standard library `ctypes` module, as shown below.

## Build (repository clone only)

`nimble build_so` and `nimble test_so` are repository-local tasks defined in
`shapeshifter.nimble`. They require a repository clone and must be run from the
package root (the directory containing `shapeshifter.nimble`). Like the
extractor and WASM tooling, they are **not** shipped in the Nimble-installed
library package: `nimble install` only installs the flattened `srcDir` (`src/`)
sources, without `tools/`, `include/`, or the nimble tasks. The build also
relies on the repository-root `nim.cfg` and on
`tools/wasm/shapeshifter_wasm.nim`.

```bash
cd /path/to/shapeshifter   # package root containing shapeshifter.nimble
nimble build_so
# equivalent (run from the package root so nim.cfg applies):
nim c -d:release --app:lib --noMain -o:build/lib/libshapeshifter.so \
  tools/wasm/shapeshifter_wasm.nim
```

`nimble build_so` creates `build/lib/libshapeshifter.so` on Linux,
`build/lib/libshapeshifter.dylib` on macOS, and `build\lib\shapeshifter.dll` on
Windows (via `hostOS` selection in `shapeshifter.nimble`; verified on Linux).
Compilation uses the repository's strict `nim.cfg` with no warning
suppressions. The task may add platform linker strip/SONAME flags defined in
`shapeshifter.nimble`, so the built library's size, strip status, and SONAME
depend on the current build flags; inspect a build with `file` and
`readelf -d` instead of relying on a fixed size.

## Consumer workflows

- **Installed Nimble package consumers**: use the headless Nim API via the
  umbrella module (`import shapeshifter`), which works from the installed
  package. If you need this Python/C shared library, clone the repository and
  run `nimble build_so` there.
- **Python/C shared-library consumers**: build the `.so` from a repository
  clone, then copy the single library file (`build/lib/libshapeshifter.so` on
  Linux; `.dylib`/`.dll` on macOS/Windows) to any directory and load it from
  there with `ctypes` or a C host. At runtime the library does not need the
  repository or the `build/` directory; callers only supply the IR/locale bytes
  (and fixture paths on the Python side).

## Required initialization

The native library exports the 34 `ss_*` C ABI v2 functions plus the Nim
runtime helpers `NimMain` and `NimDestroyGlobals` (runtime symbols outside the
stable `ss_*` ABI; see [`include/shapeshifter_abi.h`](../include/shapeshifter_abi.h)
and [`docs/15_C_ABI_REFERENCE.md`](15_C_ABI_REFERENCE.md)). Call `NimMain()`
once after loading the library and before any stateful `ss_*` call
(`ss_load_ir`, `ss_frame`, ...). Skipping `NimMain` leaves the engine globals
uninitialized and stateful calls will crash. `ss_abi_version()` is a constant
and happens to work either way; always call `NimMain()` first. Calling
`NimMain()` twice before any stateful call is harmless, but do not re-call it
after using the engine: re-running runtime initialization resets engine state
(emitted commands, queued input, clipboard, registered locale catalogs/active
locale, rows) and can leak runtime allocations. Load each library instance
once and keep that handle. `NimDestroyGlobals()` is optional teardown for hosts
that explicitly unload the library; call it only before unloading (no `ss_*`
calls are valid afterward), and it is **not** required for a normal Python
process (process exit cleans up).

## Python ctypes example

The example below assumes the current working directory is the repository root
and the library is still at `build/lib/libshapeshifter.so` (Linux naming). Run
it from the repository root (for example with
`python3 - <<'PY' ... PY`; do not commit a `.py` file). If you copied the `.so`
elsewhere, update the `CDLL` path; if you run from outside the repository,
also point the fixture path at your own `main.ssir.json` copy. The library
itself reads no files: the Python side loads the `.so` and the IR fixture.

```python
import ctypes
from pathlib import Path

# Adjust these two paths if the .so or fixture was copied elsewhere.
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

The full C ABI reference is
[`docs/15_C_ABI_REFERENCE.md`](15_C_ABI_REFERENCE.md) with the exact prototypes
in [`include/shapeshifter_abi.h`](../include/shapeshifter_abi.h);
[`tools/wasm/ABI_V2.md`](../tools/wasm/ABI_V2.md) summarizes the v2 subset and
WASM host approximations. The native library exports the same 34 `ss_*` symbols
plus the Nim runtime helpers `NimMain` and `NimDestroyGlobals`:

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
- State is global per loaded library instance and the API is not thread-safe;
  serialize calls within an instance. Loading the same library path twice
  with `ctypes.CDLL` (or another `dlopen`) returns the same loaded OS library
  and shares its state; copying the `.so` to a distinct path and loading that
  copy gives independent state (one copy per thread/process avoids sharing).
  For hot loops, set `argtypes`/`restype` once on each bound function and
  reuse preallocated `ctypes` buffers (for example a `(ctypes.c_float * 36)()`
  array and reusable byte buffers sized with a `(None, 0)` query) instead of
  allocating buffers per call. All pointers are caller-owned buffers; no
  `free` is required from Python.

## Verification

`nimble audit` also guards the header/export/constant sync via
`tools/audit/drift_abi.nim`.

Run these from the repository package root like the build commands above:

```bash
nimble audit            # includes header↔exportc and ABI constant/enum drift checks
nimble test_so          # build_so + tools/so_smoke.nim via std/dynlib (in nimble gate)
nm -D build/lib/libshapeshifter.so | grep ' T '   # 34 ss_* + NimMain/NimDestroyGlobals
ldd build/lib/libshapeshifter.so                   # libc/libm + dynamic loader, no libSDL2
```

`tools/so_smoke.nim` loads the built library with `std/dynlib`, calls
`NimMain`, exercises the ABI error paths, frames both `main.ssir.json` and
`wasm_coverage.ssir.json`, checks `SS_HASH`/`SS_HASH_COV` pins, pointer/UTF-8
text/key events, clipboard, rows, assets, and path/gradient accessors.
On glibc Linux the library depends only on libm, libc, and the dynamic loader
(`ld-linux-*.so.*`, shown by `ldd` and in `readelf -d` `NEEDED` entries); there
is no libSDL2 or other runtime dependency. Its size and strip status depend on
the `build_so` flags in `shapeshifter.nimble` (which may add platform linker
strip/SONAME flags), so check the actual file with `file`/`readelf -d` rather
than assuming a fixed size. Strip it locally before distribution if your build
is unstripped and size matters.
