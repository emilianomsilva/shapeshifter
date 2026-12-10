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

### Q: Linker fails with `cannot find -lSDL2` or `SDL.h: No such file or directory`.
- **Fix**: Install the SDL2 development headers for your OS:
  - Ubuntu / Debian: `sudo apt install libsdl2-dev`
  - Fedora: `sudo dnf install SDL2-devel`
  - Arch: `sudo pacman -S sdl2`
  - macOS: `brew install sdl2`
  - Windows (MSYS2 MinGW64): `pacman -S mingw-w64-x86_64-SDL2`

### Q: My binary is larger than 2.0 MB!
- **Check**:
  1. Did you run `nimble release` (not debug `nim c`)? Debug binaries include full debug symbols and stack traces (typically 4-10 MB) — that is expected for debug builds.
  2. Did you embed multiple full multi-megabyte font files via `staticRead`? Embed a single compact Latin + Latin Extended TTF (`~100-420 KB`, e.g., `Inter-Regular.ttf`).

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
  - SDL2 mouse coordinates stay in **logical CSS pixels**.
  - OpenGL orthographic projection uses `(logicalW, logicalH)`.
  - ONLY `glViewport`, `glScissor`, and `stb_truetype` rasterization pixel height multiply by `dpiScale = float32(drawableW) / float32(logicalW)`.

### Q: Text or `VirtualList` rows spill outside their box!
- **Fix**: Check the Y-flip in `glScissor`! UI coordinates start top-left `(0, 0)`, while OpenGL's scissor origin is **bottom-left**:
  ```nim
  let sy = int32(floor((logicalH - (rect.y + rect.h)) * dpiScale))
  ```

---

## 4. Frequently Asked Questions

### Q: Do my end users need Chrome, Nim, Node.js, or Python installed?
- **No.** End users never need Chrome, Nim, Node.js, or Python. In the MVP, Windows builds ship your ~1-2 MB `.exe` alongside `SDL2.dll` (or statically linked); Linux/macOS use system SDL2. In Phase 11 (native Win32/Wayland/Cocoa backends), even SDL2 disappears completely.

### Q: Can I use Tailwind CSS or CSS Grid/Flexbox in `ui/main.html`?
- **Yes.** Chrome computes the final layout rectangles and styles at build time regardless of how you wrote the CSS, as long as your visual styling sticks to the allowlist in [spec/css_supported_subset.md](../spec/css_supported_subset.md) and scales linearly between `R1` (`1000x700`) and `R2` (`1200x800`).

### Q: Can I reuse `ui/main.html`, `build/main.ssir.json`, and `locales/*.json` with `-rust`, `-odin`, `-go`, `-zig`, or `-py` later?
- **100% unchanged.** Every IR file, locale catalog, and conformance suite is completely language-agnostic.

### Q: How do Dark/Light themes and 2D/3D scenes stay in sync between HTML (Chrome CLI) and Flutter-style widgets?
- Define `:root { --bg-app: ... }` and `:root[data-theme="light"] { --bg-app: ... }` (both `--bg-*` and `--ss-bg-*` prefixes are supported); the Chrome CLI extracts both `themeTokens` and `lightThemeTokens` without overwriting omitted Light tokens with Dark fallbacks, and `applyThemeToScreen` re-skins baked HTML panels, `BakedView` cards, `<select>` popups, scrollbars, gutters, and 3D viewports together.
- For 2D and 3D canvases, declare `data-scene2d` / `<ss-sprite>` or `data-scene3d` / `<ss-mesh>` (`box`, `sphere`, `plane`, `cylinder`, `cone`, `torus`, `icosphere`, `helix`, `customMesh`) in HTML or call `scene2dView` / `scene3dView` in widgets (`src/widgets/catalog.nim`) — both compile through the same `Scene2D` / `Scene3D` pipeline. See `docs/13_FLUTTER_STYLE_WIDGET_SPEC.md` Section 10 for current format and backend limitations.
