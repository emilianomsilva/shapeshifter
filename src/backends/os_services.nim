## Pure-Nim Native OS Services: File/Folder Dialogs, Tray, Menu Bar, OpenURL, and Drag-and-Drop URI decoding.
## Layer 3 (backends): imports contracts/*, sibling backends (win32/cocoa ABI), stdlib; zero SDL2.

import std/[base64, os, osproc, strutils, unicode]
import contracts/[geometry, os_types]
when not defined(windows) and not defined(macosx):
  import std/[posix, times] ## bounded popen capture + appearance cache
when defined(windows):
  import ./win32_abi
when defined(macosx):
  import ./cocoa_abi

proc escapeAppleScriptStr*(s: string): string =
  result = newStringOfCap(s.len)
  for ch in s:
    if ch == '\\': result.add("\\\\")
    elif ch == '"': result.add("\\\"")
    elif ch notin {'\0', '\r', '\n'}: result.add(ch)

proc encodePowerShellUtf16B64*(script: string): string =
  ## UTF-16LE (with surrogate pairs for astral runes), base64-encoded.
  ## Iterating UTF-8 bytes here would mojibake non-ASCII titles/paths.
  var bytes = newSeqOfCap[byte](script.len * 2)
  for r in script.runes:
    let cp = uint32(r)
    if cp <= 0xFFFF'u32:
      bytes.add(byte(cp and 0xFF'u32))
      bytes.add(byte((cp shr 8) and 0xFF'u32))
    else:
      let adj = cp - 0x10000'u32
      for u in [uint32(0xD800) + (adj shr 10), uint32(0xDC00) + (adj and 0x3FF'u32)]:
        bytes.add(byte(u and 0xFF'u32))
        bytes.add(byte((u shr 8) and 0xFF'u32))
  result = encode(bytes)

proc escapePsSingleQuoted*(s: string): string {.inline.} =
  s.replace("'", "''")

proc decodePercentUri*(uri: string): string =
  ## Decodes file:///path%20with%20spaces URIs into local filesystem paths (POSIX / Windows).
  var body = uri.strip()
  if body.len == 0 or body.startsWith("#"): return ""
  if body.startsWith("file://"):
    body = body[7 .. ^1]
    if body.startsWith("localhost/"): body = body[9 .. ^1]
    when defined(windows):
      if body.len >= 3 and body[0] == '/' and body[2] == ':': body = body[1 .. ^1]
  var i = 0
  while i < body.len:
    if body[i] == '%' and i + 2 < body.len:
      try:
        let b = parseHexInt(body[i + 1 .. i + 2])
        result.add(char(b)); i += 3; continue
      except ValueError: discard
    result.add(body[i]); inc i

proc parseUriDropList*(payload: string): seq[string] =
  ## Parses RFC 2483 text/uri-list payloads from Xdnd / Wayland wl_data_device / OS drop.
  result = @[]
  for rawLine in payload.splitLines():
    let path = decodePercentUri(rawLine)
    if path.len > 0: result.add(path)

proc openFileDialog*(spec: FileDialogSpec): FileDialogResult =
  ## Invokes OS native file/folder picker (zenity/kdialog, PowerShell -EncodedCommand, escaped osascript).
  when defined(windows):
    let p = findExe("powershell")
    if p.len == 0: return FileDialogResult(accepted: false, error: "PowerShell unavailable")
    let titlePs = escapePsSingleQuoted(spec.title)
    let dirPs = escapePsSingleQuoted(spec.defaultDir)
    let namePs = escapePsSingleQuoted(spec.defaultName)
    let script =
      case spec.kind
      of fdSelectFolder:
        "Add-Type -AssemblyName System.Windows.Forms; $d=New-Object System.Windows.Forms.FolderBrowserDialog; " &
        "$d.Description='" & titlePs & "'; if('" & dirPs & "' -ne ''){$d.SelectedPath='" & dirPs & "'}; " &
        "if($d.ShowDialog() -eq 'OK'){Write-Output $d.SelectedPath}"
      of fdSaveFile:
        "Add-Type -AssemblyName System.Windows.Forms; $d=New-Object System.Windows.Forms.SaveFileDialog; " &
        "$d.Title='" & titlePs & "'; $d.InitialDirectory='" & dirPs & "'; $d.FileName='" & namePs & "'; " &
        "if($d.ShowDialog() -eq 'OK'){Write-Output $d.FileName}"
      of fdOpenMultiple:
        "Add-Type -AssemblyName System.Windows.Forms; $d=New-Object System.Windows.Forms.OpenFileDialog; " &
        "$d.Multiselect=$true; $d.Title='" & titlePs & "'; $d.InitialDirectory='" & dirPs & "'; " &
        "if($d.ShowDialog() -eq 'OK'){foreach($f in $d.FileNames){Write-Output $f}}"
      of fdOpenFile:
        "Add-Type -AssemblyName System.Windows.Forms; $d=New-Object System.Windows.Forms.OpenFileDialog; " &
        "$d.Title='" & titlePs & "'; $d.InitialDirectory='" & dirPs & "'; " &
        "if($d.ShowDialog() -eq 'OK'){Write-Output $d.FileName}"
    try:
      let (outStr, code) = execCmdEx(quoteShell(p) & " -NoProfile -STA -EncodedCommand " & encodePowerShellUtf16B64(script))
      if code != 0 or outStr.strip().len == 0: return FileDialogResult(accepted: false)
      var paths: seq[string] = @[]
      for line in outStr.splitLines():
        let s = line.strip()
        if s.len > 0: paths.add(s)
      return FileDialogResult(accepted: paths.len > 0, paths: paths)
    except CatchableError as e: return FileDialogResult(accepted: false, error: e.msg)
  elif defined(macosx):
    let osa = findExe("osascript")
    if osa.len == 0: return FileDialogResult(accepted: false, error: "osascript unavailable")
    let t = escapeAppleScriptStr(spec.title)
    let script =
      case spec.kind
      of fdSelectFolder: "POSIX path of (choose folder with prompt \"" & t & "\")"
      of fdSaveFile: "POSIX path of (choose file name with prompt \"" & t & "\")"
      of fdOpenMultiple, fdOpenFile: "POSIX path of (choose file with prompt \"" & t & "\")"
    try:
      let (outStr, code) = execCmdEx(quoteShell(osa) & " -e " & quoteShell(script))
      if code != 0 or outStr.strip().len == 0: return FileDialogResult(accepted: false)
      return FileDialogResult(accepted: true, paths: @[outStr.strip()])
    except CatchableError as e: return FileDialogResult(accepted: false, error: e.msg)
  else:
    let zen = findExe("zenity")
    if zen.len > 0:
      var cmd = quoteShell(zen) & " --file-selection --separator=" & quoteShell("\n")
      if spec.title.len > 0: cmd.add(" --title=" & quoteShell(spec.title))
      if spec.defaultDir.len > 0 or spec.defaultName.len > 0:
        let fullDef = if spec.defaultDir.len > 0 and spec.defaultName.len > 0: spec.defaultDir / spec.defaultName
                      elif spec.defaultDir.len > 0: spec.defaultDir else: spec.defaultName
        cmd.add(" --filename=" & quoteShell(fullDef))
      case spec.kind
      of fdOpenFile: discard
      of fdOpenMultiple: cmd.add(" --multiple")
      of fdSaveFile: cmd.add(" --save --confirm-overwrite")
      of fdSelectFolder: cmd.add(" --directory")
      for flt in spec.filters:
        if flt.patterns.len > 0: cmd.add(" --file-filter=" & quoteShell(flt.label & " | " & flt.patterns.join(" ")))
      try:
        let (outStr, code) = execCmdEx(cmd)
        if code != 0: return FileDialogResult(accepted: false)
        var paths: seq[string] = @[]
        for line in outStr.splitLines():
          let s = line.strip()
          if s.len > 0: paths.add(s)
        return FileDialogResult(accepted: paths.len > 0, paths: paths)
      except CatchableError as e: return FileDialogResult(accepted: false, error: e.msg)

    let kd = findExe("kdialog")
    if kd.len > 0:
      let flag =
        case spec.kind
        of fdOpenFile, fdOpenMultiple: "--getopenfilename"
        of fdSaveFile: "--getsavefilename"
        of fdSelectFolder: "--getexistingdirectory"
      let startDir = if spec.defaultDir.len > 0: spec.defaultDir else: getCurrentDir()
      var cmd = quoteShell(kd) & " " & flag & " " & quoteShell(startDir)
      if spec.kind == fdOpenMultiple: cmd.add(" --multiple")
      try:
        let (outStr, code) = execCmdEx(cmd)
        if code != 0: return FileDialogResult(accepted: false)
        var paths: seq[string] = @[]
        for line in outStr.splitLines():
          let s = line.strip()
          if s.len > 0: paths.add(s)
        return FileDialogResult(accepted: paths.len > 0, paths: paths)
      except CatchableError as e: return FileDialogResult(accepted: false, error: e.msg)
    result = FileDialogResult(accepted: false, error: "No native dialog tool found (zenity/kdialog)")

proc sendDesktopNotification*(title, body: string): bool =
  ## Dispatches an OS notification cleanly and reaps short-lived helper child to prevent zombies.
  when defined(linux):
    let ns = findExe("notify-send")
    if ns.len == 0: return false
    try:
      let p = startProcess(ns, args = @["--", title, body], options = {poUsePath})
      discard p.waitForExit(); p.close(); return true
    except CatchableError: return false
  elif defined(macosx):
    let osa = findExe("osascript")
    if osa.len == 0: return false
    try:
      let (_, code) = execCmdEx(quoteShell(osa) & " -e " & quoteShell("display notification \"" & escapeAppleScriptStr(body) & "\" with title \"" & escapeAppleScriptStr(title) & "\""))
      return code == 0
    except CatchableError: return false
  else:
    result = false

proc buildVaultDefaultMenu*(): MenuSpec =
  MenuSpec(
    id: "mainMenu", title: "File",
    items: @[
      MenuItemSpec(id: "mnuOpen", label: "Open Media Files...", shortcut: "Ctrl+O", kind: mkAction, enabled: true),
      MenuItemSpec(id: "mnuFolder", label: "Select Watch Folder...", shortcut: "Ctrl+Shift+O", kind: mkAction, enabled: true),
      MenuItemSpec(id: "mnuSave", label: "Export Manifest...", shortcut: "Ctrl+S", kind: mkAction, enabled: true),
      MenuItemSpec(id: "mnuSep", label: "", kind: mkSeparator, enabled: false),
      MenuItemSpec(id: "mnuA11y", label: "AT-SPI2 Reader Announcements", shortcut: "F6", kind: mkCheckbox, checked: true, enabled: true)
    ]
  )

proc buildVaultTraySpec*(): TraySpec =
  TraySpec(id: "vaultTray", tooltip: "shapeshifter AetherVault (Zero-SDL2)", visible: true, menu: buildVaultDefaultMenu())

# ---- Live OS appearance (ADR-017, AUDIT Tier 3) ----

when not defined(windows) and not defined(macosx):
  proc runCmdCapture*(cmd: string; args: seq[string]; timeoutMs = 600): string =
    ## Runs a short-lived helper with a hard timeout. Drains stdout/stderr
    ## continuously (no pipe-buffer deadlock) and always closes the Process.
    if findExe(cmd).len == 0: return ""
    var p: Process = nil
    try:
      p = startProcess(cmd, args = args,
                       options = {poStdErrToStdOut, poUsePath})
      let fd = cint(p.outputHandle)
      var outp = ""
      var buf = newString(4096)
      let deadline = epochTime() + float64(max(1, timeoutMs)) / 1000.0
      var exited = false
      var eof = false
      while not (exited and eof):
        let now = epochTime()
        if now >= deadline:
          kill(p)
          discard waitForExit(p, 100)
          return ""
        if not exited and not p.running: exited = true
        if eof and not exited:
          sleep(5) # helper closed stdout early; wait for process exit/timeout
          continue
        let waitMs = min(20, max(1, int((deadline - now) * 1000.0 + 0.999)))
        var pfd = TPollfd(fd: fd, events: POLLIN)
        let ready = poll(addr pfd, 1, cint(waitMs))
        if ready > 0 and (pfd.revents and (POLLIN or POLLHUP or POLLERR)) != 0:
          let n = read(fd, addr buf[0], buf.len)
          if n > 0:
            outp.add(buf[0 ..< n])
          elif n == 0:
            eof = true
          else:
            let e = int(osLastError())
            if e != int(EINTR) and e != int(EAGAIN) and e != int(EWOULDBLOCK):
              eof = true
        if not exited and not p.running: exited = true
      result = outp
    except CatchableError:
      if p != nil:
        try:
          kill(p)
          discard waitForExit(p, 100)
        except CatchableError: discard
      result = ""
    finally:
      if p != nil:
        try: p.close()
        except CatchableError: discard

  proc parseFontSpec(spec: string): tuple[family: string, sizePt: float32] =
    ## Parses GTK font descriptions like "Inter 11" / "Noto Sans Bold 12".
    result = ("", 0.0'f32)
    let t = spec.strip()
    if t.len == 0: return result
    let parts = t.rsplit(' ', 1)
    if parts.len == 2:
      try:
        result.sizePt = parseFloat(parts[1]).float32
        result.family = parts[0].strip()
        return result
      except CatchableError:
        discard
    result.family = t

when not defined(windows) and not defined(macosx):
  const AppearanceCacheTtlSec = 5.0
  var gAppearanceCache: OsAppearance
  var gAppearanceCacheAt = 0.0
  var gAppearanceCacheValid = false

  proc clearOsAppearanceCache*() =
    ## Test/diagnostic hook: force the next queryOsAppearance() to probe OS.
    gAppearanceCacheValid = false

  proc applyGsInterfaceOutput*(app: var OsAppearance; output: string; darkKnown: var bool) =
    ## Parses `gsettings list-recursively org.gnome.desktop.interface` lines
    ## ("schema key value") into OsAppearance fields.
    for rawLine in output.splitLines():
      var rest = rawLine.strip()
      let p1 = rest.find(' ')
      if p1 <= 0: continue
      if rest[0 ..< p1] != "org.gnome.desktop.interface": continue
      rest = rest[p1 + 1 .. ^1].strip()
      let p2 = rest.find(' ')
      if p2 <= 0: continue
      let key = rest[0 ..< p2]
      let val = rest[p2 + 1 .. ^1].strip()
      case key
      of "color-scheme":
        if val.contains("prefer-dark"):
          app.darkMode = true; darkKnown = true
        elif val.contains("prefer-light") or val.contains("'default'"):
          app.darkMode = false; darkKnown = true
      of "gtk-theme":
        if not darkKnown and val.toLowerAscii().contains("dark"):
          app.darkMode = true; darkKnown = true
      of "text-scaling-factor":
        try:
          let f = parseFloat(val).float32
          if f > 0.1'f32 and f < 4.0'f32: app.fontScale = f
        except CatchableError: discard
      of "enable-animations":
        if val.toLowerAscii() == "false": app.reducedMotion = true
      of "font-name":
        let parsed = parseFontSpec(val.strip(chars = {'\''}))
        if parsed.family.len > 0:
          app.fontFamily = parsed.family
          if parsed.sizePt > 0.0'f32 and app.fontScale == 1.0'f32:
            app.fontScale = clamp(parsed.sizePt / 11.0'f32, 0.75'f32, 1.75'f32)
      else: discard

proc queryOsAppearance*(): OsAppearance =
  ## Best-effort live appearance snapshot; unknown fields stay at defaults
  ## (light, scale 1.0, no accent) so apps can theme-sync opportunistically.
  ## Bounded and cached for 5s per process on Linux.
  when not defined(windows) and not defined(macosx):
    if gAppearanceCacheValid and epochTime() - gAppearanceCacheAt < AppearanceCacheTtlSec:
      return gAppearanceCache
  result = OsAppearance(darkMode: false, accentColor: Color(), hasAccent: false,
                        fontScale: 1.0'f32, fontFamily: "", reducedMotion: false,
                        highContrast: false)
  when defined(windows):
    # Registry: HKCU ...\Themes\Personalize AppsUseLightTheme (DWORD).
    var sub = utf8ToUtf16Le("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize")
    var valName = utf8ToUtf16Le("AppsUseLightTheme")
    var hkey: pointer = nil
    let hkcu = cast[pointer](cast[int64](cast[int32](0x80000001'i32)))
    if winRegOpenKeyExW(hkcu, addr sub[0], 0'u32, 0x20019'u32, addr hkey) == 0 and hkey != nil:
      var typ: uint32 = 0'u32
      var data: uint32 = 1'u32
      var dataSize: uint32 = 4'u32
      if winRegQueryValueExW(hkey, addr valName[0], nil, addr typ,
                            cast[ptr uint8](addr data), addr dataSize) == 0 and typ == 4'u32:
        result.darkMode = data == 0'u32
      discard winRegCloseKey(hkey)
    # Accent via DWM colorization (COLORREF 0x00BBGGRR).
    var colorRef: uint32 = 0'u32
    var opaque: int32 = 0'i32
    if winDwmGetColorizationColor(addr colorRef, addr opaque) == 0:
      result.accentColor = Color(r: uint8(colorRef and 0xFF'u32),
                                 g: uint8((colorRef shr 8) and 0xFF'u32),
                                 b: uint8((colorRef shr 16) and 0xFF'u32), a: 255'u8)
      result.hasAccent = true
    # Reduced motion: SPI_GETCLIENTAREAANIMATION (0x1042) BOOL in param.
    var animOn: int32 = 1'i32
    if winSystemParametersInfoW(0x1042'u32, 0'u32, cast[pointer](addr animOn), 0'u32) != 0:
      result.reducedMotion = animOn == 0
    # High contrast: SPI_GETHIGHCONTRAST (0x0042), HIGHCONTRAST{cbSize,flags,..}.
    var hcStruct = newSeq[uint8](24)
    cast[ptr uint32](addr hcStruct[0])[] = 24'u32
    if winSystemParametersInfoW(0x0042'u32, 24'u32, cast[pointer](addr hcStruct[0]), 0'u32) != 0:
      let flags = cast[ptr uint32](addr hcStruct[4])[]
      result.highContrast = (flags and 1'u32) != 0'u32
  elif defined(macosx):
    let app = objcMsg0(objcGetClass("NSApplication".cstring), selRegisterName("sharedApplication".cstring))
    if app != nil:
      let appr = objcMsg0(app, selRegisterName("effectiveAppearance".cstring))
      if appr != nil:
        let nameObj = objcMsg0(appr, selRegisterName("name".cstring))
        if nameObj != nil:
          let c = objcMsgGetCstr(nameObj, selRegisterName("UTF8String".cstring))
          if c != nil:
            result.darkMode = ($c).contains("Dark")
    let ws = objcMsg0(objcGetClass("NSWorkspace".cstring), selRegisterName("sharedWorkspace".cstring))
    if ws != nil:
      result.reducedMotion =
        objcMsgGetU8(ws, selRegisterName("accessibilityDisplayShouldReduceMotion".cstring)) != 0'u8
  else:
    # Linux: xdg-desktop-portal Settings first (color-scheme), then
    # gsettings, then ~/.config/gtk-4.0/settings.ini.
    var darkKnown = false
    if getEnv("DBUS_SESSION_BUS_ADDRESS").len > 0 or
       fileExists("/run/user/" & $getEnv("UID") & "/bus"):
      let outp = runCmdCapture("gdbus", @["call", "--session",
        "--dest", "org.freedesktop.portal.Desktop",
        "--object-path", "/org/freedesktop/portal/settings",
        "--method", "org.freedesktop.DBus.Properties.Get",
        "org.freedesktop.appearance", "color-scheme"], 300)
      if outp.contains("uint32 1"):
        result.darkMode = true; darkKnown = true
      elif outp.contains("uint32 2"):
        result.darkMode = false; darkKnown = true
    let gsOut = runCmdCapture("gsettings",
      @["list-recursively", "org.gnome.desktop.interface"], 400)
    if gsOut.len > 0:
      applyGsInterfaceOutput(result, gsOut, darkKnown)
    if not darkKnown or result.fontFamily.len == 0:
      let cfgPath = getHomeDir() / ".config/gtk-4.0/settings.ini"
      if fileExists(cfgPath):
        try:
          for line in readFile(cfgPath).splitLines():
            let t = line.strip()
            if not darkKnown and t.startsWith("gtk-application-prefer-dark-theme"):
              let v = t.toLowerAscii()
              result.darkMode = v.contains("true") or v.endsWith("=1") or v.endsWith("=1\r")
              darkKnown = true
            elif result.fontFamily.len == 0 and t.startsWith("gtk-font-name"):
              let parts = t.split('=', 1)
              if parts.len == 2:
                let parsed = parseFontSpec(parts[1].strip())
                result.fontFamily = parsed.family
                if parsed.sizePt > 0.0'f32 and result.fontScale == 1.0'f32:
                  result.fontScale = clamp(parsed.sizePt / 11.0'f32, 0.75'f32, 1.75'f32)
        except CatchableError:
          discard
  when not defined(windows) and not defined(macosx):
    gAppearanceCache = result
    gAppearanceCacheAt = epochTime()
    gAppearanceCacheValid = true
