# 12 - Troubleshooting & FAQ (Plain English)

Direct answers to the most common build, compiler, extractor, rendering, and UTF-8 issues encountered by humans and AI agents.

---

## 1. Strict Compiler & Build Issues

### Q: Nim compilation fails with `Error: ... [UnusedImport]`, `[XDeclaredButNotUsed]`, `[ResultShadowed]`, or `[StdPrefix]`!
- **Why**: `nim.cfg` promotes every defect-class warning and hint to a hard compilation error so dead code, wrong imports, and subtle bugs cannot enter the codebase.
- **Fix**: Fix the exact line reported by Nim (remove unused import/variable, rename local variable shadowing `result`, prefix stdlib import with `std/`). **Never** disable rules in `nim.cfg` and **never** pass `--hints:off`.

### Q: Nim fails with `Error: ... sha1 is deprecated [Deprecated]`!
- **Why**: `std/sha1` is deprecated in Nim 2.x and `nim.cfg` enforces `--warningAsError:Deprecated:on`.
- **Fix**: Never import `std/sha1`. Use the pure-Nim FIPS 180-4 SHA-1 implementation in `tools/extractor/sha1_pure.nim` (reference implementation provided in `templates/cdp_extractor_skeleton.nim`).

### Q: Nim fails with `Error: 'foo_bar' should be: 'fooBar'`!
- **Why**: `nim.cfg` sets `--styleCheck:error` to enforce uniform NEP-1 `camelCase` across all LLM sessions.
- **Fix**: Rename Nim symbols to `camelCase`. For C library functions in `src/backends/`, keep Nim wrapper names `camelCase` and bind the C symbol explicitly via `{.importc: "SDL_Init".}`.

### Q: My native app needs `libSDL2-2.0.so.0` at runtime, or the linker cannot find SDL2.
- **Why**: Native apps (`platform_native`: Linux X11/GLX and Wayland/EGL) use zero SDL2. Only the legacy SDL2 demo paths (`src/app/main.nim`, `showcase_main.nim`, `pipeline_main.nim`, `platform_sdl.nim`) dynamically load `libSDL2-2.0.so.0` via `std/dynlib` at runtime; they do not link `-lSDL2`.
- **Fix**: Run a native app instead, or install the SDL2 runtime package (Debian/Ubuntu `libsdl2-2.0-0`, Fedora `SDL2`, Arch `sdl2`, macOS `brew install sdl2`, Windows `SDL2.dll` beside the exe). No C development headers are needed to compile the pure-Nim ABI wrappers.

### Q: My binary is larger than 2.0 MB!
- **Check**:
  1. Did you run `nimble release` / `nimble release_tiny` (not debug `nim c`)? Debug binaries include full debug symbols and stack traces (typically 4-10 MB) — that is expected for debug builds.
  2. Note `nim.cfg`'s `--define:strip` in the project config only defines a symbol and does not invoke linker stripping (Nim's toolchain config evaluates its `strip` hook before the project cfg is read); use `nimble release_tiny` or `shapeshifter build -nim --tiny` for explicit linker strip (`--passL:-s`). `nim.cfg` selects size flags per host OS: macOS uses Apple-clang-safe `-ffunction-sections -fdata-sections` + `-Wl,-dead_strip` (no `-flto=auto`), while Linux/BSD/MinGW GCC keeps `-flto=auto -ffunction-sections -fdata-sections` + `-Wl,--gc-sections`; the release/`check_size` tasks and `scripts/showcase.nim` also add per-OS section-GC/dead-strip flags, so no manual Linux/GCC assumption is needed. `-flto=auto` requires GCC 10+, so older MinGW-w64 GCC toolchains may reject it (upgrade the MinGW-w64 GCC toolchain). Run `nimble check_size` to build the tiny variant and assert the <= 2.0 MB (2,000,000-byte decimal) budget.
  3. Full `nimble release` intentionally embeds all four Inter weights (Regular/Medium/SemiBold/Bold, ~2.3 MB of fonts), producing a ~3.6 MiB binary guarded by the 4 MiB (4,194,304-byte) regression budget. Use `-d:shapeshifterMinimalFonts` / `-d:shapeshifterTiny` (embeds only `Inter-Regular.ttf`, ~411 KB), `nimble release_tiny` (~1.2 MB), or a subsetted Latin + Latin Extended face when shipping size matters.

---

## 2. Pure-Nim Chrome/Chromium CDP Extractor Issues

### Q: `shapeshifter extract` says `No Chrome, Chromium, Brave, or Edge binary found.`
- **Fix**: Install Google Chrome or Chromium, OR pass its path explicitly:
  ```bash
  build/bin/shapeshifter extract ui/main.html --browser="/path/to/chrome"
  # Or export once in your shell:
  export SHAPESHIFTER_BROWSER="/usr/bin/chromium"
  ```

### Q: Extraction times out waiting for `DevToolsActivePort` or `http://127.0.0.1:<port>/json/list`.
- **Common causes & fixes**:
  1. Running inside Docker / CI as `root` on Linux: Chromium requires `--no-sandbox`. Set `SHAPESHIFTER_CHROME_NO_SANDBOX=1`.
  2. Very old Chrome/Chromium binary that predates `--headless=new`: upgrade Chrome/Chromium (or test whether `--headless=new` works in terminal).
  3. Antivirus or firewall blocking local `127.0.0.1` loopback connections: allow loopback IPC for Chrome/shapeshifter.

