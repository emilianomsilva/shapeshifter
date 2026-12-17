## Minimal SDL2 runtime C-ABI declarations via dynlib (no SDL.h required).
## Layer 3 (backends): zero imports of src/core/.

when defined(windows):
  const SdlLib* = "SDL2.dll"
elif defined(macosx):
  const SdlLib* = "libSDL2-2.0.0.dylib"
else:
  const SdlLib* = "libSDL2-2.0.so.0"

const
  SdlInitVideo* = 0x00000020'u32
  SdlWindowPosCentered* = 0x2FFF0000'i32
  SdlWindowOpenGl* = 0x00000002'u32
  SdlWindowHidden* = 0x00000008'u32
  SdlWindowResizable* = 0x00000020'u32
  SdlWindowAllowHighDpi* = 0x00002000'u32
  SdlWindowBorderless* = 0x00000010'u32
  SdlWindowMinimized* = 0x00000040'u32
  SdlWindowMaximized* = 0x00000080'u32
  SdlGlDoubleBuffer* = 5.cint
  SdlGlContextMajorVersion* = 17.cint
  SdlGlContextMinorVersion* = 18.cint
  SdlGlContextProfileMask* = 21.cint
  SdlGlContextProfileCore* = 0x0001.cint
  SdlGlFramebufferSrgbCapable* = 23.cint ## SDL_GL_FRAMEBUFFER_SRGB_CAPABLE (Phase 3)

  SdlQuit* = 0x100'u32
  SdlWindowEvent* = 0x200'u32
  SdlKeyDown* = 0x300'u32
  SdlTextInput* = 0x303'u32
  SdlMouseMotion* = 0x400'u32
  SdlMouseButtonDown* = 0x401'u32
  SdlMouseButtonUp* = 0x402'u32
  SdlMouseWheel* = 0x403'u32
  SdlWindowEvExposed* = 3'u8
  SdlWindowEvResized* = 5'u8
  SdlWindowEvSizeChanged* = 6'u8
  SdlButtonLeft* = 1'u8
  SdlButtonMiddle* = 2'u8
  SdlButtonRight* = 3'u8

  SdlkBackspace* = 8'i32
  SdlkTab* = 9'i32
  SdlkReturn* = 13'i32
  SdlkEscape* = 27'i32
  SdlkA* = int32('a')
  SdlkC* = int32('c')
  SdlkV* = int32('v')
  SdlkX* = int32('x')
  SdlkY* = int32('y')
  SdlkZ* = int32('z')
  SdlkDelete* = 127'i32
  SdlkHome* = (1'i32 shl 30) or 74'i32
  SdlkPageUp* = (1'i32 shl 30) or 75'i32
  SdlkEnd* = (1'i32 shl 30) or 77'i32
  SdlkPageDown* = (1'i32 shl 30) or 78'i32
  SdlkRight* = (1'i32 shl 30) or 79'i32
  SdlkLeft* = (1'i32 shl 30) or 80'i32
  SdlkDown* = (1'i32 shl 30) or 81'i32
  SdlkUp* = (1'i32 shl 30) or 82'i32
  SdlkInsert* = (1'i32 shl 30) or 73'i32
  SdlkKpEnter* = (1'i32 shl 30) or 88'i32
  SdlkKp2* = (1'i32 shl 30) or 90'i32
  SdlkKp4* = (1'i32 shl 30) or 92'i32
  SdlkKp6* = (1'i32 shl 30) or 94'i32
  SdlkKp8* = (1'i32 shl 30) or 96'i32
  SdlkKpBackspace* = (1'i32 shl 30) or 187'i32
  SdlDropFile* = 0x1000'u32
  KmodShift* = 0x0003'u16
  SdlSysCursorArrow* = 0.cint
  SdlSysCursorIbeam* = 1.cint
  SdlSysCursorWait* = 2.cint ## SDL_SYSTEM_CURSOR_WAIT
  SdlSysCursorCrosshair* = 3.cint
  SdlSysCursorSizeNWSE* = 5.cint
  SdlSysCursorSizeNESW* = 6.cint
  SdlSysCursorSizeWE* = 7.cint
  SdlSysCursorSizeNS* = 8.cint
  SdlSysCursorSizeAll* = 9.cint
  SdlSysCursorNo* = 10.cint
  SdlSysCursorHand* = 11.cint

when defined(macosx):
  const
    SdlGlContextFlags* = 20.cint
    SdlGlContextForwardCompatibleFlag* = 0x0002.cint
    KmodPrimaryCtrl* = 0x0C00'u16
    KmodAlt* = 0x0300'u16   ## Option
    KmodSuper* = 0x00C0'u16 ## Control (secondary on macOS)
else:
  const
    KmodPrimaryCtrl* = 0x00C0'u16
    KmodAlt* = 0x0300'u16
    KmodSuper* = 0x0C00'u16 ## Gui/Windows key

type
  SdlWindow* = ptr object
  SdlGlContext* = pointer
  SdlCursor* = ptr object
  SdlRect* = object
    x*, y*, w*, h*: cint
  SdlWindowEv* = object
    evType*, timestamp*, windowId*: uint32
    event*, pad1*, pad2*, pad3*: uint8
    data1*, data2*: int32
  SdlKeyboardEv* = object
    evType*, timestamp*, windowId*: uint32
    state*, repeat*, pad2*, pad3*: uint8
    scancode*, sym*: int32
    keyMod*: uint16
    unused*: uint32
  SdlTextInputEv* = object
    evType*, timestamp*, windowId*: uint32
    text*: array[32, char]
  SdlMouseMotionEv* = object
    evType*, timestamp*, windowId*, which*, state*: uint32
    x*, y*, xrel*, yrel*: int32
  SdlMouseButtonEv* = object
    evType*, timestamp*, windowId*, which*: uint32
    button*, state*, clicks*, pad1*: uint8
    x*, y*: int32
  SdlMouseWheelEv* = object
    evType*, timestamp*, windowId*, which*: uint32
    x*, y*: int32
    direction*: uint32
    preciseX*, preciseY*: float32
  SdlDropEv* = object
    evType*, timestamp*: uint32
    file*: cstring
    windowId*: uint32
  SdlEventRaw* {.union.} = object
    evType*: uint32
    window*: SdlWindowEv
    key*: SdlKeyboardEv
    text*: SdlTextInputEv
    motion*: SdlMouseMotionEv
    button*: SdlMouseButtonEv
    wheel*: SdlMouseWheelEv
    drop*: SdlDropEv
    padding*: array[56, uint8]

# int SDL_Init(Uint32 flags);
proc sdlInit*(flags: uint32): cint {.importc: "SDL_Init", dynlib: SdlLib.}
# void SDL_Quit(void);
proc sdlQuit*() {.importc: "SDL_Quit", dynlib: SdlLib.}
# const char* SDL_GetError(void);
proc sdlGetError*(): cstring {.importc: "SDL_GetError", dynlib: SdlLib.}
# int SDL_GL_SetAttribute(SDL_GLattr attr, int value);
proc sdlGlSetAttribute*(attr, value: cint): cint {.importc: "SDL_GL_SetAttribute", dynlib: SdlLib.}
# SDL_Window* SDL_CreateWindow(const char* title, int x, int y, int w, int h, Uint32 flags);
proc sdlCreateWindow*(title: cstring; x, y, w, h: cint;
                      flags: uint32): SdlWindow {.importc: "SDL_CreateWindow", dynlib: SdlLib.}
# void SDL_DestroyWindow(SDL_Window* window);
proc sdlDestroyWindow*(w: SdlWindow) {.importc: "SDL_DestroyWindow", dynlib: SdlLib.}
# void SDL_SetWindowTitle(SDL_Window* window, const char* title);
proc sdlSetWindowTitle*(w: SdlWindow; title: cstring) {.importc: "SDL_SetWindowTitle", dynlib: SdlLib.}
# void SDL_SetWindowMinimumSize(SDL_Window* window, int min_w, int min_h);
proc sdlSetWindowMinimumSize*(w: SdlWindow; minW, minH: cint) {.importc: "SDL_SetWindowMinimumSize", dynlib: SdlLib.}
# Uint32 SDL_GetWindowFlags(SDL_Window* window); (SDL 2.0.5+)
proc sdlGetWindowFlags*(w: SdlWindow): uint32 {.importc: "SDL_GetWindowFlags", dynlib: SdlLib.}
# void SDL_SetWindowBordered(SDL_Window* window, SDL_bool bordered); (SDL 2.0.5+)
proc sdlSetWindowBordered*(w: SdlWindow; bordered: cint) {.importc: "SDL_SetWindowBordered", dynlib: SdlLib.}
# int SDL_MinimizeWindow(SDL_Window* window); (SDL 2.0.5+)
proc sdlMinimizeWindow*(w: SdlWindow): cint {.importc: "SDL_MinimizeWindow", dynlib: SdlLib.}
# int SDL_MaximizeWindow(SDL_Window* window); (SDL 2.0.5+)
proc sdlMaximizeWindow*(w: SdlWindow): cint {.importc: "SDL_MaximizeWindow", dynlib: SdlLib.}
# int SDL_RestoreWindow(SDL_Window* window); (SDL 2.0.5+)
proc sdlRestoreWindow*(w: SdlWindow): cint {.importc: "SDL_RestoreWindow", dynlib: SdlLib.}
# void SDL_SetWindowPosition(SDL_Window* window, int x, int y);
proc sdlSetWindowPosition*(w: SdlWindow; x, y: cint) {.importc: "SDL_SetWindowPosition", dynlib: SdlLib.}
# void SDL_GetWindowPosition(SDL_Window* window, int* x, int* y);
proc sdlGetWindowPosition*(w: SdlWindow; x, y: ptr cint) {.importc: "SDL_GetWindowPosition", dynlib: SdlLib.}
# void SDL_ShowWindow(SDL_Window* window);
proc sdlShowWindow*(w: SdlWindow) {.importc: "SDL_ShowWindow", dynlib: SdlLib.}
# void SDL_GetWindowSize(SDL_Window* window, int* w, int* h);
proc sdlGetWindowSize*(w: SdlWindow; lw, lh: ptr cint) {.importc: "SDL_GetWindowSize", dynlib: SdlLib.}
# SDL_GLContext SDL_GL_CreateContext(SDL_Window* window);
proc sdlGlCreateContext*(w: SdlWindow): SdlGlContext {.importc: "SDL_GL_CreateContext", dynlib: SdlLib.}
# int SDL_GL_GetAttribute(SDL_GLattr attr, int *value);
proc sdlGlGetAttribute*(attr: cint; value: ptr cint): cint {.importc: "SDL_GL_GetAttribute", dynlib: SdlLib.}
# void SDL_GL_DeleteContext(SDL_GLContext context);
proc sdlGlDeleteContext*(ctx: SdlGlContext) {.importc: "SDL_GL_DeleteContext", dynlib: SdlLib.}
# int SDL_GL_SetSwapInterval(int interval);
proc sdlGlSetSwapInterval*(interval: cint): cint {.importc: "SDL_GL_SetSwapInterval", dynlib: SdlLib.}
# void SDL_GL_SwapWindow(SDL_Window* window);
proc sdlGlSwapWindow*(w: SdlWindow) {.importc: "SDL_GL_SwapWindow", dynlib: SdlLib.}
# void SDL_GL_GetDrawableSize(SDL_Window* window, int* w, int* h);
proc sdlGlGetDrawableSize*(w: SdlWindow; dw, dh: ptr cint) {.importc: "SDL_GL_GetDrawableSize", dynlib: SdlLib.}
# void* SDL_GL_GetProcAddress(const char* proc);
proc sdlGlGetProcAddress*(name: cstring): pointer {.importc: "SDL_GL_GetProcAddress", dynlib: SdlLib, cdecl.}
# int SDL_WaitEventTimeout(SDL_Event* event, int timeout);
proc sdlWaitEventTimeout*(ev: ptr SdlEventRaw; timeoutMs: cint): cint {.importc: "SDL_WaitEventTimeout", dynlib: SdlLib.}
# int SDL_PollEvent(SDL_Event* event);
proc sdlPollEvent*(ev: ptr SdlEventRaw): cint {.importc: "SDL_PollEvent", dynlib: SdlLib.}
# SDL_Keymod SDL_GetModState(void);
proc sdlGetModState*(): uint16 {.importc: "SDL_GetModState", dynlib: SdlLib.}
# Uint32 SDL_GetTicks(void);
proc sdlGetTicks*(): uint32 {.importc: "SDL_GetTicks", dynlib: SdlLib.}
# void SDL_StartTextInput(void);
proc sdlStartTextInput*() {.importc: "SDL_StartTextInput", dynlib: SdlLib.}
# void SDL_StopTextInput(void);
proc sdlStopTextInput*() {.importc: "SDL_StopTextInput", dynlib: SdlLib.}
# void SDL_SetTextInputRect(const SDL_Rect* rect);
proc sdlSetTextInputRect*(rect: ptr SdlRect) {.importc: "SDL_SetTextInputRect", dynlib: SdlLib.}
# char* SDL_GetClipboardText(void);
proc sdlGetClipboardText*(): cstring {.importc: "SDL_GetClipboardText", dynlib: SdlLib, gcsafe, raises: [].}
# int SDL_SetClipboardText(const char* text);
proc sdlSetClipboardText*(text: cstring): cint {.importc: "SDL_SetClipboardText", dynlib: SdlLib, gcsafe, raises: [].}
# void SDL_free(void* mem);
proc sdlFree*(mem: pointer) {.importc: "SDL_free", dynlib: SdlLib, gcsafe, raises: [].}
# SDL_Cursor* SDL_CreateSystemCursor(SDL_SystemCursor id);
proc sdlCreateSystemCursor*(id: cint): SdlCursor {.importc: "SDL_CreateSystemCursor", dynlib: SdlLib.}
# void SDL_SetCursor(SDL_Cursor* cursor);
proc sdlSetCursor*(cursor: SdlCursor) {.importc: "SDL_SetCursor", dynlib: SdlLib.}
# void SDL_FreeCursor(SDL_Cursor* cursor);
proc sdlFreeCursor*(cursor: SdlCursor) {.importc: "SDL_FreeCursor", dynlib: SdlLib.}
