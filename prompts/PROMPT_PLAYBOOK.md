# LLM Execution Prompt Playbook

This playbook lets a human operator (even with little or no programming experience) drive any advanced AI coding agent from an empty repository to a complete, verified, stripped ~1-2 MB native `shapeshifter` desktop application — and later evolve it or port it to additional languages.

---

## Golden Operator Rules

1. **Run one prompt at a time in order (`01` -> `05`)**: never combine two phases in a single session.
2. **Enforce the green gate before advancing**: every phase MUST finish with:
   - `0 warnings, 0 errors` under `nim.cfg`
   - `nimble check` passing 100% (`audit` + `test` + `conformance`)
   - `PROGRESS.md` updated (< 80 lines)
3. **Commit a clean Git snapshot after every green phase**:
   ```bash
   git add -A && git commit -m "Phase X complete"
   ```
4. **Never permit shortcuts**: reject any agent proposal to relax `nim.cfg`, pass `--hints:off`, skip conformance vectors, or add Python/Node.js scripts.

---

## Prompt Sequence

| Step | Prompt File | Goal | Proof of Completion |
|---|---|---|---|
| **1** | [01_prompt_phase0_bootstrap.md](01_prompt_phase0_bootstrap.md) | Initialize folders, copy templates, implement `src/contracts/` + `tools/audit/audit.nim` | `nimble audit` + `tests/test_contracts.nim` exit `0` |
| **2** | [02_prompt_phase1_pure_nim_cdp_extractor.md](02_prompt_phase1_pure_nim_cdp_extractor.md) | Build 100% pure-Nim Chrome/Chromium CDP extractor (`tools/extractor/`) | `tests/test_ws_client.nim` + `tests/test_extractor_cdp.nim` exit `0`; `build/main.ssir.json` valid |
| **3** | [03_prompt_phase2_core_engine_and_i18n.md](03_prompt_phase2_core_engine_and_i18n.md) | Build pure headless core (`src/core/`) + mocks + 5-suite conformance runner | `nimble check` passes 100% headlessly (5/5 suites green) |
| **4** | [04_prompt_phase3_renderer_and_sdl2.md](04_prompt_phase3_renderer_and_sdl2.md) | Build `font_stb.nim`, `render_gl.nim` SDF shaders, and `platform_sdl.nim` | All backends compile with 0 warnings; `nimble check` green; live smoke window renders |
| **5** | [05_prompt_phase4_cli_and_mvp_app.md](05_prompt_phase4_cli_and_mvp_app.md) | Build unified `shapeshifter` CLI (`-nim`), MVP demo app, and release hardening | `nimble dev` works interactively; `nimble release` binary < 2.0 MB |
| **Ongoing** | [06_prompt_design_new_screen.md](06_prompt_design_new_screen.md) | Describe a new screen or button in plain English and wire it end-to-end | `nimble extract` + `nimble check` green; visible in `nimble dev` |
| **Future** | [07_prompt_port_new_language_target.md](07_prompt_port_new_language_target.md) | Build a zero-bindings clean-room target (`-rust`, `-odin`, `-go`, `-zig`, `-c`, `-py`) | 5/5 conformance suites green + 0 warnings + CLI flag registered |

---

## Starting a Fresh Session Mid-Project

Whenever you open a new chat window with your AI agent, paste this 3-line preamble before your next prompt:

```text
Read AGENTS.md and PROGRESS.md completely before doing anything.
Run `nimble check` first to confirm the current repository state is green.
Then proceed with the exact next task below.
```