### Q: My `:hover` or `:active` color looks identical to the normal color in the native app!
- **Common causes**:
  1. CSS `transition` delayed the style change during capture -> verify `cdp_session.nim` injects `* { transition: none !important; animation: none !important; }` before reading styles.
  2. You wrote `.btn:hover span { color: ... }` on an untagged child instead of directly on the tagged `[data-id="..."]` element. In MVP v1, attach `:hover`, `:active`, and `:focus` rules directly to the tagged element.

### Q: A container panel's text repeats all button labels inside it!
- **Why**: `el.textContent` includes descendant text.
- **Fix**: Per `docs/04_PURE_NIM_CDP_EXTRACTOR_SPEC.md` Section 4.2, container `data-panel` elements that contain tagged descendants MUST emit `text: ""`.

---

## 3. Runtime Visual, HiDPI & UTF-8 Text Issues

### Q: Accented letters (`ç`, `ã`, `é`, `ü`, `€`) show up as blank boxes or `?`.
- **Fix**:
  1. Verify `font_stb.nim` iterates `for r in runes(text):` (`std/unicode`), never raw ASCII bytes `for ch in text:`.
  2. Verify your embedded `.ttf` includes Latin-1 Supplement (`U+0080..U+00FF`) and currency glyphs (`Inter-Regular.ttf` covers all of these).

### Q: Clicking a button feels offset on a 4K / 150% / 200% monitor!
- **Fix**: HiDPI coordinate mismatch. Confirm:
  - Platform adapter mouse coordinates (`platform_sdl.nim` or `platform_native.nim`) stay in **logical CSS pixels**.
  - OpenGL orthographic projection uses `(logicalW, logicalH)`.
  - ONLY `glViewport`, `glScissor`, and glyph rasterization pixel height multiply by `dpiScale = float32(drawableW) / float32(logicalW)`.

### Q: Text or `VirtualList` rows spill outside their box!
- **Fix**: Check the Y-flip in `glScissor`! UI coordinates start top-left `(0, 0)`, while OpenGL's scissor origin is **bottom-left**:
  ```nim
  let sy = int32(floor((logicalH - (rect.y + rect.h)) * dpiScale))
  ```

---

## 4. Frequently Asked Questions

### Q: Do my end users need Chrome, Nim, Node.js, or Python installed?
- **No.** End users never need Chrome, Nim, Node.js, or Python. Native apps use `platform_native` (Linux X11/GLX or Wayland/EGL, plus Win32/Cocoa ABI adapters which remain hardware-unverified per ADR-007 D2) with zero SDL2 dependency. Only apps built on the legacy `platform_sdl.nim` reference path need `libSDL2-2.0.so.0`/`SDL2.dll` present at runtime.

### Q: Can I use Tailwind CSS or CSS Grid/Flexbox in `ui/main.html`?
- **Yes.** Chrome computes the final layout rectangles and styles at build time regardless of how you wrote the CSS, as long as your visual styling sticks to the allowlist in [spec/css_supported_subset.md](../spec/css_supported_subset.md) and scales linearly between `R1` (`1000x700`) and `R2` (`1200x800`).

### Q: Can I reuse `ui/main.html`, `build/main.ssir.json`, and `locales/*.json` with `-rust`, `-odin`, `-go`, `-zig`, or `-py` later?
- **No in-repo target exists.** shapeshifter is **Nim-only** per ADR-007 (`-rust`/`-py`/etc. exit 2). The IR files, locale catalogs, schemas, and conformance suites remain frozen and language-agnostic, so an external clean-room implementation could consume them (`docs/10` is retained as the frozen contract reference, not a roadmap).

### Q: How do Dark/Light themes and 2D/3D scenes stay in sync between HTML (Chrome CLI) and Flutter-style widgets?
- Define `:root { --bg-app: ... }` and `:root[data-theme="light"] { --bg-app: ... }` (both `--bg-*` and `--ss-bg-*` prefixes are supported); the Chrome CLI extracts both `themeTokens` and `lightThemeTokens` without overwriting omitted Light tokens with Dark fallbacks. `applyThemeToScreen` re-skins baked HTML panels, `BakedView` cards, borders/gradients, `<select>` popups, table colors, textarea gutters, scrollbars, checkbox/radio/select/slider/switch/progress accents, rich-text spans + code pills (`reskinSpans`), document styles/blocks (`reskinDocStyles`/`reskinDocBlocks`), and 3D viewport colors (WF-10 fixed).
- For 2D and 3D canvases, declare `data-scene2d` / `<ss-sprite>` or `data-scene3d` / `<ss-mesh>` (`box`, `sphere`, `plane`, `cylinder`, `cone`, `torus`, `icosphere`, `helix`, `customMesh`) in HTML or call `scene2dView` / `scene3dView` in widgets (`src/widgets/catalog.nim`) — both compile through the same `Scene2D` / `Scene3D` pipeline. See `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 10 for current format and backend limitations.
