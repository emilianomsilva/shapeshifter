# 06 - Renderer & Platform Backend Specification (`src/backends/`)

Under the Ship-of-Theseus architecture (`adr/ADR-006`), `src/backends/` is the **only** layer permitted to invoke OS, windowing, font-rasterization, or GPU C APIs. It imports `src/contracts/*` exclusively, consumes pure `openArray[DrawCmd]`, and supplies `UiInputState`, `TextInputEvent`, `TextMeasurer`, and `ClipboardOps`.

---

## 1. Abstract `DrawCmd` Contract (`src/contracts/draw_cmd.nim`)

Every rendered frame reduces to a flat painter's-order sequence of command kinds (v1 baseline in [spec/draw_cmd_schema_v1.json](../spec/draw_cmd_schema_v1.json); v2 + ADR-015 fields in [spec/draw_cmd_schema_v2.json](../spec/draw_cmd_schema_v2.json)):

| `DrawCmdKind` | Fields | Exact Rendering Semantics |
|---|---|---|
| `cmdRect` | `rect`, `fillColor`, `borderColor`, `borderWidth`, `radius`, `radii`, `hasRadii`, `edgeWidths`, `edgeColors`, `hasEdgeBorders` | Anti-aliased SDF rounded rectangle with uniform or per-corner radii and uniform or per-edge borders. |
| `cmdText` | `x`, `y`, `lineHeight`, `text`, `fontSize`, `fontWeight`, `color`, `italic`, `monospace`, `letterSpacing`, `fontRole` | Single-line UTF-8 text vertically centered within `[y, y + lineHeight]`; optionally italic/monospace/letter-spaced and selecting the icon-font face (`fontRole = 1`). |
| `cmdClipPush` | `clipRect`, `clipRadii`, `hasClipRadii` | Intersect `clipRect` with current clip stack top, push, and update scissor; optional rounded clip mask. |
| `cmdClipPop` | *(none)* | Pop clip stack top; disable scissoring when stack empties, else restore new top. |
| `cmdShadow` | `shadowRect`, `shadowRadii`, `offsetX`, `offsetY`, `blurRadius`, `spreadRadius`, `shadowColor`, `inset` | Analytical Gaussian SDF drop/inset shadow (multiple shadows emitted per style). |
| `cmdGradient` | `gradRect`, `gradRadii`, `gradient`, `gradEdgeWidths`, `gradEdgeColors` | Linear/radial gradient fill with corner radii and per-edge borders. |
| `cmdImage` | `imageRect`, `imageRadii`, `imageId`, `tint`, `srcRect`, `hasSrcRect` | Baked image blit with optional UV-normalized source crop (`srcRect` negative width mirrors in RTL). |
| `cmdPath` | `points`, `closed`, `pathFillColor`, `strokeColor`, `strokeWidth`, `strokeCap`, `strokeJoin`, `dashArray`, `fillRule` | Flattened polyline/polygon path (Bezier/arc flattened in core) with caps, joins, dashes, and fill rule; `blend` carries optional blend mode. |
| `cmdLayerPush` | `layerRect`, `layerRadii`, `hasLayerRadii`, `layerOpacity`, `backdropBlurRadius` | Starts an offscreen group for true group opacity/frosted backdrop; paired with `cmdLayerPop`. |
| `cmdLayerPop` | *(none)* | Ends the matching `cmdLayerPush`. |

ADR-015 fields keep the schema version at `2.0.0` (zero defaults preserve legacy behavior). Headless producers for `cmdLayerPush/Pop`, `backdropBlurRadius`, `dashArray`, and `fillRule` remain intentionally contract-only (no core/widget source fields yet; AUDIT WF-20 documented in `docs/13` §10).

---

## 2. OpenGL 3.3 Core SDF Renderer (`src/backends/render_gl.nim`)

### 2.1 Why Signed Distance Field (SDF) Rounded Rectangles
Rather than tessellating corner arcs into dozens of CPU triangles per widget, each `cmdRect` draws a single quad (2 triangles) evaluated by a compact GLSL 330 fragment shader (`sdRoundedBox`). This produces sub-pixel anti-aliased borders and corners at any HiDPI scale (`1x`, `1.25x`, `1.5x`, `2x`, `4K`) with minimal geometry upload.

