# 10 - Multi-Language Target Architecture (`-nim`, `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`)

`shapeshifter` is designed from Day 1 as a **multi-language ecosystem** controlled by one unified CLI (`shapeshifter`), **without generating cross-language FFI or C-ABI bindings** (`adr/ADR-003`).

---

## 1. The Zero-Bindings Clean-Room Principle

Traditional multi-language GUI frameworks maintain a massive C/C++ library and generate brittle bindings for Rust, Go, Python, and Nim. That architecture introduces ownership bugs across FFI seams, fragile binding generators, and complex cross-language builds.

`shapeshifter` inverts the architecture:

### Shared Once Across Every Language (100% Universal)
1. **Build-Time Extractor & CLI**: `tools/extractor/` + `src/cli/shapeshifter_cli.nim` (one compiled pure-Nim binary `shapeshifter` that bakes any `ui/*.html` via local Chrome/Chromium CDP).
2. **Formal Schemas**: `spec/ir_schema_v1.json`, `spec/draw_cmd_schema_v1.json`, `spec/i18n_catalog_schema_v1.json`, `spec/css_supported_subset.md`.
3. **User UI & Localization Assets**: `ui/*.html`, `build/*.ssir.json`, `locales/*.json` — 100% reusable across languages with zero edits.
4. **Universal Conformance Suite**: All 5 golden suites in `spec/conformance/*_v1.json`.

### Native Clean-Room Implementation Per Target
Each language target implements the compact pure core (~1,500-2,500 LOC) + idiomatic backend natively under that language's strictest compiler/linter configuration, verified to **100% mathematical and behavioral parity** by running `spec/conformance/*_v1.json`.

---

## 2. Unified CLI Flag Specification

`src/cli/shapeshifter_cli.nim` parses an exhaustive `TargetLang` enum (`tlNim`, `tlRust`, `tlPy`, `tlGo`, `tlOdin`, `tlZig`, `tlC`) accepting either shorthand flags (`-nim`, `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) or explicit `--target=<lang>`:

```bash
# Universal (target-independent) commands
shapeshifter extract ui/main.html -o build/main.ssir.json
shapeshifter validate build/main.ssir.json

# Flagship Nim target (implemented in MVP)
shapeshifter build -nim --release
shapeshifter check -nim

# Future clean-room native targets (identical IR, identical UX)
shapeshifter init my_app -rust
shapeshifter build -rust --release
shapeshifter check -rust

shapeshifter init my_app -odin
shapeshifter build -odin --release
shapeshifter check -odin

shapeshifter init my_app -go
shapeshifter build -go --release
shapeshifter check -go

shapeshifter init my_app -zig
shapeshifter build -zig --release
shapeshifter check -zig

shapeshifter init my_app -py
shapeshifter check -py
```

In the MVP, passing `-nim` (or `--target=nim`, or omitting target on `build`/`check` with default `-nim`) executes the full Nim pipeline; passing any unimplemented future target prints a clear message referencing this document and `prompts/07_prompt_port_new_language_target.md`, and exits with status code `2`.

---

## 3. Multi-Target Repository Layout

```text
shapeshifter/
├── spec/                  # Universal Draft 2020-12 JSON Schemas + 5 golden conformance suites
├── tools/extractor/       # Universal 100% pure-Nim Chrome/Chromium CDP extractor
├── src/                   # Flagship Nim target (-nim, MVP)
└── targets/               # Future clean-room native ports (zero bindings to Nim)
    ├── rust/              # Cargo crate: pure Rust core + sdl2/winit + glow/wgpu + fontdue/ab_glyph
    ├── odin/              # Pure Odin core + vendor:sdl2 + vendor:OpenGL + vendor:stb/truetype
    ├── go/                # Pure Go core + Ebitengine / SDL2 + OpenGL
    ├── zig/               # Pure Zig core + SDL2/GLFW + OpenGL + stb_truetype
    ├── c/                 # Strict C11 core (-Wall -Wextra -Werror) + SDL2 + OpenGL + stb_truetype
    └── py/                # Pure Python 3.12+ core (mypy --strict + ruff) + PySDL2/ModernGL
```

---

## 4. Exact Cross-Language Type & Strictness Mapping Table

Because `src/contracts/` and `spec/*.json` mandate fixed-width value types, every target language maps 1-to-1 with zero ambiguity:

| Spec Type (`spec/*.json`) | Nim (`-nim`) | Rust (`-rust`) | Odin (`-odin`) | Go (`-go`) | Zig (`-zig`) | C (`-c`) | Python (`-py`) |
|---|---|---|---|---|---|---|---|
| `float32` | `float32` | `f32` | `f32` | `float32` | `f32` | `float` | `float` (float32-checked) |
| `int32` | `int32` | `i32` | `i32` | `int32` | `i32` | `int32_t` | `int` |
| `uint8` (`0..255`) | `uint8` | `u8` | `u8` | `uint8` | `u8` | `uint8_t` | `int` (`0..255`) |
| `string` (UTF-8 runes) | `string` + `std/unicode` | `String` + `.chars()` | `string` + `core:unicode/utf8` | `string` + `[]rune` | `[]const u8` + `std.unicode` | UTF-8 byte slice + rune decoder | `str` (native code points) |
| `DrawCmd` (tagged union) | `case kind` object variant | `enum DrawCmd` | `union` | tagged struct / interface | `union(enum)` | `struct` + `enum` tag | `@dataclass` union |
| Strict Compiler / Linter Gate | `nim.cfg` + `tools/audit` | `#![deny(warnings)]` + `clippy -D warnings` | `-vet -strict-style` | `go vet` + `staticcheck` | Zig compiler errors | `-std=c11 -Wall -Wextra -Werror -Wpedantic` | `mypy --strict` + `ruff check` |
| Recommended MVP Backend | SDL2 + GL 3.3 + `stb_truetype` | `winit`/`sdl2` + `glow` + `fontdue` | `vendor:sdl2` + `vendor:OpenGL` + `vendor:stb/truetype` | `go-sdl2` / Ebitengine | SDL2 + GL 3.3 + `stb_truetype` | SDL2 + GL 3.3 + `stb_truetype` | PySDL2 + ModernGL |

---

## 5. 3-Step Clean-Room Target Certification Protocol

To officially certify and register a new target `<lang>` in `src/cli/shapeshifter_cli.nim`, an AI agent or contributor executes `prompts/07_prompt_port_new_language_target.md` and satisfies all 3 gates:

1. **Pure Core Implementation**: Implement all 8 pure headless core modules (`ir_loader`, `anchor_solver`, `i18n`, `interaction`, `text_utf8`, `text_input`, `virtual_list`, `draw_builder`) natively inside `targets/<lang>/` with zero FFI bindings to Nim and strict 4-layer isolation.
2. **Conformance Runner Parity**: Implement the deterministic mock `TextMeasurer` (`runeLen(text) * (fontSize * 0.5)`) and in-memory `ClipboardOps`, plus a headless conformance runner executing **every vector in all 5 files** under `spec/conformance/*_v1.json` with float tolerance `<= 0.01`.
3. **Strict Compiler + CLI Registration**: Achieve **0 warnings / 0 linter errors** under that language's strict gate, wire `shapeshifter check -<lang>` and `shapeshifter build -<lang>` in `src/cli/shapeshifter_cli.nim`, and document build prerequisites in `targets/<lang>/README.md`.
