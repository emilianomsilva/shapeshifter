# 08 - Ultra-Fast MVP Roadmap: Zero to Working Single Binary (Phases 0-6)

This roadmap takes `shapeshifter` from an empty repository to a **working, interactive, localized, ~1-2 MB pure compiled Nim desktop application** as fast as possible while locking in 100% strict compilation from Day 1. Every build phase maps 1-to-1 to a ready-to-paste prompt in `prompts/`. (Historical MVP roadmap: the current tree has grown to 15 contract modules, 18 conformance suites, a widget layer, and Nim-only targeting per ADR-007; see `AUDIT.md` and `docs/13`.)

---

## 1. Execution Timeline Overview (LLM-Assisted)

| Phase | Deliverable | Estimated Effort | Mandatory Gate / Proof of Completion | Prompt |
|---|---|---|---|---|
| **Phase 0** | Repo folders, `nim.cfg`, `shapeshifter.nimble`, `tools/audit/audit.nim`, pure `src/contracts/` | Day 1 (2-4 hrs) | `nimble audit` + `tests/test_contracts.nim` exit `0` (0 warnings, 0 errors) | `prompts/01_prompt_phase0_bootstrap.md` |
| **Phase 1** | 100% Pure-Nim Chrome/Chromium CDP Extractor (`tools/extractor/`) + IR Validator | Days 2-4 | `shapeshifter extract ui/main.html` produces schema-valid `build/main.ssir.json` with exact anchors & `:hover`/`:active`/`:focus` | `prompts/02_prompt_phase1_pure_nim_cdp_extractor.md` |
| **Phase 2** | Pure Headless Core Engine (`src/core/`) + Mocks + Foundation Conformance Suites | Days 5-8 | `nimble gate` passes 100% headlessly (audit + unit tests + all conformance suites; 18 currently) | `prompts/03_prompt_phase2_core_engine_and_i18n.md` |
| **Phase 3** | Swappable Backends (`platform_sdl.nim`, `render_gl.nim` SDF, `font_stb.nim`) | Days 9-12 | Live GPU window renders `ui/main.html` with crisp SDF borders, nested scissor clipping, UTF-8 accents (`ação`) at 60+ FPS | `prompts/04_prompt_phase3_renderer_and_sdl2.md` |
| **Phase 4** | Unified `shapeshifter` CLI (`extract`, `validate`, `build -nim`, `check`, `widgets`) + MVP Demo App | Days 13-15 | `nimble dev` runs end-to-end: sidebar tabs, live UTF-8 search filtering 10,000-row `VirtualList`, live EN/PT-BR switch | `prompts/05_prompt_phase4_cli_and_mvp_app.md` |
| **Phase 5** | Footprint, HiDPI, IME, Clipboard, UTF-8 & Idle-CPU Hardening | Days 16-18 | tiny `nimble release_tiny` / `nimble check_size` binary **<= 2,000,000 B (2.0 MB decimal)**; full four-weight `nimble release` guarded at **4 MiB**, idle RAM **< 20 MB**, idle CPU **< 0.5%**, 0 leaks | `prompts/05_prompt_phase4_cli_and_mvp_app.md` |
| **Phase 6** | Clean-Checkout Non-Coder Walkthrough & Tag `v0.1.0` | Day 19 | Fresh checkout succeeds following only `docs/00_NON_CODER_GUIDE.md`; `PROGRESS.md` finalized; tag `v0.1.0` | Manual / Operator Sign-Off |

---

## 2. Detailed Phase Acceptance Criteria

### Phase 0 - Strict Foundation, Static Audit & Pure Contracts
- Initialize directories per `AGENTS.md` Section 3 (`src/{contracts,core,widgets,backends,cli,app}`, `tools/{audit,extractor}`, `tests/mocks`, `ui`, `locales`, `src/vendor/fonts`, `build/bin`).
- Copy `templates/ui_starter_main.html` -> `ui/main.html`, `templates/locales_en_US.json` -> `locales/en-US.json`, `templates/locales_pt_BR.json` -> `locales/pt-BR.json`; the current repo also has `locales/ar-SA.json` (RTL) and starter `shapeshifter.nimble`/`PROGRESS.md` files in-tree.
- Split `templates/contracts_reference.nim` (v1 reference) into the pure contract modules in `src/contracts/` (now 15 modules; see docs/10).
- Implement `tools/audit/audit.nim` enforcing the static architecture rules in `docs/03_STRICT_COMPILATION_AND_QUALITY.md` Section 3.
- Implement `tests/test_contracts.nim` covering constructors, exhaustive enum coverage, and zero OS/C FFI imports.
- **Gate**: `nimble audit` and `nim c -r tests/test_contracts.nim` exit `0` with 0 warnings, 0 errors.

### Phase 1 - 100% Pure-Nim Chrome/Chromium CDP Extractor (`tools/extractor/`)
- `browser_detect.nim`: Linux/Windows/macOS Chrome/Chromium/Brave/Edge detection honoring `--browser=<path>` and `SHAPESHIFTER_BROWSER`.
- `sha1_pure.nim`: Pure-Nim FIPS 180-4 SHA-1 + `computeWebSocketAccept` verified against RFC 6455 vector (`dGhlIHNhbXBsZSBub25jZQ==` -> `s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`). Zero `std/sha1` import!
- `ws_client.nim`: Zero-dep RFC 6455 client over `std/net` handling masking, 7-bit/16-bit/64-bit lengths, fragmented server frames (`FIN=0`), Ping->Pong, and Close frames + headless unit tests in `tests/test_ws_client.nim` (0B, 125B, 126B, 1KB, 70KB payloads).
- `anchor_infer.nim`: 2-resolution linear anchor solver + `0.002` tolerance snapping.
- `cdp_session.nim` & `extractor_main.nim`: `--headless=new --remote-debugging-port=0` + `DevToolsActivePort` discovery, guaranteed `defer:` cleanup, freeze transitions `<style>`, R1 (`1000x700`) normal + `:hover` + `["hover","active"]` + `:focus` extraction, R2 (`1200x800`) geometry sampling, `--ss-*` custom property resolution, `parentClipId` derivation.
- `ir_validator.nim`: Validates all 13 rules in `docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md` Section 6.
- **Gate**: `tests/test_ws_client.nim` and `tests/test_extractor_cdp.nim` (extracting `ui/main.html` -> `build/main.ssir.json` and validating it) pass with 0 warnings; `nimble audit` passes.

