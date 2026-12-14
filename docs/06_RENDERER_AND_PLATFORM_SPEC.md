# 06 - Renderer & Platform Backend Specification (`src/backends/`)

Under the Ship-of-Theseus architecture (`adr/ADR-006`), `src/backends/` is the **only** layer permitted to invoke OS, windowing, font-rasterization, or GPU C APIs. It imports `src/contracts/*` exclusively, consumes pure `openArray[DrawCmd]`, and supplies `UiInputState`, `TextInputEvent`, `TextMeasurer`, and `ClipboardOps`.

---

## 1. Abstract `DrawCmd` Contract (`src/contracts/draw_cmd.nim`)

Every rendered frame reduces to a flat painter's-order sequence of four MVP v1 command kinds (defined formally in [spec/draw_cmd_schema_v1.json](../spec/draw_cmd_schema_v1.json)):

| `DrawCmdKind` | Fields | Exact Rendering Semantics |
|---|---|---|
| `cmdRect` | `rect`, `fillColor`, `borderColor`, `borderWidth`, `radius` | Anti-aliased SDF rounded rectangle with optional inward border. |
| `cmdText` | `x`, `y`, `lineHeight`, `text`, `fontSize`, `fontWeight`, `color` | Single-line UTF-8 text vertically centered within `[y, y + lineHeight]` and rendered from the R8 glyph atlas. |
| `cmdClipPush` | `clipRect` | Intersect `clipRect` with current clip stack top (if non-empty), push, and update `glScissor`. |
| `cmdClipPop` | *(none)* | Pop clip stack top; disable `GL_SCISSOR_TEST` when stack empties, else restore new top. |

*(Post-MVP Phase 7 introduces `cmdImage`, `cmdShadow`, `cmdGradient`, and `cmdPath` under `draw_cmd_schema_v2.json`.)*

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
- Pin single-header `src/src/vendor/stb_truetype.h` (v1.28, Public Domain / MIT, commit `9f755b604db3492df2cbeb39bf84b81e3e3932e3` from `nothings/stb`) + `src/src/vendor/stb_truetype.LICENSE`. Compile directly into the Nim binary via `{.emit.}` inside `src/backends/font_stb.nim`.
- Embed open-source Latin + Latin Extended TTF faces in `assets/fonts/` via `staticRead`:
  - `Inter-Regular.ttf` (used for `fontWeight < 600`)
  - `Inter-Bold.ttf` (optional; used for `fontWeight >= 600`, falling back to Regular if omitted to stay under the 2.0 MB binary budget — note: full Inter v4.1 Regular is ~411 KB, or subsetted Latin + Latin Extended + symbols is ~90-140 KB).

### 3.2 Lazy Shelf-Packed `GL_R8` Atlas
- Texture size: `1024 x 1024` single-channel `GL_R8` (`GL_UNPACK_ALIGNMENT = 1`, `GL_LINEAR` filtering, `GL_CLAMP_TO_EDGE`).
- Cache key: `(codepoint: int32, pixelHeightRounded: int32, isBold: bool)` where `pixelHeightRounded = int32(round(fontSize * dpiScale))`.
- On cache miss:
  1. Rasterize with `stbtt_GetCodepointBitmapBox` + `stbtt_MakeCodepointBitmap` using `scale = stbtt_ScaleForPixelHeight(info, float32(pixelHeightRounded))`.
  2. Pack into the next shelf slot with `1 px` padding on right/bottom to prevent bilinear bleed.
  3. If the 1024x1024 atlas fills up (e.g., after repeated DPI changes), clear the cache, reset shelf cursors to `(1, 1)`, zero the texture, and re-pack lazily on demand (zero unbounded VRAM growth).
  4. Upload sub-rect via `glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, w, h, GL_RED, GL_UNSIGNED_BYTE, buf)`.
  5. Store UVs, physical bitmap `(w, h)`, bearing `(xoff, yoff)`, and logical `advanceWidth = float32(adv) * scale / dpiScale`.
- **Vertical Baseline Placement**: Given `cmdText(x, y, lineHeight, fontSize, ...)`, read font metrics `ascent`, `descent` scaled to logical `fontSize`, and place baseline at:
  `baselineY = y + (lineHeight - (ascent - descent)) * 0.5'f32 + ascent`.

### 3.3 `TextMeasurer` Implementation
`font_stb.nim` exports `makeTextMeasurer(): TextMeasurer` implementing the exact Layer 1 contract:
- Select Regular (`fontWeight < 600`) or Bold (`fontWeight >= 600`) face.
- Iterate UTF-8 runes via `for r in runes(text):` (NEVER raw bytes!).
- Sum `advanceWidth * scale` + `stbtt_GetCodepointKernAdvance(prevRune, r) * scale` in logical pixels.

---

## 4. Platform Adapter (`src/backends/platform_sdl.nim`)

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

## 5. Ship-of-Theseus Backend Swap Roadmap (Post-MVP)

Because `src/core/` has zero references to SDL2, OpenGL, or `stb_truetype`:

| Post-MVP Phase | New Backend Module | Replaces / Augments | Core Changes Required |
|---|---|---|---|
| Phase 7 / 10 | `src/backends/render_software.nim` | CPU RGBA framebuffer renderer for headless golden pixel regression tests & VMs without GL 3.3 | **0 lines** |
| Phase 9 | `src/backends/font_harfbuzz.nim` | HarfBuzz + FreeType shaping, Arabic/Hebrew BiDi, emoji & CJK fallback | **0 lines** (`TextMeasurer` unchanged) |
| Phase 11 | `src/backends/platform_win32.nim`, `platform_wayland.nim`, `platform_cocoa.nim` | Zero-DLL native OS windowing, dialogs, tray, drag-and-drop, Accessibility | **0 lines** |
| Phase 11 | `src/backends/render_vulkan.nim` / `render_d3d11.nim` / `render_metal.nim` | Modern GPU backends behind `DrawCmd` | **0 lines** |

