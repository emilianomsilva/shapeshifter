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
| Release: `--opt:size --checks:off --assertions:off --define:strip -flto=auto -ffunction-sections -fdata-sections -Wl,--gc-sections` (macOS: `-Wl,-dead_strip`) | Whole-program dead-code elimination & symbol stripping | Keeps single binary inside the **0.8-2.0 MB** MVP budget |

---

## 3. Static Architecture Audit Gate (`tools/audit/audit.nim`)

Two rules cannot be enforced reliably by the Nim compiler alone (verified empirically on Nim 2.4.2): rejecting bare `except:` blocks and rejecting `else:` catch-all branches on core enums. In addition, layer boundaries, file length ceilings, and zero-Node/Python rules are repository-level invariants.

Phase 0 MUST implement `tools/audit/audit.nim` (pure Nim stdlib, <= 250 LOC), invoked automatically by `nimble audit` and `nimble check`. It scans the repository and exits `1` with file + line number on ANY violation:

| Audit Check | Scope | Hard Failure Condition |
|---|---|---|
| **1. Layer Isolation** | `src/contracts/`, `src/core/` | Any import or token matching `sdl`, `opengl`, `gl`, `stb`, `backends`, `app`, `cli`, `osproc`, `httpclient`, `net`, `times`, `importc`, `passL`, `passC`, `emit`, `compile` (in `src/contracts/` also forbid `os`, `json`, `unicode`, `strutils`, `math`, `algorithm` — allow only `std/tables` and `std/options`). |
| **2. Backend Boundary** | `src/backends/` | Any import of `core/`, `app/`, `cli/`, `tools/`. |
| **3. Zero Node / Zero Python** | Entire repo (excluding `.git/`, `build/`) | Any `package.json`, `package-lock.json`, `pnpm-lock.yaml`, `requirements.txt`, `pyproject.toml`, `*.mjs`, `*.cjs`, `*.py`. |
| **4. Warning Suppression Containment** | All `*.nim` files | Any `warning[` or `hint[` pragma with `: off` outside `src/backends/`. Inside `src/backends/`, allowed ONLY if the immediately preceding line is a `#` justification comment explaining the C FFI reason. |
| **5. No Bare `except:`** | `src/`, `tools/`, `tests/` | Any line whose stripped code is `except:` (bare untyped catch). Must specify `except CatchableError` or concrete exception type. |
| **6. Exhaustive Core Enum `case`** | `src/`, `tools/` | Any `case` block switching on a core enum expression (`kind`, `keyAction`, `overflowPolicy`, `textAlign`, `textVAlign`, `cursor`, `direction`, `targetLang`) that contains an `else:` branch. |
| **7. File Size Ceiling** | All `*.nim` files in `src/`, `tools/` | **Error (exit 1)** if file > **450 lines**. **Advisory note** printed if file > **350 lines** (split before adding features). |
| **8. No `--hints:off` Bypass** | `nim.cfg`, `shapeshifter.nimble`, scripts | Any occurrence of `--hints:off` outside documentation comments. |

---

## 4. Coding Standards by Layer

### Pure Layers (`src/contracts/`, `src/core/`, `tools/extractor/`, `tools/audit/`, `src/cli/`)
- **Zero** `{.push warning[...]: off.}` or `{.push hint[...]: off.}` pragmas.
- **Zero** `cast[...]` expressions (use explicit safe bit shifts `shl`/`shr`/`and`/`or` for WebSocket framing and SHA-1).
- Use `func` (pure, checked by `--experimental:strictFuncs`) for all geometry, anchor math, hit-testing, UTF-8 rune stepping, i18n lookup/formatting/overflow, `VirtualList` calculations, and `DrawCmd` building.
- Construct every contract struct using **named fields** (`Color(r: 255'u8, g: 255'u8, b: 255'u8, a: 255'u8)`).
- Handle every variant of core enums explicitly; never use `else: discard`.

### C FFI Layer (`src/backends/` ONLY)
- Wrap only the minimal C API surface needed (~15-35 symbols across SDL2, OpenGL 3.3, and `stb_truetype`).
- Place the exact upstream C function signature in a comment immediately above every `{.importc: "...".}` declaration.
- Expose Nim-style `camelCase` wrappers (`sdlInit`, `glScissor`, `stbttInitFont`) so `--styleCheck:error` stays enabled globally.
- If a C header triggers an unavoidable warning, isolate it to the smallest possible `{.push warning[SpecificName]: off.} ... {.pop.}` block with a 1-line `#` justification comment right above it.

---

## 5. Automated CI Quality Gate Commands

Before any milestone or task is marked complete, ALL commands below must exit `0`:

```bash
# 1. Static architecture, boundary, line-count, bare-except, and enum audit
nimble audit

# 2. Strict headless unit tests (no GPU / display required)
nimble test

# 3. Universal language-agnostic JSON conformance suite (all 5 suites)
nimble conformance

# 4. Unified CLI build & live HTML -> IR extraction + schema validation
nimble extract

# 5. Release binary build + footprint verification (< 2.0 MB stripped)
nimble release
ls -lh build/bin/shapeshifter_app
```
