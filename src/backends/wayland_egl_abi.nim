## EGL + xkbcommon dynamic ABI types/constants used by Wayland backends.
## Layer 3 (backends): imports std/dynlib ONLY.

import std/dynlib

const
  EglOpenglApi* = 0x30A2'u32
  EglOpenglBit* = 0x0008'i32
  EglRedSize* = 0x3024'i32
  EglGreenSize* = 0x3023'i32
  EglBlueSize* = 0x3022'i32
  EglAlphaSize* = 0x3021'i32
  EglDepthSize* = 0x3025'i32
  EglRenderableType* = 0x3040'i32
  EglSurfaceType* = 0x3033'i32
  EglWindowBit* = 0x0004'i32
  EglSamples* = 0x3031'i32 ## EGL_SAMPLES (MSAA sample count; system egl.h)
  EglContextMajorVersion* = 0x3098'i32
  EglContextMinorVersion* = 0x30FB'i32
  EglContextOpenGlProfileMask* = 0x30FD'i32
  EglContextCoreProfileBit* = 0x00000001'i32
  EglNone* = 0x3038'i32
  EglGlColorSpace* = 0x309D'i32 ## EGL_GL_COLORSPACE (Phase 3 sRGB default FB)
  EglGlColorSpaceSrgb* = 0x3089'i32 ## EGL_GL_COLORSPACE_SRGB

type
  WlEglWinCreateProc* = proc (surface: pointer; w, h: cint): pointer {.cdecl, gcsafe, raises: [].}
  WlEglWinDestroyProc* = proc (eglWin: pointer) {.cdecl, gcsafe, raises: [].}
  WlEglWinResizeProc* = proc (eglWin: pointer; w, h, dx, dy: cint) {.cdecl, gcsafe, raises: [].}

  EglGetDisplayProc* = proc (nativeDpy: pointer): pointer {.cdecl, gcsafe, raises: [].}
  EglInitProc* = proc (dpy: pointer; maj, min: ptr cint): cint {.cdecl, gcsafe, raises: [].}
  EglBindApiProc* = proc (api: uint32): cint {.cdecl, gcsafe, raises: [].}
  EglChooseCfgProc* = proc (dpy: pointer; attrs: ptr cint; cfgs: ptr pointer; maxCfg: cint; numCfg: ptr cint): cint {.cdecl, gcsafe, raises: [].}
  EglCreateCtxProc* = proc (dpy, cfg, share: pointer; attrs: ptr cint): pointer {.cdecl, gcsafe, raises: [].}
  EglCreateWinSurfProc* = proc (dpy, cfg, win: pointer; attrs: ptr cint): pointer {.cdecl, gcsafe, raises: [].}
  EglMakeCurrentProc* = proc (dpy, draw, read, ctx: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglSwapBuffersProc* = proc (dpy, surf: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglSwapIntervalProc* = proc (dpy: pointer; interval: cint): cint {.cdecl, gcsafe, raises: [].}
  EglDestroySurfProc* = proc (dpy, surf: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglDestroyCtxProc* = proc (dpy, ctx: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglTerminateProc* = proc (dpy: pointer): cint {.cdecl, gcsafe, raises: [].}
  EglGetProcProc* = proc (name: cstring): pointer {.cdecl, gcsafe, raises: [].}

  XkbCtxNewProc* = proc (flags: cint): pointer {.cdecl, gcsafe, raises: [].}
  XkbCtxUnrefProc* = proc (ctx: pointer) {.cdecl, gcsafe, raises: [].}
  XkbKeymapFromStrProc* = proc (ctx: pointer; s: cstring; format, flags: cint): pointer {.cdecl, gcsafe, raises: [].}
  XkbKeymapUnrefProc* = proc (km: pointer) {.cdecl, gcsafe, raises: [].}
  XkbStateNewProc* = proc (km: pointer): pointer {.cdecl, gcsafe, raises: [].}
  XkbStateUnrefProc* = proc (st: pointer) {.cdecl, gcsafe, raises: [].}
  XkbStateUpdateMaskProc* = proc (st: pointer; dM, latM, locM, dG, latG, locG: uint32): cint {.cdecl, gcsafe, raises: [].}
  XkbStateKeySymProc* = proc (st: pointer; key: uint32): uint32 {.cdecl, gcsafe, raises: [].}
  XkbStateKeyUtf8Proc* = proc (st: pointer; key: uint32; buf: cstring; sz: csize_t): cint {.cdecl, gcsafe, raises: [].}

  EglLibs* = ref object
    hWlEgl*, hEgl*: LibHandle
    eglWinCreate*: WlEglWinCreateProc
    eglWinDestroy*: WlEglWinDestroyProc
    eglWinResize*: WlEglWinResizeProc
    eglGetDisplay*: EglGetDisplayProc
    eglInit*: EglInitProc
    eglBindApi*: EglBindApiProc
    eglChooseCfg*: EglChooseCfgProc
    eglCreateCtx*: EglCreateCtxProc
    eglCreateWinSurf*: EglCreateWinSurfProc
    eglMakeCurrent*: EglMakeCurrentProc
    eglSwapBuffers*: EglSwapBuffersProc
    eglSwapInterval*: EglSwapIntervalProc
    eglDestroySurf*: EglDestroySurfProc
    eglDestroyCtx*: EglDestroyCtxProc
    eglTerminate*: EglTerminateProc
    eglGetProc*: EglGetProcProc

  XkbLibs* = ref object
    hXkb*: LibHandle
    xkbCtxNew*: XkbCtxNewProc
    xkbCtxUnref*: XkbCtxUnrefProc
    xkbKeymapStr*: XkbKeymapFromStrProc
    xkbKeymapUnref*: XkbKeymapUnrefProc
    xkbStateNew*: XkbStateNewProc
    xkbStateUnref*: XkbStateUnrefProc
    xkbUpdateMask*: XkbStateUpdateMaskProc
    xkbKeySym*: XkbStateKeySymProc
    xkbKeyUtf8*: XkbStateKeyUtf8Proc