### 2.2 Reference GLSL 330 Rounded-Rect Fragment Shader
```glsl
#version 330 core
in vec2 vLocalPos;        // Center-relative logical pixel coord in [-vHalfSize, +vHalfSize]
flat in vec2 vHalfSize;
flat in float vRadius;
flat in float vBorderWidth;
flat in vec4 vFillColor;
flat in vec4 vBorderColor;

out vec4 FragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  float r = min(vRadius, min(vHalfSize.x, vHalfSize.y));
  float d = sdRoundedBox(vLocalPos, vHalfSize, r);
  float aa = max(fwidth(d), 0.5);

  // Outer shape anti-aliased edge
  float outerAlpha = 1.0 - smoothstep(-aa, aa, d);
  if (outerAlpha <= 0.001) discard;

  // Inward border blend
  vec4 color = vFillColor;
  if (vBorderWidth > 0.0) {
    float innerMask = 1.0 - smoothstep(-aa, aa, d + vBorderWidth);
    color = mix(vBorderColor, vFillColor, innerMask);
  }
  FragColor = vec4(color.rgb, color.a * outerAlpha);
}
```

### 2.3 Reference GLSL 330 Glyph Quad Fragment Shader
```glsl
#version 330 core
in vec2 vUv;
in vec4 vColor;
uniform sampler2D uAtlas;
out vec4 FragColor;

void main() {
  float coverage = texture(uAtlas, vUv).r;
  if (coverage <= 0.001) discard;
  FragColor = vec4(vColor.rgb, vColor.a * coverage);
}
```

### 2.4 Batching, Blending & Coordinate Projection
- **Projection**: 2D orthographic matrix mapping logical `[0 .. logicalW]` horizontally and `[0 .. logicalH]` top-to-bottom (`top = 0`, `bottom = logicalH`).
- **Viewport**: `glViewport(0, 0, GLsizei(drawableW), GLsizei(drawableH))`.
- **Alpha Blending**: Enable non-premultiplied alpha once per frame:
  ```nim
  glEnable(glBlend)
  glBlendFunc(glSrcAlpha, glOneMinusSrcAlpha)
  ```
- **Draw Batching**: Batch consecutive `cmdRect` calls into a single dynamic VBO flush, and consecutive `cmdText` glyph quads into a single textured VBO flush; flush active batch before any `cmdClipPush`, `cmdClipPop`, or shader switch to preserve exact painter's order.

### 2.5 Nested Scissor Stack (`cmdClipPush` / `cmdClipPop`)
Maintain `clipStack: seq[Rect]` in logical CSS pixels:
- On `cmdClipPush(r)`:
  - Compute `effective = if clipStack.len == 0: r else: intersectRect(clipStack[^1], r)` (nested clips MUST NEVER expand outside an enclosing clip).
  - Push `effective` onto `clipStack`.
  - Flip Y to OpenGL bottom-left physical framebuffer pixels:
    ```nim
    let sx = int32(floor(effective.x * dpiScale))
    let sy = int32(floor((logicalH - (effective.y + effective.h)) * dpiScale))
    let sw = int32(max(0.0'f32, ceil(effective.w * dpiScale)))
    let sh = int32(max(0.0'f32, ceil(effective.h * dpiScale)))
    glEnable(glScissorTest)
    glScissor(sx, sy, sw, sh)
    ```
- On `cmdClipPop`:
  - Pop `clipStack` (assert non-empty in debug).
  - If `clipStack.len == 0`: `glDisable(glScissorTest)`.
  - Else: re-apply `glScissor` for `clipStack[^1]`.

---

## 3. UTF-8 Font Engine & Dynamic Glyph Atlas (`src/backends/font_stb.nim`)

