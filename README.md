# shapeshifter

**Build-time HTML/CSS to native desktop UI compiler and engine.**
Flagship target: **pure compiled Nim 2.x (`-nim`)** with zero runtime WebView, zero Python, and zero Node.js. Architected for clean-room multi-language targets (`-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) with zero cross-language bindings, evolving toward full WebView parity in pure native binaries.

---

## Core Architecture in One Sentence

At **build time**, a 100% pure-Nim Chrome DevTools Protocol (CDP) extractor opens your `ui/*.html` in headless Chrome/Chromium/Edge across two reference viewports (`1000x700` and `1200x800`), resolves CSS Grid/Flexbox geometry, forced pseudo-states (`:hover`, `:active`, `:focus`), and linear resize anchors, and writes a language-agnostic Intermediate Representation (`*.ssir.json`); at **runtime**, your compiled binary embeds the IR and renders directly via GPU SDF shaders with no browser engine attached.

---

## CLI Vision (Unified Multi-Target Interface)

```bash
# 1. Bake HTML/CSS layout + pseudo-states into universal IR using Chrome/Chromium CDP
shapeshifter extract ui/main.html -o build/main.ssir.json

# 2. Validate IR against spec/ir_schema_v1.json and semantic invariants
shapeshifter validate build/main.ssir.json

# 3. Run static architecture audit + unit tests + universal JSON conformance suite
shapeshifter check -nim

# 4. Build stripped single-binary native executable (MVP flagship target)
shapeshifter build -nim --release

# 5. Future clean-room native targets (zero bindings, 100% identical IR & conformance)
shapeshifter build -rust --release
shapeshifter build -odin --release
shapeshifter build -go --release
shapeshifter build -zig --release
shapeshifter build -py --bundle
```

---

## Footprint & Performance Budgets (MVP `-nim`)

| Metric | `shapeshifter -nim` Target | OS WebView2 / Electron Baseline |
|---|---|---|
| Release Executable Size (stripped, LTO) | **0.8 MB - 2.0 MB** | 1-3 MB (WebView2) / 100+ MB (Electron) |
| Idle RAM (typical desktop utility) | **10 MB - 20 MB** | 90 MB - 280 MB |
| Cold Startup Time | **< 40 ms** | 150 ms - 800 ms |
| Idle CPU Usage | **< 0.5%** (event-driven wait) | 1% - 5% background processes |
| Runtime Browser / Node.js / Python | **None (0%)** | Required |

---

## Quick Start (3 Steps)

1. Verify you have **Nim >= 2.0.0**, **Google Chrome / Chromium / Edge**, and **SDL2 dev headers** installed (see [docs/00_NON_CODER_GUIDE.md](docs/00_NON_CODER_GUIDE.md)).
2. Open your AI coding agent in this repository and follow [prompts/PROMPT_PLAYBOOK.md](prompts/PROMPT_PLAYBOOK.md), starting with [prompts/01_prompt_phase0_bootstrap.md](prompts/01_prompt_phase0_bootstrap.md).
3. Advance one phase at a time (`01` -> `05`), requiring `nimble check` to exit `0` with **0 warnings, 0 errors, and 100% passing conformance suites** before moving to the next phase.

---

## Complete Documentation & Specification Map

### For Non-Programmers & Operators (Start Here)
- [docs/00_NON_CODER_GUIDE.md](docs/00_NON_CODER_GUIDE.md) - Plain-English setup, 5 commands, 5 HTML tags, LLM workflow, and error rescue prompts.
- [docs/01_GLOSSARY.md](docs/01_GLOSSARY.md) - Every technical term in plain English paired with its exact engineering definition.
- [prompts/PROMPT_PLAYBOOK.md](prompts/PROMPT_PLAYBOOK.md) - Sequential copy-paste prompt plan to build the entire MVP from scratch.

### AI Agent Governance & Strict Build Configuration
- [AGENTS.md](AGENTS.md) - Mandatory constitution for every AI coding agent (12 invariants, dependency matrix, Nim 2.x rules).
- [CONTRIBUTING_LLM.md](CONTRIBUTING_LLM.md) - Long-term LLM maintenance protocol, 350-LOC file ceiling, hierarchy of truth, and 6-gate verification.
- [PROGRESS.md.template](PROGRESS.md.template) - Stateless session handoff template (< 80 lines).
- [nim.cfg](nim.cfg) - Verified strict Nim 2.x compiler configuration (explicit per-warning/hint promotion to hard errors, `--panics:on`, `--experimental:strictFuncs`, `--styleCheck:error`, ORC, LTO release stripping).
- [shapeshifter.nimble.template](shapeshifter.nimble.template) - Standardized tasks (`build_cli`, `extract`, `audit`, `test`, `conformance`, `check`, `dev`, `release`).

### Normative Technical Specifications
- [docs/02_ARCHITECTURE.md](docs/02_ARCHITECTURE.md) - Four-layer Ship-of-Theseus architecture, dependency enforcement matrix, event-driven frame lifecycle, and HiDPI coordinate spaces.
- [docs/03_STRICT_COMPILATION_AND_QUALITY.md](docs/03_STRICT_COMPILATION_AND_QUALITY.md) - Verified Nim 2.x strict flag matrix, `tools/audit/audit.nim` static gate, layer coding standards, and CI commands.
- [docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md](docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md) - 100% pure-Nim Chrome/Chromium CDP extractor, ephemeral port discovery (`DevToolsActivePort`), zero-dep RFC 6455 WebSocket + FIPS 180-4 SHA-1, pseudo-state baking, and 2-resolution anchor solver math.
- [docs/05_INTERACTION_AND_TEXT_ENGINE.md](docs/05_INTERACTION_AND_TEXT_ENGINE.md) - Reverse Z-order hit-testing, state machine, UTF-8 rune editing, selection, clipboard, IME, `VirtualList`, and `DrawCmd` layering.
- [docs/06_RENDERER_AND_PLATFORM_SPEC.md](docs/06_RENDERER_AND_PLATFORM_SPEC.md) - `DrawCmd` contract, OpenGL 3.3 SDF rounded-rect shaders, `stb_truetype` glyph atlas, SDL2 backend, and post-MVP swap paths.
- [docs/07_I18N_AND_L10N_SPEC.md](docs/07_I18N_AND_L10N_SPEC.md) - Runtime locale catalogs, 5-step fallback chain, interpolation, pluralization, overflow policies (`ellipsis`, `clip`, `shrinkToFit`), and Phase 9 RTL/BiDi/HarfBuzz roadmap.
- [docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md](docs/08_MVP_ROADMAP_ZERO_TO_SHIP.md) - Fastest path from zero to working MVP (Phases 0-6) with strict acceptance gates.
- [docs/09_WEBVIEW_PARITY_VISION.md](docs/09_WEBVIEW_PARITY_VISION.md) - Long-term roadmap (Phases 7-12) toward full WebView parity in pure compiled Nim.
- [docs/10_MULTI_LANGUAGE_TARGET_SPEC.md](docs/10_MULTI_LANGUAGE_TARGET_SPEC.md) - Zero-bindings clean-room target architecture (`-nim`, `-rust`, `-py`, `-go`, `-odin`, `-zig`, `-c`) and 3-step target certification.
- [docs/11_TESTING_AND_CONFORMANCE.md](docs/11_TESTING_AND_CONFORMANCE.md) - Four-layer test pyramid, deterministic mocks, and the 5 golden JSON conformance suites.
- [docs/12_TROUBLESHOOTING_AND_FAQ.md](docs/12_TROUBLESHOOTING_AND_FAQ.md) - Plain-English solutions for compiler, linker, Chrome CDP, UTF-8, HiDPI, and scissor issues.

### Machine-Verifiable Schemas, Conformance Suites, ADRs & Templates
- `spec/` - Formal Draft 2020-12 JSON Schemas ([ir_schema_v1.json](spec/ir_schema_v1.json), [draw_cmd_schema_v1.json](spec/draw_cmd_schema_v1.json), [i18n_catalog_schema_v1.json](spec/i18n_catalog_schema_v1.json)), [css_supported_subset.md](spec/css_supported_subset.md), and 5 golden conformance suites in `spec/conformance/`.
- `adr/` - Six settled Architecture Decision Records (`ADR-001` through `ADR-006`).
- `templates/` - Compiler-verified reference contracts ([contracts_reference.nim](templates/contracts_reference.nim)), pure-Nim CDP skeleton ([cdp_extractor_skeleton.nim](templates/cdp_extractor_skeleton.nim)), starter dark-mode screen ([ui_starter_main.html](templates/ui_starter_main.html)), and starter locale catalogs ([locales_en_US.json](templates/locales_en_US.json), [locales_pt_BR.json](templates/locales_pt_BR.json)).