### Phase 2 - Pure Headless Core Engine & Universal Conformance (`src/core/`)
- Implement the pure core modules (`ir_loader.nim`, `anchor_solver.nim`, `i18n.nim`, `interaction.nim`, `text_utf8.nim`, `text_input.nim`, `virtual_list.nim`, `draw_builder.nim`, now 55 modules in total; see docs/10 and AGENTS.md).
- Implement `tests/mocks/mock_backends.nim`: deterministic `TextMeasurer` (`float32(text.runeLen) * (fontSize * 0.5'f32)`, ignoring the optional `mono` flag) and in-memory `ClipboardOps`.
- Implement `tests/test_conformance.nim` executing the frozen golden JSON suites in `spec/conformance/` (started with the 5 v1 suites below; currently all 18 suites in `spec/conformance/`):
  1. `test_anchor_solver_v1.json`
  2. `test_interaction_v1.json`
  3. `test_utf8_text_editing_v1.json`
  4. `test_i18n_v1.json`
  5. `test_virtual_list_and_draw_v1.json`
- Implement `tests/test_all.nim` aggregating all unit tests (currently 42 suites).
- **Gate**: `nimble gate` passes 100% headlessly (0 warnings, 0 errors, all 18 conformance suites passing, audit 100% clean).

### Phase 3 - GPU SDF Renderer, `stb_truetype` Atlas & SDL2 Backend (`src/backends/`)
- Pin `src/vendor/stb_truetype.h` (v1.28 + LICENSE) and open-source fonts in `src/vendor/fonts/` (Inter-Regular.ttf plus Medium/SemiBold/Bold OTF; see `src/vendor/fonts/Inter-OFL.txt`).
- `font_stb.nim`: `2048x2048` `GL_R8` lazy shelf-packed banded atlas keyed by `(codepoint, round(fontSize * dpiScale), isBold, isMono)` + `makeTextMeasurer()`; FreeType/HarfBuzz shaping is wired through `font_metrics.nim` / `font_shape_cache.nim`.
- `render_gl.nim`: OpenGL 3.3 Core batched SDF rounded-rect + border shader, R8 glyph quad shader, nested Y-flipped HiDPI `glScissor` clip stack (plus multi-shadow/outline, gradients, images, paths, layers per ADR-015).
- `platform_sdl.nim`: Resizable HiDPI GL 3.3 window, `SDL_WaitEventTimeout` idle sleep, IME lifecycle (`SDL_StartTextInput`/`SDL_StopTextInput`/`SDL_SetTextInputRect`), cached system cursors, `ClipboardOps` freeing `SDL_GetClipboardText()` buffers. (Later phases added the zero-SDL2 `platform_native.nim` X11/Wayland backends, which new apps use by default.)
- **Gate**: All backend modules compile cleanly under `nim.cfg` (0 warnings), `nimble gate` stays 100% green, and a live smoke window renders `ui/main.html` matching Chrome preview.

### Phase 4 - Unified `shapeshifter` CLI & Flagship MVP Demo App
- `src/cli/shapeshifter_cli.nim`: `extract`, `validate`, `build -nim [--release] [--tiny]` (non-Nim targets `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c` exit `2` citing ADR-007 Nim-only), `check -nim`, `widgets [--json]`, and clean `--help`.
- `src/app/main.nim`: Embeds `build/main.ssir.json`, `locales/en-US.json`, `locales/pt-BR.json`, and embedded TTF via `staticRead`. Populates `itemList` (`data-viewport`) with 10,000 UTF-8 rows filtered live by `searchBox` (`data-input`), wires `btnTabAll`/`btnTabFavorites`/`btnTabSettings`/`btnClearSearch`/`btnExport`, live `btnLangEn`/`btnLangPt` switching, and pluralized `files.selected` status bar updates.
- **Gate**: `nimble dev` extracts, audits, tests, conforms, and launches the interactive desktop app cleanly.

### Phase 5 - Footprint, UTF-8 & Reliability Hardening
- Verify `nimble release_tiny` (and `nimble check_size`) produces a stripped single binary **<= 2,000,000 bytes (2.0 MB decimal)**, and full `nimble release` stays within its **4 MiB (4,194,304-byte)** four-weight regression budget (report exact byte size).
- Verify stress scenarios:
  - Rapid resize from `720x480` to `2560x1440` with zero visual glitches or panics.
  - Typing, mouse drag-selecting, copying, cutting, and pasting `"ação coração über €100"` (plus CRLF multi-line paste sanitization).
  - Scrolling 10,000+ rows via wheel with crisp clipping and proportional scrollbar.
  - Idle CPU `< 0.5%` and idle RAM `< 20 MB` measured over 30 seconds untouched.
  - Live `EN` <-> `PT-BR` switching with zero layout overflow or clipped text.

### Phase 6 - MVP Sign-Off & Tag `v0.1.0`
- Perform a clean-directory checkout walkthrough following **only** `docs/00_NON_CODER_GUIDE.md`.
- Finalize `PROGRESS.md`, verify `nimble release` + `nimble gate`, and tag `v0.1.0`.