### 3.1 Vendored Dependencies (Zero External Font DLLs)
- Pin single-header `src/vendor/stb_truetype.h` (v1.28, Public Domain / MIT, commit `9f755b604db3492df2cbeb39bf84b81e3e3932e3` from `nothings/stb`) + `src/vendor/stb_truetype.LICENSE` (and `src/vendor/stb_image.h` + `stb_image.LICENSE` for images; `src/vendor/MANIFEST` pins hashes). Compile directly into the Nim binary (`{.emit.}`/includes inside `src/backends/font_stb.nim`, `image_stb.nim`).
- Embed open-source fonts in `src/vendor/fonts/` via `staticRead` (Inter Regular TTF + Medium/SemiBold/Bold OTF + `Inter-OFL.txt`; `-d:shapeshifterMinimalFonts`/`-d:shapeshifterTiny` embeds only Regular). System UI/script/icon faces are registered at runtime via `font_system.nim`; deterministic tests/goldens stay pinned to embedded Inter.
- FreeType hinter (`font_ft_hinter.nim`) + HarfBuzz shaping (`font_harfbuzz.nim`) are wired through `font_metrics.nim` / `font_shape_cache.nim` (loaded via `font_stb.nim`) and `app/bootstrap.nim` (enabled by default unless `SHAPESHIFTER_HARFBUZZ=0`). ADR-016 uses unified EM scaling, light hinting, color emoji (`FT_LOAD_COLOR`), variable-font axes, and true italic face selection; `font_stb.nim` provides the no-FreeType fallback.

### 3.2 Lazy Shelf-Packed `GL_R8` Banded Atlas
- Texture size: `2048 x 2048` single-channel `GL_R8` (`GL_UNPACK_ALIGNMENT = 1`, `GL_LINEAR` filtering, `GL_CLAMP_TO_EDGE`) with banded shelf rows.
- Cache key: `(codepoint: int32, pixelHeightRounded: int32, isBold: bool, isMono: bool)` (plus shaped/color glyph keys where applicable) where `pixelHeightRounded = int32(round(fontSize * dpiScale))`.
- On cache miss:
  1. Rasterize with `stbtt_GetCodepointBitmapBox` + `stbtt_MakeCodepointBitmap` using EM scaling (`stbtt_ScaleForMappingEmToPixels`) or FreeType/HarfBuzz for registered faces.
  2. Pack into the next shelf slot with `1 px` padding on right/bottom to prevent bilinear bleed.
  3. When shelves fill up, recycle the oldest shelf rows (shelf-LRU: evict glyph entries and re-pack lazily) and only clear/zero the whole atlas when every row is consumed (ADR-016; zero unbounded VRAM growth).
  4. Upload sub-rect via `glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, w, h, GL_RED, GL_UNSIGNED_BYTE, buf)` (RGBA for LCD/color emoji paths).
  5. Store UVs, physical bitmap `(w, h)`, bearing `(xoff, yoff)`, and logical `advanceWidth`.
- **Vertical Baseline Placement**: Given `cmdText(x, y, lineHeight, fontSize, ...)`, read font metrics `ascent`, `descent` scaled to logical `fontSize`, and place baseline at:
  `baselineY = y + (lineHeight - (ascent - descent)) * 0.5'f32 + ascent`. ADR-016 adds `TextMetricsMeasurer` (ascent/descent/capHeight/xHeight/lineGap/underline metrics) threaded through `layoutWidgetTree(metrics=...)`, `reconcileAndLayout(metrics=...)`, and `mountWidgetsInViewport(metrics=...)` for widget baseline alignment (EM-proportion fallback when omitted).

### 3.3 `TextMeasurer` Implementation
`font_stb.nim`/FontEngine exports `makeTextMeasurer(): TextMeasurer` implementing the exact Layer 1 contract (`mono: bool = false` selects the monospace face when available):
- Select the requested weight/family face (embedded Inter Regular/Medium/SemiBold/Bold, system faces, or mono face) with FreeType/HarfBuzz when available, falling back to `stb_truetype`.
- Iterate UTF-8 runes via `for r in runes(text):` (NEVER raw bytes!) for fallback advances.
- Sum logical advance widths (plus GPOS/HarfBuzz adjustments when shaped) and return logical pixels.

---

## 4. Legacy SDL2 Adapter (`src/backends/platform_sdl.nim`)

