# 00 - Non-Coder Operator Guide (Start Here)

Welcome to **shapeshifter**. You do **not** need a computer science degree or deep programming experience to build, customize, and ship fast native desktop apps with this repository.

Think of `shapeshifter` as a **factory assembly line** powered by your AI coding agent:
1. You design (or ask your AI to design) your app window as a normal webpage (`ui/main.html`), so you can preview it right inside Google Chrome.
2. When you run one command (`nimble extract`), `shapeshifter` opens Chrome invisibly in the background, measures every box, color, button hover state, and resize rule, and saves a small blueprint (`build/main.ssir.json`).
3. When you run `nimble release`, `shapeshifter` compiles that blueprint into a standalone desktop program (full-font `nimble release` is ~3.6 MiB with all four Inter weights; `nimble release_tiny` is ~1.2 MB) that opens in under 40 milliseconds and **does not include Chrome or any browser at runtime**.

---

## 1. One-Time Computer Setup

You only need **three free tools** installed on your build computer (your end users need none of these!):

1. **Nim 2.x** (the compiler that creates the tiny native app):
   - Linux/macOS: `curl https://nim-lang.org/choosenim/init.sh -sSf | sh`
   - Windows: download installer from `https://nim-lang.org/install_windows.html`
   - Verify by running: `nim --version` (must show `2.4.2` or newer; verified on `2.4.2`).
2. **Google Chrome, Chromium, Brave, or Microsoft Edge** (used only during `nimble extract` to measure your HTML layout — zero Python, zero Node.js required).
3. **Graphics runtime for running desktop apps** (not needed to build or test):
   - Native Linux apps use the distribution's X11/GLX or Wayland/EGL libraries (loaded at runtime) and need **no SDL2**.
   - The legacy SDL2 demo apps (`main`, `showcase_main`, `pipeline_main`) dynamically load `libSDL2-2.0.so.0` at runtime; install your distro's SDL2 package (e.g. `libsdl2-2.0-0` on Debian/Ubuntu, `sdl2` on Arch, `brew install sdl2` on macOS, MSYS2 `SDL2` on Windows) only if you run those.

---

## 2. The Only 5 Commands You Ever Need

Every command runs from inside the `shapeshifter/` project folder:

| Command | Plain-English Meaning | When to Run It |
|---|---|---|
| `nimble extract` | Reads `ui/main.html` in invisible Chrome and generates `build/main.ssir.json`. | Whenever you edit `ui/main.html`. |
| `nimble gate` | Runs the static audit, all 42 unit test suites, all 19 conformance suites, suite watchdog self-test, C ABI v2 stress checks, native WASM ABI + host tests, native shared-library build/smoke, template/showcase checks, 8 demo app type-checks, and the static-server test. | After every change (your AI agent runs this automatically). |
| `nimble dev` | Extracts the UI, runs all tests, and opens your live native app window. | Day-to-day testing while building features. |
| `nimble release` / `nimble release_tiny` | Builds your executable at `build/bin/shapeshifter_app`: full-font `release` is ~3.6 MiB (all four Inter weights); `release_tiny` is ~1.2 MB (explicit linker stripping and size flags). `nimble check_size` builds the tiny variant and asserts the 2.0 MB (2,000,000-byte) budget. | When you are ready to share or ship your app. |
| `git status` | Shows which files changed so you can save a clean snapshot (`git commit`). | After each finished phase or feature. |

---

## 3. The 5 HTML Tags That Control Everything

You (or your AI agent) can use normal HTML5 and CSS Grid/Flexbox inside `ui/main.html`. Only elements with one of these five `data-*` tags appear in the compiled native app:

| HTML Tag | What It Creates in the Native App | Example |
|---|---|---|
| `data-panel="name"` | A static box, bar, background panel, or static text label. | `<header data-panel="topBar">...</header>` |
| `data-id="name"` | A clickable button or tab (supports `:hover` and `:active` colors). | `<button data-id="btnExport">Export</button>` |
| `data-input="name"` | A typing box (supports accents like `ação`, mouse drag-select, `Ctrl+C`/`V`/`A`, `:focus` border). | `<input data-input="searchBox" placeholder="Search..." />` |
| `data-viewport="name"` | A dynamic box where Nim draws 10,000+ scrollable list rows or a custom canvas. | `<div data-viewport="itemList"></div>` |
| `data-i18n="key"` | Connects the text to `locales/en-US.json` and `locales/pt-BR.json` for instant language switching. | `<button data-id="btnSave" data-i18n="nav.save">Save</button>` |

*(For input placeholders, use `data-i18n-placeholder="search.placeholder"`.)*

---

## 4. How to Work With Your AI Coding Agent

1. **Building the MVP from scratch**: Open [prompts/PROMPT_PLAYBOOK.md](../prompts/PROMPT_PLAYBOOK.md) and paste Prompts `01` through `05` one by one into your AI coding agent.
2. **Wait for the green light after every prompt**: Do not move to the next prompt until the agent reports:
   - `"0 warnings, 0 errors"`
   - `"nimble gate passed 100%"`
   - `PROGRESS.md` updated.
3. **Save a Git checkpoint after every green phase**:
   ```bash
   git add -A && git commit -m "Complete Phase X"
   ```
4. **Adding new screens or buttons later**: Copy-paste [prompts/06_prompt_design_new_screen.md](../prompts/06_prompt_design_new_screen.md) and describe what you want in plain English.

---

## 5. Emergency Rescue Prompts (Copy-Paste If Anything Breaks)

### If a command fails with a compiler or test error:
> Read `AGENTS.md`, `docs/03_STRICT_COMPILATION_AND_QUALITY.md`, and `docs/12_TROUBLESHOOTING_AND_FAQ.md`. I ran `<COMMAND>` and got this error:
> `<PASTE ERROR HERE>`
> Fix the root cause cleanly WITHOUT disabling any rule in `nim.cfg` or `tools/audit/audit.nim`, then re-run `nimble gate` until there are 0 warnings, 0 errors, and 100% passing tests. Explain what you fixed in 2 plain-English sentences.

### If you start a fresh AI chat session:
> Read `AGENTS.md` and `PROGRESS.md` first. Summarize where we stopped in 2 sentences, confirm `nimble gate` is green, and proceed with the single next task listed in `PROGRESS.md`.
