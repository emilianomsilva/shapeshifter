# Prompt 04 - Phase 3: OpenGL 3.3 SDF Renderer, stb_truetype Atlas & SDL2 Backend

Copy and paste everything inside the block below into your AI coding agent:

```text
Read AGENTS.md, PROGRESS.md, docs/06_RENDERER_AND_PLATFORM_SPEC.md, and docs/03_STRICT_COMPILATION_AND_QUALITY.md completely before writing any code.

Task (Phase 3 - Swappable Platform & GPU Renderer Backends):
Implement the isolated C FFI backend layer inside `src/backends/` (communicating ONLY via `src/contracts/*`; zero imports of `src/core/*`; each `.nim` file <= 350 LOC):

1. Vendor required static assets:
   - `src/vendor/stb_truetype.h` (pinned upstream v1.28 from nothings/stb) + `src/vendor/stb_truetype.LICENSE`.
   - Open-source fonts in `src/vendor/fonts/`: `Inter-Regular.ttf` plus Medium/SemiBold/Bold OTF weights and `Inter-OFL.txt` (full release embeds all four weights under the 4 MiB budget; `-d:shapeshifterTiny`/`-d:shapeshifterMinimalFonts` embeds only Regular so tiny builds stay <= 2.0 MB).
2. `src/backends/font_stb.nim`:
   - Compile `src/vendor/stb_truetype.h` directly into the binary with zero external font DLLs.
   - Maintain a lazy shelf-packed `2048x2048` `GL_R8` banded dynamic glyph atlas keyed by `(codepoint: int32, pixelHeightRounded: int32, isBold: bool, isMono: bool)` where `pixelHeightRounded = int32(round(fontSize * dpiScale))`.
   - Handle atlas-full eviction cleanly by recycling oldest shelf rows (shelf-LRU; clear only when whole atlas consumed).
   - Export `makeTextMeasurer(): TextMeasurer` iterating UTF-8 runes via `std/unicode.runes` and summing scaled advance + kerning widths (the current tree wires FreeType/HarfBuzz via `font_metrics.nim` / `font_shape_cache.nim` by default).
3. `src/backends/render_gl.nim`:
   - OpenGL 3.3 Core Profile batched renderer consuming `openArray[DrawCmd]`.
   - GLSL 330 SDF rounded-rectangle + inward anti-aliased border shader (`sdRoundedBox`).
   - GLSL 330 textured `GL_R8` glyph quad shader with alpha blending (`GL_SRC_ALPHA`, `GL_ONE_MINUS_SRC_ALPHA`).
   - Nested `cmdClipPush` / `cmdClipPop` scissor stack intersecting rects and flipping Y to OpenGL bottom-left physical framebuffer pixels (`floor((logicalH - (r.y + r.h)) * dpiScale)`).
   - Flush batches cleanly on shader or scissor state transitions to guarantee exact painter's order.
4. `src/backends/platform_sdl.nim`:
   - Thin SDL2 C FFI wrapper using NEP-1 camelCase Nim proc names (`{.importc: "SDL_...".}`) with exact C prototypes in comments.
   - Resizable HiDPI OpenGL 3.3 Core window enforcing `screen.minWindowW` / `screen.minWindowH`.
   - Event-driven `SDL_WaitEventTimeout` loop draining remaining events via `SDL_PollEvent` (< 0.5% idle CPU).
   - Normalize mouse coordinates (logical px), wheel, buttons, `SDL_TEXTINPUT` UTF-8 text, and `SDL_KEYDOWN` shortcuts (`Ctrl` on Linux/Windows, `Cmd`/`GUI` on macOS for `C`/`X`/`V`/`A`, plus navigation keys).
   - Manage OS IME lifecycle (`SDL_StartTextInput`, `SDL_StopTextInput`, `SDL_SetTextInputRect`) and cached system cursors (`ckDefault`, `ckPointer`, `ckText`), destroying cursors on shutdown.
   - Provide `ClipboardOps` ensuring `SDL_free(raw)` is ALWAYS called after `SDL_GetClipboardText()`.
   - Any unavoidable C FFI warning MUST be isolated in a minimal `{.push warning[SpecificName]: off.} ... {.pop.}` block with a 1-line `#` justification comment directly above it; NEVER weaken `nim.cfg`.

Verification Gate:
- Compile all backend modules cleanly under `nim.cfg` (NEVER pass `--hints:off`) -> 0 warnings, 0 errors.
- Run `nimble gate` (`audit` + `test` + `conformance` + WASM ABI/template/app checks) -> 100% green.
- Verify a minimal smoke entry opens a window, renders `ui/main.html` cleanly with UTF-8 accents (`ação`) and crisp rounded rects, and exits cleanly.
- Update `PROGRESS.md` (< 80 lines) and report results in plain English.
```