**Status**: retained legacy reference path; still imported by `src/app/main.nim`, `showcase_main.nim`, and `pipeline_main.nim` (loads `libSDL2-2.0.so.0` dynamically at runtime). New desktop apps and the native showcase/demos use `platform_native.nim` (§6), and `src/core/` remains completely free of SDL2.

Encapsulates SDL2 behind a clean pure-contract facade:

1. **Window & GL Context**:
   - Flags: `SDL_WINDOW_OPENGL or SDL_WINDOW_RESIZABLE or SDL_WINDOW_ALLOW_HIGHDPI`.
   - Attributes: `SDL_GL_CONTEXT_MAJOR_VERSION = 3`, `MINOR = 3`, `SDL_GL_CONTEXT_PROFILE_MASK = SDL_GL_CONTEXT_PROFILE_CORE`, `SDL_GL_DOUBLEBUFFER = 1`, plus `SDL_GL_CONTEXT_FORWARD_COMPATIBLE_FLAG` on macOS.
   - Query logical size via `SDL_GetWindowSize` and physical size via `SDL_GL_GetDrawableSize` to compute `dpiScale`.
   - Enforce `SDL_SetWindowMinimumSize(win, cint(screen.minWindowW), cint(screen.minWindowH))`.
2. **Event-Driven Sleep**:
   - `waitEventTimeout(timeoutMs: int32)` calls `SDL_WaitEventTimeout` for the first event, then drains all remaining pending events with `SDL_PollEvent` before returning.
   - Resets per-frame edge flags (`mouseJustPressed`, `mouseJustReleased`, `wheelDeltaY`, `textInput`, `keyAction`) at the start of every poll cycle.
3. **Keyboard & Shortcut Normalization**:
   - Map `SDL_TEXTINPUT` UTF-8 bytes directly into `keyEv.textInput`.
   - Map `SDL_KEYDOWN` control keys (`Backspace`, `Delete`, `Left`, `Right`, `Home`, `End`, `Return`, `Tab`) and modifier chords (`Ctrl` on Linux/Windows, `Cmd`/`GUI` on macOS + `C`/`X`/`V`/`A`) into `KeyAction`.
4. **OS IME & Accented Dead-Keys**:
   - Track `imeActive: bool`. When `focusedId` enters an `nkTextInput`, call `SDL_StartTextInput()` and `SDL_SetTextInputRect(addr sdlRect)` so dead-keys (`~ + a -> ã`) and CJK/OS IME popups position cleanly under the input box.
   - Update `SDL_SetTextInputRect` on resize while focused.
   - When `focusedId` leaves `nkTextInput`, call `SDL_StopTextInput()`.
5. **Clipboard (`ClipboardOps`)**:
   - `getText`: call `SDL_GetClipboardText()`; if non-nil, copy to Nim `string` and **immediately call `SDL_free(raw)`**.
   - `setText`: call `discard SDL_SetClipboardText(text.cstring)`.
6. **Cached System Cursors**:
   - Pre-create `SDL_SYSTEM_CURSOR_ARROW` (`ckDefault`), `SDL_SYSTEM_CURSOR_HAND` (`ckPointer`), and `SDL_SYSTEM_CURSOR_IBEAM` (`ckText`) once at startup.
   - Call `SDL_SetCursor` only when the active `CursorKind` changes. Destroy all three cursors on shutdown.

---

## 5. Swappable Backend Modules (Current Status)

Because `src/core/` and `src/widgets/` have zero references to SDL2, OpenGL, or `stb_truetype`, backends remain replaceable behind `DrawCmd`:

