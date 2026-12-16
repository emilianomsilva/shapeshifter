# 03 - Strict Compilation, Static Audit & Quality Gates

Because `shapeshifter` is maintained long-term by AI coding agents and operated by humans who may have minimal programming experience, **the compiler and automated static audit are the primary quality enforcers**. Every defect-class diagnostic is a hard compilation error.

---

## 1. Verified Nim 2.x Compiler Facts (Do Not Regress)

Empirical verification against **Nim 2.4.2** established three facts that every agent MUST respect:

1. **`--warningAsError:on` is INVALID in Nim**: passing `--warningAsError:on` emits `Warning: unknown warning: on [UnknownNotes]` and silently enforces nothing. Every warning MUST be promoted explicitly with `--warningAsError:<Name>:on` (as configured in `nim.cfg`).
2. **Unused declarations and duplicate imports are HINTS, not warnings**: `XDeclaredButNotUsed` and `DuplicateModuleImport` are promoted via `--hintAsError:<Name>:on`.
3. **NEVER pass `--hints:off`**: passing `--hints:off` on the command line or inside a `.nimble` task turns off all hint processing, which silently disables every `--hintAsError` rule! Purely noisy hints (`Processing`, `CC`, `Link`, `Conf`, `Exec`) are already turned off individually inside `nim.cfg`.

---

## 2. Strict `nim.cfg` Policy Matrix