---

## 6. Native OS Backends, Wayland Protocols & Native Popups

Beyond the legacy SDL2 adapter, `src/backends/platform_native.nim` provides zero-SDL2 native backends on Linux (Wayland/EGL and X11/GLX), Windows (Win32/WGL), and macOS (Cocoa/NSOpenGL):

1. **Wayland Frame Pacing (`wl_surface.frame`)**:
   - `platform_wayland_win.nim` registers a `wl_surface.frame` callback (`requestWlFrame`) before `eglSwapBuffers` with `eglSwapInterval(0)` when `wl_callback_interface` is present, preventing swap stalls on occluded/minimized surfaces while pacing frames to the compositor.
2. **Wayland Drag-and-Drop Receive (`wl_data_device`)**:
   - `wayland_clipboard.nim` and `wayland_descriptors.nim` handle `data_offer`, `enter`, `motion`, `leave`, and `drop`, reading `text/uri-list` over a pipe and decoding UTF-8 percent-escaped `file://` URIs (`parseUriList`) into `popDroppedFiles()`.
3. **Wayland IME (`zwp_text_input_manager_v3` / `zwp_text_input_v3`)**:
   - `wayland_text_input.nim` manages `enable`/`disable`, `set_content_type`, `set_cursor_rectangle`, `preedit_string` (converting UTF-8 byte offsets to rune indices via `byteOffsetToRune`), and `commit_string`, reporting `canImeSync` dynamically when the compositor advertises `zwp_text_input_manager_v3`.
4. **Cross-Platform Native OS Popups (`NativePopupSpec`)**:
   - `native_popup.nim` + `platform_native.nim` (`openPopup`, `getPopupSizes`, `makeCurrentPopup`, `makeCurrentParent`, `swapPopupBuffers`, `isPopupDismissed`, `closePopup`) open OS-managed popup surfaces sharing the parent OpenGL context:
     - **Wayland**: `xdg_popup` + `xdg_positioner` (`wayland_popup.nim`), with optional `grab`.
     - **X11**: `override_redirect` window (`platform_x11_popup.nim`).
     - **Windows**: `WS_POPUP` (`platform_win32_popup.nim`).
     - **macOS**: `NSPanel` (`platform_cocoa_popup.nim`).
5. **Showcase Launcher**:
   - `./scripts/showcase.nim` (`--rebuild`, `--build-only`) builds and launches `src/app/audit_showcase_main.nim` with `-d:release -d:shapeshifterGui`.

---

## 7. OpenGL 3.3 Core Default & Optional Vulkan 1.x Backend

`src/backends/render_backend.nim` + `render_vulkan.nim` default to **OpenGL 3.3 Core** (`gbAuto` / `gbOpenGl`) for desktop UI apps (lower idle RAM, ~2x faster startup, and hardware SDF rounded rects + 3D shadow maps), while offering a modular 5-stage **Vulkan 1.x** backend opt-in via `SHAPESHIFTER_BACKEND=vulkan` with automatic fallback to OpenGL 3.3 Core:

1. **Dynamic ABI & Device (`vulkan_abi.nim`, `vulkan_abi_wsi.nim`, `vulkan_device.nim`)**: loads `libvulkan.so.1` / `vulkan-1.dll` / `libvulkan.1.dylib` via `std/dynlib`, selects the best GPU (`discrete -> integrated -> virtual -> CPU`), and manages `VkDevice`, `VkQueue`, `VkCommandPool`, and host-visible `VkBuffer` allocations.
2. **WSI Surface & Swapchain (`vulkan_swapchain.nim`)**: creates `VkSurfaceKHR` (Wayland/X11/Win32), `VkSwapchainKHR` (`VK_FORMAT_B8G8R8A8_SRGB` when supported, with IEC 61966-2-1 sRGB-to-linear `colorToLinearF4` conversion), `VkRenderPass`, `VkFramebuffer`s, double-buffered semaphores/fences, and swapchain recreation on resize.
3. **Pure-Nim SPIR-V & 2D Pipelines (`vulkan_spirv.nim`, `vulkan_abi_pipe.nim`, `vulkan_pipeline.nim`, `vulkan_renderer.nim`)**: assembles SPIR-V 1.0 vertex/fragment modules in pure Nim (zero `glslangValidator`/`glslc` dependency), builds `solidPipe` and `texPipe`, uploads glyph/image/color-emoji textures, triangulates per-corner `CornerRadii` rounded rects/borders/shadows/gradients in stack buffers, and renders `DrawCmd` streams with `vkCmdSetScissor` clipping and `cmdLayerPush`/`cmdLayerPop` opacity.
4. **3D Scene Renderer (`vulkan_3d.nim`)**: projects and lights `Scene3DFrame` (`MeshDrawCmd3D`) with directional shading, sRGB-linearized materials, and depth-sorted triangles integrated into `render_backend.nim` frames.
5. **Unified Backend Selector (`render_backend.nim`)**: `SHAPESHIFTER_BACKEND=gl|auto` (default) uses OpenGL 3.3 Core; `SHAPESHIFTER_BACKEND=vulkan` activates Vulkan 1.x and falls back transparently to OpenGL 3.3 Core on any driver/WSI failure. Live verification: `tests/test_vulkan_smoke.nim`.
