## Native OS actions for App Manager (open, remove, rename, update).
## Adapted from tests/fixtures/app-manager-main.zip under strict Nim 2.x rules.

import std/[os, osproc, sequtils, streams, strutils]
import ./am_collectors

const
  AilUpdateBin* = "/opt/appimagelauncher.AppDir/usr/bin/update"

type
  AppActionError* = object of CatchableError
    code*: string
    detail*: string

proc newAppActionError*(code: string; detail = ""): ref AppActionError =
  new(result)
  result.code = code
  result.detail = detail
  result.msg = if detail.len > 0: code & ": " & detail else: code

proc shellQuote(s: string): string =
  "'" & s.replace("'", "'\\''") & "'"

proc spawnDetached*(cmd: seq[string]) =
  if cmd.len == 0:
    return
  let script = "exec " & cmd.mapIt(shellQuote(it)).join(" ") &
               " </dev/null >/dev/null 2>&1"
  discard execShellCmd("setsid -f sh -c " & shellQuote(script))

proc openManagedApp*(app: ManagedApp) =
  ## Launches the selected application natively.
  var cmd: seq[string] = @[]
  let pkgSource = app.kind
  case pkgSource
  of "appimage", "manual":
    if app.path.len == 0 or not fileExists(app.path):
      raise newAppActionError("not_found", app.path)
    cmd = @[app.path]
  of "snap":
    if findExe("snap").len == 0:
      raise newAppActionError("open_failed", "snap not found")
    cmd = @["snap", "run", app.name]
  of "flatpak":
    if findExe("flatpak").len == 0:
      raise newAppActionError("open_failed", "flatpak not found")
    cmd = @["flatpak", "run", (if app.source.len > 0: app.source else: app.name)]
  of "apt":
    let exe = findExe(app.name)
    if exe.len == 0:
      raise newAppActionError("open_unavailable", app.name)
    cmd = @[exe]
  else:
    return
  spawnDetached(cmd)

proc removeCommand*(app: ManagedApp): seq[string] =
  ## Returns the native uninstall command for package-managed apps.
  let pkgSource = app.kind
  case pkgSource
  of "apt": @["pkexec", "apt", "remove", "-y", app.name]
  of "snap": @["pkexec", "snap", "remove", app.name]
  of "flatpak": @["flatpak", "uninstall", "-y", (if app.source.len > 0: app.source else: app.name)]
  else: @[]

proc removeManagedApp*(app: ManagedApp) =
  ## Uninstalls or deletes the application. Raises AppActionError on failure.
  let cmd = removeCommand(app)
  try:
    if app.kind == "appimage":
      if app.path.len > 0 and fileExists(app.path):
        removeFile(app.path)
      if app.desktop.len > 0 and fileExists(app.desktop):
        removeFile(app.desktop)
    elif cmd.len > 0:
      let p = startProcess("timeout", args = @["180"] & cmd,
                           options = {poUsePath, poStdErrToStdOut})
      try:
        let outp = p.outputStream.readAll()
        let code = p.waitForExit()
        if code != 0:
          let msg = outp.strip()
          raise newAppActionError("remove_failed", if msg.len > 0: msg else: "exit " & $code)
      finally:
        p.close()
    else:
      if app.path.len > 0 and fileExists(app.path):
        removeFile(app.path)
      elif app.path.len > 0 and dirExists(app.path):
        removeDir(app.path)
  except AppActionError:
    raise
  except CatchableError as e:
    raise newAppActionError("remove_failed", e.msg)

proc renameAppImage*(app: ManagedApp; newName: string): bool =
  ## Renames an integrated AppImage by updating Name= inside its .desktop file.
  if app.kind != "appimage" or app.desktop.len == 0:
    return false
  let trimmed = newName.strip()
  if trimmed.len == 0:
    return false
  var content = ""
  try:
    content = readFile(app.desktop)
  except CatchableError as e:
    raise newAppActionError("rename_failed", e.msg)

  var output: seq[string] = @[]
  var replaced = false
  for line in content.splitLines(keepEol = true):
    if not replaced and line.startsWith("Name="):
      let eol =
        if line.endsWith("\r\n"): "\r\n"
        elif line.endsWith("\n"): "\n"
        else: ""
      output.add("Name=" & trimmed & eol)
      replaced = true
    else:
      output.add(line)
  if not replaced:
    return false
  try:
    writeFile(app.desktop, output.join(""))
  except CatchableError as e:
    raise newAppActionError("rename_failed", e.msg)
  result = true

proc updateAppImage*(app: ManagedApp) =
  ## Starts AppImageLauncher's updater for an integrated AppImage.
  if app.kind != "appimage":
    return
  if app.path.len == 0 or not fileExists(app.path):
    raise newAppActionError("not_found", app.path)
  if not fileExists(AilUpdateBin):
    raise newAppActionError("update_unavailable", AilUpdateBin)
  spawnDetached(@[AilUpdateBin, app.path])