| Compiler Flag | Exact Effect | Defect Class Prevented |
|---|---|---|
| `--mm:orc` | Deterministic ARC + cycle collector | GC pauses, non-deterministic finalization |
| `--threads:on` | Thread-safe runtime defaults | Hidden thread-local state issues |
| `--panics:on` | Fatal `Defect`s abort and cannot be caught by `except` | Silent swallowing of out-of-bounds / nil / range bugs |
| `--experimental:strictFuncs` | `func` cannot mutate memory reachable via `ref`/`ptr` params | Hidden side effects inside pure core routines |
| `--styleCheck:error` | Enforces NEP-1 casing (`camelCase` procs/vars, `PascalCase` types) | Naming drift (`snake_case` vs `camelCase`) across LLM sessions |
| `--warningAsError:UnusedImport:on` | Rejects unused module imports | Hallucinated imports & dependency creep |
| `--hintAsError:XDeclaredButNotUsed:on` | Rejects declared but unused locals/consts/procs | Dead code left behind after refactors |
| `--hintAsError:DuplicateModuleImport:on` | Rejects duplicate imports | Cluttered import blocks |
| `--warningAsError:StdPrefix:on` | Requires `std/` prefix on all stdlib imports | Ambiguous module resolution vs local files |
| `--warningAsError:Deprecated:on` | Rejects deprecated stdlib/API calls (e.g., `std/sha1`) | Bit-rot against future Nim 2.x / 3.x releases |
| `--warningAsError:HoleEnumConv:on` & `AnyEnumConv:on` & `EnumConv:on` | Rejects unsafe integer-to-enum conversions | Corrupted state machines from bad JSON or C ints |
| `--warningAsError:Uninit:on`, `ProveInit:on`, `ProveField:on`, `XmightNotBeenInit:on` | Rejects uninitialized reads and missing variant fields | Garbage float/pixel coordinates |
| `--warningAsError:ResultShadowed:on` | Rejects local variable shadowing implicit `result` | Classic LLM bug returning empty strings/seqs |
| `--warningAsError:CStringConv:on` & `PtrToCstringConv:on` | Rejects unsafe `string` -> `cstring` lifetime conversions | Dangling C pointers passed to SDL2/OpenGL |
| `--warningAsError:UnsafeSetLen:on` & `UnsafeDefault:on` | Rejects zeroing non-nilable / complex structures unsafely | Broken type invariants |
| `--warningAsError:ImplicitRangeConversion:on` & `CastSizes:on` | Flags narrowing / mismatched casts | Cross-platform 32/64-bit numeric drift |
| `--warningAsError:ImplicitCyclicImport:on` | Rejects cyclic module imports | Tangled architecture graphs |
| `--warningAsError:UnknownNotes:on` | Rejects invalid warning/hint names in configs/pragmas | Silent typos in warning flags |
| Debug: `--checks:on --assertions:on --stackTrace:on --lineTrace:on --debugger:native` | Full runtime bounds/overflow/nil checks + symbols | Immediate failure with exact line trace during tests |
| Release: `--opt:size --checks:off --assertions:off --stackTrace:off --lineTrace:off --define:strip` + non-macOS GCC `-flto=auto -ffunction-sections -fdata-sections` / `-Wl,--gc-sections` (macOS Apple-clang-safe: `-ffunction-sections -fdata-sections` / `-Wl,-dead_strip`, no `-flto=auto`) | Whole-program dead-code elimination and size optimization; `--define:strip` in project `nim.cfg` is only a symbol definition (verified on Nim 2.4.2: toolchain config's linker `strip` hook runs before the project cfg is read), so `nimble release`, `release_tiny`, `check_size`, `scripts/showcase.nim`, and `shapeshifter build --tiny` add explicit linker stripping (`--passL:-s`), while `nimble build_so` adds per-host linker strip/SONAME flags (`-s` + `-Wl,-soname,libshapeshifter.so` on Linux, `-Wl,-x` + install name on macOS, `-s` on Windows); `scripts/showcase.nim`, `nimble check_size`, and `shapeshifter build --tiny` also select per-OS section-GC/dead-strip flags (`-Wl,--gc-sections` on GNU ld/MinGW, `-Wl,-dead_strip` on macOS). `-flto=auto` requires GCC 10+, so older MinGW-w64 GCC toolchains may reject it (portability caution; macOS omits it for Apple clang). Budgets are asserted by `tools/check_size.nim`: tiny builds (`nimble check_size` / `release_tiny`) must be **<= 2,000,000 bytes (2.0 MB decimal)**; the full `nimble release` embeds all four Inter weights (Regular TTF + Medium/SemiBold/Bold OTF, ~3.6 MiB) and is guarded by a **4 MiB (4,194,304-byte)** regression budget |

---

## 3. Static Architecture Audit Gate (`tools/audit/audit.nim`)

Two rules cannot be enforced reliably by the Nim compiler alone (verified empirically on Nim 2.4.2): rejecting bare `except:` blocks and rejecting `else:` catch-all branches on core enums. In addition, layer boundaries, file length ceilings, anti-drift claims, and zero-Node/Python rules are repository-level invariants.

`tools/audit/audit.nim` (split into `cfg_checks.nim`, `module_index.nim`, `layer_rules.nim`, `enum_variants.nim`, `drift_checks.nim`, `drift_guards.nim`, `drift_doc_guards.nim`, `drift_wasm.nim`, `drift_templates.nim`, and `drift_abi.nim`) is invoked by `nimble audit` and `nimble gate`. It scans the repository and exits `1` with file + line number on ANY violation:

| Audit Check | Scope | Hard Failure Condition |
|---|---|---|
| **1. Layer Isolation** | All `*.nim` files via canonical module-index allowlists (`module_index.nim`, `layer_rules.nim`) | Any import/from/export/include violating layer allowlists: `src/contracts/` pure values (`std/tables`, optional `std/options` only); `src/core/` and `src/widgets/` pure stdlib allowlist with zero OS/FFI/backend/widget tokens; `src/backends/` never imports `core/`, `widgets/`, `app/`, `cli/`, `tools/`; `tools/extractor/` never imports `backends/`, `core/`, `widgets/`, `app/`, `cli/`; `src/cli/` never imports `backends/`, `app/`, `widgets/` and only `src/core/ir_loader*`; umbrella `src/shapeshifter.nim` never exports/imports backends/app/cli/tools. |
| **2. Zero Node / Zero Python / Shell** | Entire repo (excluding `.git/`, `build/`) | Any forbidden repo file (`package.json`, `package-lock.json`, `pnpm-lock.yaml`, `requirements.txt`, `pyproject.toml`) or extension (`*.mjs`, `*.cjs`, `*.py`, `*.zip`, `*.sh`, `*.bat`, `*.cmd`, `*.ts`, `*.tsx`). JS is confined to `tools/wasm/`. |
| **3. Warning Suppression Containment** | All `*.nim` files | Any `warning[` or `hint[` pragma with `: off` outside `src/backends/`. Inside `src/backends/`, allowed ONLY if the immediately preceding line is a `#` justification comment explaining the C FFI reason. |
| **4. No Bare `except:`** | `src/`, `tools/`, `tests/` | Any line whose stripped code is `except:` (bare untyped catch). Must specify `except CatchableError` or concrete exception type. |
| **5. Exhaustive Core Enum `case`** | `src/`, `tools/` | Any `case` block switching on a core enum (variants derived from contract enum declarations + explicit registry) that contains an `else:` branch. |
| **6. File Size Ceiling** | `src/`, `tools/`, `scripts/`, `templates/`, `tests/` `*.nim` files | **Error (exit 1)** if any `src/`/`tools/`/`scripts/`/`templates/` `.nim` file or any test `.nim` file exceeds **450 lines**. **Advisory note** printed if a `src/`/`tools/`/`scripts/`/`templates/` file exceeds **350 lines** (split before adding features); `tests/` has only the hard cap. Include-expanded units (resolved `include` chains of `src/`/`tools/`/`scripts/`/`templates/` modules) exceeding **450 lines** are also a hard error, and unresolved includes fail the audit. |
| **7. Strict Config & Tooling Guards** | `nim.cfg`, `shapeshifter.nimble`, `tools/wasm/nim_wasm.cfg` | Missing/weakened required `nim.cfg` strictness tokens or `:off` demotions; `--hints:off` anywhere outside docs comments; third-party `requires`; `nim_wasm.cfg` missing load-bearing builder tokens. |
| **8. Anti-Drift Guards** | Docs/spec/runner/fixtures/templates | Every `wk*` widget kind present in `docs/13`, `docs/WIDGET_QUICKREF.md`, `spec/widgets_catalog.json`; README conformance/unit fractions validated on every line (incl. `%2F`, spaces, bold/backtick formatting); suite counts in README, AGENTS, CONTRIBUTING, docs/03 and docs/11 match derived unit (42) and conformance (19) counts; every `tests/test_*.nim` is registered in `test_all.nim` (import + called `run*Tests`) or in the explicit standalone allowlist; conformance `inc suiteCount` and `Suite()` call counts match `spec/conformance/*.json`; ADR files numbered contiguously with matching headings and README/AGENTS ranges (backtick-safe); AGENTS module counts for contracts/core/widgets/backends/extractor match actual; every committed file under `tests/fixtures/` + `ui/` matches `tests/fixtures/MANIFEST.txt` (FNV-1a) and `build/` live-extraction drift is checked; `shapeshifter.nimble` wasm_build exports match `{.exportc.}` procs (+ malloc/free), wasm_test coverage uses `-` hash pin, pins file has both hashes; template locale JSON parses with required fields/key parity and starter HTML matches `ui/main.html` + references existing i18n keys; `drift_abi.nim` guards `include/shapeshifter_abi.h` prototypes, constants, and enum ordinals against exported procs and wasm/host serialization. |

---

## 4. Coding Standards by Layer

### Pure Layers (`src/contracts/`, `src/core/`, `src/widgets/`, `tools/extractor/`, `tools/audit/`, `src/cli/`)
- **Zero** `{.push warning[...]: off.}` or `{.push hint[...]: off.}` pragmas.
- **Zero** `cast[...]` expressions outside the narrow FFI/ABI boundary (use explicit safe bit shifts `shl`/`shr`/`and`/`or` for WebSocket framing and SHA-1).
- Use `func` (pure, checked by `--experimental:strictFuncs`) for all geometry, anchor math, hit-testing, UTF-8 rune stepping, i18n lookup/formatting/overflow, `VirtualList` calculations, widget layout, and `DrawCmd` building.
- Construct every contract struct using **named fields** (`Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)`).
- Handle every variant of core enums explicitly; never use `else: discard`.

### C FFI Layer (`src/backends/` ONLY)
- Wrap only the C API surface needed for dynamically loaded OS/GPU/font/image/icon libraries (SDL2 fallback, OpenGL 3.3/EGL/GLX, Wayland/X11, Win32/Cocoa, Vulkan, FreeType/HarfBuzz, vendored `stb_*`).
- Place the exact upstream C function signature in a comment immediately above every `{.importc: "...".}` declaration.
- Expose Nim-style `camelCase` wrappers (`sdlInit`, `glScissor`, `stbttInitFont`) so `--styleCheck:error` stays enabled globally.
- If a C header triggers an unavoidable warning, isolate it to the smallest possible `{.push warning[SpecificName]: off.} ... {.pop.}` block with a 1-line `#` justification comment right above it.

---

## 5. Automated Quality Gate Commands

`nimble gate` is the single blocking local gate (toolchain-free; no wasm32 compiler, GPU, or Chrome needed). It runs:

```bash
nimble audit                              # 1. static architecture + anti-drift + template/fixture hash + C ABI header audit
nimble test                               # 2. 42 unit test suites under tests/test_all.nim
nimble conformance                        # 3. all 19 JSON conformance suites
nimble test_watchdog                      # 4. watchdog self-test (timeout/env exit 124; healthy/disabled exit 0)
nimble test_abi_stress                    # 5. C ABI v2 stress/boundary/UTF-8/determinism checks -> build/bin/abi_stress
nim c -r tests/test_wasm_api.nim          # 6. native WASM ABI logic test
nimble test_so                            # 7. native shared-library build + tools/so_smoke.nim via std/dynlib
nim check templates/contracts_reference.nim
nim check templates/cdp_extractor_skeleton.nim
nim check scripts/showcase.nim
nimble check_apps_compile                 # 8. nim check of 8 demo app mains against committed fixtures
nimble wasm_host_test                     # 9. Node mock-canvas Canvas2D host tests
nimble test_serve                         # 10. loopback static-server regression test
```

Separate (not part of `nimble gate`) verification commands:

```bash
nimble extract       # live Chrome extraction of 7 ui/*.html screens + validation
nimble test_live     # live headless Chrome CDP integration tests (needs Chrome)
nimble cross_check   # Windows/macOS compile-only checks of backend branches
nimble test_install  # clean-room isolated Nimble install + downstream consumer smoke
nimble test_vulkan   # live Vulkan smoke (display + Vulkan driver; CI live job under Xvfb)
nimble wasm_spike    # wasm32-wasi toolchain proof (needs clang/wasi-libc + Node)
nimble wasm_test     # wasm build + Node determinism harness against hash_pins.txt
nimble check_size    # tiny stripped build + 2.0 MB (2,000,000-byte decimal) budget assertion
nimble release       # gate + linker-stripped full release (~3.6 MiB all four Inter weights; 4 MiB guard)
nimble release_tiny  # gate + check_size tiny build (-d:shapeshifterTiny; <= 2.0 MB decimal)
```