| Backend Module(s) | Current Status | Core Changes Required |
|---|---|---|
| `render_software.nim`, `render_software_layer.nim` | CPU RGBA framebuffer renderer for headless golden-pixel tests and VMs without GL 3.3 | **0 lines** |
| `font_harfbuzz.nim`, `font_ft_hinter.nim`, `font_ft_color.nim`, `font_config.nim` | FreeType/HarfBuzz shaping wired via `font_metrics.nim` / `font_shape_cache.nim` + `bootstrap.nim` (kill-switch `SHAPESHIFTER_HARFBUZZ=0`); LCD subpixel, emoji, variable axes, true italic; config/OS overrides | **0 lines** (`TextMeasurer` contract unchanged) |
| `platform_native.nim` + `platform_{wayland,x11,win32,cocoa}.nim` + `wayland_*`/`x11_*`/`*_popup` | Linux Wayland/EGL + X11/GLX live-tested; Win32/Cocoa ABI-checked on Linux only and unverified on physical hardware (ADR-007 D2); native popups implemented; Wayland text-input-v3 (`set_surrounding_text`/change-cause/content-type/delete) + key-repeat + async clipboard implemented; X11 reports `canImeSync=false` (XIM preedit/spot unsupported); `a11y_linux.nim` is a D-Bus announcement bridge and `a11y_atspi*.nim` is a partial AT-SPI2 accessible-object exporter (no UIA/NSAccessibility provider) | **0 lines** |
| `render_vulkan.nim` + `vulkan_*.nim` | Optional partial **Vulkan 1.x** subset (not feature parity; see §7); no D3D11/Metal backends exist | **0 lines** |

---

## 6. Native OS Backends, Wayland Protocols & Native Popups

Beyond the legacy SDL2 adapter, `src/backends/platform_native.nim` provides zero-SDL2 native backends on Linux (Wayland/EGL and X11/GLX), Windows (Win32/WGL), and macOS (Cocoa/NSOpenGL):

1. **Wayland Frame Pacing (`wl_surface.frame`)**:
   - `platform_wayland_win.nim` registers a `wl_surface.frame` callback (`requestWlFrame`) before `eglSwapBuffers` with `eglSwapInterval(0)` when `wl_callback_interface` is present, preventing swap stalls on occluded/minimized surfaces while pacing frames to the compositor.
2. **Wayland Drag-and-Drop Receive & Clipboard (`wl_data_device`)**:
   - `wayland_clipboard.nim` and `wayland_descriptors.nim` handle `data_offer`, `enter`, `motion`, `leave`, and `drop`, reading `text/uri-list` over a pipe and decoding UTF-8 percent-escaped `file://` URIs (`parseUriList`) into `popDroppedFiles()`. Clipboard offer reads and source sends are asynchronous non-blocking queues drained from `pollEvents`; external inter-client clipboard and cursor-hover checks remain open per `docs/HARDWARE_VERIFICATION.md`.
3. **Wayland IME (`zwp_text_input_manager_v3` / `zwp_text_input_v3`)**:
   - `wayland_text_input.nim` manages `enable`/`disable`, `set_surrounding_text` (UTF-8 cursor/anchor byte offsets, 4000-byte cap on rune boundaries), `set_text_change_cause`, `set_content_type` (content hint/purpose derived from node kind/a11y role), `set_cursor_rectangle`, `preedit_string` (UTF-8 byte→rune via `byteOffsetToRune`), `commit_string`, and applies `delete_surrounding_text` as ordered core Backspace/Delete events at `done`. `canImeSync` is reported dynamically when the compositor advertises `zwp_text_input_manager_v3`.
   - X11 reports `canImeSync=false`: XIM preedit/spot synchronization is not implemented (physical keys still work).
4. **Cross-Platform Native OS Popups (`NativePopupSpec`)**:
   - `native_popup.nim` + `platform_native.nim` (`openPopup`, `getPopupSizes`, `makeCurrentPopup`, `makeCurrentParent`, `swapPopupBuffers`, `isPopupDismissed`, `closePopup`) open OS-managed popup surfaces sharing the parent OpenGL context:
     - **Wayland**: `xdg_popup` + `xdg_positioner` (`wayland_popup.nim`), with optional `grab`.
     - **X11**: `override_redirect` window (`platform_x11_popup.nim`).
     - **Windows**: `WS_POPUP` + registered class/WndProc (`platform_win32_popup.nim`; cross-checked, runtime unverified on physical Windows hardware).
     - **macOS**: `NSPanel` (`platform_cocoa_popup.nim`; cross-checked, runtime unverified on physical macOS hardware).
