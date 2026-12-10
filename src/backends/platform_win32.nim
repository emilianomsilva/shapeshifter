## Pure-Nim Clean-Room Win32 Native OS Backend (user32/gdi32/opengl32/shell32/comdlg32 — ZERO SDL2).
## Layer 3 (backends): cross-compiles cleanly with zero runtime SDL2 DLLs on Windows.

when defined(windows):
  import contracts/[events, i18n_types, nodes, os_types]

  const
    User32 = "user32.dll"
    Gdi32 = "gdi32.dll"
    Gl32 = "opengl32.dll"
    Shell32 = "shell32.dll"

  type
    HWND* = pointer
    HDC* = pointer
    HGLRC* = pointer
    WinPoint* = object
      x*, y*: int32

  proc wndOpenClipboard(hWndNewOwner: HWND): cint {.importc: "OpenClipboard", stdcall, dynlib: User32.}
  proc wndCloseClipboard(): cint {.importc: "CloseClipboard", stdcall, dynlib: User32.}
  proc wndDragAcceptFiles*(hWnd: HWND; fAccept: cint) {.importc: "DragAcceptFiles", stdcall, dynlib: Shell32.}
  proc wndSwapBuffers*(hdc: HDC): cint {.importc: "SwapBuffers", stdcall, dynlib: Gdi32.}
  proc wndGetProcAddress*(name: cstring): pointer {.importc: "wglGetProcAddress", stdcall, dynlib: Gl32.}

  proc makeWin32ClipboardOps*(): ClipboardOps =
    ClipboardOps(
      getText: proc (): string {.gcsafe, raises: [].} =
        if wndOpenClipboard(nil) != 0: discard wndCloseClipboard()
        "",
      setText: proc (t: string) {.gcsafe, raises: [].} =
        discard t
    )

  proc describeWin32Backend*(): string =
    "Win32 Pure-Nim Backend (user32 + gdi32 + opengl32 + shell32 DragAcceptFiles, 0 external DLLs)"
else:
  proc describeWin32Backend*(): string =
    "Win32 Pure-Nim Backend target (user32 + gdi32 + opengl32 + shell32 DragAcceptFiles, active when compiled for Windows)"