5. **Showcase Launcher**:
   - `./scripts/showcase.nim` (`--rebuild`, `--build-only`, `--tiny`) builds and launches `src/app/audit_showcase_main.nim` with `-d:release -d:shapeshifterGui`; the script is compiled/audited via `nimble gate` and rebuilds on source/dependency changes.

---

## 7. OpenGL 3.3 Core Default & Optional Vulkan 1.x Backend (Partial Subset)

`src/backends/render_backend.nim` selects **OpenGL 3.3 Core** (`gbAuto` / `gbOpenGl`) by default: hardware SDF rounded rects, multi-shadow/outline, gradients, images, paths, layers, 3D shadow maps/PBR/MSAA. `SHAPESHIFTER_BACKEND=vulkan` opts into the pure-Nim **Vulkan 1.x** backend with transparent fallback to OpenGL 3.3 Core.

Vulkan modules implemented (stages 1–5):

1. **Dynamic ABI & Device (`vulkan_abi.nim`, `vulkan_abi_wsi.nim`, `vulkan_device.nim`)**: loads `libvulkan.so.1` / `vulkan-1.dll` / `libvulkan.1.dylib` via `std/dynlib`, selects a GPU (`discrete -> integrated -> virtual -> CPU`), and manages `VkDevice`, `VkQueue`, `VkCommandPool`, and host-visible `VkBuffer` allocations.
2. **WSI Surface & Swapchain (`vulkan_swapchain.nim`)**: creates `VkSurfaceKHR` (Wayland/X11/Win32), `VkSwapchainKHR` (`VK_FORMAT_B8G8R8A8_SRGB` when supported, with IEC 61966-2-1 sRGB-to-linear conversion), `VkRenderPass`, `VkFramebuffer`s, double-buffered semaphores/fences, and swapchain recreation on resize/out-of-date.
3. **Pure-Nim SPIR-V & 2D Pipelines (`vulkan_spirv.nim`, `vulkan_abi_pipe.nim`, `vulkan_pipeline.nim`, `vulkan_renderer.nim`, `vulkan_shapes.nim`, `vulkan_draw2d.nim`)**: assembles SPIR-V 1.0 vertex/fragment modules in pure Nim (zero `glslangValidator`/`glslc`), builds solid/textured × normal/additive/multiply pipelines, supports per-corner `CornerRadii` rounded rects/images with 1px geometric AA, per-edge borders, CPU-grid analytical blurred/spread/inset shadows, multi-stop (≤8) linear/radial gradients with edge borders, `srcRect` image crops/mirroring, convex rounded clip polygons, and stroke caps/joins/dashes. Explicit subset: `frEvenOdd` path fills fall back to nonzero like the GL GPU path; `cmdLayerPush` opacity scales per-vertex alpha (no offscreen group isolation/backdrop blur); rounded clips are hard-edged polygon clips; no MSAA/LCD dual-source subpixel path.
4. **3D Scene Renderer (`vulkan_3d.nim`)**: transforms normals to world space (inverse-transpose), shades per vertex with GL-matched ambient/hemisphere, diffuse, PBR metallic/roughness specular, and rim terms, linearizes sRGB materials, and renders wireframe/clip-scissored triangles. 3D batches use depth test/write (`LESS_OR_EQUAL`) against a D32 depth attachment recreated with the swapchain while 2D batches keep depth disabled. Explicit subset: no directional shadow map, no MSAA, no backface culling; per-vertex rather than per-fragment shading.
5. **Unified Backend Selector (`render_backend.nim`)**: `SHAPESHIFTER_BACKEND=gl|auto` (default) uses OpenGL 3.3 Core; `SHAPESHIFTER_BACKEND=vulkan` activates Vulkan 1.x with transparent GL fallback on any driver/WSI failure. Currently wired for `audit_showcase_main` (via `scripts/showcase.nim`), `vault_main`, and other `render_backend` callers; `desk_main`/`hybrid_main`/`studio_main` and SDL2 apps `main`/`showcase_main`/`pipeline_main` remain OpenGL-only. Live verification: `tests/test_vulkan_smoke.nim` (`nimble test_vulkan`, CI live job).
